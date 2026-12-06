#!/usr/bin/env python3
import argparse
import json
import os
import pathlib
import signal
import time


def sample(pid: int):
    with pathlib.Path(f"/proc/{pid}/stat").open() as stream:
        fields = stream.read().split()
    with pathlib.Path(f"/proc/{pid}/status").open() as stream:
        status = stream.read().splitlines()
    clock_ticks = fields[13:15]
    rss_kb = next(
        int(line.split()[1]) for line in status if line.startswith("VmRSS:")
    )
    return int(clock_ticks[0]) + int(clock_ticks[1]), rss_kb


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pid", required=True, type=int)
    parser.add_argument("--output", required=True, type=pathlib.Path)
    parser.add_argument("--interval", default=0.2, type=float)
    args = parser.parse_args()
    running = True

    def stop(_signal_number, _frame):
        nonlocal running
        running = False

    signal.signal(signal.SIGTERM, stop)

    started = time.monotonic()
    initial_ticks, first_rss = sample(args.pid)
    cpu_ticks = 0
    max_rss_kb = first_rss
    samples = 1
    try:
        while running:
            time.sleep(args.interval)
            try:
                current_ticks, current_rss = sample(args.pid)
            except (FileNotFoundError, ProcessLookupError):
                break
            cpu_ticks = current_ticks - initial_ticks
            max_rss_kb = max(max_rss_kb, current_rss)
            samples += 1
    finally:
        elapsed = time.monotonic() - started
        clock_ticks = os.sysconf("SC_CLK_TCK")
        result = {
            "samples": samples,
            "elapsed_seconds": elapsed,
            "cpu_seconds": cpu_ticks / clock_ticks,
            "cpu_cores": (cpu_ticks / clock_ticks) / elapsed if elapsed else 0,
            "max_rss_kb": max_rss_kb,
        }
        args.output.write_text(json.dumps(result, indent=2) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
