"""Fail before a macOS CI runner can start a Homebrew source build."""
import argparse
import os
import re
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
    # Let Homebrew select compatible bottles. A missing bottle can yield a source path or no path.
    paths = subprocess.check_output(["brew", "--cache", "--force-bottle", *formulae], text=True).splitlines()
    if len(paths) != len(formulae) or not all(re.search(r"\.bottle(?:\.\d+)?\.tar\.gz$", p) for p in paths):
        message = f"No compatible bottle for {args.formula} or one of its dependencies"
        if args.optional:
            print(message + "; omitting optional tool")
            return
        raise SystemExit(message)
    # --force-bottle applies only to named formulae, not implicit dependencies.
    subprocess.run(["brew", "install", "--force-bottle", *formulae], check=True)


if __name__ == "__main__":
    main()
