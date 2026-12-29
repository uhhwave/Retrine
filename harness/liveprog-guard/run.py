#!/usr/bin/env python3
"""Build/run the real engine; negative mutations require explicit manual opt-in."""
import argparse
import pathlib
import platform
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
FX = ROOT / "tweak/Sources/Shared/AudioEffects"
VENDOR = ROOT / "vendor/audio"
HERE = pathlib.Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--mutations", action="store_true", help="run manual mutation proofs")
args = parser.parse_args()


def run(args, **kwargs):
    return subprocess.run([str(a) for a in args], check=True, **kwargs)


host = (FX / "AudioEffects.x").read_text()


def host_slice(start, end):
    for marker in (start, end):
        if host.count(marker) != 1:
            raise RuntimeError(f"AudioEffects.x: expected exactly one {marker!r}")
    first, last = host.index(start), host.index(end)
    if first >= last:
        raise RuntimeError(f"AudioEffects.x: expected {start!r} before {end!r}")
    return host[first:last]


queue = "#pragma mark - the queue: setting the effects"
errors = host_slice("#pragma mark - errors", queue)
constants = host_slice("static const double kApplyAfter", "enum { kScratchFrames")
config = host_slice(queue, "static dispatch_source_t sg_tendTimer;")
pending = host_slice("static os_unfair_lock sg_pendingLock", "#pragma mark - what the page shows")
route = host_slice("static void followRoute(void)", "%ctor {")


