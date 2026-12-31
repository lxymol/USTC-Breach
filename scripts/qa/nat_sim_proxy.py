#!/usr/bin/env python3
"""
Local UDP Asymmetric Port-Restricted Cone-NAT Simulator + RFC 5389 STUN + UDP Signaling Relay
for black-box R1 Cross-City Multiplayer QA (`cross_nat_mp_qa.ps1`).

Distinct Loopback IPs prevent single-127.0.0.1 source-port collision:
  - Host ENet (127.0.0.1:host_local_port)   <-> Host NAT External (127.0.0.2:host_nat_port)
  - Client ENet (127.0.0.1:dyn_client_port) <-> Client NAT External (127.0.0.3:client_nat_port)
  - STUN Server (127.0.0.1:stun_port)
  - Signaling Relay (127.0.0.1:sig_relay_port)

Port-Restricted Cone NAT Rule:
  - Inbound Client packets to Host NAT (127.0.0.2:host_nat_port) are DROPPED until Host
    has sent an outbound punch packet toward Client NAT (127.0.0.3:client_nat_port).
  - Outbound Host ENet replies to (127.0.0.2:host_nat_port) are forwarded to Client ONLY
    after Client has sent an outbound packet to Host NAT (127.0.0.2:host_nat_port).
"""

import argparse
import json
import os
import socket
import struct
import threading
import time


STUN_MAGIC_COOKIE = 0x2112A442
HOST_NAT_IP = "127.0.0.2"
CLIENT_NAT_IP = "127.0.0.3"


def build_stun_binding_response(tx_id: bytes, mapped_ip: str, mapped_port: int) -> bytes:
    ip_bytes = socket.inet_aton(mapped_ip)
    ip_int = struct.unpack("!I", ip_bytes)[0]
    x_port = mapped_port ^ (STUN_MAGIC_COOKIE >> 16)
    x_addr = ip_int ^ STUN_MAGIC_COOKIE

    xor_val = struct.pack("!BBHI", 0, 1, x_port, x_addr)
    attr_xor = struct.pack("!HH", 0x0020, len(xor_val)) + xor_val

    map_val = struct.pack("!BBH4s", 0, 1, mapped_port, ip_bytes)
    attr_map = struct.pack("!HH", 0x0001, len(map_val)) + map_val

    body = attr_xor + attr_map
    header = struct.pack("!HHI12s", 0x0101, len(body), STUN_MAGIC_COOKIE, tx_id)
    return header + body


class NatProxyState:
    def __init__(
        self,
        host_local_port: int,
        host_nat_port: int,
        client_nat_port: int,
        stun_port: int,
        sig_relay_port: int,
        host_sig_port: int,
        client_sig_port: int,
        status_file: str,
    ) -> None:
        self.host_local_port = host_local_port
        self.host_nat_port = host_nat_port
        self.client_local_port = 0
        self.client_nat_port = client_nat_port
        self.stun_port = stun_port
        self.sig_relay_port = sig_relay_port
        self.host_sig_port = host_sig_port
        self.client_sig_port = client_sig_port
        self.status_file = status_file

        self.lock = threading.Lock()
        self.host_punched = False
        self.client_punched = False
        self.host_to_client_forwarded: int = 0
        self.client_to_host_forwarded: int = 0
        self.dropped_before_punch: int = 0
        self.stun_requests: int = 0
        self.sig_packets_relayed: int = 0
        self.running = True

    def write_status(self) -> None:
        if not self.status_file:
            return
        with self.lock:
            payload = {
                "host_local_port": self.host_local_port,
                "host_nat_ip": HOST_NAT_IP,
                "host_nat_port": self.host_nat_port,
                "client_local_port": self.client_local_port,
                "client_nat_ip": CLIENT_NAT_IP,
                "client_nat_port": self.client_nat_port,
                "host_punched": self.host_punched,
                "client_punched": self.client_punched,
                "host_to_client_forwarded": self.host_to_client_forwarded,
                "client_to_host_forwarded": self.client_to_host_forwarded,
                "dropped_before_punch": self.dropped_before_punch,
                "stun_requests": self.stun_requests,
                "sig_packets_relayed": self.sig_packets_relayed,
            }
        tmp = self.status_file + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2)
        os.replace(tmp, self.status_file)


def run_stun_server(state: NatProxyState) -> None:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("127.0.0.1", state.stun_port))
    sock.settimeout(0.25)
    while state.running:
        try:
            data, addr = sock.recvfrom(2048)
        except socket.timeout:
            continue
        except OSError:
            break
        if len(data) >= 20:
            msg_type, _msg_len, cookie = struct.unpack("!HHI", data[:8])
            if msg_type == 0x0001 and cookie == STUN_MAGIC_COOKIE:
                tx_id = data[8:20]
                src_port = addr[1]
                if src_port == state.host_local_port:
                    mapped_ip = HOST_NAT_IP
                    mapped_port = state.host_nat_port
                else:
                    with state.lock:
                        state.client_local_port = src_port
                    mapped_ip = CLIENT_NAT_IP
                    mapped_port = state.client_nat_port
                resp = build_stun_binding_response(tx_id, mapped_ip, mapped_port)
                sock.sendto(resp, addr)
                with state.lock:
                    state.stun_requests += 1
    sock.close()


