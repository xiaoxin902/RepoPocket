import SwiftUI
import Security

@MainActor final class TranslationSettings: ObservableObject {
    static let shared = TranslationSettings()
    private static let addressKey = "translation.address.v1"
    private static let modelKey = "translation.model.v1"
    private static let enabledKey = "translation.enabled.v1"
    @Published private(set) var revision = UUID()
    private(set) var address: String
    private(set) var model: String
    private(set) var enabled: Bool
    private(set) var configuration: TranslationConfiguration?

    private init() {
        let defaults = UserDefaults.standard
        let address = defaults.string(forKey: Self.addressKey) ?? ""
        let model = defaults.string(forKey: Self.modelKey) ?? ""
        let configuration = TranslationConfiguration(address: address, model: model, key: TranslationKeychain.read(address: address))
        self.address = address; self.model = model; self.configuration = configuration
        self.enabled = defaults.bool(forKey: Self.enabledKey) && configuration != nil
    }

    func save(address: String, model: String, newKey: String) -> Bool {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        // Changing providers requires deliberate re-entry rather than sending a saved key to a new host.
        let key = newKey.isEmpty && address == self.address ? configuration?.key ?? "" : newKey
        guard let config = TranslationConfiguration(address: address, model: model, key: key) else { return false }
        setEnabled(false)
        guard TranslationKeychain.write(config.key, address: address) else { return false }
        self.address = address; self.model = model; self.configuration = config
        let defaults = UserDefaults.standard
        defaults.set(address, forKey: Self.addressKey); defaults.set(model, forKey: Self.modelKey)
        revision = UUID()
        return true
    }

    func setEnabled(_ enabled: Bool) {
        self.enabled = enabled && configuration != nil
        UserDefaults.standard.set(self.enabled, forKey: Self.enabledKey)
        revision = UUID()
    }

    func clearKey() -> Bool {
        setEnabled(false)
        guard TranslationKeychain.clear() else { return false }
        configuration = nil; revision = UUID()
        return true
    }
}

private enum TranslationKeychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.wm0104.RepoPocket.translation",
         kSecAttrAccount as String: "provider-api-key"]
    }

    private struct StoredKey: Codable { let address: String; let key: String }

    static func read(address: String) -> String {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &value) == errSecSuccess, let data = value as? Data else { return "" }
        guard let stored = try? JSONDecoder().decode(StoredKey.self, from: data), stored.address == address else { return "" }
        return stored.key
    }

    static func write(_ value: String, address: String) -> Bool {
        guard let data = try? JSONEncoder().encode(StoredKey(address: address, key: value)) else { return false }
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    static func clear() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

@MainActor struct TranslationSettingsView: View {
    @ObservedObject private var settings = TranslationSettings.shared
    @State private var address = ""
    @State private var model = ""
    @State private var key = ""
    @State private var status = ""
    @State private var confirmEnable = false
    @State private var testing = false

    private func testConnection() {
        guard !dirty, let config = settings.configuration else { return }
        let revision = settings.revision
        testing = true; status = "正在测试连接…"
        Task { @MainActor in
            defer { testing = false }
            do {
                try await TranslationService().probe(config)
                if revision == settings.revision { status = "连接成功，模型已返回有效格式。" }
            } catch {
                if revision == settings.revision { status = TranslationError.message(error) }
            }
        }
    }

    private var dirty: Bool { address != settings.address || model != settings.model || !key.isEmpty }

    var body: some View {
        Form {
            Section {
                TextField("HTTPS API 地址", text: $address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("模型", text: $model).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField(settings.configuration == nil ? "AI API 密钥（非 GitHub Token）" : "更换密钥（留空保留）", text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("保存配置") {
                    if settings.save(address: address, model: model, newKey: key) {
                        key = ""; address = settings.address; model = settings.model
                        status = "配置已保存。若要自动翻译，请重新启用。"
                    } else { status = "请检查 HTTPS 地址、模型和密钥；更换地址时须重新输入密钥。也可能无法写入钥匙串。" }
                }.disabled(!dirty && settings.configuration != nil)
                Button(testing ? "测试中…" : "测试连接", action: testConnection)
                    .disabled(testing || dirty || settings.configuration == nil)
                Text("先保存配置。测试仅向服务发送一句示例，可能计费。")
                    .font(.caption).foregroundStyle(.secondary)
                if settings.configuration != nil {
                    Button("清除 AI 密钥", role: .destructive) {
                        status = settings.clearKey() ? "密钥已清除。" : "无法清除钥匙串密钥；自动翻译已关闭。"
                        key = ""
                    }
                }
            } header: { Text("OpenAI 兼容服务") } footer: {
                Text("可填 API 基址（例如 https://api.example.com/v1）或完整 chat/completions 地址。AI 密钥仅保存在本机钥匙串。")
            }
            Section {
                Toggle("自动翻译为简体中文", isOn: Binding(get: { settings.enabled }, set: { value in
                    if value { confirmEnable = true } else { settings.setEnabled(false) }
                })).disabled(!settings.enabled && (dirty || settings.configuration == nil))
            } header: { Text("授权") } footer: {
                Text("启用后，已核验为公开的 README 和已发布 Release 正文会发送到所选第三方服务。不会发送 GitHub Token、账号或独立的仓库元数据。长文分段请求，可能多次计费。超过 128 KiB 或无法核验时保留原文。关闭自动翻译后仍可手动确认单次翻译。")
            }
            if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
        }
        .navigationTitle("AI 翻译").navigationBarTitleDisplayMode(.inline)
        .onAppear { address = settings.address; model = settings.model }
        .confirmationDialog("允许向所选服务发送已核验的公开正文？", isPresented: $confirmEnable, titleVisibility: .visible) {
            Button("允许并启用") { if !dirty { settings.setEnabled(true) } }
            Button("取消", role: .cancel) {}
        }
    }
}
