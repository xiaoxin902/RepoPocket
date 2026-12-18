import Foundation
import SwiftUI

struct SavedWorkflowLog: Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    let date: Date
    let size: Int
}

/// The ZIP itself is the record. No absolute paths or server download URLs are persisted.
enum WorkflowLogDownloads {
    private static func folder(account: String) throws -> URL {
        guard !account.isEmpty, account.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw AppError(text: "请登录 GitHub 账号后使用日志下载。")
        }
        return try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: false)
            .appendingPathComponent("WorkflowLogDownloads", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    static func save(_ source: URL, account: String) throws -> URL {
        try Task.checkCancellation()
        _ = try WorkflowLogArchiveRules.downloadedEntries(source)
        let parent = try folder(account: account)
        let fm = FileManager.default
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        var root = parent.deletingLastPathComponent()
        var attributes = URLResourceValues(); attributes.isExcludedFromBackup = true
        try root.setResourceValues(attributes)
        let id = UUID().uuidString
        let staging = parent.appendingPathComponent("." + id, isDirectory: true)
        let destination = parent.appendingPathComponent(id, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        let staged = staging.appendingPathComponent(source.lastPathComponent)
        try fm.moveItem(at: source, to: staged)
        try fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: staged.path)
        try Task.checkCancellation()
        try fm.moveItem(at: staging, to: destination)
        return destination.appendingPathComponent(staged.lastPathComponent)
    }

    static func list(account: String) throws -> [SavedWorkflowLog] {
        let parent = try folder(account: account)
        let fm = FileManager.default
        guard fm.fileExists(atPath: parent.path) else { return [] }
        let directoryKeys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let fileKeys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .creationDateKey]
        var logs: [SavedWorkflowLog] = []
        for record in try fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: Array(directoryKeys), options: [.skipsHiddenFiles]) {
            try Task.checkCancellation()
            guard UUID(uuidString: record.lastPathComponent) != nil,
                  let values = try? record.resourceValues(forKeys: directoryKeys),
                  values.isDirectory == true, values.isSymbolicLink != true else { continue }
            for file in try fm.contentsOfDirectory(at: record, includingPropertiesForKeys: Array(fileKeys), options: [.skipsHiddenFiles]) {
                guard file.pathExtension == "zip", let values = try? file.resourceValues(forKeys: fileKeys),
                      values.isRegularFile == true, values.isSymbolicLink != true,
                      let size = values.fileSize, size > 0 else { continue }
                logs.append(SavedWorkflowLog(url: file, date: values.creationDate ?? .distantPast, size: size))
            }
        }
        return logs.sorted { $0.date == $1.date ? $0.url.path < $1.url.path : $0.date > $1.date }
    }
}

@MainActor struct WorkflowLogDownloadsView: View {
    @ObservedObject var api: GitHub
    @State private var logs: [SavedWorkflowLog] = []
    @State private var loaded = false
    @State private var error = ""
    @State private var share: SharedFile?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            if api.isCurrentSession {
                ForEach(logs) { log in
                    HStack(spacing: 4) {
                        NavigationLink {
                            DownloadedWorkflowLogArchiveView(api: api, file: log.url)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(log.url.lastPathComponent).lineLimit(2)
                                Text(log.date.formatted(date: .abbreviated, time: .shortened) + " · " +
                                    ByteCountFormatter.string(fromByteCount: Int64(log.size), countStyle: .file))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            guard api.isCurrentSession else { return }
                            guard FileManager.default.fileExists(atPath: log.url.path) else { error = "文件已不存在，请刷新列表。"; return }
                            share = SharedFile(url: log.url)
                        } label: {
                            Image(systemName: "square.and.arrow.up").font(.caption)
                                .frame(width: 44, height: 44)
                        }.buttonStyle(.borderless).accessibilityLabel("分享 \(log.url.lastPathComponent)")
                    }
                }
                if loaded && logs.isEmpty && error.isEmpty { Text("还没有下载的日志。") }
                if !loaded { ProgressView("正在读取下载列表…") }
                if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("下载列表")
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $share) { item in if api.isCurrentSession { ShareSheet(url: item.url) } }
        .onReceive(NotificationCenter.default.publisher(for: .githubAccountChanged)) { _ in
            logs = []; share = nil; dismiss()
        }
    }
    private func load() async {
        guard api.isCurrentSession else { return }
        let account = api.accountID
        error = ""
        let worker = Task.detached(priority: .utility) { try WorkflowLogDownloads.list(account: account) }
        do {
            let files = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
            try Task.checkCancellation(); guard api.isCurrentSession else { return }
            logs = files; loaded = true
        } catch {
            if api.isCurrentSession, !Task.isCancelled { self.error = error.localizedDescription; loaded = true }
        }
    }
}

@MainActor private struct DownloadedWorkflowLogArchiveView: View {
    @ObservedObject var api: GitHub
    let file: URL
    @State private var entries: [DownloadedLogEntry] = []
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            if api.isCurrentSession {
                ForEach(entries) { entry in
                    NavigationLink {
                        DownloadedWorkflowLogTextView(api: api, file: file, entry: entry)
                    } label: { Text(entry.path) }
                }
                if !error.isEmpty { Text(error) }
                else if entries.isEmpty { ProgressView("正在读取 ZIP…") }
            }
        }
        .navigationTitle("日志文件")
        .task {
            guard api.isCurrentSession else { return }
            let url = file
            let worker = Task.detached(priority: .utility) { try WorkflowLogArchiveRules.downloadedEntries(url) }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                try Task.checkCancellation(); guard api.isCurrentSession else { return }
                entries = result
            } catch { if api.isCurrentSession, !Task.isCancelled { self.error = error.localizedDescription } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .githubAccountChanged)) { _ in entries = []; dismiss() }
    }
}

@MainActor private struct DownloadedWorkflowLogTextView: View {
    @ObservedObject var api: GitHub
    let file: URL
    let entry: DownloadedLogEntry
    @State private var text: String?
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Group {
            if api.isCurrentSession {
                if let text { WorkflowLogReader(rawText: text) }
                else if !error.isEmpty { Text(error).padding() }
                else { ProgressView("正在读取日志…") }
            }
        }
        .navigationTitle(entry.path.split(separator: "/").last.map(String.init) ?? "日志")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard api.isCurrentSession else { return }
            let url = file, selection = entry
            let worker = Task.detached(priority: .utility) { try WorkflowLogArchiveRules.readDownloadedEntry(url, selection: selection) }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                try Task.checkCancellation(); guard api.isCurrentSession else { return }
                text = result
            } catch { if api.isCurrentSession, !Task.isCancelled { self.error = error.localizedDescription } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .githubAccountChanged)) { _ in text = nil; dismiss() }
    }
}
