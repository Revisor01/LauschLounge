"""Lampion-Spotify-Brücke: gibt den Ton von go-librespot als MP3-Strom aus und reicht dessen Steuerung geschützt weiter.

Aufruf: LAMPION_TOKEN=… python3 bridge.py
"""

import asyncio
import fcntl
import hmac
import os
import stat
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

SAMPLE_RATE = 44100
BYTES_PER_FRAME = 4
TICK = 0.02
F_SETPIPE_SZ = 1031

TOKEN = os.environ.get("LAMPION_TOKEN", "")
LIBRESPOT = os.environ.get("LIBRESPOT_URL", "http://librespot:3678").rstrip("/")
FIFO = os.environ.get("AUDIO_PIPE", "/pipe/audio")
PORT = int(os.environ.get("PORT", "8080"))
BITRATE = os.environ.get("BITRATE", "256k")


def bytes_for(seconds: float) -> int:
    return round(seconds * SAMPLE_RATE) * BYTES_PER_FRAME


class Pacer:
    """Wie viele Bytes seit dem Start fällig sind, damit der Ton in Echtzeit fließt."""

    def __init__(self, start: float):
        self.start = start
        self.sent = 0

    def due(self, now: float) -> int:
        owed = bytes_for(now - self.start) - self.sent
        return max(0, owed - owed % BYTES_PER_FRAME)

    def advance(self, count: int):
        self.sent += count

    def restart(self, now: float):
        self.start = now
        self.sent = 0


def take(buffer: bytes, size: int) -> tuple[bytes, bytes]:
    """Ganze Frames aus dem Puffer, mit Stille auf `size` aufgefüllt; der Rest wartet auf den nächsten Takt."""
    whole = min(len(buffer), size) // BYTES_PER_FRAME * BYTES_PER_FRAME
    return buffer[:whole] + bytes(size - whole), buffer[whole:]


def token_from(target: str, headers: dict) -> str:
    query = urllib.parse.parse_qs(urllib.parse.urlsplit(target).query)
    if "token" in query:
        return query["token"][0]
    auth = headers.get("authorization", "")
    return auth[7:] if auth.lower().startswith("bearer ") else ""


def authorized(given: str, expected: str) -> bool:
    return bool(expected) and hmac.compare_digest(given.encode(), expected.encode())


def upstream_target(target: str) -> str:
    """Der Pfad für go-librespot: ohne `/api` und ohne den eigenen Schlüssel."""
    parts = urllib.parse.urlsplit(target)
    query = [(k, v) for k, v in urllib.parse.parse_qsl(parts.query, keep_blank_values=True) if k != "token"]
    path = parts.path[len("/api"):] or "/"
    return path + ("?" + urllib.parse.urlencode(query) if query else "")


class Broadcast:
    """Verteilt die MP3-Daten an alle Hörer; wer nicht nachkommt, wird getrennt statt alle aufzuhalten."""

    def __init__(self, loop: asyncio.AbstractEventLoop):
        self.loop = loop
        self.listeners: set[asyncio.Queue] = set()

    def join(self) -> asyncio.Queue:
        queue = asyncio.Queue(maxsize=256)
        self.listeners.add(queue)
        return queue

    def leave(self, queue: asyncio.Queue):
        self.listeners.discard(queue)

    def publish(self, chunk: bytes):
        for queue in list(self.listeners):
            try:
                queue.put_nowait(chunk)
            except asyncio.QueueFull:
                self.listeners.discard(queue)
                while not queue.empty():
                    queue.get_nowait()
                queue.put_nowait(None)


def open_fifo(path: str) -> int:
    if not os.path.exists(path):
        os.mkfifo(path)
    elif not stat.S_ISFIFO(os.stat(path).st_mode):
        raise SystemExit(f"{path} ist keine Pipe")
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    try:
        # Ein kleiner Pipe-Puffer hält die Verzögerung nach Spulen und Weiter klein.
        fcntl.fcntl(fd, F_SETPIPE_SZ, 16384)
    except OSError:
        pass
    return fd


