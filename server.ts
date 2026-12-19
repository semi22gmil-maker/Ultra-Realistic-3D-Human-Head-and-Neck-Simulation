import express, { type Request, type Response } from 'express';
import { createServer as createViteServer } from 'vite';
import path from 'path';
import fs from 'fs';
import { fileURLToPath } from 'url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const app = express();
const PORT = process.env.PORT ? parseInt(process.env.PORT, 10) : 3000;

app.use(express.json());

// Cross-Origin Resource Sharing for local Python scripts & Flutter clients
app.use((req, res, next) => {
  res.header('Access-Control-Allow-Origin', '*');
  res.header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.header('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') {
    return res.sendStatus(200);
  }
  next();
});

// Real-time Eye & Head Tracking state
let latestEyeData = {
  direction: 'Stop',
  command: 'S',
  eyeCommand: 'S',
  headCommand: 'S',
  gazeX: 0,
  gazeY: 0,
  eyeOpen: true,
  eyeOpenness: 100,
  headRoll: 0,
  headPitch: 0,
  headYaw: 0,
  controlMode: 'eye_only',
  timestamp: Date.now(),
  source: 'python_opencv' as const
};

// Connected SSE clients for instantaneous broadcast (Web & Flutter)
const sseClients = new Set<Response>();

// Health check for Web & Flutter auto-discovery
app.get('/api/health', (_req: Request, res: Response) => {
  res.json({
    status: 'online',
    service: 'smart-wheelchair-3d-relay',
    port: PORT,
    eyeSubscribers: sseClients.size,
    esp32Subscribers: esp32Clients.size,
    esp32TargetIp: wifiRelayEnabled ? currentEsp32TargetIp : null,
    timestamp: Date.now()
  });
});

// Safe static downloads for Python tracker & ESP32 firmware (works in dev & production)
app.get('/eye_tracker.py', (_req: Request, res: Response) => {
  const filePath = path.join(__dirname, 'eye_tracker.py');
  if (!fs.existsSync(filePath)) {
    return res.status(404).send('eye_tracker.py not found');
  }
  res.setHeader('Content-Type', 'text/x-python; charset=utf-8');
  res.setHeader('Content-Disposition', 'attachment; filename="eye_tracker.py"');
  res.sendFile(filePath);
});

app.get('/Chair_WiFi_Full.ino', (_req: Request, res: Response) => {
  const filePath = path.join(__dirname, 'Chair_WiFi_Full.ino');
  if (!fs.existsSync(filePath)) {
    return res.status(404).send('Chair_WiFi_Full.ino not found');
  }
  res.setHeader('Content-Type', 'text/plain; charset=utf-8');
  res.setHeader('Content-Disposition', 'attachment; filename="Chair_WiFi_Full.ino"');
  res.sendFile(filePath);
});

// Python OpenCV / Mobile Endpoint: receives eye & head tracking detections
app.post('/api/eye-tracking', (req: Request, res: Response) => {
  const {
    direction,
    command,
    eyeCommand,
    headCommand,
    gazeX,
    gazeY,
    eyeOpen,
    eyeOpenness,
    headRoll,
    headPitch,
    headYaw,
    controlMode
  } = req.body;

  let eyeCmd = 'S';
  const dirLower = String(direction || '').toLowerCase();
  if (dirLower === 'forward') eyeCmd = 'F';
  else if (dirLower === 'backward') eyeCmd = 'B';
  else if (dirLower === 'left') eyeCmd = 'L';
  else if (dirLower === 'right') eyeCmd = 'R';
  else eyeCmd = 'S';

  const resolvedEyeOpen = eyeOpen !== undefined ? Boolean(eyeOpen) : true;
  const resolvedEyeCmd = resolvedEyeOpen ? (eyeCommand || eyeCmd) : 'S';
  const resolvedHeadCmd = headCommand || 'S';
  const finalControlMode = controlMode || 'eye_only';

  let effectiveCmd = resolvedEyeCmd;
  if (finalControlMode === 'head_only') {
    effectiveCmd = resolvedHeadCmd;
  } else if (!resolvedEyeOpen) {
    // Biometric Deadman Brake when eyes close
    effectiveCmd = 'S';
  } else if (finalControlMode === 'eye_only') {
    effectiveCmd = resolvedEyeCmd;
  } else {
    // fused_head_eye
    effectiveCmd = resolvedEyeCmd !== 'S' ? resolvedEyeCmd : resolvedHeadCmd;
  }

  // Honor explicit command unless Deadman brake overrides it
  const finalCmd = !resolvedEyeOpen && finalControlMode !== 'head_only'
    ? 'S'
    : (command || effectiveCmd);

  latestEyeData = {
    direction: direction || 'Stop',
    command: finalCmd,
    eyeCommand: resolvedEyeCmd,
    headCommand: resolvedHeadCmd,
    gazeX: typeof gazeX === 'number' ? Math.max(-1, Math.min(1, gazeX)) : 0,
    gazeY: typeof gazeY === 'number' ? Math.max(-1, Math.min(1, gazeY)) : 0,
    eyeOpen: resolvedEyeOpen,
    eyeOpenness: typeof eyeOpenness === 'number'
      ? Math.max(0, Math.min(100, eyeOpenness))
      : (resolvedEyeOpen ? 100 : 0),
    headRoll: typeof headRoll === 'number' ? Math.max(-45, Math.min(45, headRoll)) : 0,
    headPitch: typeof headPitch === 'number' ? Math.max(-50, Math.min(50, headPitch)) : 0,
    headYaw: typeof headYaw === 'number' ? Math.max(-60, Math.min(60, headYaw)) : 0,
    controlMode: finalControlMode,
    timestamp: Date.now(),
    source: 'python_opencv'
  };

  // Broadcast to all active browser & Flutter clients via SSE
  const payload = `data: ${JSON.stringify(latestEyeData)}\n\n`;
  for (const client of sseClients) {
    try {
      client.write(payload);
    } catch {
      sseClients.delete(client);
    }
  }

  res.json({
    status: 'ok',
    message: 'Eye tracking data received and broadcast to 3D simulation',
    received: latestEyeData,
    activeSubscribers: sseClients.size
  });
});

