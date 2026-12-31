#!/usr/bin/env python3
"""
Zero-Dependency Python 3 RFC 6455 Binary WebSocket Room Relay for USTC: BREACH.
- Runs locally for automated 2-instance Release QA verification of WssRelayMultiplayerPeer.
- Can also be self-hosted behind Nginx/Caddy TLS (Port 443 WSS) on any campus server / VPS.
"""

from __future__ import annotations

import argparse
import asyncio
import base64
import hashlib
import os
import re
import struct
import sys
from typing import Dict, Set

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
MSG_HELLO = 0x01
MSG_PEER_JOINED = 0x02
MSG_PEER_LEFT = 0x03
MSG_PING = 0x04
MSG_PONG = 0x05
MSG_DATA = 0x10


def ws_encode_frame(payload: bytes, opcode: int = 0x2) -> bytes:
    header = bytearray([0x80 | (opcode & 0x0F)])
    n = len(payload)
    if n < 126:
        header.append(n)
    elif n < 65536:
        header.append(126)
        header.extend(struct.pack("!H", n))
    else:
        header.append(127)
        header.extend(struct.pack("!Q", n))
    return bytes(header) + payload


async def ws_read_frame(reader: asyncio.StreamReader) -> tuple[int, bytes] | None:
    try:
        hdr = await reader.readexactly(2)
    except (asyncio.IncompleteReadError, ConnectionError):
        return None
    opcode = hdr[0] & 0x0F
    masked = (hdr[1] & 0x80) != 0
    length = hdr[1] & 0x7F
    if length == 126:
        length = struct.unpack("!H", await reader.readexactly(2))[0]
    elif length == 127:
        length = struct.unpack("!Q", await reader.readexactly(8))[0]
    if length > 131072:
        return None
    mask = await reader.readexactly(4) if masked else b""
    data = bytearray(await reader.readexactly(length))
    if masked:
        for i in range(length):
            data[i] ^= mask[i & 3]
    return opcode, bytes(data)


class Client:
    def __init__(self, writer: asyncio.StreamWriter, room_id: str) -> None:
        self.writer = writer
        self.room_id = room_id
        self.peer_id = 0
        self.is_host = False

    def send_bin(self, payload: bytes) -> None:
        if not self.writer.is_closing():
            self.writer.write(ws_encode_frame(payload, 0x2))


rooms: Dict[str, Set[Client]] = {}


def make_peer_frame(msg_type: int, peer_id: int) -> bytes:
    return struct.pack("!BI", msg_type, peer_id & 0xFFFFFFFF)


async def handle_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    client: Client | None = None
    try:
        raw_req = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=5.0)
        lines = raw_req.decode("utf-8", errors="ignore").split("\r\n")
        if not lines:
            writer.close()
            return
        req_parts = lines[0].split(" ")
        path = req_parts[1] if len(req_parts) >= 2 else "/"
        headers: Dict[str, str] = {}
        for line in lines[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()

        ws_key = headers.get("sec-websocket-key", "")
        if not ws_key:
            body = b'{"service":"USTC: BREACH WSS Relay","status":"ok"}'
            writer.write(
                b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: "
                + str(len(body)).encode()
                + b"\r\nConnection: close\r\n\r\n"
                + body
            )
            await writer.drain()
            writer.close()
            return

        room_id = "default"
        m = re.search(r"(?:/room/|[?&]room=)([a-zA-Z0-9_-]{1,64})", path)
        if m:
            room_id = m.group(1)

        accept = base64.b64encode(hashlib.sha1((ws_key + WS_GUID).encode()).digest()).decode()
        writer.write(
            (
                "HTTP/1.1 101 Switching Protocols\r\n"
                "Upgrade: websocket\r\n"
                "Connection: Upgrade\r\n"
                f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
            ).encode()
        )
        await writer.drain()

        client = Client(writer, room_id)
        rooms.setdefault(room_id, set()).add(client)

        while True:
            frame = await ws_read_frame(reader)
            if frame is None:
                break
            opcode, payload = frame
            if opcode == 0x8:  # close
                break
            if opcode == 0x9:  # ws ping
                writer.write(ws_encode_frame(payload, 0xA))
                await writer.drain()
                continue
            if opcode not in (0x1, 0x2) or not payload:
                continue

            mtype = payload[0]
            if mtype == MSG_PING:
                client.send_bin(bytes([MSG_PONG]))
                await writer.drain()
            elif mtype == MSG_HELLO and len(payload) >= 6:
                pid = struct.unpack("!I", payload[1:5])[0]
                is_host = payload[5] == 1
                client.peer_id = 1 if is_host else pid
                client.is_host = is_host
                room_set = rooms.get(room_id, set())
                if is_host:
                    j_host = make_peer_frame(MSG_PEER_JOINED, 1)
                    for other in list(room_set):
                        if other is not client and other.peer_id > 1:
                            other.send_bin(j_host)
                            client.send_bin(make_peer_frame(MSG_PEER_JOINED, other.peer_id))
                else:
                    j_cli = make_peer_frame(MSG_PEER_JOINED, client.peer_id)
                    for other in list(room_set):
                        if other.is_host:
                            other.send_bin(j_cli)
                            client.send_bin(make_peer_frame(MSG_PEER_JOINED, 1))
                await writer.drain()
            elif mtype == MSG_DATA and len(payload) >= 11 and client.peer_id > 0:
                dst_peer = struct.unpack("!i", payload[5:9])[0]
                for other in list(rooms.get(room_id, set())):
                    if other is client or other.peer_id <= 0:
                        continue
                    if dst_peer > 0 and other.peer_id != dst_peer:
                        continue
                    if dst_peer < 0 and other.peer_id == -dst_peer:
                        continue
                    other.send_bin(payload)
                await writer.drain()
    except Exception:
        pass
    finally:
        if client is not None:
            room_set = rooms.get(client.room_id)
            if room_set is not None:
                room_set.discard(client)
                if client.peer_id > 0:
                    left = make_peer_frame(MSG_PEER_LEFT, client.peer_id)
                    for other in list(room_set):
                        other.send_bin(left)
                if not room_set:
                    rooms.pop(client.room_id, None)
        if not writer.is_closing():
            writer.close()


async def main() -> None:
    parser = argparse.ArgumentParser(description="USTC: BREACH WSS Room Relay Server")
    parser.add_argument("--host", default=os.environ.get("HOST", "127.0.0.1"))
    parser.add_argument("--port", type=int, default=int(os.environ.get("PORT", "18080")))
    args = parser.parse_args()
    server = await asyncio.start_server(handle_client, args.host, args.port)
    print(f"[USTC_RELAY] Listening on ws://{args.host}:{args.port}", flush=True)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        sys.exit(0)
