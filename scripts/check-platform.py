"""Check settings portability and shared diagnostics without changing the build or CI gates."""
from pathlib import Path
import re
import runpy
import sys


rules = runpy.run_path(str(Path(__file__).with_name("check-repo-rules.py")))
CONSTANT = re.compile(r'(?:#\s*define\s+(\w+)\s+|NSString\s*\*\s*const\s+(\w+)\s*=\s*)@"([^"]*)"')
COLLECTION = re.compile(r'\b(?:arrayForKey|dictionaryForKey|stringArrayForKey):\s*(\w+|@"[^"]*")\]'
                        r'|\b(?:SGArray|SGKeptFor|SGKeepFor)\((\w+|@"[^"]*")')
TESTED = re.compile(r'\b(?P<var>\w+)\s*=[^;\n]*\bobjectForKey:(\w+|@"[^"]*")\];'
                    r'(?:[^\n]*\n){0,3}?[^\n]*\[(?P=var) isKindOfClass:NS(?:Mutable)?(?:Array|Dictionary)\.class')
LOG = re.compile(r'\b(?:SGLog(?:Long)?|artworkLog)\s*\(')
TAG = re.compile(r'\.(?:trackTitle|artistName|albumTitle)\b|\b(?:query|asked)\.(?:title|artist|album)\b'
                 r'|[,:?]\s*(?:title,\s*(?:artist|lead)|artist,\s*album|album,\s*artist)\s*[,)]')
ERROR = re.compile(r'\bNSError\s*\*\s*(?:__\w+\s+)?(\w+)')


def constants(text):
    return {a or b: key for a, b, key in CONSTANT.findall(text)}


def keys(text, names):
    for literal, name in re.findall(r'@"([^"]*)"|\b(\w+)\b', text):
        if name in names:
            yield names[name]
        elif literal.startswith("spotifyglass."):
            yield literal


def settings(sources, names):
    backup = sources[Path("App/About/Backup.m")]
    prefs = sources[Path("Core/SGPrefs.m")]
    local = backup[backup.index("static BOOL isSetting("):backup.index("static NSDictionary *storedDefaults(")]
    prefixes = tuple(keys(local[local.index("for (NSString *local in"):], names))
    private = prefs[prefs.index("SGPrivatePreferenceKeys(void)"):prefs.index("BOOL SGPrivatePreferenceKey(")]
    portable = backup[backup.index("static Class settingClass("):backup.index("static NSDictionary *fromSpotiExport(")]
    listed = set(keys(private + local + portable, names))
    for entry in re.findall(r'"([^"]+)"', portable):
        listed.update("spotifyglass." + item for item in entry.split())
    seen = set()
    for path, text in sources.items():
        here = names | constants(text)
        for match in [*COLLECTION.finditer(text), *TESTED.finditer(text)]:
            name = next(group for group in reversed(match.groups()) if group)
            key = name[2:-1] if name.startswith('@"') else here.get(name, "")
            if key.startswith("spotifyglass.") and key not in seen:
                seen.add(key)
                if key not in listed and not key.startswith(prefixes):
                    yield path, text.count("\n", 0, match.start()) + 1, f"declare {key} portable or install-local in Backup.m"
    if not seen:
        yield Path("App/About/Backup.m"), 1, "no collection preferences found"


def diagnostics(path, text):
    code = rules["mask"](text)
    for match in LOG.finditer(code):
        end = rules["closing"](code, match.end() - 1)
        call = code[match.end():end + 1]
        line = code.count("\n", 0, match.start()) + 1
        before = code[code.rfind("\n}", 0, match.start()) + 1:match.start()]
        errors = ERROR.findall(before)
        if (re.search(r'\.(?:localizedDescription|localizedFailureReason|userInfo)\b', call)
                or any(re.search(rf'[,:?]\s*{name}\s*[,):]', call) for name in errors)):
            yield path, line, "log SGErrorCode(error), not an error or its message"
        if path.parts[:1] == ("Shared",) and path.parts[1] in {"Fonts", "AudioEffects", "LocalFiles", "Lossless"}:
            if re.search(r'\.(?:lastPathComponent|absoluteString|path)\b', call):
                yield path, line, "do not log a file path"
        if path.parent.as_posix() in {"Native/Navbar", "Redesigned/Navbar", "Shared/Navigation"}:
            if re.search(r'\b(?:uri|url|absoluteString)\b', call, re.I):
                yield path, line, "log the tab route or dispatcher status, not a navigation link"
        for safe in reversed(list(re.finditer(r'\bSG(?:Track|Lyrics)?LogName\s*\(', call))):
            call = call[:safe.start()] + "0" + call[rules["closing"](call, safe.end() - 1) + 1:]
        if TAG.search(call):
            yield path, line, "log song metadata through SGLogName"


def main():
    root = Path(__file__).resolve().parents[1] / rules["SOURCES"]
    sources = {path.relative_to(root): rules["mask"](path.read_text(), keep_strings=True)
               for path in sorted(root.rglob("*")) if path.suffix in {".m", ".x", ".h", ".inc"}}
    names = {key: value for path, text in sources.items() if path.suffix == ".h"
             for key, value in constants(text).items()}
    issues = list(settings(sources, names))
    for path, text in sources.items():
        if path.parts[0] != "Diagnostics" and LOG.search(text):
            issues.extend(diagnostics(path, text))
    for path, line, issue in issues:
        print(f"{path}:{line}: {issue}", file=sys.stderr)
    return bool(issues)


if __name__ == "__main__":
    sys.exit(main())
