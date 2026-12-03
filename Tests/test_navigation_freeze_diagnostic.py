"""Offline tests for the fail-closed navigation-freeze diagnostic transform."""
from pathlib import Path
import json
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "Scripts/apply_navigation_freeze_diagnostic.py"
STATE = "    @State private var openedPathCommit: PathCommitMetadata?\n"
CALLBACK = "                        PathCommitMetadataLink(path: e.path, commit: metadata.commits[e.path]) { openedPathCommit = $0 }"
ROUTE = """        .appNavigationDestination(isPresented: Binding(get: { openedPathCommit != nil }, set: { if !$0 { openedPathCommit = nil } })) {
            if let commit = openedPathCommit {
                CommitDetailView(api: api, repo: repo, sha: commit.oid)
            }
        }
"""
OLD_TEST_NAME = "def test_time_only_label_preserves_commit_navigation_and_invalid_date_fallback(self):"
OLD_TEST = """        self.assertEqual(directory_rows().count('{ openedPathCommit = $0 }'), 2)
        route = browser.split('.appNavigationDestination(isPresented: Binding(get: { openedPathCommit != nil }', 1)[1].split('.appNavigationDestination', 1)[0]
        self.assertIn('if !$0 { openedPathCommit = nil }', route)
        self.assertIn('if let commit = openedPathCommit', route)
        self.assertIn('CommitDetailView(api: api, repo: repo, sha: commit.oid)', route)
"""


class NavigationFreezeDiagnosticTests(unittest.TestCase):
    def fixture(self, app: str) -> Path:
        temporary = tempfile.TemporaryDirectory(prefix="navigation-freeze-test-")
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        (root / "RepoPocket").mkdir()
        (root / "Tests").mkdir()
        (root / "RepoPocket/RepoPocketApp.swift").write_text(app, encoding="utf-8")
        test = "class Contract:\n    " + OLD_TEST_NAME + "\n" + OLD_TEST
        (root / "Tests/test_compact_directory_rows.py").write_text(test, encoding="utf-8")
        return root

    def invoke(self, root: Path, mode: str):
        result = subprocess.run(
            [sys.executable, str(SCRIPT), mode, "--root", str(root)],
            text=True, capture_output=True, timeout=30,
        )
        payload = json.loads(result.stdout)
        return result, payload

    def test_check_then_apply_exact_contract(self):
        root = self.fixture("prefix\n" + STATE + CALLBACK + "\n" + CALLBACK + "\n" + ROUTE + "suffix\n")
        original_app = (root / "RepoPocket/RepoPocketApp.swift").read_text()
        result, payload = self.invoke(root, "--check")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(payload["status"], "applicable")
        self.assertEqual((root / "RepoPocket/RepoPocketApp.swift").read_text(), original_app)

        result, payload = self.invoke(root, "--apply")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(payload["status"], "applied")
        app = (root / "RepoPocket/RepoPocketApp.swift").read_text()
        self.assertNotIn("openedPathCommit", app)
        self.assertEqual(app.count(".disabled(true)"), 2)
        contract = (root / "Tests/test_compact_directory_rows.py").read_text()
        self.assertIn("disables_diagnostic_commit_activation", contract)
        self.assertIn("time rendering stays", contract)

    def test_all_targets_absent_reports_upstream_may_be_fixed(self):
        root = self.fixture("struct BrowserView {}\n")
        result, payload = self.invoke(root, "--check")
        self.assertEqual(result.returncode, 20)
        self.assertEqual(payload["status"], "already_fixed")
        self.assertIn("upstream may be fixed", payload["message"])

    def test_rewritten_opened_path_commit_shape_is_not_called_fixed(self):
        root = self.fixture("struct BrowserView { let marker = \"openedPathCommit\" }\n")
        result, payload = self.invoke(root, "--check")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(payload["status"], "error")
        self.assertIn("structure changed", payload["message"])

    def test_partial_shape_fails_without_writing(self):
        root = self.fixture(STATE + CALLBACK + "\n" + ROUTE)
        before = {path: path.read_bytes() for path in root.rglob("*") if path.is_file()}
        result, payload = self.invoke(root, "--apply")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(payload["status"], "error")
        self.assertIn("source shape changed", payload["message"])
        after = {path: path.read_bytes() for path in root.rglob("*") if path.is_file()}
        self.assertEqual(before, after)


if __name__ == "__main__":
    unittest.main()
