#!/usr/bin/env python3
"""Apply the navigation-freeze diagnostic ablation to a RepoPocket checkout.

This is a source transformation, not a runtime freeze test. It refuses partial or
unexpected source shapes and never invokes Git.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

APP_PATH = Path("RepoPocket/RepoPocketApp.swift")
TEST_PATH = Path("Tests/test_compact_directory_rows.py")
ALREADY_FIXED_EXIT = 20

STATE = "    @State private var openedPathCommit: PathCommitMetadata?\n"
CALLBACK = "                        PathCommitMetadataLink(path: e.path, commit: metadata.commits[e.path]) { openedPathCommit = $0 }"
DISABLED_CALLBACK = """                        // Diagnostic ablation: preserve time rendering, disable commit activation.
                        PathCommitMetadataLink(path: e.path, commit: metadata.commits[e.path]) { _ in }
                            .disabled(true)"""
ROUTE = """        .appNavigationDestination(isPresented: Binding(get: { openedPathCommit != nil }, set: { if !$0 { openedPathCommit = nil } })) {
            if let commit = openedPathCommit {
                CommitDetailView(api: api, repo: repo, sha: commit.oid)
            }
        }
"""
OLD_TEST = """        self.assertEqual(directory_rows().count('{ openedPathCommit = $0 }'), 2)
        route = browser.split('.appNavigationDestination(isPresented: Binding(get: { openedPathCommit != nil }', 1)[1].split('.appNavigationDestination', 1)[0]
        self.assertIn('if !$0 { openedPathCommit = nil }', route)
        self.assertIn('if let commit = openedPathCommit', route)
        self.assertIn('CommitDetailView(api: api, repo: repo, sha: commit.oid)', route)
"""
NEW_TEST = """        # Diagnostic ablation: time rendering stays, but activation is intentionally unavailable.
        # These source contracts do not verify SwiftUI hit testing or fix the reported freeze.
        self.assertNotIn('openedPathCommit', browser)
        rows = directory_rows()
        disabled_time = ('PathCommitMetadataLink(path: e.path, commit: metadata.commits[e.path]) { _ in }\\n'
                         '                            .disabled(true)')
        self.assertEqual(rows.count(disabled_time), 2)
        self.assertNotIn('CommitDetailView(api: api, repo: repo, sha: commit.oid)', browser)
        self.assertIn('.appNavigationDestination(isPresented: $showingHistory)', browser)
"""
OLD_TEST_NAME = "def test_time_only_label_preserves_commit_navigation_and_invalid_date_fallback(self):"
NEW_TEST_NAME = "def test_time_only_label_preserves_display_but_disables_diagnostic_commit_activation(self):"


class ContractError(RuntimeError):
    pass


def inspect_source(source: str) -> dict[str, int]:
    return {
        "opened_path_commit_state": source.count(STATE),
        "opened_path_commit_callbacks": source.count(CALLBACK),
        "opened_path_commit_route": source.count(ROUTE),
    }


def transform_app(source: str) -> tuple[str | None, dict[str, int]]:
    if "\r" in source:
        raise ContractError("unexpected source line endings")
    counts = inspect_source(source)
    if all(value == 0 for value in counts.values()):
        if "openedPathCommit" in source:
            raise ContractError("exact targets are absent but openedPathCommit still exists; upstream structure changed")
        return None, counts
    expected = {
        "opened_path_commit_state": 1,
        "opened_path_commit_callbacks": 2,
        "opened_path_commit_route": 1,
    }
    if counts != expected:
        raise ContractError(f"navigation source shape changed: expected {expected}, found {counts}")
    result = source.replace(STATE, "", 1).replace(ROUTE, "", 1).replace(CALLBACK, DISABLED_CALLBACK)
    if "openedPathCommit" in result:
        raise ContractError("openedPathCommit remains after transformation")
    if result.count(DISABLED_CALLBACK) != 2:
        raise ContractError("disabled callback replacement count is not two")
    return result, counts


def transform_test(source: str) -> str:
    old_count = source.count(OLD_TEST)
    name_count = source.count(OLD_TEST_NAME)
    if old_count != 1 or name_count != 1:
        raise ContractError(
            "compact-directory contract changed: "
            f"expected old assertion block/name once, found block={old_count}, name={name_count}"
        )
    result = source.replace(OLD_TEST, NEW_TEST, 1).replace(OLD_TEST_NAME, NEW_TEST_NAME, 1)
    if result.count(NEW_TEST) != 1 or result.count(NEW_TEST_NAME) != 1:
        raise ContractError("diagnostic test contract replacement failed")
    return result


def result_payload(status: str, root: Path, counts: dict[str, int] | None = None, message: str = "") -> dict:
    return {
        "status": status,
        "root": str(root),
        "application_file": str(APP_PATH),
        "test_file": str(TEST_PATH),
        "counts": counts or {},
        "changed_files": [str(APP_PATH), str(TEST_PATH)] if status == "applied" else [],
        "runtime_tested": False,
        "message": message,
    }


def emit(payload: dict, json_path: Path | None) -> None:
    text = json.dumps(payload, ensure_ascii=True, sort_keys=True)
    print(text)
    if json_path is not None:
        json_path.parent.mkdir(parents=True, exist_ok=True)
        json_path.write_text(text + "\n", encoding="ascii")


def run(mode: str, root: Path) -> tuple[int, dict]:
    app_path = root / APP_PATH
    test_path = root / TEST_PATH
    try:
        for path in (app_path, test_path):
            if path.is_symlink() or path.parent.is_symlink():
                raise ContractError("diagnostic files and their parent directories must not be symlinks")
        app_source = app_path.read_bytes().decode("utf-8")
        transformed, counts = transform_app(app_source)
        if transformed is None:
            return ALREADY_FIXED_EXIT, result_payload(
                "already_fixed", root, counts,
                "all three diagnostic targets are absent; upstream may be fixed, so no branch should be created",
            )
        test_source = test_path.read_bytes().decode("utf-8")
        transformed_test = transform_test(test_source)
        if mode == "apply":
            app_path.write_bytes(transformed.encode("utf-8"))
            test_path.write_bytes(transformed_test.encode("utf-8"))
            return 0, result_payload(
                "applied", root, counts,
                "diagnostic ablation applied; this is not runtime validation",
            )
        return 0, result_payload(
            "applicable", root, counts,
            "exact source and test contracts match; no files were changed",
        )
    except (OSError, UnicodeError, ContractError) as error:
        return 2, result_payload("error", root, message=str(error))


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true", help="validate exact contracts without writing files")
    mode.add_argument("--apply", action="store_true", help="validate and atomically decide both transformations before writing")
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="RepoPocket checkout root")
    parser.add_argument("--json", type=Path, help="also write the one-line JSON result here")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv or sys.argv[1:])
    root = args.root.resolve()
    code, payload = run("apply" if args.apply else "check", root)
    emit(payload, args.json)
    return code


if __name__ == "__main__":
    raise SystemExit(main())