def pump(fd: int, sink, stop: threading.Event):
    """Liest im Takt der Wiedergabe; fehlt Ton, etwa in einer Pause, geht Stille raus, damit der Strom nicht abreißt."""
    pacer = Pacer(time.monotonic())
    pending = b""
    while not stop.is_set():
        time.sleep(TICK)
        now = time.monotonic()
        due = pacer.due(now)
        if due > bytes_for(1):
            pacer.restart(now)
            continue
        if due == 0:
            continue
        while len(pending) < due:
            try:
                piece = os.read(fd, due - len(pending))
            except BlockingIOError:
                break
            if not piece:
                break
            pending += piece
        block, pending = take(pending, due)
        sink.write(block)
        sink.flush()
        pacer.advance(due)


def encoder() -> subprocess.Popen:
    return subprocess.Popen(
        ["ffmpeg", "-hide_banner", "-loglevel", "warning",
         "-f", "s16le", "-ar", str(SAMPLE_RATE), "-ac", "2", "-i", "pipe:0",
         "-c:a", "libmp3lame", "-b:a", BITRATE, "-write_xing", "0", "-flush_packets", "1", "-f", "mp3", "pipe:1"],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE,
    )


def drain(source, broadcast: Broadcast):
    while chunk := source.read1(4096):
        broadcast.loop.call_soon_threadsafe(broadcast.publish, chunk)
    os._exit(1)


def forward(method: str, target: str, body: bytes | None, content_type: str | None) -> tuple[int, str, bytes]:
    request = urllib.request.Request(LIBRESPOT + upstream_target(target), data=body, method=method)
    if content_type:
        request.add_header("Content-Type", content_type)
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return response.status, response.headers.get("Content-Type", "application/json"), response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.headers.get("Content-Type", "text/plain"), error.read()
    except OSError as error:
        return 502, "text/plain", str(error).encode()


REASONS = {200: "OK", 204: "No Content", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found", 502: "Bad Gateway"}


async def respond(writer, status: int, body: bytes = b"", content_type: str = "text/plain"):
    head = f"HTTP/1.1 {status} {REASONS.get(status, 'Status')}\r\nContent-Type: {content_type}\r\nContent-Length: {len(body)}\r\nConnection: close\r\n\r\n"
    writer.write(head.encode() + body)
    await writer.drain()


async def stream(writer, broadcast: Broadcast):
    writer.write(b"HTTP/1.1 200 OK\r\nContent-Type: audio/mpeg\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n")
    queue = broadcast.join()
    try:
        while (chunk := await queue.get()) is not None:
            writer.write(chunk)
            await writer.drain()
    finally:
        broadcast.leave(queue)


def handler(broadcast: Broadcast | None, token: str, forwarder=forward):
    async def handle(reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
        try:
            head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 10)
            lines = head.decode("latin-1").split("\r\n")
            method, target, _ = lines[0].split(" ", 2)
            headers = {}
            for line in lines[1:]:
                if ":" in line:
                    name, value = line.split(":", 1)
                    headers[name.strip().lower()] = value.strip()
            path = urllib.parse.urlsplit(target).path
            if path == "/health":
                return await respond(writer, 200, b"ok")
            if not authorized(token_from(target, headers), token):
                return await respond(writer, 401)
            if path == "/stream" and broadcast is not None:
                return await stream(writer, broadcast)
            if path.startswith("/api/"):
                length = int(headers.get("content-length", "0") or 0)
                body = await reader.readexactly(length) if length else None
                status, kind, data = await asyncio.to_thread(forwarder, method, target, body, headers.get("content-type"))
                return await respond(writer, status, data, kind)
            await respond(writer, 404)
        except (asyncio.IncompleteReadError, asyncio.TimeoutError, ConnectionError, ValueError):
            pass
        finally:
            writer.close()

    return handle


async def main():
    if not TOKEN:
        raise SystemExit("LAMPION_TOKEN fehlt")
    loop = asyncio.get_running_loop()
    broadcast = Broadcast(loop)
    process = encoder()
    stop = threading.Event()
    threading.Thread(target=pump, args=(open_fifo(FIFO), process.stdin, stop), daemon=True).start()
    threading.Thread(target=drain, args=(process.stdout, broadcast), daemon=True).start()
    server = await asyncio.start_server(handler(broadcast, TOKEN), "0.0.0.0", PORT)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    asyncio.run(main())
