/**
 * PantryHub Voice Proxy
 *
 * Bidirectional WebSocket bridge between the iOS app and Vertex AI Live API.
 * Authenticates via Application Default Credentials (ADC) — no API keys.
 *
 * Locally: uses your `gcloud auth application-default login` credentials.
 * On Cloud Run: uses the runtime service account automatically.
 *
 * Client protocol (simplified JSON, NOT raw BidiGenerateContent):
 *   → { type: 'init', systemInstruction: '...' }
 *   → { type: 'audio', data: '<base64 PCM 16kHz>' }
 *   → { type: 'close' }
 *   ← { type: 'connected' }
 *   ← { type: 'audio', data: '<base64 PCM 24kHz>' }
 *   ← { type: 'output_transcript', text: '...' }
 *   ← { type: 'input_transcript', text: '...' }
 *   ← { type: 'turn_complete' }
 *   ← { type: 'error', message: '...' }
 *   ← { type: 'closed' }
 *
 * Auth: clients MUST present a valid Clerk session JWT via either
 *   - WSS upgrade query string: ?token=<jwt>
 *   - Authorization header: "Bearer <jwt>"
 * Tokens are verified against Clerk's JWKS. Unauthenticated upgrades are
 * rejected with WS close code 1008.
 */

import express from 'express';
import { createServer } from 'http';
import { WebSocketServer } from 'ws';
import { GoogleGenAI } from '@google/genai';
import { createRemoteJWKSet, jwtVerify } from 'jose';

// --- Required environment ---
if (!process.env.GCP_PROJECT_ID) {
  console.error('[VoiceProxy] FATAL: GCP_PROJECT_ID env var is required');
  process.exit(1);
}
if (!process.env.CLERK_ISSUER) {
  console.error('[VoiceProxy] FATAL: CLERK_ISSUER env var is required (e.g. https://your-app.clerk.accounts.dev)');
  process.exit(1);
}

const PROJECT_ID = process.env.GCP_PROJECT_ID;
const CLERK_ISSUER = process.env.CLERK_ISSUER;
const LOCATION = process.env.GCP_LOCATION || 'us-central1';
const MODEL = process.env.VERTEX_MODEL || 'gemini-live-2.5-flash-native-audio';
const PORT = process.env.PORT || 3001;

const ai = new GoogleGenAI({
  vertexai: true,
  project: PROJECT_ID,
  location: LOCATION,
});

const JWKS = createRemoteJWKSet(new URL(`${CLERK_ISSUER}/.well-known/jwks.json`));

console.log(`[VoiceProxy] Boot. Project=${PROJECT_ID} Location=${LOCATION} Model=${MODEL} Issuer=${CLERK_ISSUER}`);

const app = express();
app.get('/', (_req, res) => res.send('PantryHub Voice Proxy OK'));
app.get('/health', (_req, res) => res.json({ status: 'ok', model: MODEL }));

const server = createServer(app);
// noServer mode — handle upgrade ourselves so we can authenticate before
// completing the WS handshake.
const wss = new WebSocketServer({ noServer: true });

function safeSend(ws, data) {
  if (ws.readyState === ws.OPEN) {
    ws.send(JSON.stringify(data));
  }
}

function tokenFromRequest(req) {
  // Prefer Authorization header (browsers can't set custom headers on WS upgrade,
  // but iOS URLSessionWebSocketTask can; accept query-string fallback).
  const auth = req.headers['authorization'];
  if (typeof auth === 'string' && auth.startsWith('Bearer ')) {
    return auth.slice(7).trim();
  }
  try {
    const url = new URL(req.url, 'http://localhost');
    const t = url.searchParams.get('token');
    if (t) return t.trim();
  } catch {
    // ignored
  }
  return null;
}

async function verifyToken(token) {
  if (!token) return null;
  try {
    const { payload } = await jwtVerify(token, JWKS, { issuer: CLERK_ISSUER });
    return typeof payload.sub === 'string' ? payload.sub : null;
  } catch (err) {
    console.warn('[VoiceProxy] JWT verification failed:', err?.message || err);
    return null;
  }
}

