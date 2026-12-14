"""Local UDP WAN impairment proxy for real ENet co-op testing.

Forwards UDP datagrams between a guest (or multiple guests) and an ENet host
while injecting real network-layer latency, jitter, Gilbert-Elliott burst packet
loss, and packet reordering before Godot/ENet ever sees the packets.

Example:
    python tools/udp_impairment_proxy.py --listen-port 0 --target-port 7777 \\
        --latency-ms 60 --jitter-ms 15 --loss-pct 3 --burst-enter-pct 2 --burst-exit-pct 35
"""
from __future__ import annotations

import argparse
import heapq
import random
import select
import signal
import socket
import sys
import time
from dataclasses import dataclass, field


@dataclass
class LinkProfile:
    latency_s: float = 0.0
    jitter_s: float = 0.0
    loss_prob: float = 0.0
    burst_enter_prob: float = 0.0
    burst_exit_prob: float = 0.4
    reorder_prob: float = 0.0
    reorder_extra_s: float = 0.035


@dataclass
class DirectionState:
    in_burst: bool = False
    sent: int = 0
    dropped: int = 0
    reordered: int = 0
    last_due: float = 0.0
    rng: random.Random = field(default_factory=lambda: random.Random(1))

    def should_drop(self, profile: LinkProfile) -> bool:
        if profile.burst_enter_prob > 0.0:
            if self.in_burst:
                if self.rng.random() < profile.burst_exit_prob:
                    self.in_burst = False
                else:
                    self.dropped += 1
                    return True
            elif self.rng.random() < profile.burst_enter_prob:
                self.in_burst = True
                self.dropped += 1
                return True
        if profile.loss_prob > 0.0 and self.rng.random() < profile.loss_prob:
            self.dropped += 1
            return True
        return False

    def schedule_due(self, now: float, profile: LinkProfile) -> float:
        jitter = self.rng.uniform(-profile.jitter_s, profile.jitter_s) if profile.jitter_s > 0.0 else 0.0
        delay = max(0.0, profile.latency_s + jitter)
        due = now + delay
        if profile.reorder_prob > 0.0 and self.rng.random() < profile.reorder_prob:
            due += profile.reorder_extra_s
            self.reordered += 1
        elif due < self.last_due:
            # Keep natural ordering unless explicit reorder triggered.
            due = self.last_due
        self.last_due = due
        self.sent += 1
        return due


