/**
 * Quick test: connect to local voice proxy and verify Vertex AI session opens.
 * Doesn't send audio — just verifies the auth + model availability.
 */
import WebSocket from 'ws';

const ws = new WebSocket('ws://localhost:3001/api/live-cooking');

ws.on('open', () => {
  console.log('[test] Connected to local proxy');
  ws.send(JSON.stringify({
    type: 'init',
    systemInstruction: 'You are a test assistant. Just say hello.',
  }));
  console.log('[test] Sent init message');
});

ws.on('message', (data) => {
  const msg = JSON.parse(data.toString());
  console.log('[test] ←', msg.type, msg.message ? `: ${msg.message}` : '');
  if (msg.type === 'connected') {
    console.log('[test] ✅ SUCCESS — Vertex AI Live session is open');
    setTimeout(() => { ws.close(); process.exit(0); }, 1000);
  }
  if (msg.type === 'error') {
    console.log('[test] ❌ FAILURE');
    setTimeout(() => process.exit(1), 500);
  }
});

ws.on('error', (err) => {
  console.error('[test] socket error:', err.message);
  process.exit(1);
});

setTimeout(() => { console.log('[test] timeout — no response in 15s'); process.exit(1); }, 15000);
