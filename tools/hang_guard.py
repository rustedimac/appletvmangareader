#!/usr/bin/env python3
"""Stop a test run that has hung.

    python3 tools/hang_guard.py [--quiet-min N] -- <command...>

Runs the command and passes its output (stdout and stderr together) through
unchanged. If the command prints nothing for N minutes (default 15, or
$CI_HANG_MIN), it counts as hung: the guard sends SIGINT to the command so
xcodebuild can still write its result bundle, then SIGTERM
after 60 s and SIGKILL after 30 s more, prints a GitHub "::error::" line
naming the last line it saw, and exits 124.

Why: a stuck UI test used to hold a runner until the job's 180-minute
timeout, with no log (docs/CI.md, "Hang reaper"). No test is expected to go
quiet for anywhere near 15 minutes: xcodebuild prints a "Test Case" line for
every test it starts and finishes.

    python3 tools/hang_guard.py self-test

checks the guard on Linux (CI's UI lint job runs it).
"""
import os
import select
import signal
import subprocess
import sys
import time

HUNG = 124


def run(cmd, quiet_s, out=None, grace=(60, 30)):
    out = out or sys.stdout.buffer
    # Same process group as the guard, so cancelling the job still stops
    # the command (a separate session would outlive the runner's cleanup).
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    fd = p.stdout.fileno()
    last = time.monotonic()
    last_line = b""
    pending = b""
    while True:
        ready, _, _ = select.select([fd], [], [], 5)
        if ready:
            chunk = os.read(fd, 65536)
            if not chunk:
                break
            out.write(chunk)
            out.flush()
            last = time.monotonic()
            pending += chunk
            if b"\n" in pending:
                lines = [l for l in pending.split(b"\n")[:-1] if l.strip()]
                if lines:
                    last_line = lines[-1]
                pending = pending.rsplit(b"\n", 1)[1]
        elif time.monotonic() - last >= quiet_s:
            mins = quiet_s / 60
            seen = (pending.strip() or last_line).decode("utf-8", "replace")[:200]
            msg = (f"::error::hung: no output for {mins:g} min, so the test run was stopped. "
                   f"Last line: {seen or '(none)'}\n")
            out.write(msg.encode())
            out.flush()
            for sig, wait in ((signal.SIGINT, grace[0]), (signal.SIGTERM, grace[1]), (signal.SIGKILL, 10)):
                try:
                    p.send_signal(sig)
                except ProcessLookupError:
                    break
                try:
                    p.wait(wait)
                    break
                except subprocess.TimeoutExpired:
                    continue
            # Pass on whatever it printed while stopping (the result bundle path).
            try:
                while True:
                    r, _, _ = select.select([fd], [], [], 1)
                    if not r:
                        break
                    chunk = os.read(fd, 65536)
                    if not chunk:
                        break
                    out.write(chunk)
                out.flush()
            except OSError:
                pass
            return HUNG
        if p.poll() is not None and not ready:
            break
    return p.wait()


def self_test():
    import io

    class Sink(io.BytesIO):
        def flush(self):
            pass

    py = sys.executable
    cases = [
        # (name, command, quiet seconds, expected exit, text expected in output)
        ("passes through and exits 0", [py, "-c", "print('Test Case a passed')"], 2, 0, b"Test Case a passed"),
        ("keeps the command's exit code", [py, "-c", "import sys; print('x'); sys.exit(65)"], 2, 65, b"x"),
        ("steady output is not a hang", [py, "-u", "-c",
                                         "import time\nfor i in range(8): print(i); time.sleep(0.4)"], 2, 0, b"7"),
        ("silence is a hang", [py, "-u", "-c", "import time; print('Test Case b started'); time.sleep(60)"],
         1, HUNG, b"Last line: Test Case b started"),
        ("SIGINT-proof child is still stopped", [py, "-u", "-c",
                                                  "import signal, time\nsignal.signal(signal.SIGINT, signal.SIG_IGN)\n"
                                                  "print('stuck'); time.sleep(60)"], 1, HUNG, b"hung: no output"),
    ]
    bad = 0
    for name, cmd, quiet, want, text in cases:
        sink = Sink()
        t = time.monotonic()
        got = run(cmd, quiet, out=sink, grace=(1, 1))
        took = time.monotonic() - t
        if got != want or text not in sink.getvalue() or took > 30:
            bad += 1
            print(f"FAIL {name}: exit {got} (want {want}) in {took:.1f}s; output {sink.getvalue()[-200:]!r}")
    if bad:
        return 1
    print("hang guard self-test passed")
    return 0


def main(argv):
    if argv == ["self-test"]:
        return self_test()
    quiet_min = float(os.environ.get("CI_HANG_MIN") or 15)
    if argv[:1] == ["--quiet-min"] and len(argv) > 1:
        quiet_min = float(argv[1])
        argv = argv[2:]
    if argv[:1] == ["--"]:
        argv = argv[1:]
    if not argv:
        print(__doc__, file=sys.stderr)
        return 2
    return run(argv, quiet_min * 60)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