// SSE Stream for React & Flutter clients
app.get('/api/eye-tracking/stream', (req: Request, res: Response) => {
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache');
  res.setHeader('Connection', 'keep-alive');
  res.flushHeaders();

  res.write(`data: ${JSON.stringify(latestEyeData)}\n\n`);
  sseClients.add(res);

  req.on('close', () => {
    sseClients.delete(res);
  });
});

// Outbound ESP32 Motor Commands state
let latestEsp32Outbound = {
  payload: 'CMD:S,L:0,R:0,B:0\n',
  motorState: {
    command: 'S',
    leftPwm: 0,
    rightPwm: 0,
    leftDir: 'BRAKE',
    rightDir: 'BRAKE',
    deadmanActive: false,
    speedPercent: 0,
    timestamp: Date.now()
  },
  timestamp: Date.now()
};

const esp32Clients = new Set<Response>();

// Disabled by default until user explicitly connects Wi-Fi (prevents idle HTTP spam)
let currentEsp32TargetIp: string | null = null;
let currentEsp32TargetPort = 80;
let wifiRelayEnabled = false;
let lastForwardedCmd = '';
let lastForwardedTime = 0;

// Set active ESP32 IP & relay toggle
app.post('/api/esp32/target-ip', (req: Request, res: Response) => {
  const { ip, port, enabled } = req.body;
  currentEsp32TargetIp = ip ? String(ip).trim() : null;
  if (typeof port === 'number' && port > 0 && port <= 65535) {
    currentEsp32TargetPort = port;
  }
  wifiRelayEnabled = Boolean(currentEsp32TargetIp) && (enabled !== false);
  res.json({
    status: 'ok',
    targetIp: currentEsp32TargetIp,
    targetPort: currentEsp32TargetPort,
    wifiRelayEnabled
  });
});

// Explicitly disable Wi-Fi relay forwarding
app.post('/api/esp32/disconnect', (_req: Request, res: Response) => {
  wifiRelayEnabled = false;
  lastForwardedCmd = '';
  res.json({ status: 'ok', wifiRelayEnabled: false });
});

// Server-side Wi-Fi Ping to ESP32 (bypasses browser CORS & mixed-content restrictions)
app.post('/api/esp32/wifi-ping', async (req: Request, res: Response) => {
  const ip = (req.body.ip || currentEsp32TargetIp || '').trim();
  const port = Number(req.body.port) || 80;
  if (!ip) {
    return res.status(400).json({ success: false, error: 'عنوان IP مطلوب' });
  }

  currentEsp32TargetIp = ip;
  currentEsp32TargetPort = port;

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 1800);
    const resp = await fetch(`http://${ip}:${port}/status`, { signal: controller.signal });
    clearTimeout(timer);

    if (resp.ok) {
      const data = await resp.json();
      wifiRelayEnabled = true;
      return res.json({ success: true, ip, port, data, mode: 'http_rest' });
    }
  } catch {
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 1200);
      const rootResp = await fetch(`http://${ip}:${port}/`, { signal: controller.signal });
      clearTimeout(timer);
      if (rootResp.ok) {
        wifiRelayEnabled = true;
        return res.json({ success: true, ip, port, mode: 'http_rest', message: 'ESP32 WebServer is online' });
      }
    } catch {
      wifiRelayEnabled = false;
      return res.status(502).json({
        success: false,
        ip,
        port,
        error: `تعذر الوصول إلى ESP32 على العنوان ${ip}:${port}. تأكد من اتصال الكمبيوتر بشبكة ESP32`
      });
    }
  }

  wifiRelayEnabled = false;
  return res.status(502).json({ success: false, ip, port, error: 'لم يستجب ESP32' });
});

