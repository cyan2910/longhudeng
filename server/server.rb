#!/usr/bin/env ruby
# frozen_string_literal: true

require "socket"

ROOT = File.expand_path(ARGV[0] || File.expand_path("..", __dir__))
BASE_PORT = (ARGV[1] || ENV["PORT"] || "5174").to_i
BASE_PORT = 5174 if BASE_PORT <= 0
MAX_PORT = BASE_PORT + 50
HOST = "127.0.0.1"
CHUNK_SIZE = 64 * 1024

MIME_TYPES = {
  ".html" => "text/html; charset=utf-8",
  ".js" => "text/javascript; charset=utf-8",
  ".mjs" => "text/javascript; charset=utf-8",
  ".css" => "text/css; charset=utf-8",
  ".mp4" => "video/mp4",
  ".m4a" => "audio/mp4",
  ".glb" => "model/gltf-binary",
  ".png" => "image/png",
  ".jpg" => "image/jpeg",
  ".jpeg" => "image/jpeg",
  ".webp" => "image/webp",
  ".svg" => "image/svg+xml; charset=utf-8",
  ".json" => "application/json; charset=utf-8",
  ".txt" => "text/plain; charset=utf-8",
  ".ico" => "image/x-icon",
  ".woff" => "font/woff",
  ".woff2" => "font/woff2"
}.freeze

def percent_decode(str)
  bytes = +"".b
  i = 0
  while i < str.bytesize
    b = str.getbyte(i)
    if b == 37 && i + 2 < str.bytesize # '%'
      hex = str.byteslice(i + 1, 2)
      if hex =~ /\A[0-9a-fA-F]{2}\z/
        bytes << hex.to_i(16)
        i += 3
        next
      end
    end
    bytes << b
    i += 1
  end
  bytes.force_encoding("UTF-8")
  return nil unless bytes.valid_encoding?
  bytes
end

def resolve_path(raw_target)
  path_only = raw_target.split("?", 2)[0].split("#", 2)[0]
  decoded = percent_decode(path_only)
  return nil if decoded.nil?

  normalized = decoded.tr("\\", "/")
  segments = normalized.split("/").reject(&:empty?)
  return :forbidden if segments.any? { |s| s == ".." }

  rel = segments.reject { |s| s == "." }.join("/")
  rel = "index.html" if rel.empty?

  candidate = File.expand_path(File.join(ROOT, rel))
  root_prefix = ROOT.end_with?(File::SEPARATOR) ? ROOT : ROOT + File::SEPARATOR
  return :forbidden unless candidate == ROOT || candidate.start_with?(root_prefix)

  candidate
end

def parse_range(header_val, size)
  return nil if header_val.nil? || !header_val.start_with?("bytes=")

  spec = header_val[6..].split(",", 2)[0].to_s.strip
  dash = spec.index("-")
  return :invalid if dash.nil?

  start_s = spec[0...dash].strip
  end_s = spec[(dash + 1)..].strip
  return :invalid if start_s.empty? && end_s.empty?

  if start_s.empty?
    return :invalid unless end_s =~ /\A\d+\z/
    suffix = end_s.to_i
    return :invalid if suffix <= 0

    start_pos = [0, size - suffix].max
    end_pos = size - 1
  else
    return :invalid unless start_s =~ /\A\d+\z/
    start_pos = start_s.to_i
    if end_s.empty?
      end_pos = size - 1
    else
      return :invalid unless end_s =~ /\A\d+\z/
      end_pos = end_s.to_i
    end
    return :invalid if end_pos < start_pos
  end

  return :unsatisfiable if start_pos >= size

  [start_pos, [end_pos, size - 1].min]
end

def send_response(socket, status_line, headers, body = nil)
  res = +"HTTP/1.1 #{status_line}\r\n"
  headers.each { |k, v| res << "#{k}: #{v}\r\n" }
  res << "Connection: close\r\n\r\n"
  socket.write(res)
  socket.write(body) if body
end

