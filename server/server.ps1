param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [int]$Port = $(if ($env:PORT -match '^\d+$') { [int]$env:PORT } else { 5174 }),
    [switch]$NoOpen
)

$ErrorActionPreference = 'Stop'
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
} catch {}

$RootPath = [System.IO.Path]::GetFullPath($Root)

$csharpSource = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

public sealed class LonghuStaticServer : IDisposable
{
    private readonly string _root;
    private readonly string _rootWithSep;
    private readonly TcpListener _listener;
    private volatile bool _running;

    private static readonly Dictionary<string, string> MimeTypes =
        new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
    {
        { ".html", "text/html; charset=utf-8" },
        { ".js", "text/javascript; charset=utf-8" },
        { ".mjs", "text/javascript; charset=utf-8" },
        { ".css", "text/css; charset=utf-8" },
        { ".mp4", "video/mp4" },
        { ".m4a", "audio/mp4" },
        { ".glb", "model/gltf-binary" },
        { ".png", "image/png" },
        { ".jpg", "image/jpeg" },
        { ".jpeg", "image/jpeg" },
        { ".webp", "image/webp" },
        { ".svg", "image/svg+xml; charset=utf-8" },
        { ".json", "application/json; charset=utf-8" },
        { ".txt", "text/plain; charset=utf-8" },
        { ".ico", "image/x-icon" },
        { ".woff", "font/woff" },
        { ".woff2", "font/woff2" }
    };

    public int Port { get; private set; }

    public LonghuStaticServer(string root, int basePort, int maxPort)
    {
        _root = Path.GetFullPath(root);
        _rootWithSep = _root.EndsWith(Path.DirectorySeparatorChar.ToString())
            ? _root
            : _root + Path.DirectorySeparatorChar;

        TcpListener chosen = null;
        int bound = -1;
        for (int p = basePort; p <= maxPort; p++)
        {
            TcpListener candidate = new TcpListener(IPAddress.Loopback, p);
            try
            {
                candidate.Start();
                chosen = candidate;
                bound = p;
                break;
            }
            catch (SocketException)
            {
                try { candidate.Stop(); } catch {}
            }
        }
        if (chosen == null)
        {
            throw new InvalidOperationException("No available port in range.");
        }
        _listener = chosen;
        Port = bound;
    }

    public void Start()
    {
        _running = true;
        ThreadPool.QueueUserWorkItem(AcceptLoop);
    }