// Receive outbound motor commands from simulator / Flutter app
app.post('/api/esp32/outbound', (req: Request, res: Response) => {
  const { payload, motorState } = req.body;
  if (payload) {
    latestEsp32Outbound = {
      payload,
      motorState: motorState || latestEsp32Outbound.motorState,
      timestamp: Date.now()
    };

    // Forward to ESP32 ONLY when Wi-Fi relay is actively enabled;
    // send immediately on command change or every 400ms keep-alive heartbeat.
    if (wifiRelayEnabled && currentEsp32TargetIp && latestEsp32Outbound.motorState?.command) {
      const cmdChar = latestEsp32Outbound.motorState.command;
      const now = Date.now();
      const shouldSend = cmdChar !== lastForwardedCmd || (now - lastForwardedTime >= 400);

      if (shouldSend) {
        lastForwardedCmd = cmdChar;
        lastForwardedTime = now;
        const lPwm = latestEsp32Outbound.motorState.leftPwm ?? 0;
        const rPwm = latestEsp32Outbound.motorState.rightPwm ?? 0;
        const targetUrl = `http://${currentEsp32TargetIp}:${currentEsp32TargetPort}/cmd?val=${encodeURIComponent(cmdChar)}&l=${lPwm}&r=${rPwm}`;
        const controller = new AbortController();
        const timeout = setTimeout(() => controller.abort(), 600);
        fetch(targetUrl, { signal: controller.signal })
          .then(() => clearTimeout(timeout))
          .catch(() => clearTimeout(timeout));
      }
    }

    const sseMsg = `data: ${JSON.stringify(latestEsp32Outbound)}\n\n`;
    for (const client of esp32Clients) {
      try {
        client.write(sseMsg);
      } catch {
        esp32Clients.delete(client);
      }
    }
  }
  res.json({
    status: 'ok',
    sent: latestEsp32Outbound,
    targetIp: wifiRelayEnabled ? currentEsp32TargetIp : null
  });
});

// Endpoint for ESP32 (Wi-Fi client) to fetch the latest motor command
app.get('/api/esp32/command', (req: Request, res: Response) => {
  if (req.query.format === 'raw') {
    res.setHeader('Content-Type', 'text/plain');
    return res.send(latestEsp32Outbound.payload);
  }
  if (req.query.format === 'char') {
    res.setHeader('Content-Type', 'text/plain');
    return res.send(latestEsp32Outbound.motorState?.command || 'S');
  }
  res.json(latestEsp32Outbound);
});

// SSE Stream for connected ESP32 Wi-Fi devices or monitoring clients
app.get('/api/esp32/command/stream', (req: Request, res: Response) => {
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache');
  res.setHeader('Connection', 'keep-alive');
  res.flushHeaders();

  res.write(`data: ${JSON.stringify(latestEsp32Outbound)}\n\n`);
  esp32Clients.add(res);

  req.on('close', () => {
    esp32Clients.delete(res);
  });
});

// Status check
app.get('/api/eye-tracking', (_req: Request, res: Response) => {
  res.json({
    status: 'online',
    latest: latestEyeData,
    subscribers: sseClients.size
  });
});

// Initialize Vite server or static serve
async function startServer() {
  if (process.env.NODE_ENV !== 'production') {
    const vite = await createViteServer({
      server: { middlewareMode: true, allowedHosts: ['.e2b.app'] },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    app.use(express.static(path.join(__dirname, 'dist')));
    app.get('*', (_req, res) => {
      res.sendFile(path.join(__dirname, 'dist', 'index.html'));
    });
  }

  app.listen(PORT, '0.0.0.0', () => {
    console.log(`Server running at http://localhost:${PORT}`);
    console.log(`Eye Tracking API ready at http://localhost:${PORT}/api/eye-tracking`);
  });
}

startServer();
