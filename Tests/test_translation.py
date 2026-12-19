"""Check translation integration, then run the production Swift core on macOS."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'RepoPocket'


class TranslationTests(unittest.TestCase):
    def test_live_privacy_and_resources(self):
        service = (APP / 'TranslationService.swift').read_text()
        start = service.split('func translate(source:', 1)[1].split('static func request(', 1)[0]
        self.assertLess(start.index('matchesPublicRepository'), start.index('matchesPublicBody'))
        self.assertLess(start.index('matchesPublicBody'), start.index('send(request,'))
        self.assertIn('completionHandler(nil)', service)
        self.assertIn('config.urlCredentialStorage = nil', service)
        self.assertIn('config.httpShouldSetCookies = false', service)
        self.assertNotIn('CredentialStore', service)
        reader = (APP / 'TranslationReader.swift').read_text()
        self.assertIn('verifyGitHub: { request, limit in', reader)
        self.assertIn('api.fetchTranslationVerification(request, limit: limit)', reader)
        self.assertIn('X-RateLimit-Remaining', service)
        self.assertIn('Retry-After', service)
        readme = (APP / 'ReadmeDocument.swift').read_text()
        renderer = (APP / 'ReadmeHTMLView.swift').read_text()
        self.assertIn('blocksExternalResources ? "\'none\'"', readme)
        self.assertIn("script-src 'none'", readme)
        self.assertIn('blocksExternalResources: blocksExternalResources', renderer)
        self.assertIn('allowsContentJavaScript = false', renderer)

    def test_idle_reader_has_manual_action(self):
        reader = (APP / 'TranslationReader.swift').read_text()
        self.assertIn('"翻译"', reader)
        self.assertIn('翻译中', reader)
        self.assertNotIn('guard api.isCurrentSession, settings.enabled', reader)
        self.assertNotIn('if translation.canToggle || translation.failed', (APP / 'ReleaseManagementUI.swift').read_text())
        self.assertIn('测试连接', (APP / 'TranslationSettings.swift').read_text())

    def test_reader_errors_and_confirmation_do_not_depend_on_alert(self):
        reader = (APP / 'TranslationReader.swift').read_text()
        self.assertIn('Text(error)', reader)
        self.assertIn('confirming == current', reader)
        self.assertIn('guard let current, confirming == current', reader)
        self.assertNotIn('.alert("AI 翻译"', reader)
        for name in ('RepositoryReadmeSection.swift', 'ReadingViews.swift', 'ReleaseManagementUI.swift'):
            self.assertIn('translation.status', (APP / name).read_text(), name)

    def test_opt_in_and_scoped_reader(self):
        settings = (APP / 'TranslationSettings.swift').read_text()
        for marker in ('SecureField', 'SecItemAdd', 'SecItemDelete', 'WhenUnlockedThisDeviceOnly',
                       '允许并启用', 'setEnabled(false)', 'stored.address == address'):
            self.assertIn(marker, settings)
        self.assertNotIn('defaults.set(config.key', settings)
        reader = (APP / 'TranslationReader.swift').read_text()
        for marker in ('AccountStore.generation', 'settings.enabled', 'settings.revision',
                       '.task(id: work)', '.onDisappear', 'attempt == run',
                       'blocksExternalResources: true', 'else { original() }'):
            self.assertIn(marker, reader)
        for path in ('ReadingViews.swift', 'RepositoryReadmeSection.swift', 'ReleaseManagementUI.swift'):
            self.assertIn('TranslatedMarkdownBody(html: translation.html,', (APP / path).read_text())

    @unittest.skipUnless(sys.platform == 'darwin' and shutil.which('swift') and not sys.platform.startswith('ios'),
                         'requires macOS Swift and the pinned cmark package')
    def test_offline_swift_core(self):
        with tempfile.TemporaryDirectory() as folder:
            workspace = Path(folder)
            sources = workspace / 'Sources' / 'Harness'
            sources.mkdir(parents=True)
            for filename in ('TranslationService.swift', 'TranslationMarkdown.swift'):
                shutil.copy(APP / filename, sources / filename)
            shutil.copy(ROOT / 'Tests/Fixtures/TranslationHarness.swift', sources / 'TranslationHarness.swift')
            (workspace / 'Package.swift').write_text('''// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "TranslationTests", platforms: [.macOS(.v12)],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-cmark.git", exact: "0.4.0")],
    targets: [.executableTarget(name: "Harness", dependencies: [.product(name: "cmark-gfm", package: "swift-cmark")])])
''')
            subprocess.run(['swift', 'run', '--package-path', folder, 'Harness'], check=True, timeout=300)


if __name__ == '__main__':
    unittest.main()
