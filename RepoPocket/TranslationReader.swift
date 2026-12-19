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
    @State private var confirming: Identity?
    @State private var showBlocked = false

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
            confirming: current != nil && confirming == current,
            showBlocked: showBlocked,
            toggle: { if let current { presentation.toggle(for: current) } },
            requestConfirmation: {
                if let current, current == identity { confirming = current }
                else { showBlocked.toggle() }
            },
            cancel: { confirming = nil },
            restart: {
                guard let current, confirming == current, current == identity, scenePhase == .active else { return }
                confirming = nil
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
                defer {
                    if attempt == run {
                        if Task.isCancelled && identity == id && presentation.html == nil {
                            failure = "翻译已中断（可能切后台或离开页面）。如需继续，请确认重试。"
                            presentation.fail(for: id)
                        }
                        attempt = nil
                    }
                }
                do {
                    let path = try GitHub.repoPath(id.source.repo)
                    guard let repositoryURL = URL(string: "https://api.github.com" + path) else { throw TranslationError.unverified }
                    let segments = try TranslationMarkdown.segments(in: id.source.text)
                    guard !segments.isEmpty else { throw TranslationError.invalidDocument }
                    let values = try await TranslationService().translate(source: id.source, repositoryURL: repositoryURL,
                        configuration: configuration, segments: segments, scope: .init(generation: id.generation, settings: id.settings),
                        confirmedRetry: confirmed, showDiagnostics: true, verifyGitHub: { request, limit in
                            try await api.fetchTranslationVerification(request, limit: limit)
                        }) {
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
            .onDisappear { attempt = nil; manual.revoke(); confirming = nil; showBlocked = false }
    }
}

struct TranslationReaderDisplay {
    let html: String?
    let canToggle: Bool
    let busy: Bool
    let error: String?
    let blocked: String?
    let automatic: Bool
    let confirming: Bool
    let showBlocked: Bool
    let toggle: () -> Void
    let requestConfirmation: () -> Void
    let cancel: () -> Void
    let restart: () -> Void

    @MainActor @ViewBuilder var button: some View {
        if canToggle {
            Button(html == nil ? "显示译文" : "恢复原文", action: toggle)
                .buttonStyle(.borderless).accessibilityIdentifier("translation-toggle")
        } else if busy {
            Text("翻译中…").foregroundStyle(.secondary)
        } else if !confirming && error == nil {
            Button(blocked != nil && automatic ? "翻译不可用" : "翻译", action: requestConfirmation)
                .buttonStyle(.borderless).accessibilityIdentifier("translation-start")
        }
    }

    var hasButton: Bool { canToggle || busy || (!confirming && error == nil) }
    var hasStatus: Bool { error != nil || confirming || (blocked != nil && showBlocked) }

    @MainActor @ViewBuilder var status: some View {
        if hasStatus {
            VStack(alignment: .leading, spacing: 8) {
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("translation-error")
                }
                if confirming {
                    Text("仅向已配置的 AI 服务发送经核验的公开正文。长文分段请求；如果上一批未收到结果，重发可能再次计费。")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        Button("取消", action: cancel)
                        Button(error == nil ? "确认翻译" : "确认重试", action: restart)
                            .accessibilityIdentifier("translation-confirm")
                    }.buttonStyle(.borderless)
                } else if error != nil {
                    Button("重试翻译", action: requestConfirmation).buttonStyle(.borderless)
                } else if let blocked {
                    Text(blocked).font(.footnote).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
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

private extension GitHub {
    func fetchTranslationVerification(_ request: URLRequest, limit: Int) async throws -> Data {
        try Task.checkCancellation()
        guard isCurrentSession else { throw CancellationError() }
        let token = CredentialStore.read(account: accountID).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw TranslationError.githubSignInRequired }
        let data = try await TranslationService.fetchGitHubVerification(request, limit: limit, token: token)
        try Task.checkCancellation()
        guard isCurrentSession else { throw CancellationError() }
        return data
    }
}
