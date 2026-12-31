// USTC: BREACH — Zero-Cost Port-443 WSS Cloud Relay for Deno Deploy Free Tier
// Deploy in 60 seconds at https://dash.deno.com (GitHub sign-in, ZERO credit card!):
//   1. Click "New Playground" -> Paste this entire file -> Click "Save & Deploy"
//   2. Copy your wss://<project-name>.deno.dev URL
//   3. Put it in data/network_config.json ("wss_relay_urls") or paste into Lobby Relay Box!
// Free Tier: 1,000,000 req/month + 20 GiB egress (~700 hours of gameplay/month!) + global BroadcastChannel.

const MSG_HELLO = 0x01;
const MSG_PEER_JOINED = 0x02;
const MSG_PEER_LEFT = 0x03;
const MSG_PING = 0x04;
const MSG_PONG = 0x05;
const MSG_DATA = 0x10;
const INSTANCE_ID = crypto.randomUUID();

interface LocalPeer {
  socket: WebSocket;
  roomId: string;
  peerId: number;
  isHost: boolean;
}

const rooms = new Map<string, Set<LocalPeer>>();
const channels = new Map<string, BroadcastChannel>();

function makePeerFrame(msgType: number, peerId: number): Uint8Array {
  const buf = new Uint8Array(5);
  buf[0] = msgType;
  buf[1] = (peerId >>> 24) & 0xff;
  buf[2] = (peerId >>> 16) & 0xff;
  buf[3] = (peerId >>> 8) & 0xff;
  buf[4] = peerId & 0xff;
  return buf;
}

function readU32(buf: Uint8Array, off: number): number {
  return (
    ((buf[off] << 24) >>> 0) +
    ((buf[off + 1] << 16) >>> 0) +
    ((buf[off + 2] << 8) >>> 0) +
    (buf[off + 3] >>> 0)
  );
}

function readI32(buf: Uint8Array, off: number): number {
  return (buf[off] << 24) | (buf[off + 1] << 16) | (buf[off + 2] << 8) | buf[off + 3];
}

function deliverToLocalRoom(roomId: string, bytes: Uint8Array, skipPeerId: number, dstPeer: number) {
  const set = rooms.get(roomId);
  if (!set) return;
  for (const p of set) {
    if (p.peerId <= 0 || p.peerId === skipPeerId) continue;
    if (dstPeer > 0 && p.peerId !== dstPeer) continue;
    if (dstPeer < 0 && p.peerId === -dstPeer) continue;
    if (p.socket.readyState === WebSocket.OPEN) {
      try {
        p.socket.send(bytes);
      } catch {
        // Ignore broken socket
      }
    }
  }
}

function ensureChannel(roomId: string): BroadcastChannel {
  let ch = channels.get(roomId);
  if (ch) return ch;
  ch = new BroadcastChannel(`ustc_breach_room_${roomId}`);
  ch.onmessage = (ev) => {
    const msg = ev.data;
    if (!msg || msg.origin === INSTANCE_ID) return;
    if (msg.kind === "frame" && msg.bytes instanceof Uint8Array) {
      deliverToLocalRoom(roomId, msg.bytes, msg.skipPeerId ?? 0, msg.dstPeer ?? 0);
    } else if (msg.kind === "who_is_host") {
      const set = rooms.get(roomId);
      if (!set) return;
      for (const p of set) {
        if (p.isHost && p.socket.readyState === WebSocket.OPEN) {
          // Notify remote joining client that Host(1) is present, and notify local Host about remote client!
          if (msg.clientPeerId > 1) {
            try {
              p.socket.send(makePeerFrame(MSG_PEER_JOINED, msg.clientPeerId));
            } catch {
              // ignore
            }
          }
          ch!.postMessage({
            origin: INSTANCE_ID,
            kind: "frame",
            bytes: makePeerFrame(MSG_PEER_JOINED, 1),
            skipPeerId: 1,
            dstPeer: msg.clientPeerId ?? 0,
          });
        }
      }
    }
  };
  channels.set(roomId, ch);
  return ch;
}