def run_proxy(
    listen_host: str,
    listen_port: int,
    target_host: str,
    target_port: int,
    profile: LinkProfile,
    seed: int,
    duration_s: float,
    ready_file: str = "",
    stats_file: str = "",
) -> int:
    front = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    front.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    front.bind((listen_host, listen_port))
    front.setblocking(False)
    bound_port = front.getsockname()[1]

    target_addr = (target_host, target_port)
    # Per-client upstream socket so multiple guests keep distinct source ports at the host.
    client_to_back: dict[tuple[str, int], socket.socket] = {}
    back_to_client: dict[socket.socket, tuple[str, int]] = {}

    c2s = DirectionState(rng=random.Random(seed ^ 0x13579BDF))
    s2c = DirectionState(rng=random.Random(seed ^ 0x2468ACE0))

    # Min-heap of (due_time, seq, dst_socket, dst_addr, payload)
    queue: list[tuple[float, int, socket.socket, tuple[str, int], bytes]] = []
    seq = 0
    stop = False

    def _handle_stop(_signum, _frame):
        nonlocal stop
        stop = True

    signal.signal(signal.SIGINT, _handle_stop)
    signal.signal(signal.SIGTERM, _handle_stop)

    def _write_stats() -> None:
        if not stats_file:
            return
        try:
            with open(stats_file, "w", encoding="utf-8") as fh:
                fh.write(
                    f"c2s_sent={c2s.sent}\nc2s_drop={c2s.dropped}\nc2s_reorder={c2s.reordered}\n"
                    f"s2c_sent={s2c.sent}\ns2c_drop={s2c.dropped}\ns2c_reorder={s2c.reordered}\n"
                )
        except OSError:
            pass

    if ready_file:
        with open(ready_file, "w", encoding="utf-8") as fh:
            fh.write(f"port={bound_port}\n")
    print(f"PROXY_READY port={bound_port} target={target_host}:{target_port}", flush=True)
    deadline = (time.monotonic() + duration_s) if duration_s > 0.0 else 0.0
    next_stats = time.monotonic() + 0.25

    try:
        while not stop:
            now = time.monotonic()
            if deadline > 0.0 and now >= deadline:
                break
            if stats_file and now >= next_stats:
                _write_stats()
                next_stats = now + 0.25
            while queue and queue[0][0] <= now:
                _due, _seq, dst_sock, dst_addr, payload = heapq.heappop(queue)
                try:
                    dst_sock.sendto(payload, dst_addr)
                except OSError:
                    pass
            wait = 0.005
            if queue:
                wait = max(0.0, min(wait, queue[0][0] - time.monotonic()))
            sockets = [front, *back_to_client.keys()]
            try:
                readable, _, _ = select.select(sockets, [], [], wait)
            except (OSError, ValueError):
                break
            now = time.monotonic()
            for sock in readable:
                while True:
                    try:
                        data, addr = sock.recvfrom(65535)
                    except BlockingIOError:
                        break
                    except ConnectionResetError:
                        continue
                    except OSError:
                        break
                    if sock is front:
                        back = client_to_back.get(addr)
                        if back is None:
                            back = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                            back.bind((listen_host, 0))
                            back.setblocking(False)
                            client_to_back[addr] = back
                            back_to_client[back] = addr
                        if not c2s.should_drop(profile):
                            seq += 1
                            heapq.heappush(queue, (c2s.schedule_due(now, profile), seq, back, target_addr, data))
                    else:
                        client_addr = back_to_client.get(sock)
                        if client_addr is not None and not s2c.should_drop(profile):
                            seq += 1
                            heapq.heappush(queue, (s2c.schedule_due(now, profile), seq, front, client_addr, data))
    finally:
        _write_stats()
        for sock in back_to_client:
            try:
                sock.close()
            except OSError:
                pass
        try:
            front.close()
        except OSError:
            pass
    print(
        f"PROXY_STATS c2s_sent={c2s.sent} c2s_drop={c2s.dropped} c2s_reorder={c2s.reordered} "
        f"s2c_sent={s2c.sent} s2c_drop={s2c.dropped} s2c_reorder={s2c.reordered}",
        flush=True,
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--listen-host", default="127.0.0.1")
    parser.add_argument("--listen-port", type=int, default=0)
    parser.add_argument("--target-host", default="127.0.0.1")
    parser.add_argument("--target-port", type=int, required=True)
    parser.add_argument("--latency-ms", type=float, default=60.0, help="One-way latency in milliseconds")
    parser.add_argument("--jitter-ms", type=float, default=12.0, help="One-way jitter (+/- ms)")
    parser.add_argument("--loss-pct", type=float, default=0.0, help="Steady random packet loss percentage")
    parser.add_argument("--burst-enter-pct", type=float, default=0.0, help="Gilbert-Elliott burst entry %")
    parser.add_argument("--burst-exit-pct", type=float, default=40.0, help="Gilbert-Elliott burst exit %")
    parser.add_argument("--reorder-pct", type=float, default=0.0, help="Packet reorder percentage")
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--duration", type=float, default=0.0, help="Optional auto-exit duration in seconds")
    parser.add_argument("--ready-file", default="", help="Optional path written once UDP socket is bound")
    parser.add_argument("--stats-file", default="", help="Optional path periodically updated with proxy counters")
    args = parser.parse_args()
    profile = LinkProfile(
        latency_s=max(0.0, args.latency_ms) / 1000.0,
        jitter_s=max(0.0, args.jitter_ms) / 1000.0,
        loss_prob=max(0.0, min(100.0, args.loss_pct)) / 100.0,
        burst_enter_prob=max(0.0, min(100.0, args.burst_enter_pct)) / 100.0,
        burst_exit_prob=max(0.01, min(100.0, args.burst_exit_pct)) / 100.0,
        reorder_prob=max(0.0, min(100.0, args.reorder_pct)) / 100.0,
    )
    return run_proxy(
        args.listen_host,
        args.listen_port,
        args.target_host,
        args.target_port,
        profile,
        args.seed,
        args.duration,
        args.ready_file,
        args.stats_file,
    )


if __name__ == "__main__":
    raise SystemExit(main())
