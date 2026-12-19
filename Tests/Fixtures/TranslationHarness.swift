import Foundation

private func json(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }

@MainActor private final class MockTransport {
    var requests: [URLRequest] = []
    var repository = json(["full_name": "owner/repo", "visibility": "public", "private": false])
    var document = Data()
    var result = json(["choices": [["finish_reason": "stop", "message": ["content": "[\"这是译文 🧪\"]"]]]])
    var current = true
    var invalidateOnBody = false
    var failPost = false

    func send(_ request: URLRequest, limit: Int) async throws -> Data {
        requests.append(request)
        if request.url?.host == "api.github.com" {
            precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
            if request.url?.path == "/repos/owner/repo" { return repository }
            if invalidateOnBody { current = false }
            return document
        }
        if failPost { throw TranslationError.invalidResponse }
        return result
    }
}

@main struct TranslationHarness {
    @MainActor static func main() async throws {
        let endpoint = URL(string: "https://ai.example/v1/chat/completions")!
        let repoURL = URL(string: "https://api.github.com/repos/owner/repo")!
        let config = TranslationConfiguration(address: "https://ai.example/v1/", model: "demo", key: "fixture-key")!
        precondition(config.endpoint == endpoint)
        precondition(TranslationConfiguration(address: "http://ai.example", model: "demo", key: "k") == nil)
        precondition(TranslationConfiguration(address: "https://ai.example/?secret=1", model: "demo", key: "k") == nil)
        precondition(TranslationConfiguration(address: "https://user:secret@ai.example", model: "demo", key: "k") == nil)
        precondition(TranslationConfiguration(address: "https://ai.example", model: "demo", key: "k\nbad") == nil)
        let text = "Hello e\u{301} 🧪"
        let readme = TranslationSource(repo: "owner/repo", location: .readme(branch: "feature/a+b", path: "README.md", sha: "sha"), text: text)
        func file(_ body: String, sha: String = "sha") -> Data {
            json(["path": "README.md", "sha": sha, "type": "file", "encoding": "base64", "content": Data(body.utf8).base64EncodedString()])
        }
        let releaseText = "Release notes 中文"
        let release = TranslationSource(repo: "owner/repo", location: .release(id: 7, draft: false, published: true), text: releaseText)
        let draft = TranslationSource(repo: "owner/repo", location: .release(id: 7, draft: true, published: true), text: releaseText)
        let mock = MockTransport()
        let service = TranslationService { request, limit in try await mock.send(request, limit: limit) }
        func translate(_ source: TranslationSource) async throws -> [String] {
            try await service.translate(source: source, repositoryURL: repoURL, configuration: config,
                segments: [source.text]) { mock.current }
        }
        let good = mock.repository
        mock.document = file(text)
        for denied in [json(["full_name": "owner/repo", "private": false]),
                       json(["full_name": "owner/repo", "visibility": "private", "private": true]),
                       json(["full_name": "owner/repo", "visibility": "internal", "private": false]),
                       json(["full_name": "someone/else", "visibility": "public", "private": false])] {
            mock.repository = denied; mock.requests = []
            do { _ = try await translate(readme); fatalError("unverified repository") } catch TranslationError.unverified {}
            precondition(mock.requests.count == 1 && mock.requests.allSatisfy { $0.httpMethod == "GET" })
        }
        mock.repository = good
        for wrong in [file("Hello é 🧪"), file(text, sha: "stale"), file("old text")] {
            mock.document = wrong; mock.requests = []
            do { _ = try await translate(readme); fatalError("body mismatch") } catch TranslationError.unverified {}
            precondition(mock.requests.count == 2 && mock.requests.allSatisfy { $0.httpMethod == "GET" })
        }
        mock.document = file(text); mock.requests = []; mock.invalidateOnBody = true
        do { _ = try await translate(readme); fatalError("session changed before POST") } catch is CancellationError {}
        precondition(mock.requests.count == 2)
        mock.current = true; mock.invalidateOnBody = false; mock.requests = []; mock.failPost = true
        do { _ = try await translate(readme); fatalError("service failure ignored") } catch TranslationError.invalidResponse {}
        mock.failPost = false; mock.requests = []
        let translated = try await translate(readme)
        precondition(translated == ["这是译文 🧪"])
        precondition(mock.requests.count == 3 && mock.requests.last?.url == endpoint)
        precondition(URLComponents(url: mock.requests[1].url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "feature/a+b")
        let post = mock.requests.last!
        let payload = try JSONSerialization.jsonObject(with: post.httpBody!) as! [String: Any]
        precondition(Set(payload.keys) == ["model", "messages", "stream"] && payload["model"] as? String == "demo")
        let user = (payload["messages"] as! [[String: String]]).last!["content"]!
        let sent = try JSONDecoder().decode([String].self, from: Data(user.utf8))
        precondition(sent.first!.utf8.elementsEqual(text.utf8))
        precondition(post.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key")

        var verifiedRequests: [URLRequest] = []
        let authenticatedMetadata = json(["full_name": "owner/repo", "visibility": "public", "private": false])
        func verifyAuthenticated(_ request: URLRequest, _: Int) async throws -> Data {
            let authorized = try TranslationService.githubVerificationRequest(request, token: "mock-github-credential")
            precondition(authorized.value(forHTTPHeaderField: "Authorization") == "Bearer mock-github-credential")
            verifiedRequests.append(authorized)
            return authorized.url?.path == "/repos/owner/repo" ? authenticatedMetadata : file(text)
        }
        mock.requests = []
        let authenticatedTranslation = try await service.translate(source: readme, repositoryURL: repoURL,
            configuration: config, segments: [text], verifyGitHub: verifyAuthenticated) { true }
        precondition(authenticatedTranslation == translated && verifiedRequests.count == 3 && mock.requests.count == 1)
        precondition(mock.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key")
        for url in [endpoint, URL(string: "https://api.github.com:444/repos/owner/repo")!] {
            do {
                _ = try TranslationService.githubVerificationRequest(TranslationSource.githubRequest(url), token: "mock-github-credential")
                fatalError("accepted an unsafe credential destination")
            } catch TranslationError.unverified {}
        }
        func githubStatus(_ code: Int, _ headers: [String: String] = [:]) -> HTTPURLResponse {
            HTTPURLResponse(url: repoURL, statusCode: code, httpVersion: nil, headerFields: headers)!
        }
        precondition(!TranslationService.isGitHubRateLimited(githubStatus(403)))
        precondition(TranslationService.isGitHubRateLimited(githubStatus(403, ["X-RateLimit-Remaining": "0"])))
        precondition(TranslationService.isGitHubRateLimited(githubStatus(403, ["Retry-After": "60"])))
        precondition(TranslationService.isGitHubRateLimited(githubStatus(429)))
        mock.requests = []
        do {
            _ = try await service.translate(source: readme, repositoryURL: repoURL, configuration: config,
                segments: [text], verifyGitHub: { _, _ in
                    json(["full_name": "owner/repo", "visibility": "private", "private": true])
                }) { true }
            fatalError("authenticated private content passed the public check")
        } catch TranslationError.unverified {}
        precondition(mock.requests.isEmpty)
        var visibilityChecks = 0
        do {
            _ = try await service.translate(source: readme, repositoryURL: repoURL, configuration: config,
                segments: [text], verifyGitHub: { request, _ in
                    if request.url?.path.hasSuffix("/readme") == true { return file(text) }
                    visibilityChecks += 1
                    return visibilityChecks == 1 ? authenticatedMetadata :
                        json(["full_name": "owner/repo", "visibility": "private", "private": true])
                }) { true }
            fatalError("visibility change after body read was ignored")
        } catch TranslationError.unverified {}
        precondition(visibilityChecks == 2 && mock.requests.isEmpty)

        mock.requests = []
        do { _ = try await translate(draft); fatalError("local draft") } catch TranslationError.unverified {}
        precondition(mock.requests.isEmpty)
        mock.document = json(["id": 7, "draft": true, "published_at": "date", "body": releaseText]); mock.requests = []
        do { _ = try await translate(release); fatalError("remote draft") } catch TranslationError.unverified {}
        precondition(mock.requests.count == 2)
        mock.document = json(["id": 7, "draft": false, "body": releaseText]); mock.requests = []
        do { _ = try await translate(release); fatalError("unknown Release publication") } catch TranslationError.unverified {}
        precondition(mock.requests.count == 2)
        mock.document = json(["id": 7, "draft": false, "published_at": "date", "body": releaseText]); mock.requests = []
        _ = try await translate(release)
        precondition(mock.requests.last?.httpMethod == "POST")
        for bad in [json(["choices": []]), json(["choices": [["finish_reason": "length", "message": ["content": "[\"短\"]"]]]]),
                    json(["choices": [["finish_reason": "stop", "message": ["content": "[\"多\",\"条\"]"]]]])] {
            do { _ = try TranslationService.decode(bad, count: 1); fatalError("invalid provider response accepted") } catch TranslationError.invalidResponse {}
        }

        let scope = TranslationService.Scope(generation: UUID(), settings: UUID())
        let start = mock.requests.count
        let first = Task { @MainActor in
            try await service.translate(source: release, repositoryURL: repoURL, configuration: config,
                segments: [releaseText], scope: scope) { mock.current }
        }
        let second = Task { @MainActor in
            try await service.translate(source: release, repositoryURL: repoURL, configuration: config,
                segments: [releaseText], scope: scope) { mock.current }
        }
        let a = try await first.value, b = try await second.value
        precondition(a == b && mock.requests.dropFirst(start).filter { $0.httpMethod == "POST" }.count == 1)
        mock.repository = json(["full_name": "owner/repo", "visibility": "private", "private": true])
        do {
            _ = try await service.translate(source: release, repositoryURL: repoURL, configuration: config,
                segments: [releaseText], scope: scope) { mock.current }
            fatalError("cached translation skipped privacy verification")
        } catch TranslationError.unverified {}
        mock.repository = good

        mock.requests = []
        try await service.probe(config)
        precondition(mock.requests.count == 1 && mock.requests.first?.url == endpoint)
        let longText = String(repeating: "Hello 🧪 ", count: 3000)
        let longSource = TranslationSource(repo: readme.repo, location: readme.location, text: longText)
        let chunks = try TranslationService.batches([longText])
        precondition(longSource.eligible && chunks.count > 3)
        precondition(chunks.flatMap { $0 }.map { $0.text }.joined() == longText)
        mock.document = file(longText); mock.requests = []
        let joined = try await translate(longSource)
        precondition(joined == [String(repeating: "这是译文 🧪", count: chunks.count)])
        precondition(mock.requests.count == chunks.count * 3)
        precondition(TranslationError.message(TranslationError.http(401)).contains("密钥"))

        var permit = TranslationPermit<String>()
        let requestID = UUID()
        permit.issue(for: "one", request: requestID)
        precondition(!permit.consume(for: "two", request: requestID))
        precondition(!permit.consume(for: "one", request: UUID()))
        precondition(permit.consume(for: "one", request: requestID))
        precondition(!permit.consume(for: "one", request: requestID))
        permit.issue(for: "one", request: requestID); permit.revoke()
        precondition(!permit.consume(for: "one", request: requestID))

        let resumeScope = TranslationService.Scope(generation: UUID(), settings: UUID())
        let interrupted = MockTransport(); interrupted.document = file(longText)
        var posts = 0
        var failSecond = true
        let resuming = TranslationService { request, limit in
            let response = try await interrupted.send(request, limit: limit)
            if request.httpMethod == "POST" {
                posts += 1
                if posts == 2 && failSecond { throw URLError(.timedOut) }
            }
            return response
        }
        func resume(confirmed: Bool = false) async throws -> [String] {
            try await resuming.translate(source: longSource, repositoryURL: repoURL, configuration: config,
                segments: [longText], scope: resumeScope, confirmedRetry: confirmed) { true }
        }
        do { _ = try await resume(); fatalError("second POST should fail") }
        catch let error as URLError { precondition(error.code == .timedOut) }
        precondition(posts == 2)
        do { _ = try await resume(); fatalError("uncertain POST silently retried") }
        catch TranslationError.blockedRetry(let firstFailure) {
            precondition(firstFailure.contains("第 2/") && firstFailure.contains("AI 请求或接收响应"))
            precondition(firstFailure.contains("超时") && firstFailure.contains("-1001"))
        }
        precondition(posts == 2)
        failSecond = false; interrupted.requests = []
        let resumed = try await resume(confirmed: true)
        precondition(resumed == joined && posts == chunks.count + 1)
        let methods = interrupted.requests.map { $0.httpMethod ?? "" }
        precondition(methods == Array(repeating: ["GET", "GET", "POST"], count: chunks.count - 1).flatMap { $0 })

        let limiter = TranslationLimiter(limit: 1)
        var anotherAcquired = false
        try await limiter.acquire()
        let queued = Task { @MainActor in
            try await limiter.acquire(); anotherAcquired = true; limiter.release()
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        precondition(!anotherAcquired)
        queued.cancel()
        do { try await queued.value; fatalError("canceled waiter acquired") } catch is CancellationError {}
        limiter.release(); try await limiter.acquire(); limiter.release()

        var presentation = TranslationPresentation<String>()
        presentation.begin("one"); precondition(presentation.rendered(for: "one") == nil)
        presentation.fail(for: "one"); precondition(presentation.failed && presentation.rendered(for: "one") == nil)
        presentation.begin("one"); presentation.succeed("译文", for: "one")
        precondition(!presentation.failed && presentation.rendered(for: "one") == "译文")
        presentation.toggle(for: "one"); precondition(presentation.rendered(for: "one") == nil)
        presentation.toggle(for: "one"); precondition(presentation.rendered(for: "one") == "译文")
        presentation.begin("two"); presentation.succeed("过期", for: "one")
        precondition(presentation.rendered(for: "one") == nil && presentation.rendered(for: "two") == nil)

        let markdown = "# Hello 🧪\n\n[link][ref] and `literal`.\n\n```swift\nprint(\"中文\")\n```\n\n![badge](https://img.invalid/x.png)\n\n<script>raw_payload()</script>\n\n[ref]: ../manual.md\n"
        let segments = try TranslationMarkdown.segments(in: markdown)
        precondition(segments.contains("Hello 🧪") && segments.contains("link"))
        for protected in ["../manual.md", "literal", "print", "badge", "raw_payload"] {
            precondition(!segments.joined().contains(protected))
        }
        let html = try TranslationMarkdown.html(for: markdown, translations: segments.map { _ in "译文 <img src='new'> [x](https://new.invalid) 🧪" })
        precondition(html.contains("href=\"../manual.md\"") && html.contains("<code>literal</code>"))
        precondition(html.contains("print(&quot;中文&quot;)") && html.contains("译文") && html.contains("🧪"))
        precondition(html.contains("&lt;img") && !html.contains("<script>") && !html.contains("href=\"https://new.invalid"))
        print("PASS offline translation privacy, Unicode, Markdown, cancellation and original/translation switch")
    }
}
