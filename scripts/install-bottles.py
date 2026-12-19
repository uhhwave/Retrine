"""Fail before a macOS CI runner can start a Homebrew source build."""
import argparse
import json
import os
import platform
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("formula")
    parser.add_argument("--optional", action="store_true")
    args = parser.parse_args()
    os.environ.update(HOMEBREW_NO_AUTO_UPDATE="1", HOMEBREW_NO_INSTALL_CLEANUP="1",
                      HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK="1")
    deps = subprocess.check_output(["brew", "deps", "--topological", args.formula], text=True).splitlines()
    formulae = deps + [args.formula]
    metadata = subprocess.check_output(["brew", "info", "--json=v2", *formulae])
    tag = ("arm64_" if platform.machine() == "arm64" else "") + "tahoe"
    for item in json.loads(metadata)["formulae"]:
        bottles = item.get("bottle", {}).get("stable", {}).get("files", {})
        if not {tag, "all"}.intersection(bottles):
            message = f"No {tag} bottle for {item['name']} (needed by {args.formula})"
            if args.optional:
                print(message + "; omitting optional tool")
                return
            raise SystemExit(message)
    # --force-bottle applies only to named formulae, not implicit dependencies.
    subprocess.run(["brew", "install", "--force-bottle", *formulae], check=True)


if __name__ == "__main__":
    main()