    private void AcceptLoop(object state)
    {
        while (_running)
        {
            try
            {
                TcpClient client = _listener.AcceptTcpClient();
                ThreadPool.QueueUserWorkItem(HandleClient, client);
            }
            catch (SocketException)
            {
                if (!_running) break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
        }
    }

    private void HandleClient(object state)
    {
        using (TcpClient client = (TcpClient)state)
        {
            try
            {
                client.NoDelay = true;
                using (NetworkStream stream = client.GetStream())
                {
                    ProcessRequest(stream);
                }
            }
            catch (IOException)
            {
                // Client disconnected
            }
            catch (SocketException)
            {
                // Client disconnected
            }
            catch
            {
                // Ignore per-connection unexpected errors
            }
        }
    }

    private void ProcessRequest(NetworkStream stream)
    {
        StreamReader reader = new StreamReader(stream, Encoding.ASCII, false, 4096, true);
        string requestLine = reader.ReadLine();
        if (string.IsNullOrEmpty(requestLine)) return;

        string[] parts = requestLine.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 2) return;

        string method = parts[0].ToUpperInvariant();
        string rawTarget = parts[1];

        string rangeHeader = null;
        string line;
        while (!string.IsNullOrEmpty(line = reader.ReadLine()))
        {
            int idx = line.IndexOf(':');
            if (idx > 0)
            {
                string key = line.Substring(0, idx).Trim();
                if (key.Equals("Range", StringComparison.OrdinalIgnoreCase))
                {
                    rangeHeader = line.Substring(idx + 1).Trim();
                }
            }
        }

        if (method != "GET" && method != "HEAD")
        {
            SendError(stream, "405 Method Not Allowed", "Method Not Allowed", method == "HEAD");
            return;
        }

        string pathPart = rawTarget;
        int qIdx = pathPart.IndexOf('?');
        if (qIdx >= 0) pathPart = pathPart.Substring(0, qIdx);
        int hIdx = pathPart.IndexOf('#');
        if (hIdx >= 0) pathPart = pathPart.Substring(0, hIdx);

        string decoded;
        try
        {
            decoded = Uri.UnescapeDataString(pathPart);
        }
        catch
        {
            SendError(stream, "400 Bad Request", "Bad Request", method == "HEAD");
            return;
        }

        string normalized = decoded.Replace('\\', '/');
        string[] rawSegments = normalized.Split(new[] { '/' }, StringSplitOptions.RemoveEmptyEntries);
        List<string> cleanSegments = new List<string>();
        foreach (string seg in rawSegments)
        {
            if (seg == "..")
            {
                SendError(stream, "403 Forbidden", "Forbidden", method == "HEAD");
                return;
            }
            if (seg != ".")
            {
                cleanSegments.Add(seg);
            }
        }

        string rel = cleanSegments.Count == 0 ? "index.html" : string.Join(Path.DirectorySeparatorChar.ToString(), cleanSegments.ToArray());
        string candidate = Path.GetFullPath(Path.Combine(_root, rel));
        if (!candidate.Equals(_root, StringComparison.OrdinalIgnoreCase) &&
            !candidate.StartsWith(_rootWithSep, StringComparison.OrdinalIgnoreCase))
        {
            SendError(stream, "403 Forbidden", "Forbidden", method == "HEAD");
            return;
        }

        if (Directory.Exists(candidate))
        {
            candidate = Path.Combine(candidate, "index.html");
        }
        if (!File.Exists(candidate))
        {
            SendError(stream, "404 Not Found", "Not Found", method == "HEAD");
            return;
        }

        FileInfo fi = new FileInfo(candidate);
        long totalSize = fi.Length;
        string ext = fi.Extension ?? string.Empty;
        string mime;
        if (!MimeTypes.TryGetValue(ext, out mime))
        {
            mime = "application/octet-stream";
        }

        long rangeStart = 0;
        long rangeEnd = totalSize - 1;
        bool isPartial = false;

        if (!string.IsNullOrEmpty(rangeHeader))
        {
            int parseStatus = TryParseRange(rangeHeader, totalSize, out rangeStart, out rangeEnd);
            if (parseStatus < 0)
            {
                string hdr416 = string.Format(
                    "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Type: {0}\r\nAccept-Ranges: bytes\r\nContent-Range: bytes */{1}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                    mime, totalSize);
                byte[] b416 = Encoding.ASCII.GetBytes(hdr416);
                stream.Write(b416, 0, b416.Length);
                return;
            }
            if (parseStatus == 1)
            {
                isPartial = true;
            }
        }

        long contentLength = isPartial ? (rangeEnd - rangeStart + 1) : totalSize;
        StringBuilder sb = new StringBuilder();
        sb.Append(isPartial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n");
        sb.Append("Content-Type: ").Append(mime).Append("\r\n");
        sb.Append("Accept-Ranges: bytes\r\n");
        if (isPartial)
        {
            sb.AppendFormat("Content-Range: bytes {0}-{1}/{2}\r\n", rangeStart, rangeEnd, totalSize);
        }
        sb.AppendFormat("Content-Length: {0}\r\n", contentLength);
        sb.Append("Cache-Control: no-cache\r\n");
        sb.Append("Connection: close\r\n\r\n");

        byte[] headerBytes = Encoding.ASCII.GetBytes(sb.ToString());
        stream.Write(headerBytes, 0, headerBytes.Length);

        if (method == "HEAD") return;

        using (FileStream fs = new FileStream(candidate, FileMode.Open, FileAccess.Read, FileShare.Read, 65536))
        {
            fs.Seek(rangeStart, SeekOrigin.Begin);
            byte[] buffer = new byte[65536];
            long remaining = contentLength;
            while (remaining > 0)
            {
                int toRead = (int)Math.Min(buffer.Length, remaining);
                int read = fs.Read(buffer, 0, toRead);
                if (read <= 0) break;
                stream.Write(buffer, 0, read);
                remaining -= read;
            }
        }
    }

    private static int TryParseRange(string header, long size, out long start, out long end)
    {
        start = 0;
        end = size - 1;
        if (!header.StartsWith("bytes=", StringComparison.OrdinalIgnoreCase)) return 0;

        string spec = header.Substring(6).Split(',')[0].Trim();
        int dash = spec.IndexOf('-');
        if (dash < 0) return -1;

        string startStr = spec.Substring(0, dash).Trim();
        string endStr = spec.Substring(dash + 1).Trim();
        if (startStr.Length == 0 && endStr.Length == 0) return -1;

        if (startStr.Length == 0)
        {
            long suffix;
            if (!long.TryParse(endStr, out suffix) || suffix <= 0) return -1;
            start = Math.Max(0L, size - suffix);
            end = size - 1;
            return start >= size ? -1 : 1;
        }

        if (!long.TryParse(startStr, out start) || start < 0) return -1;
        if (endStr.Length == 0)
        {
            end = size - 1;
        }
        else
        {
            if (!long.TryParse(endStr, out end) || end < start) return -1;
        }
        if (start >= size) return -1;
        if (end >= size) end = size - 1;
        return 1;
    }

    private static void SendError(NetworkStream stream, string statusLine, string message, bool headOnly)
    {
        byte[] body = Encoding.UTF8.GetBytes(message);
        string hdr = string.Format(
            "HTTP/1.1 {0}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {1}\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n",
            statusLine, body.Length);
        byte[] hdrBytes = Encoding.ASCII.GetBytes(hdr);
        stream.Write(hdrBytes, 0, hdrBytes.Length);
        if (!headOnly)
        {
            stream.Write(body, 0, body.Length);
        }
    }

    public void Dispose()
    {
        _running = false;
        try { _listener.Stop(); } catch {}
    }
}
'@

if (-not ('LonghuStaticServer' -as [type])) {
    Add-Type -TypeDefinition $csharpSource -Language CSharp
}

$server = New-Object LonghuStaticServer($RootPath, $Port, ($Port + 50))
try {
    $server.Start()
    $url = "http://127.0.0.1:$($server.Port)/"
    Write-Host "龙虎灯本地服务已启动 (PowerShell): $url"
    Write-Host "站点目录: $RootPath"
    Write-Host "按 Ctrl+C 或关闭本窗口即可停止服务。"

    if (-not $NoOpen -and $env:NO_OPEN -ne '1') {
        try { Start-Process $url | Out-Null } catch {}
    }

    while ($true) {
        Start-Sleep -Seconds 1
    }
}
finally {
    $server.Dispose()
}
