import Foundation
import AVFoundation
import ClerkKit

// MARK: - State

enum VoiceSessionState: Equatable {
    case idle
    case connecting
    case ready
    case listening
    case speaking
    case error(String)
}

// MARK: - WebSocket Delegate

private final class WebSocketDelegate: NSObject, URLSessionWebSocketDelegate {
    var onOpen: (() -> Void)?
    var onClose: ((URLSessionWebSocketTask.CloseCode) -> Void)?

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        onOpen?()
    }
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        onClose?(closeCode)
    }
}

// MARK: - Service

@Observable
final class GeminiLiveService {

    var sessionState: VoiceSessionState = .idle
    var transcript: String = ""

    // Streaming transcript callbacks. Each delta is a small fragment;
    // the view should append to a single bubble per turn, then reset on onTurnComplete.
    var onAssistantDelta: ((String) -> Void)?
    var onUserDelta: ((String) -> Void)?
    var onTurnComplete: (() -> Void)?

    private var webSocket: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private var socketDelegate = WebSocketDelegate()

    private var audioEngine = AVAudioEngine()
    private var playerNode = AVAudioPlayerNode()
    private var outputFormat: AVAudioFormat?
    private var isMicMuted = true
    private var sessionConnected = false
    private var pendingListenAfterConnect = false

    // Watchdog: if no message arrives within this many seconds, transition
    // to .error and tear down. Prevents the UI hanging in .listening forever
    // when the WebSocket dies without a close frame.
    private static let receiveTimeoutSeconds: TimeInterval = 30
    private var lastReceiveAt: Date = Date()
    private var watchdogTask: Task<Void, Never>?

    // MARK: - Permission

    private func requestMicPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - Connect

    func connect(systemInstruction: String) async {
        await MainActor.run { sessionState = .connecting }

        let granted = await requestMicPermission()
        guard granted else {
            await MainActor.run { sessionState = .error("Microphone permission denied") }
            return
        }

        let baseURLString = AppConfig.voiceProxyURL
        guard !baseURLString.isEmpty else {
            await MainActor.run { sessionState = .error("Voice proxy URL is not configured") }
            return
        }

        // Fetch a fresh Clerk session token and append it to the WSS URL so
        // the proxy can verify it before opening the Vertex AI session.
        let clerkToken: String
        do {
            guard let token = try await Clerk.shared.auth.getToken() else {
                await MainActor.run { sessionState = .error("Sign-in required for voice mode") }
                return
            }
            clerkToken = token
        } catch {
            await MainActor.run { sessionState = .error("Could not fetch session token") }
            return
        }

        guard let url = makeProxyURL(base: baseURLString, token: clerkToken) else {
            await MainActor.run { sessionState = .error("Invalid proxy URL") }
            return
        }

        socketDelegate.onOpen = { [weak self] in
            print("[GeminiLive] WebSocket connected — sending init")
            self?.sendInit(systemInstruction: systemInstruction)
        }
        socketDelegate.onClose = { [weak self] code in
            print("[GeminiLive] WebSocket closed: \(code)")
            Task { @MainActor [weak self] in
                guard let self else { return }
                if case .error = self.sessionState { return }
                // 1008 = policy violation (auth rejected on the server)
                if code.rawValue == 1008 {
                    self.sessionState = .error("Voice authentication failed")
                } else {
                    self.sessionState = .idle
                }
            }
        }

        urlSession = URLSession(configuration: .default, delegate: socketDelegate, delegateQueue: nil)
        webSocket = urlSession?.webSocketTask(with: url)
        webSocket?.resume()

        setupAudioEngine()
        lastReceiveAt = Date()
        startWatchdog()
        receiveLoop()
    }