Deno.serve((req: Request) => {
  const url = new URL(req.url);
  if (req.headers.get("upgrade")?.toLowerCase() !== "websocket") {
    return new Response(
      JSON.stringify({ service: "USTC: BREACH Port-443 WSS Relay", status: "ok", rooms: rooms.size }),
      { status: 200, headers: { "content-type": "application/json" } },
    );
  }

  let roomId = url.searchParams.get("room") || "";
  if (!roomId && url.pathname.startsWith("/room/")) {
    roomId = decodeURIComponent(url.pathname.slice("/room/".length));
  }
  roomId = roomId.replace(/[^a-zA-Z0-9_-]/g, "").slice(0, 64);
  if (!roomId) {
    return new Response("Missing room token", { status: 400 });
  }

  const { socket, response } = Deno.upgradeWebSocket(req);
  const peer: LocalPeer = { socket, roomId, peerId: 0, isHost: false };
  const ch = ensureChannel(roomId);

  socket.onopen = () => {
    let set = rooms.get(roomId);
    if (!set) {
      set = new Set<LocalPeer>();
      rooms.set(roomId, set);
    }
    set.add(peer);
  };

  socket.onmessage = (ev) => {
    let bytes: Uint8Array;
    if (ev.data instanceof ArrayBuffer) {
      bytes = new Uint8Array(ev.data);
    } else if (ev.data instanceof Uint8Array) {
      bytes = ev.data;
    } else {
      return;
    }
    if (bytes.length === 0 || bytes.length > 65536) return;
    const mtype = bytes[0];

    if (mtype === MSG_PING) {
      if (socket.readyState === WebSocket.OPEN) {
        socket.send(new Uint8Array([MSG_PONG]));
      }
      return;
    }
    if (mtype === MSG_PONG) return;

    if (mtype === MSG_HELLO && bytes.length >= 6) {
      const pid = readU32(bytes, 1);
      const isHost = bytes[5] === 1;
      if (pid <= 0) return;
      peer.peerId = isHost ? 1 : pid;
      peer.isHost = isHost;

      const joinedFrame = makePeerFrame(MSG_PEER_JOINED, peer.peerId);
      if (isHost) {
        // Tell any already-waiting clients that Host(1) is online, and tell Host about existing clients
        const set = rooms.get(roomId);
        if (set) {
          for (const other of set) {
            if (other !== peer && other.peerId > 1 && other.socket.readyState === WebSocket.OPEN) {
              other.socket.send(joinedFrame);
              socket.send(makePeerFrame(MSG_PEER_JOINED, other.peerId));
            }
          }
        }
        ch.postMessage({ origin: INSTANCE_ID, kind: "frame", bytes: joinedFrame, skipPeerId: 1, dstPeer: 0 });
      } else {
        // Notify local Host (if on same edge node) AND broadcast across Deno regions
        const set = rooms.get(roomId);
        if (set) {
          for (const other of set) {
            if (other.isHost && other.socket.readyState === WebSocket.OPEN) {
              other.socket.send(joinedFrame);
              socket.send(makePeerFrame(MSG_PEER_JOINED, 1));
            }
          }
        }
        ch.postMessage({ origin: INSTANCE_ID, kind: "who_is_host", clientPeerId: peer.peerId });
      }
      return;
    }

    if (mtype === MSG_DATA && bytes.length >= 11 && peer.peerId > 0) {
      const dstPeer = readI32(bytes, 5);
      deliverToLocalRoom(roomId, bytes, peer.peerId, dstPeer);
      ch.postMessage({ origin: INSTANCE_ID, kind: "frame", bytes, skipPeerId: peer.peerId, dstPeer });
    }
  };

  const cleanup = () => {
    const set = rooms.get(roomId);
    if (set) {
      set.delete(peer);
      if (peer.peerId > 0) {
        const leftFrame = makePeerFrame(MSG_PEER_LEFT, peer.peerId);
        deliverToLocalRoom(roomId, leftFrame, peer.peerId, 0);
        ch.postMessage({ origin: INSTANCE_ID, kind: "frame", bytes: leftFrame, skipPeerId: peer.peerId, dstPeer: 0 });
      }
      if (set.size === 0) {
        rooms.delete(roomId);
        const existingCh = channels.get(roomId);
        if (existingCh) {
          existingCh.close();
          channels.delete(roomId);
        }
      }
    }
  };

  socket.onclose = cleanup;
  socket.onerror = cleanup;
  return response;
});
