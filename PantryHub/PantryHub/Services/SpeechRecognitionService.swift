//
//  SpeechRecognitionService.swift
//  PantryHub
//
//  Handles voice-to-text using SFSpeechRecognizer.
//

import Foundation
import Speech
import AVFoundation

enum SpeechRecognitionService {
    enum Error: LocalizedError {
        case notAuthorized
        case notAvailable
        case recognitionFailed(String)

        var errorDescription: String? {
            switch self {
            case .notAuthorized: return "Speech recognition not authorized"
            case .notAvailable: return "Speech recognition not available"
            case .recognitionFailed(let msg): return msg
            }
        }
    }

    /// Request authorization for speech recognition and microphone.
    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                let granted = status == .authorized
                if !granted {
                    continuation.resume(returning: false)
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { micGranted in
                    continuation.resume(returning: micGranted)
                }
            }
        }
    }

    /// Start recording and return transcribed text when finished.
    static func transcribe() async throws -> String {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            throw Error.notAvailable
        }

        let auth = await requestAuthorization()
        guard auth else { throw Error.notAuthorized }

        let audioEngine = AVAudioEngine()
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
        try AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)

        audioEngine.prepare()
        try audioEngine.start()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Swift.Error>) in
                var hasResumed = false
                var lastTranscription = ""
                func finish(_ result: Swift.Result<String, Swift.Error>) {
                    guard !hasResumed else { return }
                    hasResumed = true
                    audioEngine.stop()
                    inputNode.removeTap(onBus: 0)
                    request.endAudio()
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                    switch result {
                    case .success(let s): continuation.resume(returning: s)
                    case .failure(let e): continuation.resume(throwing: e)
                    }
                }

                _ = recognizer.recognitionTask(with: request) { result, error in
                    if let result = result {
                        lastTranscription = result.bestTranscription.formattedString
                        if result.isFinal {
                            finish(.success(lastTranscription.trimmingCharacters(in: .whitespaces)))
                            return
                        }
                    }
                    if let error = error {
                        finish(.failure(Error.recognitionFailed(error.localizedDescription)))
                        return
                    }
                }

                Task {
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    if !hasResumed {
                        finish(.success(lastTranscription.trimmingCharacters(in: .whitespaces)))
                    }
                }
            }
        } onCancel: {
            audioEngine.stop()
            inputNode.removeTap(onBus: 0)
            request.endAudio()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