    private func makeProxyURL(base: String, token: String) -> URL? {
        guard var components = URLComponents(string: base) else { return nil }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "token", value: token))
        components.queryItems = items
        return components.url
    }

    private func startWatchdog() {
        watchdogTask?.cancel()
        watchdogTask = Task { [weak self] in
            while let self = self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000) // 5s tick
                guard !Task.isCancelled else { return }
                let elapsed = Date().timeIntervalSince(self.lastReceiveAt)
                if elapsed > Self.receiveTimeoutSeconds {
                    print("[GeminiLive] Watchdog: no message for \(Int(elapsed))s — surfacing timeout")
                    await MainActor.run {
                        if case .error = self.sessionState { return }
                        self.sessionState = .error("Voice connection timed out")
                    }
                    self.stopMic()
                    self.isMicMuted = true
                    self.webSocket?.cancel(with: .abnormalClosure, reason: nil)
                    return
                }
            }
        }
    }

    // MARK: - Disconnect

    func disconnect() {
        watchdogTask?.cancel()
        watchdogTask = nil
        sendJSON(["type": "close"])
        stopMic()
        webSocket?.cancel(with: .normalClosure, reason: nil)
        webSocket = nil
        urlSession = nil
        audioEngine.stop()
        audioEngine = AVAudioEngine()
        playerNode = AVAudioPlayerNode()
        isMicMuted = true
        sessionConnected = false
        pendingListenAfterConnect = false
        Task { @MainActor in
            self.sessionState = .idle
            self.transcript = ""
        }
    }

    // MARK: - Mic Control

    func startListening() {
        guard sessionConnected else {
            pendingListenAfterConnect = true
            print("[GeminiLive] startListening deferred — waiting for server 'connected'")
            return
        }
        guard case .ready = sessionState else { return }
        isMicMuted = false
        Task { @MainActor in sessionState = .listening }
    }

    func stopListening() {
        isMicMuted = true
        pendingListenAfterConnect = false
        Task { @MainActor in
            if case .listening = sessionState { sessionState = .ready }
        }
    }

    // MARK: - Send init

    private func sendInit(systemInstruction: String) {
        sendJSON([
            "type": "init",
            "systemInstruction": systemInstruction
        ])
    }

    // MARK: - Audio Engine Setup

    private func setupAudioEngine() {
        do {
            try AVAudioSession.sharedInstance().setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetooth]
            )
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("[GeminiLive] AVAudioSession setup failed: \(error)")
        }

        outputFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: true)

        guard let outFmt = outputFormat else { return }
        audioEngine.attach(playerNode)
        audioEngine.connect(playerNode, to: audioEngine.mainMixerNode, format: outFmt)

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        guard recordingFormat.sampleRate > 0 else {
            print("[GeminiLive] No input device available")
            return
        }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: recordingFormat) { [weak self] buffer, _ in
            guard let self, !self.isMicMuted else { return }
            self.sendAudioChunk(buffer: buffer, nativeFormat: recordingFormat)
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            playerNode.play()
        } catch {
            print("[GeminiLive] AudioEngine start failed: \(error)")
        }
    }

    private func stopMic() {
        audioEngine.inputNode.removeTap(onBus: 0)
    }

    // MARK: - Send Audio

    private func sendAudioChunk(buffer: AVAudioPCMBuffer, nativeFormat: AVAudioFormat) {
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: nativeFormat, to: targetFormat) else { return }

        let ratio = targetFormat.sampleRate / nativeFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
        guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var inputConsumed = false
        var conversionError: NSError?
        converter.convert(to: converted, error: &conversionError) { _, outStatus in
            if inputConsumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            inputConsumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        guard conversionError == nil, converted.frameLength > 0,
              let channelData = converted.int16ChannelData else { return }

        let byteCount = Int(converted.frameLength) * 2
        let bytes = Data(bytes: channelData[0], count: byteCount)
        let base64 = bytes.base64EncodedString()

        sendJSON(["type": "audio", "data": base64])
    }

    private func sendJSON(_ dict: [String: Any]) {
        guard let socket = webSocket, socket.state == .running else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else { return }
        socket.send(.string(str)) { error in
            if let error { print("[GeminiLive] Send error: \(error)") }
        }
    }

    // MARK: - Receive Loop

    private func receiveLoop() {
        webSocket?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                self.lastReceiveAt = Date()
                self.handleMessage(message)
                self.receiveLoop()
            case .failure(let error):
                print("[GeminiLive] Receive error: \(error)")
                self.watchdogTask?.cancel()
                self.stopMic()
                self.isMicMuted = true
                Task { @MainActor in
                    self.sessionState = .error(error.localizedDescription)
                }
            }
        }
    }

    private func handleMessage(_ message: URLSessionWebSocketTask.Message) {
        var jsonString: String?
        switch message {
        case .string(let s): jsonString = s
        case .data(let d):   jsonString = String(data: d, encoding: .utf8)
        @unknown default: return
        }

        guard let str = jsonString,
              let data = str.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else { return }

        switch type {
        case "connected":
            print("[GeminiLive] Server confirmed Vertex AI session open")
            sessionConnected = true
            Task { @MainActor in
                self.sessionState = .ready
                if self.pendingListenAfterConnect {
                    self.pendingListenAfterConnect = false
                    self.startListening()
                }
            }

        case "audio":
            if let base64 = json["data"] as? String,
               let audioData = Data(base64Encoded: base64) {
                Task { @MainActor in
                    if case .ready = self.sessionState { self.sessionState = .speaking }
                }
                isMicMuted = true
                playAudioChunk(audioData)
            }

        case "output_transcript":
            if let text = json["text"] as? String, !text.isEmpty {
                Task { @MainActor in
                    self.transcript += text
                    self.onAssistantDelta?(text)
                }
            }

        case "input_transcript":
            if let text = json["text"] as? String, !text.isEmpty {
                Task { @MainActor in
                    self.onUserDelta?(text)
                }
            }

        case "turn_complete":
            isMicMuted = false
            Task { @MainActor in
                self.sessionState = .listening
                self.onTurnComplete?()
            }

        case "interrupted":
            // Model was interrupted; mic stays open
            break

        case "error":
            let errMsg = (json["message"] as? String) ?? "Unknown error"
            print("[GeminiLive] Server error: \(errMsg)")
            stopMic()
            isMicMuted = true
            Task { @MainActor in self.sessionState = .error(errMsg) }

        case "closed":
            print("[GeminiLive] Server reported Vertex AI session closed")

        default:
            print("[GeminiLive] Unknown message type: \(type)")
        }
    }

    // MARK: - Playback

    private func playAudioChunk(_ data: Data) {
        guard let format = outputFormat else { return }
        let frameCount = data.count / 2
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)) else { return }

        buffer.frameLength = AVAudioFrameCount(frameCount)
        data.withUnsafeBytes { rawPtr in
            guard let int16Ptr = rawPtr.bindMemory(to: Int16.self).baseAddress,
                  let channelData = buffer.int16ChannelData else { return }
            channelData[0].update(from: int16Ptr, count: frameCount)
        }
        playerNode.scheduleBuffer(buffer, completionHandler: nil)
    }
}