server.on('upgrade', async (req, socket, head) => {
  // Only accept upgrades on the live-cooking path
  if (!req.url || !req.url.startsWith('/api/live-cooking')) {
    socket.write('HTTP/1.1 404 Not Found\r\n\r\n');
    socket.destroy();
    return;
  }

  const token = tokenFromRequest(req);
  const userId = await verifyToken(token);
  if (!userId) {
    socket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
    socket.destroy();
    return;
  }

  wss.handleUpgrade(req, socket, head, (ws) => {
    ws.userId = userId;
    wss.emit('connection', ws, req);
  });
});

wss.on('connection', (clientWs) => {
  console.log(`[VoiceProxy] iOS client connected userId=${clientWs.userId}`);
  let liveSession = null;

  clientWs.on('message', async (rawData) => {
    let msg;
    try {
      msg = JSON.parse(rawData.toString());
    } catch {
      console.warn('[VoiceProxy] Bad JSON from client');
      return;
    }

    if (msg.type === 'init') {
      const systemInstruction = msg.systemInstruction || 'You are a helpful cooking assistant. Be brief.';
      console.log(`[VoiceProxy] Init. systemInstruction length=${systemInstruction.length}`);

      try {
        liveSession = await ai.live.connect({
          model: MODEL,
          config: {
            responseModalities: ['AUDIO'],
            systemInstruction: { parts: [{ text: systemInstruction }] },
            inputAudioTranscription: {},
            outputAudioTranscription: {},
            speechConfig: {
              voiceConfig: {
                prebuiltVoiceConfig: { voiceName: 'Aoede' },
              },
            },
            contextWindowCompression: { slidingWindow: {} },
          },
          callbacks: {
            onopen: () => {
              console.log('[VoiceProxy] ✅ Vertex AI session open');
              safeSend(clientWs, { type: 'connected' });
            },
            onmessage: (e) => {
              if (e.setupComplete) {
                console.log('[VoiceProxy] Setup complete from Vertex AI');
              }
              const content = e.serverContent;
              if (!content) return;

              if (content.modelTurn?.parts) {
                for (const part of content.modelTurn.parts) {
                  if (part.inlineData) {
                    safeSend(clientWs, { type: 'audio', data: part.inlineData.data });
                  }
                }
              }
              if (content.inputTranscription?.text) {
                safeSend(clientWs, { type: 'input_transcript', text: content.inputTranscription.text });
              }
              if (content.outputTranscription?.text) {
                safeSend(clientWs, { type: 'output_transcript', text: content.outputTranscription.text });
              }
              if (content.turnComplete) {
                safeSend(clientWs, { type: 'turn_complete' });
              }
              if (content.interrupted) {
                safeSend(clientWs, { type: 'interrupted' });
              }
            },
            onerror: (err) => {
              console.error('[VoiceProxy] ❌ Vertex AI error:', err?.message || err);
              safeSend(clientWs, { type: 'error', message: String(err?.message || err) });
            },
            onclose: (ev) => {
              console.log(`[VoiceProxy] Vertex AI session closed. code=${ev?.code} reason=${ev?.reason || '(none)'}`);
              safeSend(clientWs, { type: 'closed' });
            },
          },
        });
        console.log('[VoiceProxy] live.connect() resolved');
      } catch (err) {
        console.error('[VoiceProxy] ❌ Failed to connect to Vertex AI:', err?.message || err);
        safeSend(clientWs, { type: 'error', message: err?.message || 'Failed to connect to Vertex AI' });
      }
    } else if (msg.type === 'audio' && liveSession) {
      liveSession.sendRealtimeInput({
        audio: { data: msg.data, mimeType: 'audio/pcm;rate=16000' },
      });
    } else if (msg.type === 'text' && liveSession) {
      liveSession.sendRealtimeInput({ text: msg.text });
    } else if (msg.type === 'close') {
      if (liveSession) {
        liveSession.close?.();
        liveSession = null;
      }
    }
  });

  clientWs.on('close', () => {
    console.log(`[VoiceProxy] iOS client disconnected userId=${clientWs.userId}`);
    if (liveSession) {
      liveSession.close?.();
      liveSession = null;
    }
  });

  clientWs.on('error', (err) => {
    console.error('[VoiceProxy] Client socket error:', err?.message || err);
  });
});

server.listen(PORT, () => {
  console.log(`[VoiceProxy] Listening on :${PORT}`);
  console.log(`[VoiceProxy] WebSocket endpoint: ws://localhost:${PORT}/api/live-cooking`);
});
