import io
from pathlib import Path
import runpy
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch


class SimulatorLaunch(unittest.TestCase):
    def launch(self, *, live=False, timeout=False):
        main = runpy.run_path(str(Path(__file__).resolve().parents[1] / "harness/sim-launch.py"))["main"]
        stdout = io.TextIOWrapper(io.BytesIO())
        stderr = io.TextIOWrapper(io.BytesIO())
        select = Mock(KQ_EV_ADD=1, KQ_EV_ONESHOT=2, KQ_EV_CLEAR=4, KQ_NOTE_EXIT=8)
        events = [None]
        if live:
            events.append([SimpleNamespace(filter=select.KQ_FILTER_VNODE)])
        events.append([] if timeout else [SimpleNamespace(filter=select.KQ_FILTER_PROC, data=7 << 8)])
        select.kqueue.return_value.control.side_effect = events
        files = {}

        def simctl(command, **kwargs):
            if command[2] == "launch":
                for arg in command:
                    if arg.startswith(("--stdout=", "--stderr=")):
                        name, path = arg.split("=", 1)
                        files[name] = Path(path)
                        files[name].write_bytes(name.encode())
                return SimpleNamespace(returncode=0, stdout="app: 123")
            self.assertEqual(command[2], "terminate")
            if live:
                self.assertEqual(stdout.buffer.getvalue(), b"--stdout")
            for path in files.values():
                with path.open("ab") as stream:
                    stream.write(b" tail")

        argv = ["sim-launch", "--timeout", "5", *(["--live"] if live else []), "device", "app"]
        with tempfile.TemporaryDirectory() as tmp, \
             patch.dict(main.__globals__, select=select, time=Mock(monotonic=Mock(return_value=0))), \
             patch("signal.signal"), patch("os.kill"), patch("subprocess.check_output", return_value=tmp), \
             patch("subprocess.run", side_effect=simctl), patch("sys.argv", argv), \
             patch("sys.stdout", stdout), patch("sys.stderr", stderr):
            status = main()
            stderr.flush()
            return status, stdout.buffer.getvalue(), stderr.buffer.getvalue()

    def test_timeout_drains_after_termination(self):
        for live in (False, True):
            with self.subTest(live=live):
                status, out, err = self.launch(live=live, timeout=True)
                self.assertEqual(status, 124)
                self.assertEqual(out, b"--stdout tail")
                self.assertEqual(err, b"--stderr tailapp timed out after 5s; requested termination\n")

    def test_normal_exit(self):
        self.assertEqual(self.launch(), (7, b"--stdout", b"--stderr"))
