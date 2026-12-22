import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch


class RelayPorts(unittest.TestCase):
    def relay(self, **env):
        with patch.dict(os.environ, env, clear=True):
            tunnel = runpy.run_path(str(Path(__file__).with_name("phone.py")))["ensure_tunnel"]
        with patch("socket.create_connection", side_effect=[OSError(), unittest.mock.MagicMock()]), \
             patch("shutil.which", return_value="/bin/iproxy"), patch("subprocess.Popen") as spawn, \
             patch("subprocess.check_output", side_effect=["42", "iproxy -u ALPHA 8185:8085"]):
            tunnel()
        return spawn.call_args.args[0]

    def test_unqualified_explicit_device_port(self):
        self.assertEqual(self.relay(PHONE_PORT="8185", PHONE_DEVICE_PORT="8285"), ["iproxy", "8185:8285"])

    def test_simulator_ports(self):
        self.assertEqual(self.relay(PHONE_PORT="8086"), ["iproxy", "8086:8086"])
        self.assertEqual(self.relay(PHONE_PORT="8095", PHONE_DEVICE_PORT="  "), ["iproxy", "8095:8095"])

    def test_qualified_default_device_port(self):
        self.assertEqual(self.relay(PHONE_PORT="8185", PHONE_UDID="ALPHA"),
                         ["iproxy", "-s", "127.0.0.1", "-l", "-u", "ALPHA", "8185:8085"])
