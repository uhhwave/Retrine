"""Lease a planner device, or boot and own a disposable simulator when standalone."""
import argparse
from contextlib import ExitStack, contextmanager
import json
import os
import signal
import socket
import subprocess


def simctl(*args, timeout=None):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()


def iphone_profile(inventory, minimum="17.0"):
    phones = {t["identifier"] for t in inventory["devicetypes"] if t["productFamily"] == "iPhone"}
    candidates = [(tuple(map(int, r["version"].split("."))), r)
                  for r in inventory["runtimes"] if r["isAvailable"] and r["platform"] == "iOS"]
    for version, runtime in sorted(candidates, key=lambda pair: pair[0], reverse=True):
        if version < tuple(map(int, minimum.split("."))):
            break
        for device in runtime["supportedDeviceTypes"]:
            if device["identifier"] in phones:
                return device["identifier"], runtime["identifier"]
    raise RuntimeError(f"An available iOS {minimum} or newer runtime with a supported iPhone device type is required")


def pooled_device(pool, action, device, runtime, timeout, install):
    if action == "clone":
        inventory = json.loads(simctl("list", "devices", "available", "-j"))
        device, version = next((d["deviceTypeIdentifier"], version)
                               for version, group in inventory["devices"].items()
                               for d in group if d["udid"] == device)
    elif runtime:
        version, = runtime
    else:
        inventory = json.loads(simctl("list", "runtimes", "available", "-j"))
        version = max((r for r in inventory["runtimes"] if r["platform"] == "iOS"),
                      key=lambda r: tuple(map(int, r["version"].split("."))))["identifier"]
    with socket.socket(socket.AF_UNIX) as client:
        client.connect(pool)
        client.sendall(json.dumps([device, version, install.name if install else None]).encode())
        client.shutdown(socket.SHUT_WR)
        with client.makefile("rb") as response:
            udid, fresh, retained = json.load(response)
    if fresh:
        simctl("bootstatus", udid, "-b", timeout=timeout)
    if install and not retained:
        simctl("install", udid, install)
    if retained:
        print("reusing installed", install.name, flush=True)
    return udid


@contextmanager
def simulator(action, name, device=None, *runtime, timeout=None, handoff=False, install=None, minimum="17.0"):
    if device is None:
        if action != "create":
            raise ValueError("clone requires a source simulator")
        device, version = iphone_profile(json.loads(simctl("list", "-j")), minimum)
        runtime = (version,)
    pool = os.environ.get("HARNESS_SIM_POOL")
    if pool:
        yield pooled_device(pool, action, device, runtime, timeout, install)
        return

    pending = None
    interruptible = False

    def interrupt(signum, frame):
        nonlocal pending
        pending = signum
        if interruptible:
            raise SystemExit(128 + signum)

    with ExitStack() as handlers:
        for sig in (signal.SIGTERM, signal.SIGINT):
            handlers.callback(signal.signal, sig, signal.signal(sig, interrupt))
        # Finish creation even on a group signal: only its result identifies the owned device.
        profile = ("clone", device, name) if action == "clone" else ("create", name, device, *runtime)
        udid = subprocess.check_output(["xcrun", "simctl", *profile], text=True, start_new_session=True).strip()
        transferred = False
        try:
            interruptible = True
            if pending:
                raise SystemExit(128 + pending)
            simctl("bootstatus", udid, "-b", timeout=timeout)
            if install:
                simctl("install", udid, install)
            yield udid
            transferred = handoff
        finally:
            interruptible = False
            if not transferred:
                subprocess.run(["xcrun", "simctl", "delete", udid], check=True, start_new_session=True)
        if pending:
            raise SystemExit(128 + pending)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timeout", type=int)
    parser.add_argument("--minimum", default="17.0")
    parser.add_argument("action", choices=("create", "clone", "release"))
    parser.add_argument("name")
    parser.add_argument("profile", nargs="*")
    args = parser.parse_args()
    if args.action == "release":
        if not os.environ.get("HARNESS_SIM_POOL"):
            simctl("delete", args.name)
    else:
        with simulator(args.action, args.name, *args.profile, timeout=args.timeout, handoff=True, minimum=args.minimum) as udid:
            print(udid, flush=True)
