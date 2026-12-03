"""Static contracts for the automatic navigation-freeze diagnostic sync workflow."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/sync-navigation-freeze-diagnostic.yml"


class NavigationFreezeSyncWorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = WORKFLOW.read_text(encoding="utf-8")

    def test_triggers_permissions_and_concurrency_are_bounded(self):
        source = self.source
        self.assertIn("  schedule:\n", source)
        self.assertIn("  workflow_dispatch:\n", source)
        self.assertIn("permissions:\n  contents: read\n  actions: write", source)
        self.assertIn("actions: write", source)
        self.assertIn("cancel-in-progress: false", source)
        self.assertNotIn("pull_request:", source)
        self.assertNotIn("permissions: write-all", source)

    def test_branch_and_push_are_fail_closed(self):
        source = self.source
        for token in [
            "diagnostic/navigation-freeze-{tag}",
            "git ls-remote --exit-code --heads origin",
            "git switch --detach",
            "git switch -c \"$branch\" \"$sha\"",
            "push origin \"HEAD:refs/heads/$branch\"",
            "Scripts/apply_navigation_freeze_diagnostic.py",
            "ALREADY_FIXED:",
            "[ \"$remote_sha\" = 0000000000000000000000000000000000000000 ]",
            "docker run --rm --network none --read-only",
        ]:
            self.assertIn(token, source)
        for forbidden in ["--force", "reset --hard", "git branch -D", "git push upstream", "gh release", "pull-request"]:
            self.assertNotIn(forbidden, source)

    def test_validates_and_dispatches_existing_build_workflow(self):
        source = self.source
        for token in [
            "git diff --check",
            "Tests/test_compact_directory_rows.py",
            "Tests/test_path_commit_metadata.py",
            "Tests/test_lazy_directory_navigation.py",
            "Tests/test_swift_structure.py",
            ".github/workflows/build.yml",
            "'validate_only': False",
            "'fork_people_only': False",
            "'style_preview': False",
            "'build_update_probe': False",
            "/actions/workflows/build.yml/dispatches",
        ]:
            self.assertIn(token, source)
        self.assertIn("Diagnostic branch was pushed, but Build IPA dispatch failed", source)

    def test_only_reviewed_commit_is_dispatched(self):
        sha = '5978d58275fe589326ebee517619963919b95f59'
        hold, dispatch = self.source.split('      - name: Dispatch Build IPA', 1)
        self.assertIn(f"steps.upstream.outputs.sha != '{sha}'", hold)
        self.assertIn(f"steps.upstream.outputs.sha == '{sha}'", dispatch)
        self.assertNotIn('/dispatches', hold)

    def test_app_token_is_only_used_after_workflow_tree_and_static_checks(self):
        source = self.source
        for marker in ('persist-credentials: false', 'environment: navigation-freeze-sync',
                       'permission-contents: write', 'permission-workflows: write',
                       'APP_PUSH_TOKEN: ${{ steps.push-token.outputs.token }}', 'GIT_ASKPASS='):
            self.assertIn(marker, source)
        self.assertLess(source.index('[ "$reviewed" != "$candidate" ]'), source.index('docker run'))
        self.assertLess(source.index('docker run'), source.index('id: push-token'))
        self.assertNotIn('APP_PUSH_TOKEN', source.split('      - name: Dispatch Build IPA', 1)[1])

    def test_yaml_parses_when_pyyaml_is_available(self):
        try:
            import yaml
        except ImportError:
            self.skipTest("PyYAML is not installed; static contracts still run")
        parsed = yaml.load(self.source, Loader=yaml.BaseLoader)
        self.assertIsInstance(parsed, dict)
        self.assertEqual(set(parsed["on"]), {"schedule", "workflow_dispatch"})
        self.assertEqual(parsed["permissions"], {"contents": "read", "actions": "write"})
        self.assertIn("sync", parsed["jobs"])


if __name__ == "__main__":
    unittest.main()
