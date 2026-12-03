#!/usr/bin/env python3
import argparse
import os
import re
import selectors
import shutil
import subprocess
import sys
import time
from pathlib import Path


PASSWORD = b"KoinosSmoke42!"


def wait_for(process, selector, output, pattern, timeout, offset=0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise RuntimeError(f"QEMU exited with status {process.returncode}")

        events = selector.select(min(0.5, deadline - time.monotonic()))
        for key, _ in events:
            chunk = os.read(key.fd, 4096)
            if not chunk:
                raise RuntimeError("QEMU serial output closed")
            output.extend(chunk)
            if pattern.search(output[offset:]):
                return

    raise TimeoutError(f"Timed out waiting for serial output matching {pattern.pattern!r}")


def send_line(process, text):
    process.stdin.write(text + b"\n")
    process.stdin.flush()


def main():
    parser = argparse.ArgumentParser(description="Boot and log in to the Koinos image under QEMU")
    parser.add_argument("image", type=Path)
    parser.add_argument("kernel", type=Path)
    parser.add_argument("--timeout", type=int, default=180)
    args = parser.parse_args()

    qemu = shutil.which("qemu-system-riscv64")
    if not qemu:
        parser.error("qemu-system-riscv64 is required")
    if not args.image.is_file() or not args.kernel.is_file():
        parser.error("the disk image and kernel must both exist")

    command = [
        qemu,
        "-machine", "virt",
        "-cpu", "rv64",
        "-m", "2G",
        "-smp", "2",
        "-drive", f"file={args.image.resolve()},format=raw,if=none,id=rootdisk",
        "-device", "virtio-blk-device,drive=rootdisk",
        "-kernel", str(args.kernel.resolve()),
        "-append", "console=ttyS0,115200 earlycon root=/dev/vda2 rw rootwait",
        "-device", "virtio-rng-device",
        "-display", "none",
        "-monitor", "none",
        "-serial", "stdio",
        "-no-reboot",
    ]

    output = bytearray()
    process = subprocess.Popen(
        command,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        bufsize=0,
    )
    selector = selectors.DefaultSelector()
    selector.register(process.stdout, selectors.EVENT_READ)

    try:
        wait_for(process, selector, output, re.compile(rb"New password:"), args.timeout)
        send_line(process, PASSWORD)
        wait_for(process, selector, output, re.compile(rb"Retype new password:"), 30)
        send_line(process, PASSWORD)
        wait_for(process, selector, output, re.compile(rb"login:"), args.timeout)

        send_line(process, b"root")
        wait_for(process, selector, output, re.compile(rb"Password:"), 30)
        send_line(process, PASSWORD)
        time.sleep(1)

        marker_start = len(output)
        send_line(process, b"id -u")
        wait_for(
            process,
            selector,
            output,
            re.compile(rb"(?:^|\r?\n)0\r?\n"),
            30,
            offset=marker_start,
        )

        print("QEMU first-boot password setup and root console login passed")
        return 0
    except (OSError, RuntimeError, TimeoutError) as error:
        print(f"QEMU login smoke test failed: {error}", file=sys.stderr)
        print(output[-12000:].decode(errors="replace"), file=sys.stderr)
        return 1
    finally:
        selector.close()
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()


if __name__ == "__main__":
    raise SystemExit(main())
