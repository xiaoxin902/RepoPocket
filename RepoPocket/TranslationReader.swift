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
    @State private var manual = TranslationPermit<Identity>()
    @State private var failure = ""

    private var unavailable: String? {
        guard settings.configuration != nil else { return "请先在设置 → AI 翻译中保存服务地址、模型和密钥。" }
        guard api.isCurrentSession else { return "账号已切换，请重新打开页面。" }
        guard let source else { return "原文尚未就绪或无法读取，请刷新。仅支持公开 README 和已发布的说明。" }
        if source.text.utf8.count > TranslationSource.sourceLimit { return "正文超过 128 KiB，已停止翻译。" }
        return source.eligible ? nil : "缺少有效原文或版本信息，草稿和未发布内容不支持翻译。"
    }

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
        guard api.isCurrentSession, settings.configuration != nil, let source, source.eligible else { return nil }
        return Identity(source: source, account: api.accountID, generation: AccountStore.generation, settings: settings.revision)
    }
    var body: some View {
        let current = identity
        let work = Work(identity: current, active: scenePhase == .active, retry: retry)
        let matching = current != nil && presentation.identity == current
        let display = TranslationReaderDisplay(
            html: current.flatMap { presentation.rendered(for: $0) },
            canToggle: matching && presentation.html != nil,
            busy: matching && attempt != nil,
            error: matching && presentation.failed ? failure : nil,
            blocked: current == nil ? unavailable : nil,
            automatic: settings.enabled,
            toggle: { if let current { presentation.toggle(for: current) } },
            restart: {
                guard scenePhase == .active, let current, current == identity else { return }
                let request = UUID()
                manual.issue(for: current, request: request); retry = request
            })
        content(display)
            .task(id: work) {
                guard !Task.isCancelled, work.retry == retry, work.identity == identity else { return }
                guard let id = work.identity else { attempt = nil; manual.revoke(); presentation = .init(); return }
                guard work.active, scenePhase == .active, settings.revision == id.settings,
                      let configuration = settings.configuration else { manual.revoke(); return }
                let confirmed = manual.consume(for: id, request: work.retry)
                guard settings.enabled || confirmed else { return }
                if presentation.identity == id && presentation.html != nil { return }
                // A restarted task cannot replay a canceled automatic or manual request.
                if presentation.identity == id && !confirmed { return }
                let run = UUID()
                attempt = run; presentation.begin(id)
                defer { if attempt == run { attempt = nil } }
                do {
                    let path = try GitHub.repoPath(id.source.repo)
                    guard let repositoryURL = URL(string: "https://api.github.com" + path) else { throw TranslationError.unverified }
                    let segments = try TranslationMarkdown.segments(in: id.source.text)
                    guard !segments.isEmpty else { throw TranslationError.invalidDocument }
                    let values = try await TranslationService().translate(source: id.source, repositoryURL: repositoryURL,
                        configuration: configuration, segments: segments, scope: .init(generation: id.generation, settings: id.settings),
                        confirmedRetry: confirmed) {
                            attempt == run && api.isCurrentSession && AccountStore.generation == id.generation &&
                                scenePhase == .active && (settings.enabled || confirmed) && settings.revision == id.settings
                        }
                    try Task.checkCancellation()
                    guard attempt == run, api.isCurrentSession, settings.revision == id.settings else { return }
                    presentation.succeed(try TranslationMarkdown.html(for: id.source.text, translations: values), for: id)
                } catch {
                    guard !Task.isCancelled, !(error is CancellationError), attempt == run,
                          api.isCurrentSession, settings.revision == id.settings else { return }
                    failure = TranslationError.message(error)
                    presentation.fail(for: id)
                }
            }
            .onDisappear { attempt = nil; manual.revoke() }
    }
}

struct TranslationReaderDisplay {
    let html: String?
    let canToggle: Bool
    let busy: Bool
    let error: String?
    let blocked: String?
    let automatic: Bool
    let toggle: () -> Void
    let restart: () -> Void

    @MainActor var button: some View { TranslationAction(display: self) }
}

private struct TranslationAction: View {
    let display: TranslationReaderDisplay
    @State private var prompt = false
    var body: some View {
        Group {
            if display.canToggle {
                Button(display.html == nil ? "显示译文" : "恢复原文", action: display.toggle)
                    .accessibilityIdentifier("translation-toggle")
            } else if display.busy {
                Text("翻译中…").foregroundStyle(.secondary)
            } else {
                Button(display.error != nil ? "翻译失败" : (display.automatic && display.blocked != nil ? "翻译不可用" : "翻译")) {
                    prompt = true
                }
                .accessibilityIdentifier("translation-start")
                .alert("AI 翻译", isPresented: $prompt) {
                    if display.blocked == nil {
                        Button(display.error == nil ? "确认翻译" : "重试翻译", action: display.restart)
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text(display.blocked ?? ((display.error.map { $0 + "\n" } ?? "") + "仅向已配置的 AI 服务发送经核验的公开正文。长文分段请求；如果上一批未收到结果，重发可能再次计费。"))
                }
            }
        }.buttonStyle(.borderless)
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
