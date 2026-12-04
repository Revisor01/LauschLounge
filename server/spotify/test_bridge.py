"""Tests der Spotify-Brücke: python3 -m unittest -v"""

import asyncio
import unittest

import bridge


class PacerTests(unittest.TestCase):
    def test_owes_real_time_in_whole_frames(self):
        pacer = bridge.Pacer(start=100.0)
        self.assertEqual(pacer.due(100.0), 0)
        self.assertEqual(pacer.due(101.0), 176400)
        pacer.advance(176400)
        self.assertEqual(pacer.due(101.0), 0)
        self.assertEqual(pacer.due(101.02), 3528)
        self.assertEqual(pacer.due(101.02) % 4, 0)

    def test_restart_forgets_the_backlog(self):
        pacer = bridge.Pacer(start=0.0)
        pacer.restart(50.0)
        self.assertEqual(pacer.due(50.0), 0)
        self.assertEqual(pacer.sent, 0)


class TakeTests(unittest.TestCase):
    def test_pads_with_silence(self):
        block, rest = bridge.take(b"\x01\x02\x03\x04", 12)
        self.assertEqual(block, b"\x01\x02\x03\x04" + bytes(8))
        self.assertEqual(rest, b"")

    def test_keeps_a_broken_frame_for_later(self):
        block, rest = bridge.take(b"\x01\x02\x03\x04\x05\x06", 8)
        self.assertEqual(block, b"\x01\x02\x03\x04" + bytes(4))
        self.assertEqual(rest, b"\x05\x06")

    def test_keeps_what_does_not_fit(self):
        block, rest = bridge.take(bytes(range(12)), 8)
        self.assertEqual(block, bytes(range(8)))
        self.assertEqual(rest, bytes(range(8, 12)))


class PumpTests(unittest.TestCase):
    def test_real_pipe_flows_in_real_time_and_fills_silence(self):
        import io, os, tempfile, threading, time
        path = os.path.join(tempfile.mkdtemp(), "audio")
        fd = bridge.open_fifo(path)
        writer = os.open(path, os.O_WRONLY)
        tone = bytes([1, 2, 3, 4]) * 1000
        os.write(writer, tone)
        sink = io.BytesIO()
        stop = threading.Event()
        worker = threading.Thread(target=bridge.pump, args=(fd, sink, stop))
        started = time.monotonic()
        worker.start()
        time.sleep(0.5)
        stop.set()
        worker.join()
        elapsed = time.monotonic() - started
        out = sink.getvalue()
        os.close(writer)
        os.close(fd)
        self.assertTrue(out.startswith(tone))
        self.assertEqual(len(out) % 4, 0)
        self.assertLessEqual(len(out), bridge.bytes_for(elapsed))
        self.assertGreaterEqual(len(out), bridge.bytes_for(0.4))
        self.assertEqual(set(out[len(tone):]), {0})


class TokenTests(unittest.TestCase):
    def test_query_and_header(self):
        self.assertEqual(bridge.token_from("/stream?token=abc", {}), "abc")
        self.assertEqual(bridge.token_from("/api/status", {"authorization": "Bearer xyz"}), "xyz")
        self.assertEqual(bridge.token_from("/api/status", {"authorization": "Basic xyz"}), "")

    def test_authorized(self):
        self.assertTrue(bridge.authorized("geheim", "geheim"))
        self.assertFalse(bridge.authorized("falsch", "geheim"))
        self.assertFalse(bridge.authorized("", ""))

    def test_upstream_target_drops_prefix_and_token(self):
        self.assertEqual(bridge.upstream_target("/api/status?token=abc"), "/status")
        self.assertEqual(bridge.upstream_target("/api/context/tracks?uri=spotify%3Aalbum%3A1&token=abc"), "/context/tracks?uri=spotify%3Aalbum%3A1")
        self.assertEqual(bridge.upstream_target("/api/"), "/")


class BroadcastTests(unittest.IsolatedAsyncioTestCase):
    async def test_slow_listener_is_dropped(self):
        broadcast = bridge.Broadcast(asyncio.get_running_loop())
        slow = broadcast.join()
        for _ in range(257):
            broadcast.publish(b"x")
        self.assertNotIn(slow, broadcast.listeners)
        self.assertIsNone(await slow.get())

    async def test_listener_receives_in_order(self):
        broadcast = bridge.Broadcast(asyncio.get_running_loop())
        queue = broadcast.join()
        broadcast.publish(b"a")
        broadcast.publish(b"b")
        self.assertEqual([await queue.get(), await queue.get()], [b"a", b"b"])


class HandlerTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.calls = []

        def forwarder(method, target, body, content_type):
            self.calls.append((method, target, body, content_type))
            return 200, "application/json", b'{"ok":true}'

        self.server = await asyncio.start_server(bridge.handler(None, "geheim", forwarder), "127.0.0.1", 0)
        self.port = self.server.sockets[0].getsockname()[1]

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def ask(self, raw: bytes) -> bytes:
        reader, writer = await asyncio.open_connection("127.0.0.1", self.port)
        writer.write(raw)
        await writer.drain()
        answer = await reader.read()
        writer.close()
        return answer

    async def test_health_needs_no_key(self):
        answer = await self.ask(b"GET /health HTTP/1.1\r\nHost: x\r\n\r\n")
        self.assertTrue(answer.startswith(b"HTTP/1.1 200 OK"))
        self.assertTrue(answer.endswith(b"ok"))

    async def test_without_key_nothing_is_forwarded(self):
        answer = await self.ask(b"POST /api/player/pause HTTP/1.1\r\nHost: x\r\n\r\n")
        self.assertTrue(answer.startswith(b"HTTP/1.1 401"))
        self.assertEqual(self.calls, [])

    async def test_wrong_key_is_refused(self):
        answer = await self.ask(b"GET /stream?token=falsch HTTP/1.1\r\nHost: x\r\n\r\n")
        self.assertTrue(answer.startswith(b"HTTP/1.1 401"))

    async def test_with_key_the_call_reaches_librespot(self):
        body = b'{"uri":"spotify:album:1"}'
        answer = await self.ask(
            b"POST /api/player/play?token=geheim HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\n"
            + f"Content-Length: {len(body)}\r\n\r\n".encode() + body
        )
        self.assertTrue(answer.startswith(b"HTTP/1.1 200 OK"))
        self.assertTrue(answer.endswith(b'{"ok":true}'))
        self.assertEqual(self.calls, [("POST", "/api/player/play?token=geheim", body, "application/json")])

    async def test_unknown_path(self):
        answer = await self.ask(b"GET /etwas HTTP/1.1\r\nAuthorization: Bearer geheim\r\n\r\n")
        self.assertTrue(answer.startswith(b"HTTP/1.1 404"))


if __name__ == "__main__":
    unittest.main()
