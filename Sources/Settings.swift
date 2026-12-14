import SwiftUI

struct TranslationSettings: View {
    let close: () -> Void
    @State private var address = ""
    @State private var model = ""
    @State private var key = ""
    @State private var savedAddress: String?
    @State private var operation: Task<Void, Never>?
    @State private var notice = ""
    @State private var failed = false
    @State private var confirmRemoval = false

    private var reuse: Bool {
        savedAddress != nil && (try? Provider.normalize(address)) == savedAddress
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 4) {
                    Text("整句翻译").font(.title2.bold())
                    Text("英语 → 简体中文  ·  OpenAI 兼容接口").foregroundStyle(.secondary)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text("Base URL")
                    TextField("https://api.openai.com/v1", text: $address)
                }
                GridRow {
                    Text("模型")
                    TextField("服务商提供的模型 ID", text: $model)
                }
                GridRow {
                    Text("API Key")
                    SecureField(reuse ? "已存入钥匙串，留空沿用" : "输入当前服务的密钥", text: $key)
                }
            }
            .textFieldStyle(.roundedBorder).controlSize(.large)
            .disabled(operation != nil)
            .onChange(of: address) { _ in notice = "" }
            .onChange(of: model) { _ in notice = "" }
            .onChange(of: key) { _ in notice = "" }

            VStack(alignment: .leading, spacing: 5) {
                Label("单词离线查询，短语和句子会发送到你指定的服务。", systemImage: "lock.shield")
                Text("测试会发送一条固定例句，可能产生费用。测试后请点击保存。")
            }
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("测试连接") { perform(.test) }.disabled(operation != nil)
                if operation != nil { ProgressView().controlSize(.small) }
                Text(notice).font(.callout).foregroundStyle(failed ? Color.red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(height: 40, alignment: .leading)
            Divider()
            HStack {
                if savedAddress != nil {
                    Button("移除配置", role: .destructive) { confirmRemoval = true }
                        .disabled(operation != nil)
                }
                Spacer()
                Button("取消", action: close).keyboardShortcut(.cancelAction)
                Button("保存") { perform(.save) }.keyboardShortcut(.defaultAction)
                    .disabled(operation != nil)
            }
        }
        .padding(24).frame(width: 490)
        .onAppear { perform(.load) }
        .onDisappear { operation?.cancel(); key = "" }
        .alert("移除翻译配置？", isPresented: $confirmRemoval) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { perform(.remove) }
        } message: {
            Text("这会删除 TapTap 在钥匙串中保存的配置。单词查询和智能复制不受影响。")
        }
    }

    private enum Action { case load, save, test, remove }

    @MainActor private func perform(_ action: Action) {
        guard operation == nil else { return }
        notice = ""
        failed = false
        operation = Task { @MainActor in
            defer { operation = nil }
            do {
                let store = ProviderStore.shared
                switch action {
                case .load:
                    if let profile = try await store.load() {
                        address = profile.baseURL
                        model = profile.model
                        savedAddress = profile.baseURL
                    }
                case .remove:
                    try await store.clear()
                    savedAddress = nil
                    address = ""
                    key = ""
                    model = ""
                case .save, .test:
                    let saved = key.isEmpty && reuse ? try await store.load() : nil
                    try Task.checkCancellation()
                    let profile = try Provider(baseURL: address, model: model, key: key, saved: saved)
                    if action == .save {
                        try await store.save(profile)
                        if !Task.isCancelled { close() }
                    } else {
                        _ = try await SentenceTranslator.shared.translate(SentenceTranslator.sample, provider: profile)
                        if !Task.isCancelled { notice = "连接成功，已收到模型回复。" }
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                notice = TranslationFailure.describe(error)
            }
        }
    }
}
