import json
import sys
import zipfile
from pathlib import Path

out = Path(sys.argv[1])
font = Path(sys.argv[2]).read_bytes()


def shader(identifier, images=(), **manifest):
    manifest["images"] = [{"file": file, "slot": slot} for slot, file in enumerate(images)]
    return json.dumps({"shader": {"id": identifier, "msl": "vertex x fragment y", "manifest": manifest}})


def pack(name, entries, method=zipfile.ZIP_DEFLATED):
    with zipfile.ZipFile(out / name, "w", method) as archive:
        for path, data in entries.items():
            archive.writestr(path, data)


pack("whole.zip", {
    "Kit/Player/a.json": shader("pack", ["café.webp", "grain.webp"], name="Pack one", params=[{"id": "gain"}]),
    "Kit/Player/pack/cafe\u0301.webp": b"image",
    "Kit/Player/pack/grain.webp": b"grain",
    "Kit/Lyrics/b.json": shader("pack", ["words.webp"], kind="lyrics"),
    "Kit/Lyrics/pack/words.webp": b"lyrics",
    "Kit/Lyrics/c.json": shader("pack-by-folder"),
    "Kit/TabBar/d.json": shader("pack-rail"),
    "Kit/LockScreen/e.json": json.dumps({"style": {"engine": 1, "id": "pack-card", "css": "b{}"}}),
    "Kit/Fonts/space-mono/SpaceMono-Regular.ttf": font,
    "Kit/Fonts/space-mono/OFL.txt": b"license",
    "Kit/Fonts/meta.json": "{}",
    "__MACOSX/Kit/Player/._a.json": b"ignored",
    "Kit/.ignore.json": b"ignored",
    "notes.json": '{"notes":true}',
})
pack("incomplete.zip", {
    "Player/a.json": shader("pack", ["café.webp", "grain.webp"], name="Incomplete"),
    "Player/pack/café.webp": b"replacement",
})
pack("stored.zip", {
    "Player/caf@.json": shader("pack", name="Updated"),
    "bad.json": "{",
    "damage.json": shader("corrupt"),
    "Player/too-large.json": bytes(8 * 1024 * 1024 + 1),
    "Player/broken.json": shader("missing", ["gone.png"]),
    "Player/badpic.json": shader("unsafe", ["../a.png"]),
    "Player/ok.json": shader("../id", ["pic.png"]),
    "Player/ok/pic.png": b"safe",
    "Player/also.json": shader("/"),
    "Player/repeat.json": shader("/"),
    "Player/x.json": shader(None),
    "Other/Player/x.json": shader(None),
    "Fonts/invalid.ttf": b"not a font",
    "Fonts/../danger.txt": b"bad",
    "../outside.json": shader("outside"),
    "/absolute.json": shader("absolute"),
    "Fonts/link/outside.txt": b"bad",
    "Fonts/ok/OFL.txt": b"still written",
}, zipfile.ZIP_STORED)
stored = out / "stored.zip"
stored.write_bytes(stored.read_bytes().replace(b"caf@.json", b"caf\x82.json").replace(b"corrupt", b"CORRUPT"))
pack("draft.zip", {"manifest.json": "{}", "shader.wgsl": "fn demo() {}", "extra.json": "{}"})
pack("many.zip", {f"Player/{i}.json": shader(f"many-{i}") for i in range(300)})
pack("heavy.zip", {f"{i}.json": bytes(8 << 20) for i in range(9)})
