from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import yaml


GITHUB = Path(__file__).resolve().parents[1] / ".github"
WORKFLOWS = GITHUB / "workflows"


def unpinned_git_urls(run):
    urls = re.findall(r"""git\+https://[^\s'"`;|&()]+""", run)
    return [url for url in urls if not re.search(r"@[0-9a-fA-F]{40}$", url)]


class WorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.release = yaml.safe_load((WORKFLOWS / "release.yml").read_text(encoding="utf-8"))
        cls.jobs = cls.release["jobs"]
        cls.watch = cls.jobs["runner-watchdog"]["steps"][0]
        cls.wait = int(cls.watch["env"]["RUNNER_WAIT_SECONDS"])
        cls.theos = yaml.safe_load((GITHUB / "actions/setup-theos/action.yml").read_text())

    def test_git_installs_reject_missing_and_branch_refs(self):
        for ref in ("", "@main"):
            with self.subTest(ref=ref):
                url = "git+https://example.org/tool.git" + ref
                self.assertEqual(unpinned_git_urls(f'pip install "{url}"'), [url])

    def test_workflow_and_composite_git_installs_pin_commits(self):
        for suffix in ("yml", "yaml"):
            for path in [*WORKFLOWS.glob(f"*.{suffix}"), *GITHUB.glob(f"actions/**/action.{suffix}")]:
                with self.subTest(path=path):
                    config = yaml.safe_load(path.read_text())
                    jobs = config["jobs"].values() if path.parent == WORKFLOWS else [config["runs"]]
                    for job in jobs:
                        for step in job.get("steps", []):
                            self.assertEqual(unpinned_git_urls(step.get("run", "")), [])

    def test_ccache_restore_stays_in_workflow_and_toolchain(self):
        cache = next(step["with"] for step in self.theos["runs"]["steps"]
                     if step.get("with", {}).get("path") == "${{ runner.temp }}/ccache")
        prefix = "ccache-v2-${{ github.workflow }}-${{ runner.arch }}-${{ steps.keys.outputs.xcode }}-"
        self.assertEqual(cache["key"], prefix + "${{ github.sha }}")
        self.assertEqual(cache["restore-keys"].strip(), prefix)

    def test_only_harness_requests_logos_only(self):
        default = self.theos["inputs"]["logos-only"]["default"]
        self.assertEqual(default, "false")
        for name in ("harness", "build-ipa", "release", "wireguard-check"):
            with self.subTest(workflow=name):
                jobs = yaml.safe_load((WORKFLOWS / f"{name}.yml").read_text())["jobs"]
                modes = [step.get("with", {}).get("logos-only", default)
                         for job in jobs.values() for step in job.get("steps", [])
                         if step.get("uses") == "./.github/actions/setup-theos"]
                self.assertEqual(modes, ["true" if name == "harness" else "false"])

    def test_logos_only_selects_xcode_and_checks_out_theos(self):
        steps = self.theos["runs"]["steps"]
        xcode, checkout = [step for step in steps if "if" not in step]
        self.assertTrue(xcode["uses"].startswith("maxim-lobanov/setup-xcode@"))
        self.assertTrue(checkout["uses"].startswith("actions/checkout@"))
        self.assertEqual(checkout["with"]["repository"], "theos/theos")
        self.assertRegex(checkout["with"]["ref"], r"^[0-9a-f]{40}$")
        self.assertEqual(checkout["with"]["submodules"], "recursive")
        for step in steps:
            if "if" in step:
                self.assertIn("inputs.logos-only != 'true'", step["if"].split(" && "))

    def test_extension_cache_changes_with_xcode_build(self):
        steps = yaml.safe_load((WORKFLOWS / "build-ipa.yml").read_text())["jobs"]["build"]["steps"]
        cache = next(step for step in steps if step.get("with", {}).get("path") == "out/extension")
        sdk = next(step for step in steps[:steps.index(cache)] if step.get("id") == "sdk")
        self.assertNotIn("restore-keys", cache["with"])
        key = cache["with"]["key"]
        self.assertIn("${{ steps.spotify.outputs.version }}", key)
        self.assertIn("${{ hashFiles(", key)
        keys = []
        for build in ("17A100", "17A101"):
            with TemporaryDirectory() as tmp:
                script = """xcrun() { echo "$MIN_IOS_SDK"; }
xcodebuild() { echo 'Xcode 26.5'; echo "Build version $BUILD"; }
""" + sdk["run"].replace("${{ inputs.runner || 'macos-latest' }}", "macos-latest")
                result = subprocess.run(["bash", "-ec", script], cwd=tmp, capture_output=True, text=True,
                                        env={**sdk["env"], "BUILD": build, "GITHUB_OUTPUT": "output"})
                self.assertEqual(result.returncode, 0, result.stderr)
                output = dict(line.split("=", 1) for line in (Path(tmp) / "output").read_text().splitlines())
                self.assertEqual(output["xcode"], build)
                keys.append(key.replace("${{ steps.sdk.outputs.xcode }}", output["xcode"]))
        self.assertNotEqual(*keys)

    def test_pull_request_diff_and_fallback_cover_weekly_checks(self):
        workflow = yaml.safe_load((WORKFLOWS / "harness.yml").read_text())
        step = next(step for step in workflow["jobs"]["plan"]["steps"] if step.get("id") == "plan")
        for success in (True, False):
            with self.subTest(success=success), TemporaryDirectory() as tmp:
                script = 'git() { ' + ("return 0" if success else "return 1") + '; }\npython3() { echo "$*"; }\n'
                result = subprocess.run(["bash", "-ec", script + step["run"]], capture_output=True, text=True,
                                        env={"GITHUB_OUTPUT": "output", "BASE_REF": "main", "SHA": "head", "TMPDIR": tmp})
                self.assertEqual(result.returncode, 0, result.stderr)
                if success:
                    self.assertRegex(result.stdout, r"^scripts/harness-plan.py plan --changed-from \S+ --github-output output\n$")
                else:
                    self.assertEqual(result.stdout.strip(), "scripts/harness-plan.py plan --all --tier weekly --github-output output")

    def test_release_runner_selection(self):
        inputs = self.release[True]["workflow_dispatch"]["inputs"]  # PyYAML reads "on" as True.
        self.assertEqual(inputs["runner"]["type"], "choice")
        self.assertEqual(inputs["runner"]["options"], ["macos-latest", "macos-26-intel"])
        self.assertEqual(inputs["runner"]["default"], "macos-latest")
        self.assertEqual(inputs["runner_hops"]["type"], "number")
        self.assertEqual(inputs["runner_hops"]["default"], 0)
        for runner in (self.jobs["prebuilt-kit"]["runs-on"], self.watch["env"]["CURRENT_RUNNER"]):
            self.assertRegex(runner, r"inputs\.runner\s*\|\|\s*'macos-latest'")

    def test_release_kit_can_resolve_actions_from_pre_clover_tags(self):
        steps = self.jobs["prebuilt-kit"]["steps"]
        available = {"./.github/actions/setup-theos"}
        for step in steps:
            action = step.get("uses", "")
            if action.startswith("./"):
                self.assertIn(action, available, "local actions resolve before step conditions")
            if "rustup" in step.get("run", "") or "clover-" in step.get("with", {}).get("key", ""):
                self.assertEqual(step.get("if"), "hashFiles('vendor/clover-wgsl/Cargo.lock') != ''")

    def test_release_clover_target_cache_requires_same_toolchain_and_source_tree(self):
        steps = self.jobs["prebuilt-kit"]["steps"]
        cache, = [step for step in steps if step.get("with", {}).get("path") == "vendor/clover-wgsl/build/target"]
        self.assertNotIn("restore-keys", cache["with"])
        key = cache["with"]["key"]
        for field in ("runner.os", "runner.arch"):
            self.assertIn("${{ " + field + " }}", key)
        setup = next(step for step in steps[:steps.index(cache)] if step.get("id") == "clover")
        script = """
rustup() { :; }
rustc() { echo "$RUST"; }
xcodebuild() { echo "Build version $BUILD"; }
git() { [[ "$*" == 'rev-parse HEAD:vendor/clover-wgsl' ]] && echo "$TREE"; }
"""
        keys = set()
        with TemporaryDirectory() as folder:
            for rust, build, tree in [("1", "A", "abc"), ("2", "A", "abc"), ("1", "B", "abc"), ("1", "A", "def")]:
                output = Path(folder) / str(len(keys))
                subprocess.run(["bash", "-eo", "pipefail", "-c", script + setup["run"]], check=True,
                               env=dict(os.environ, GITHUB_ENV=os.devnull, GITHUB_OUTPUT=str(output),
                                        RUST=rust, BUILD=build, TREE=tree))
                rendered = key
                for line in output.read_text().splitlines():
                    name, value = line.split("=", 1)
                    rendered = rendered.replace("${{ steps.clover.outputs." + name + " }}", value)
                keys.add(rendered)
        self.assertEqual(len(keys), 4)

    def test_release_limits_write_access_by_job(self):
        self.assertEqual(self.release["permissions"], {})
        self.assertEqual(self.jobs["certify-release"]["permissions"], {})
        self.assertEqual(self.jobs["runner-watchdog"]["permissions"], {"actions": "write"})
        self.assertEqual(self.jobs["prebuilt-kit"]["permissions"], {"contents": "read"})
        self.assertEqual(self.jobs["attach-kit"]["permissions"], {"contents": "write"})
        self.assertEqual(self.jobs["release-please"]["permissions"], {"contents": "write", "pull-requests": "write"})

    def test_certification_dispatches_only_a_new_public_release_sha(self):
        job = self.jobs["certify-release"]
        self.assertEqual(job["needs"], "release-please")
        self.assertIn("github.repository == 'oneulddu/Retrine' && !inputs.kit_tag && needs.release-please.outputs.tag",
                      job["if"])
        outputs = self.jobs["release-please"]["outputs"]
        self.assertIn("steps.release.outputs.release_created == 'true' && steps.release.outputs.tag_name", outputs["tag"])
        self.assertEqual(outputs["sha"], "${{ steps.release.outputs.sha }}")
        step, = job["steps"]
        self.assertEqual(step["env"], {"GH_TOKEN": "${{ secrets.RETRINE_CI_DISPATCH_TOKEN }}",
                                       "SHA": "${{ needs.release-please.outputs.sha }}"})
        sha = "0123456789abcdef" * 2 + "01234567"
        for token, commit, status, expected in [
            ("", sha, 0, "::warning::"),
            ("set", "", 1, "::error::"),
            ("set", sha, 0, "workflow run check.yml --repo oneulddu/Retrine-CI --ref main -f sha=" + sha),
        ]:
            with self.subTest(commit=commit, status=status):
                result = subprocess.run(["bash", "-ec", 'gh() { echo "$*"; }\n' + step["run"]],
                                        env={"GH_TOKEN": token, "SHA": commit}, capture_output=True, text=True)
                self.assertEqual(result.returncode, status, result.stderr)
                self.assertTrue(result.stdout.strip().startswith(expected), result.stdout)
                self.assertEqual(len(result.stdout.splitlines()), 1)

    def test_release_kit_hops_do_not_queue_behind_release_please(self):
        concurrency = self.release["concurrency"]
        self.assertIs(concurrency["cancel-in-progress"], False)
        self.assertRegex(concurrency["group"], r"inputs\.kit_tag\s*&&.*github\.run_id.*\|\|\s*'release-main'")

    def test_release_serializes_successful_uploads_by_resolved_tag(self):
        attach = self.jobs["attach-kit"]
        self.assertCountEqual(attach["needs"], ["release-please", "prebuilt-kit"])
        self.assertRegex(attach["if"], r"needs\.prebuilt-kit\.result\s*==\s*'success'")
        self.assertIs(attach["concurrency"]["cancel-in-progress"], False)
        group = attach["concurrency"]["group"]
        self.assertRegex(group, r"needs\.release-please\.outputs\.tag\s*\|\|\s*inputs\.kit_tag")
        self.assertNotIn("github.run_id", group)

    def test_release_watchdog_only_watches_eligible_kits_before_last_hop(self):
        watchdog = self.jobs["runner-watchdog"]
        self.assertEqual(self.wait, 480)
        self.assertGreater(watchdog["timeout-minutes"] * 60, self.wait)
        self.assertEqual(watchdog["needs"], "release-please")
        self.assertEqual(watchdog["runs-on"], "ubuntu-latest")
        self.assertIn("!cancelled()", watchdog["if"])
        self.assertRegex(watchdog["if"], r"github\.repository\s*==\s*'oneulddu/Retrine'")
        self.assertRegex(watchdog["if"], r"inputs\.runner_hops\s*<\s*5\b")
        for tag in (watchdog["if"], self.watch["env"]["TAG"]):
            self.assertRegex(tag, r"needs\.release-please\.outputs\.tag\s*\|\|\s*inputs\.kit_tag")
        self.assertRegex(self.watch["env"]["HOPS"], r"inputs\.runner_hops\s*\|\|\s*0\b")

    def run_watchdog(self, runner, hops, status):
        env = dict(self.watch["env"], CURRENT_RUNNER=runner, HOPS=hops, TAG="v1.0.2-beta.4",
                   GITHUB_REF_NAME="main", GITHUB_RUN_ID="101", GH_REPO="owner/repo")
        created = datetime(2026, 1, 1, tzinfo=timezone.utc)
        elapsed = 0
        dispatches = []

        class Clock(datetime):
            @classmethod
            def now(cls, tz):
                return (created + timedelta(seconds=elapsed)).astimezone(tz)

        def advance(seconds):
            nonlocal elapsed
            self.assertGreater(seconds, 0)
            elapsed += seconds
            self.assertLessEqual(elapsed, self.wait)

        def api(command, **kwargs):
            if command[2] == "repos/owner/repo/actions/runs/101/jobs":
                return json.dumps({"jobs": [{"name": "prebuilt-kit", "status": status(elapsed, bool(dispatches)),
                                             "created_at": created.isoformat()}]})
            self.assertEqual(command[2], "repos/owner/repo/actions/workflows/release.yml/dispatches")
            dispatches.append((elapsed, json.loads(kwargs["input"])))
            return '{"workflow_run_id": 102}'

        with patch.dict(os.environ, env), patch("subprocess.check_output", api), \
                patch("subprocess.run") as run, patch("builtins.print"), \
                patch("datetime.datetime", Clock), patch("time.sleep", advance), \
                patch("time.monotonic", lambda: elapsed):
            try:
                exec(self.watch["run"], {})
            except SystemExit as exit:
                if exit.code != 0:
                    raise
        return elapsed, dispatches, [call.args[0] for call in run.call_args_list]

    def test_release_watchdog_leaves_a_build_started_before_deadline_alone(self):
        elapsed, dispatches, cancellations = self.run_watchdog(
            "macos-latest", "0", lambda seconds, dispatched: "in_progress" if seconds >= 400 else "queued")
        self.assertGreaterEqual(elapsed, 400)
        self.assertLess(elapsed, self.wait)
        self.assertEqual(dispatches, [])
        self.assertEqual(cancellations, [])

    def test_release_watchdog_rejects_fractional_hops_before_polling(self):
        with self.assertRaisesRegex(SystemExit, "runner_hops"):
            self.run_watchdog("macos-latest", "1.5", lambda *_: self.fail("polled before validating hops"))

    def test_release_watchdog_keeps_the_run_that_acquired_a_runner(self):
        for runner, hops, alternate, next_hops, status, cancel in (
            ("macos-latest", "0.0", "macos-26-intel", "1", "queued", "101"),
            ("macos-26-intel", "3", "macos-latest", "4", "in_progress", "102"),
        ):
            with self.subTest(runner=runner):
                _, dispatches, cancellations = self.run_watchdog(
                    runner, hops, lambda seconds, dispatched: status if dispatched else "queued")
                self.assertEqual(dispatches, [(self.wait, {
                    "ref": "main", "return_run_details": True,
                    "inputs": {"kit_tag": "v1.0.2-beta.4", "runner": alternate, "runner_hops": next_hops},
                })])
                self.assertEqual(cancellations, [["gh", "run", "cancel", cancel]])

    def test_build_and_release_pin_external_actions(self):
        for name in ("build-ipa.yml", "release.yml"):
            with self.subTest(workflow=name):
                workflow = yaml.safe_load((WORKFLOWS / name).read_text(encoding="utf-8"))
                self.assertTrue(workflow["jobs"])
                for job_id, job in workflow["jobs"].items():
                    for action in [job, *job.get("steps", [])]:
                        uses = action.get("uses")
                        if uses and not uses.startswith("./"):
                            self.assertRegex(uses, r"^[^@]+@[0-9a-f]{40}$", job_id)

    def test_local_actions_pin_external_actions(self):
        for path in sorted(GITHUB.glob("actions/*/action.yml")):
            with self.subTest(action=path.parent.name):
                for step in yaml.safe_load(path.read_text(encoding="utf-8"))["runs"]["steps"]:
                    uses = step.get("uses")
                    if uses and not uses.startswith("./"):
                        self.assertRegex(uses, r"^[^@]+@[0-9a-f]{40}$")
