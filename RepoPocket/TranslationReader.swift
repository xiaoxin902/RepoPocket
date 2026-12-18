import SwiftUI

@MainActor struct TranslationReader<Content: View>: View {
    @ObservedObject var api: GitHub
    let source: TranslationSource?
    let content: (TranslationReaderDisplay) -> Content
    @ObservedObject private var settings = TranslationSettings.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var presentation = TranslationPresentation<Identity>()
    @State private var retry = UUID()
    @State private var attempt: UUID?

    init(api: GitHub, source: TranslationSource?, @ViewBuilder content: @escaping (TranslationReaderDisplay) -> Content) {
        self.api = api; self.source = source; self.content = content
    }

    private struct Identity: Equatable {
        let source: TranslationSource
        let account: String
        let generation: UUID
        let settings: UUID
    }
    private struct Work: Equatable {
        let identity: Identity?
        let active: Bool
        let retry: UUID
    }
    private var identity: Identity? {
        guard api.isCurrentSession, settings.enabled, let source, source.eligible else { return nil }
        return Identity(source: source, account: api.accountID, generation: AccountStore.generation, settings: settings.revision)
    }
    var body: some View {
        let current = identity
        let work = Work(identity: current, active: scenePhase == .active, retry: retry)
        let display = current.map { id in
            TranslationReaderDisplay(html: presentation.rendered(for: id),
                canToggle: presentation.identity == id && presentation.html != nil,
                failed: presentation.identity == id && presentation.failed,
                toggle: { presentation.toggle(for: id) }, restart: { retry = UUID() })
        } ?? TranslationReaderDisplay()
        content(display)
            .task(id: work) {
                guard let id = work.identity else { presentation = .init(); return }
                guard work.active, settings.revision == id.settings, settings.enabled,
                      let configuration = settings.configuration else { return }
                if presentation.identity == id && presentation.html != nil { return }
                let run = UUID()
                attempt = run; presentation.begin(id)
                do {
                    let path = try GitHub.repoPath(id.source.repo)
                    guard let repositoryURL = URL(string: "https://api.github.com" + path) else { throw TranslationError.unverified }
                    let segments = try TranslationMarkdown.segments(in: id.source.text)
                    guard !segments.isEmpty else { return }
                    let values = try await TranslationService().translate(source: id.source, repositoryURL: repositoryURL,
                        configuration: configuration, segments: segments, scope: .init(generation: id.generation, settings: id.settings)) {
                            attempt == run && api.isCurrentSession && AccountStore.generation == id.generation &&
                                settings.enabled && settings.revision == id.settings
                        }
                    try Task.checkCancellation()
                    guard attempt == run, api.isCurrentSession, settings.revision == id.settings else { return }
                    presentation.succeed(try TranslationMarkdown.html(for: id.source.text, translations: values), for: id)
                } catch {
                    guard !Task.isCancelled, !(error is CancellationError), attempt == run,
                          api.isCurrentSession, settings.revision == id.settings else { return }
                    presentation.fail(for: id)
                }
            }
            .onDisappear { attempt = nil }
    }
}

struct TranslationReaderDisplay {
    var html: String? = nil
    var canToggle = false
    var failed = false
    var toggle: () -> Void = {}
    var restart: () -> Void = {}

    @ViewBuilder var button: some View {
        if canToggle {
            Button(html == nil ? "显示译文" : "恢复原文", action: toggle).buttonStyle(.borderless)
                .accessibilityIdentifier("translation-toggle")
        } else if failed {
            Button("重试翻译", action: restart).buttonStyle(.borderless)
                .accessibilityIdentifier("translation-retry")
                .accessibilityHint("核验或翻译失败，当前显示原文。")
        }
    }
}

struct TranslatedMarkdownBody<Original: View>: View {
    let html: String?
    let baseURL: URL?
    let api: GitHub
    var scrolling = false
    let original: () -> Original
    @State private var height: CGFloat = 180
    @State private var link: ReadingLink?
    @State private var failedHTML: String?

    init(html: String?, baseURL: URL?, api: GitHub, scrolling: Bool = false, @ViewBuilder original: @escaping () -> Original) {
        self.html = html; self.baseURL = baseURL; self.api = api; self.scrolling = scrolling; self.original = original
    }

    var body: some View {
        Group {
            if let html, html != failedHTML {
                if scrolling { renderer(html).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else { renderer(html).frame(height: height) }
            } else { original() }
        }
        .onChange(of: html) { value in
            height = 180; if value == nil { failedHTML = nil }
        }
        .sheet(item: $link) { ReadingLinkDestination(url: $0.url, api: api) { link = nil } }
    }
    private func renderer(_ html: String) -> some View {
        ReadmeHTMLView(html: html, baseURL: baseURL, scrolling: scrolling,
            blocksExternalResources: true, height: $height, onFailure: { _ in failedHTML = html }) { link = ReadingLink(url: $0) }
            .id(html)
    }
}

extension TranslationSource {
    static func readme(repo: String, branch: String, document: ReadmeDocument?) -> Self? {
        guard let document, let text = document.source else { return nil }
        return Self(repo: repo, location: .readme(branch: branch, path: document.entry.path, sha: document.entry.sha), text: text)
    }

    static func release(repo: String, document: ManagedRelease?) -> Self? {
        guard let document, let text = document.body else { return nil }
        return Self(repo: repo, location: .release(id: document.id, draft: document.draft,
            published: document.published_at?.isEmpty == false), text: text)
    }
}