with tempfile.TemporaryDirectory(prefix="retrine-liveprog-guard-") as directory:
    out = pathlib.Path(directory)
    run(["make", "-s", "-C", VENDOR, "PLATFORM=mac", f"BUILD={out / 'vendor'}", "-j8"])
    flags = ["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-O2", "-g", "-Wall", "-Werror",
             "-target", f"{platform.machine()}-apple-macos13.0", "-I", ROOT / "tweak/Sources", "-I", FX]
    for include in ("libbs2b", "eel2-parser", "wdl/eel2"):
        flags += ["-isystem", VENDOR / include]
    objects = []
    for name in ("SGDSPFilters", "SGDSPConvolver", "SGDSPTone", "SGDSPDynamics",
                 "SGDSPCrossfeed", "SGDSPReverb", "SGDSPAmbient", "SGDSPLiveprog"):
        obj = out / f"{name}.o"
        run(flags + ["-c", FX / f"{name}.m", "-o", obj])
        objects.append(obj)
    source = (FX / "SGDSPEngine.m").read_text()
    (out / "AudioEffectsErrors.m").write_text(errors)
    (out / "AudioEffectsConfig.m").write_text(constants + config)
    (out / "AudioEffectsApply.m").write_text(pending)
    (out / "AudioEffectsRoute.m").write_text(route)
    flags += ["-I", out]
    localize = out / "SGLocalize.o"
    run(flags + ["-c", ROOT / "tweak/Sources/Core/SGLocalize.m", "-o", localize])
    objects.append(localize)

    def build(name, text):
        engine = out / f"{name}.m"
        engine.write_text(text)
        obj = out / f"{name}.o"
        run(flags + ["-Dmach_absolute_time=guard_clock", "-DSGDSPLiveprogRun=guard_run", "-DSGDSPLiveprogRunPair=guard_pair",
                     "-DSGDSPLiveprogCreate=guard_create", "-DSGDSPLiveprogFree=guard_free",
                     "-Ddispatch_semaphore_signal=guard_signal", "-Ddispatch_time=guard_deadline",
                     "-Ddispatch_semaphore_wait=guard_wait",
                     "-c", engine, "-o", obj])
        executable = out / name
        run(flags + [HERE / "main.m", obj] + objects +
            [out / "vendor/libsgaudio.a", "-framework", "Foundation",
             "-framework", "AudioToolbox", "-framework", "Accelerate", "-o", executable])
        return executable

    executable = build("guard", source)
    for case in ("thresholds", "normal", "heavy", "limits", "deadline", "abandonment", "messages", "quarantine", "adjacent"):
        run([executable, case], timeout=120)

    if not args.mutations:
        raise SystemExit(0)

    admission = "if ((atomic_load_explicit(&engine->numericalFaults, memory_order_relaxed) & (1u << slot)) ||"
    mutations = [
        ("consecutive", "engine->liveprogOverBudget >= kLiveprogConsecutiveBlocks",
         "engine->liveprogOverBudget > kLiveprogConsecutiveBlocks", "thresholds"),
        ("single", "nanos > durationNanos ||", "false ||", "thresholds"),
        ("bypass",
         "if (s == SlotLiveprog) {\n            if (engine->liveprogTailPending)",
         "if (false) {\n            if (engine->liveprogTailPending)", "thresholds"),
        ("normal", "nanos > durationNanos ||", "nanos > 0 ||", "normal"),
        ("reset", "atomic_exchange_explicit(&engine->liveprogTripped, false, memory_order_acq_rel)",
         "atomic_load_explicit(&engine->liveprogTripped, memory_order_acquire)", "thresholds"),
        ("deadline", "kLiveprogStartSeconds = 2", "kLiveprogStartSeconds = 4", "deadline"),
        ("preserve", "copyError(error, errorSize, kLiveprogStartError);\n            return false;",
         "install(engine, SlotLiveprog, NULL);\n"
         "            copyError(error, errorSize, kLiveprogStartError);\n            return false;", "deadline"),
        ("cleanup", "SGDSPLiveprogFree(job->result);", "(void)job->result;", "abandonment"),
        ("slow", "if (job->expired || job->slow) {", "if (job->expired) {", "limits"),
        ("quarantine", admission,
         "if (slot == SlotLiveprog) {\n"
         "        atomic_store(&sg_liveprogQuarantined, LiveprogOK);\n"
         "        atomic_store(&engine->liveprogTripped, false);\n    }\n    " + admission, "quarantine"),
        ("adjacent", admission,
         "if (slot == SlotLiveprog) engine->liveprogTailPending = false;\n    " + admission,
         "adjacent"),
    ]
    for name, old, new, case in mutations:
        if source.count(old) != 1:
            raise RuntimeError(f"mutation {name}: expected one live source match")
        mutant = build(name, source.replace(old, new))
        result = subprocess.run([str(mutant), case], text=True, capture_output=True, timeout=120)
        if result.returncode != 1 or "FAIL:" not in result.stderr:
            raise RuntimeError(f"mutation {name} was not caught: {result.returncode}\n"
                               f"{result.stdout}\n{result.stderr}")
        print(f"PASS mutation {name}: {result.stderr.strip()}", flush=True)

    old = " && !SGDSPFollowingPreset()"
    if pending.count(old) != 1:
        raise RuntimeError("route mutation: expected one live source match")
    (out / "AudioEffectsApply.m").write_text(pending.replace(old, ""))
    mutant = build("route", source)
    result = subprocess.run([str(mutant), "quarantine"], text=True, capture_output=True, timeout=15)
    if result.returncode != 1 or "FAIL:" not in result.stderr:
        raise RuntimeError(f"route mutation was not caught: {result.stdout}\n{result.stderr}")
    print(f"PASS mutation route: {result.stderr.strip()}", flush=True)
    (out / "AudioEffectsApply.m").write_text(pending)

    old = "if (reason) return"
    if errors.count(old) != 1:
        raise RuntimeError("message mutation: expected one live source match")
    (out / "AudioEffectsErrors.m").write_text(errors.replace(old, "if (false) return"))
    mutant = build("messages", source)
    result = subprocess.run([str(mutant), "messages"], text=True, capture_output=True, timeout=15)
    if result.returncode != 1 or "SGDSPError exposes the runaway message" not in result.stderr:
        raise RuntimeError(f"message mutation was not caught: {result.stdout}\n{result.stderr}")
    print(f"PASS mutation messages: {result.stderr.strip()}", flush=True)