def run_sig_relay(state: NatProxyState) -> None:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("127.0.0.1", state.sig_relay_port))
    sock.settimeout(0.25)
    while state.running:
        try:
            data, addr = sock.recvfrom(4096)
        except socket.timeout:
            continue
        except OSError:
            break
        src_port = addr[1]
        if src_port == state.host_sig_port:
            sock.sendto(data, ("127.0.0.1", state.client_sig_port))
            with state.lock:
                state.sig_packets_relayed += 1
        elif src_port == state.client_sig_port:
            sock.sendto(data, ("127.0.0.1", state.host_sig_port))
            with state.lock:
                state.sig_packets_relayed += 1
    sock.close()


def run_nat_pair(state: NatProxyState) -> None:
    host_nat_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    host_nat_sock.bind((HOST_NAT_IP, state.host_nat_port))
    host_nat_sock.settimeout(0.25)

    client_nat_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    client_nat_sock.bind((CLIENT_NAT_IP, state.client_nat_port))
    client_nat_sock.settimeout(0.25)

    # Host NAT (127.0.0.2:host_nat_port):
    # - From Host local (src_port == host_local_port): ENet replies back to Client local.
    # - From Client local (src_port != host_local_port): Client's ENet/punch traffic -> Host local
    #   ONLY allowed once Host has punched Client NAT (127.0.0.3:client_nat_port)!
    def host_loop() -> None:
        while state.running:
            try:
                data, addr = host_nat_sock.recvfrom(65535)
            except socket.timeout:
                continue
            except OSError:
                break
            src_port = addr[1]
            if src_port == state.host_local_port:
                with state.lock:
                    allowed = state.client_punched
                    cport = state.client_local_port
                    if allowed and cport > 0:
                        state.host_to_client_forwarded += 1
                if allowed and cport > 0:
                    host_nat_sock.sendto(data, ("127.0.0.1", cport))
            else:
                with state.lock:
                    if state.client_local_port == 0:
                        state.client_local_port = src_port
                    state.client_punched = True
                    allowed = state.host_punched
                    if allowed:
                        state.client_to_host_forwarded += 1
                    else:
                        state.dropped_before_punch += 1
                if allowed:
                    host_nat_sock.sendto(data, ("127.0.0.1", state.host_local_port))

    # Client NAT (127.0.0.3:client_nat_port):
    # - Receives Host's outbound hole-punch packets (src_port == host_local_port): opens Host pinhole!
    def client_loop() -> None:
        while state.running:
            try:
                data, addr = client_nat_sock.recvfrom(65535)
            except socket.timeout:
                continue
            except OSError:
                break
            src_port = addr[1]
            if src_port == state.host_local_port:
                with state.lock:
                    state.host_punched = True
                    allowed = state.client_punched
                    cport = state.client_local_port
                    if allowed and cport > 0:
                        state.host_to_client_forwarded += 1
                if allowed and cport > 0:
                    client_nat_sock.sendto(data, ("127.0.0.1", cport))

    t1 = threading.Thread(target=host_loop, daemon=True)
    t2 = threading.Thread(target=client_loop, daemon=True)
    t1.start()
    t2.start()
    while state.running:
        state.write_status()
        time.sleep(0.20)
    host_nat_sock.close()
    client_nat_sock.close()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--host-local-port", type=int, default=17777)
    parser.add_argument("--host-nat-port", type=int, default=19001)
    parser.add_argument("--client-nat-port", type=int, default=19002)
    parser.add_argument("--stun-port", type=int, default=13478)
    parser.add_argument("--sig-relay-port", type=int, default=18783)
    parser.add_argument("--host-sig-port", type=int, default=18781)
    parser.add_argument("--client-sig-port", type=int, default=18782)
    parser.add_argument("--status-file", type=str, default="")
    args = parser.parse_args()

    state = NatProxyState(
        args.host_local_port,
        args.host_nat_port,
        args.client_nat_port,
        args.stun_port,
        args.sig_relay_port,
        args.host_sig_port,
        args.client_sig_port,
        args.status_file,
    )

    t_stun = threading.Thread(target=run_stun_server, args=(state,), daemon=True)
    t_sig = threading.Thread(target=run_sig_relay, args=(state,), daemon=True)
    t_stun.start()
    t_sig.start()

    try:
        run_nat_pair(state)
    except KeyboardInterrupt:
        pass
    finally:
        state.running = False
        state.write_status()


if __name__ == "__main__":
    main()
