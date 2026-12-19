#!/bin/sh
set -eu
exec python3 -B - "$@" <<'PY'
import fcntl
from contextlib import closing, suppress
import os
from pathlib import Path
import select
import signal
import subprocess
import sys
import tempfile
import time
import uuid

app, verdict, *options = sys.argv[1:]
app_args = []
if "--args" in options:
    split = options.index("--args")
    options, app_args = options[:split], options[split + 1:]
timeout = int(os.environ.get("HARNESS_CATALYST_TIMEOUT", "180"))
if timeout <= 0:
    sys.exit("HARNESS_CATALYST_TIMEOUT must be positive (seconds)")


def instance():
    result = subprocess.run(["pgrep", "-f", token + "$"], capture_output=True, text=True)
    if result.returncode == 1:
        return None
    result.check_returncode()
    return int(result.stdout)


def cancel(signum, frame):
    for sig in signals:
        signal.signal(sig, signal.SIG_IGN)
    raise SystemExit(128 + signum)


signals = (signal.SIGHUP, signal.SIGINT, signal.SIGTERM)
for sig in signals:
    signal.signal(sig, cancel)
token = "retrine-launch-" + uuid.uuid4().hex
with tempfile.TemporaryDirectory(prefix="retrine-launch-") as tmp:
    gate, out, err = (Path(tmp) / name for name in ("gate", "out", "err"))
    out.touch()
    err.touch()
    with gate.open("xb") as lock, closing(select.kqueue()) as queue:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for key in ("TMPDIR", "CFFIXED_USER_HOME"):
            if key in os.environ:
                options.extend(["--env", key + "=" + os.environ[key]])
        deadline = time.monotonic() + timeout
        watching = finished = False
        try:
            # Launch Services supplies the UIKit app identity. open -W loses the app exit status.
            subprocess.run(["open", "-n", "-F", *options, "--env", f"RETRINE_LAUNCH_GATE={gate}",
                            "--stdout", out, "--stderr", err, app, "--args", *app_args, token],
                           timeout=timeout, check=True)
            pid = instance()
            if pid is None:
                sys.exit(f"FAIL: {app} exited before its status could be observed")
            # Darwin sys/event.h NOTE_EXITSTATUS, not exposed by Python.
            event = select.kevent(pid, filter=select.KQ_FILTER_PROC,
                                  flags=select.KQ_EV_ADD | select.KQ_EV_ONESHOT,
                                  fflags=select.KQ_NOTE_EXIT | 0x04000000)
            queue.control([event], 0)
            watching = True
            lock.write(b"1")
            lock.close()
            remaining = deadline - time.monotonic()
            events = queue.control([], 1, remaining) if remaining > 0 else []
            if not events:
                raise TimeoutError
            finished = True
            status = os.waitstatus_to_exitcode(events[0].data)
            if status:
                sys.exit(f"FAIL: {app} exited with status {status}")
        except (TimeoutError, subprocess.TimeoutExpired):
            sys.exit(f"FAIL: {app} timed out after {timeout}s")
        except (OSError, subprocess.CalledProcessError) as error:
            sys.exit(f"FAIL: {app}: {error}")
        finally:
            for sig in signals:
                signal.signal(sig, signal.SIG_IGN)
            try:
                if not finished:
                    current = instance()
                    if current is not None:
                        with suppress(ProcessLookupError):
                            os.kill(current, signal.SIGTERM if watching else signal.SIGKILL)
                            # Leave time for cleanup inside the planner's two-second grace period.
                            if watching and not queue.control([], 1, 1) and instance() == current:
                                os.kill(current, signal.SIGKILL)
                                queue.control([], 1, 0.5)
            finally:
                sys.stderr.buffer.write(err.read_bytes())
                sys.stdout.buffer.write(out.read_bytes())
        if subprocess.run(["grep", "-xq", verdict, out]).returncode:
            sys.exit(f"FAIL: {app} did not report success: {verdict}")
PY