def handle_client(client)
  request_line = client.gets("\n", 8192)
  return if request_line.nil?

  parts = request_line.strip.split(/\s+/)
  return if parts.length < 2

  method = parts[0].upcase
  raw_target = parts[1]

  headers = {}
  while (line = client.gets("\n", 8192))
    stripped = line.strip
    break if stripped.empty?

    colon = stripped.index(":")
    next if colon.nil?

    key = stripped[0...colon].strip.downcase
    val = stripped[(colon + 1)..].strip
    headers[key] = val
  end

  unless %w[GET HEAD].include?(method)
    send_response(client, "405 Method Not Allowed", {
      "Content-Type" => "text/plain; charset=utf-8",
      "Content-Length" => "18"
    }, method == "HEAD" ? nil : "Method Not Allowed")
    return
  end

  resolved = resolve_path(raw_target)
  if resolved.nil?
    send_response(client, "400 Bad Request", {
      "Content-Type" => "text/plain; charset=utf-8",
      "Content-Length" => "11"
    }, method == "HEAD" ? nil : "Bad Request")
    return
  end

  if resolved == :forbidden
    send_response(client, "403 Forbidden", {
      "Content-Type" => "text/plain; charset=utf-8",
      "Content-Length" => "9"
    }, method == "HEAD" ? nil : "Forbidden")
    return
  end

  resolved = File.join(resolved, "index.html") if File.directory?(resolved)
  unless File.file?(resolved)
    send_response(client, "404 Not Found", {
      "Content-Type" => "text/plain; charset=utf-8",
      "Content-Length" => "9"
    }, method == "HEAD" ? nil : "Not Found")
    return
  end

  size = File.size(resolved)
  ext = File.extname(resolved).downcase
  content_type = MIME_TYPES.fetch(ext, "application/octet-stream")
  range = parse_range(headers["range"], size)

  if range == :invalid || range == :unsatisfiable
    send_response(client, "416 Range Not Satisfiable", {
      "Content-Type" => content_type,
      "Accept-Ranges" => "bytes",
      "Content-Range" => "bytes */#{size}",
      "Content-Length" => "0"
    })
    return
  end

  if range.is_a?(Array)
    start_pos, end_pos = range
    length = end_pos - start_pos + 1
    send_response(client, "206 Partial Content", {
      "Content-Type" => content_type,
      "Accept-Ranges" => "bytes",
      "Content-Range" => "bytes #{start_pos}-#{end_pos}/#{size}",
      "Content-Length" => length.to_s,
      "Cache-Control" => "no-cache"
    })
  else
    start_pos = 0
    length = size
    send_response(client, "200 OK", {
      "Content-Type" => content_type,
      "Accept-Ranges" => "bytes",
      "Content-Length" => size.to_s,
      "Cache-Control" => "no-cache"
    })
  end

  return if method == "HEAD"

  File.open(resolved, "rb") do |f|
    f.seek(start_pos)
    remaining = length
    while remaining > 0
      chunk = f.read([CHUNK_SIZE, remaining].min)
      break if chunk.nil? || chunk.empty?

      client.write(chunk)
      remaining -= chunk.bytesize
    end
  end
rescue Errno::EPIPE, Errno::ECONNRESET, IOError
  # Client aborted connection cleanly
ensure
  client.close unless client.closed?
end

server = nil
bound_port = nil

(BASE_PORT..MAX_PORT).each do |port|
  begin
    server = TCPServer.new(HOST, port)
    bound_port = port
    break
  rescue Errno::EADDRINUSE, Errno::EACCES
    next
  end
end

if server.nil?
  warn "无法找到可用端口 (#{BASE_PORT}-#{MAX_PORT})"
  exit 1
end

url = "http://#{HOST}:#{bound_port}/"
$stdout.sync = true
puts "龙虎灯本地服务已启动 (Ruby): #{url}"
puts "站点目录: #{ROOT}"
puts "按 Ctrl+C 或关闭本窗口即可停止服务。"

if ENV["NO_OPEN"] != "1"
  begin
    pid = Process.spawn("open", url, out: File::NULL, err: File::NULL)
    Process.detach(pid)
  rescue StandardError
    # Non-fatal
  end
end

Signal.trap("INT") { exit 0 }
Signal.trap("TERM") { exit 0 }

loop do
  client = server.accept
  Thread.new(client) { |sock| handle_client(sock) }
end
