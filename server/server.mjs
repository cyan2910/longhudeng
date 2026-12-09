import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const ROOT = path.resolve(process.argv[2] || path.resolve(__dirname, '..'));
const BASE_PORT = parseInt(process.argv[3] || process.env.PORT || '5174', 10) || 5174;
const MAX_PORT = BASE_PORT + 50;
const HOST = '127.0.0.1';
const CHUNK_SIZE = 64 * 1024;

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.mp4': 'video/mp4',
  '.m4a': 'audio/mp4',
  '.glb': 'model/gltf-binary',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
};

function getMimeType(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  return MIME_TYPES[ext] || 'application/octet-stream';
}

function resolveRequestPath(rawUrl) {
  const pathPart = (rawUrl || '/').split('?')[0].split('#')[0];
  let decoded;
  try {
    decoded = decodeURIComponent(pathPart);
  } catch {
    return null;
  }
  const normalized = decoded.replace(/\\/g, '/');
  const rel = normalized.replace(/^\/+/, '');
  const candidate = path.resolve(ROOT, rel === '' ? 'index.html' : rel);
  const rootWithSep = ROOT.endsWith(path.sep) ? ROOT : ROOT + path.sep;
  if (candidate !== ROOT && !candidate.startsWith(rootWithSep)) {
    return 'FORBIDDEN';
  }
  return candidate;
}

function parseRange(rangeHeader, size) {
  if (!rangeHeader || !rangeHeader.startsWith('bytes=')) return null;
  const spec = rangeHeader.slice(6).split(',')[0].trim();
  const dash = spec.indexOf('-');
  if (dash === -1) return 'INVALID';
  const startStr = spec.slice(0, dash).trim();
  const endStr = spec.slice(dash + 1).trim();

  if (startStr === '' && endStr === '') return 'INVALID';

  let start;
  let end;
  if (startStr === '') {
    const suffix = Number(endStr);
    if (!Number.isInteger(suffix) || suffix <= 0) return 'INVALID';
    start = Math.max(0, size - suffix);
    end = size - 1;
  } else {
    start = Number(startStr);
    end = endStr === '' ? size - 1 : Number(endStr);
    if (!Number.isInteger(start) || !Number.isInteger(end) || start < 0 || end < start) {
      return 'INVALID';
    }
  }
  if (start >= size) return 'UNSATISFIABLE';
  end = Math.min(end, size - 1);
  return { start, end };
}

function sendError(res, status, message) {
  if (res.writableEnded) return;
  res.writeHead(status, {
    'Content-Type': 'text/plain; charset=utf-8',
    'Cache-Control': 'no-cache',
  });
  res.end(message);
}

const server = http.createServer(async (req, res) => {
  res.on('error', () => {});
  req.on('error', () => {});

  const method = (req.method || 'GET').toUpperCase();
  if (method !== 'GET' && method !== 'HEAD') {
    sendError(res, 405, 'Method Not Allowed');
    return;
  }

  let filePath = resolveRequestPath(req.url);
  if (!filePath) {
    sendError(res, 400, 'Bad Request');
    return;
  }
  if (filePath === 'FORBIDDEN') {
    sendError(res, 403, 'Forbidden');
    return;
  }

  let stat;
  try {
    stat = await fs.promises.stat(filePath);
    if (stat.isDirectory()) {
      filePath = path.join(filePath, 'index.html');
      stat = await fs.promises.stat(filePath);
    }
    if (!stat.isFile()) {
      sendError(res, 404, 'Not Found');
      return;
    }
  } catch {
    sendError(res, 404, 'Not Found');
    return;
  }

  const totalSize = stat.size;
  const contentType = getMimeType(filePath);
  const commonHeaders = {
    'Content-Type': contentType,
    'Accept-Ranges': 'bytes',
    'Cache-Control': 'no-cache',
  };

  const range = parseRange(req.headers.range, totalSize);
  if (range === 'INVALID' || range === 'UNSATISFIABLE') {
    res.writeHead(416, {
      ...commonHeaders,
      'Content-Range': `bytes */${totalSize}`,
    });
    res.end();
    return;
  }

  if (range) {
    const { start, end } = range;
    const length = end - start + 1;
    res.writeHead(206, {
      ...commonHeaders,
      'Content-Range': `bytes ${start}-${end}/${totalSize}`,
      'Content-Length': String(length),
    });
    if (method === 'HEAD') {
      res.end();
      return;
    }
    const stream = fs.createReadStream(filePath, {
      start,
      end,
      highWaterMark: CHUNK_SIZE,
    });
    stream.on('error', () => {
      if (!res.destroyed) res.destroy();
    });
    res.on('close', () => stream.destroy());
    stream.pipe(res);
    return;
  }

  res.writeHead(200, {
    ...commonHeaders,
    'Content-Length': String(totalSize),
  });
  if (method === 'HEAD') {
    res.end();
    return;
  }
  const stream = fs.createReadStream(filePath, { highWaterMark: CHUNK_SIZE });
  stream.on('error', () => {
    if (!res.destroyed) res.destroy();
  });
  res.on('close', () => stream.destroy());
  stream.pipe(res);
});

function openBrowser(url) {
  if (process.env.NO_OPEN === '1') return;
  try {
    if (process.platform === 'darwin') {
      spawn('open', [url], { detached: true, stdio: 'ignore' }).unref();
    } else if (process.platform === 'win32') {
      spawn('cmd', ['/c', 'start', '', url], { detached: true, stdio: 'ignore' }).unref();
    } else {
      spawn('xdg-open', [url], { detached: true, stdio: 'ignore' }).unref();
    }
  } catch {
    // Browser open failure is non-fatal.
  }
}

function tryListen(port) {
  if (port > MAX_PORT) {
    console.error(`无法找到可用端口 (${BASE_PORT}-${MAX_PORT})`);
    process.exit(1);
  }
  const onError = (err) => {
    if (err && (err.code === 'EADDRINUSE' || err.code === 'EACCES')) {
      tryListen(port + 1);
    } else {
      console.error(err);
      process.exit(1);
    }
  };
  server.once('error', onError);
  server.listen(port, HOST, () => {
    server.removeListener('error', onError);
    const url = `http://${HOST}:${port}/`;
    console.log(`龙虎灯本地服务已启动 (Node.js): ${url}`);
    console.log(`站点目录: ${ROOT}`);
    console.log('按 Ctrl+C 或关闭本窗口即可停止服务。');
    openBrowser(url);
  });
}

tryListen(BASE_PORT);
