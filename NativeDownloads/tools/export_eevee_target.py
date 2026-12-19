#!/usr/bin/env python3
"""Export a Retrine Pixie target into EeveeSpotifyReincarnated's format.

Retrine's targets/spotify-*.json and Eevee's are cousins: the site data
(native addresses/originals, trace points, export points/windows) is
identical in shape, but Retrine moved the shared runtime layout into
targets/runtime-*.json and added admission/provenance/primary/shared_uuid,
while Eevee's loader expects source groups, packaging lanes and
native.manager_setter_slot in the target itself. This converter rebuilds
an Eevee-shaped target from a Retrine one plus an Eevee template target
from the recipient's own tree (its groups/source lists must match that
tree), and emits the separate caves_<version>.json Eevee's port tooling
uses. The result is meant to be dropped into Eevee's NativeDownloads/
(targets/spotify-<version>.json, tools/port/caves_<version>.json) and
selected with PIXIE_TARGET=targets/spotify-<version>.json.

Caveats, printed on every run: manager_setter_slot is copied from the
template (verified 69 for Spotify 9.2.6 against Retrine's vtable, but the
converter cannot derive it), a 0x0 render_callback stays 0x0, and Eevee's
generate_target.py needs Retrine's owner_descriptor_offset support for
9.2.6's rewritten layout1 window or header generation raises there.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

# Template-owned keys: source ownership and packaging lanes that must match
# the recipient tree exactly, copied verbatim from the template target.
TEMPLATE_KEYS = {
    "eevee_version", "groups", "companion_sources", "swift_sources",
    "audio_export", "supported_packaging", "unsupported_packaging",
}


def convert(retrine: dict, template: dict) -> dict:
    version = retrine["spotify_version"]
    out = {}
    for key in template:
        if key in TEMPLATE_KEYS:
            out[key] = template[key]
        elif key == "id":
            out[key] = f"eevee-spotify-{version}-pixie-{retrine['pixie_version']}"
        elif key in retrine:
            out[key] = retrine[key]
        else:
            out[key] = template[key]

    native = dict(retrine["native"])
    native.pop("provider_context_register", None)
    native["manager_setter_slot"] = template["native"]["manager_setter_slot"]
    out["native"] = native

    # Reorder native to the template's key order for a readable diff.
    out["native"] = {key: native[key] for key in template["native"] if key in native}

    # Export in template order; synthesize Eevee's provenance comment from
    # Retrine's scope text, and keep any Retrine-only export keys (such as
    # owner_descriptor_offset, needed by a patched generate_target.py) last.
    export = {}
    for key in template.get("export", {}):
        if key == "comment":
            export[key] = (retrine.get("provenance", {}).get("scope")
                           or template["export"][key])
        elif key in retrine.get("export", {}):
            export[key] = retrine["export"][key]
        else:
            export[key] = template["export"][key]
    for key, value in retrine.get("export", {}).items():
        export.setdefault(key, value)
    out["export"] = export
    return out


def caves(retrine: dict) -> dict:
    return {
        "trace": {point["name"]: point["cave"] for point in retrine["trace_points"]},
        "points": {name: point["cave"] for name, point in retrine["export"]["points"].items()},
        "setter_cave": retrine["native"]["setter_cave"],
        "selector_cave": retrine["native"]["selector_cave"],
        "cave_base": retrine["export"]["cave_base"],
    }


def keyset(obj, prefix=""):
    out = set()
    if isinstance(obj, dict):
        for key, value in obj.items():
            out.add(prefix + key)
            out |= keyset(value, prefix + key + ".")
    elif isinstance(obj, list) and obj and isinstance(obj[0], dict):
        out |= keyset(obj[0], prefix + "[].")
    return out


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", type=Path, required=True,
                        help="Retrine target JSON, e.g. targets/spotify-9.2.6.json")
    parser.add_argument("--template", type=Path, required=True,
                        help="Eevee-format target from the recipient tree, e.g. their spotify-9.2.2.json")
    parser.add_argument("--out-dir", type=Path, required=True)
    args = parser.parse_args(argv)

    retrine = json.loads(args.target.read_text())
    template = json.loads(args.template.read_text())
    out = convert(retrine, template)

    problems = []
    if set(out) != set(template):
        problems.append(f"top-level keys differ: extra={sorted(set(out) - set(template))} "
                        f"missing={sorted(set(template) - set(out))}")
    if set(out["native"]) != set(template["native"]):
        problems.append(f"native keys differ: extra={sorted(set(out['native']) - set(template['native']))} "
                        f"missing={sorted(set(template['native']) - set(out['native']))}")
    # Newer upstream targets carry additional windows that the older Eevee
    # template does not have (9.2.6's descriptor load was outlined into a
    # helper). Keep them: their side's generate_target.py needs them.
    allowed_extra = ({"export.owner_descriptor_offset",
                      "export.windows.layout_entry", "export.windows.layout_entry.address",
                      "export.windows.layout_entry.bytes",
                      "export.windows.layout_helper", "export.windows.layout_helper.address",
                      "export.windows.layout_helper.bytes"} & keyset(out))
    diff = (keyset(out) ^ keyset(template)) - allowed_extra
    if diff:
        problems.append(f"nested key diff: {sorted(diff)[:10]}")
    if problems:
        for problem in problems:
            print(f"error: {problem}", file=sys.stderr)
        return 1

    version = retrine["spotify_version"]
    args.out_dir.mkdir(parents=True, exist_ok=True)
    target_path = args.out_dir / f"spotify-{version}.json"
    caves_path = args.out_dir / f"caves_{version}.json"
    target_path.write_text(json.dumps(out, indent=2) + "\n")
    caves_path.write_text(json.dumps(caves(retrine), indent=2) + "\n")
    print(f"Wrote {target_path}")
    print(f"Wrote {caves_path}")
    print("Notes for the Eevee side:")
    print(f"  select with PIXIE_TARGET=targets/spotify-{version}.json")
    print(f"  manager_setter_slot copied from the template ({out['native']['manager_setter_slot']}); "
          "confirm it is still the setter's slot in this build's vtable")
    if retrine["native"].get("render_callback") == "0x0":
        print("  render_callback is 0x0 (diagnostics gate stays closed)")
    if "owner_descriptor_offset" in retrine.get("export", {}):
        print(f"  export.owner_descriptor_offset={retrine['export']['owner_descriptor_offset']}: "
              "Eevee's generate_target.py needs the same explicit-descriptor support "
              "or layout1 header generation raises on this build")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
