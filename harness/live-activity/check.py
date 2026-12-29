import platform
from pathlib import Path
import subprocess
import tempfile

here = Path(__file__).resolve().parent
root = here.parents[1]
widget = (root / "extension/LiveActivity/LiveActivityWidget.swift").read_text()
shared = (root / "tweak/Sources/Shared/LiveActivity/LiveActivityShared.swift").read_text()


def section(source, start, end):
    first = source.index(start)
    return source[first:source.index(end, first)]


# Catalyst 17 lacks Live Activity registration. Compile the actual
# payload and view declarations together with the probe so private types stay private.
source = "\n".join([
    "import SwiftUI\nimport UIKit",
    section(shared, "struct SGLyricsAttributes:", "// The same activity").replace(": ActivityAttributes", ""),
    section(widget, "private let green", "@main"),
    section(widget, "private func coverImage", "private struct Badge"),
    section(widget, "private struct SmallView", "private func runningTimer"),
    section(widget, "private struct PlayingSymbol", "private struct QueueView"),
    (here / "check.swift").read_text(),
])
with tempfile.TemporaryDirectory() as work:
    probe = Path(work) / "Probe.swift"
    probe.write_text(source)
    exe = Path(work) / "check"
    sdk = Path(subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip())
    support = sdk / "System/iOSSupport"
    subprocess.run(["xcrun", "swiftc", "-sdk", sdk, "-F", support / "System/Library/Frameworks",
                    "-I", support / "usr/lib/swift", "-parse-as-library", "-target",
                    platform.machine() + "-apple-ios17.0-macabi", probe, "-o", exe], check=True)
    subprocess.run([exe], check=True)
