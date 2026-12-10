import SwiftUI

struct GPUWatchConfigurationView: View {
    let servers: [GPUServerConfiguration]
    let passwordIDs: Set<UUID>
    let error: String?
    let onBack: () -> Void
    let onSave: (GPUServerConfiguration, GPUCredentialChange) -> Bool
    let onDelete: (UUID) -> Bool

    @State private var editor: Editor?

    private enum Editor: Hashable {
        case add
        case edit(UUID)

        var id: UUID? {
            if case let .edit(id) = self { return id }
            return nil
        }
    }

    var body: some View {
        Group {
            if let editor {
                let server = servers.first { $0.id == editor.id }
                GPUWatchServerEditor(
                    server: server, hasPassword: server.map { passwordIDs.contains($0.id) } ?? false,
                    error: error, onBack: { self.editor = nil },
                    onSave: { server, credential in
                        guard onSave(server, credential) else { return false }
                        self.editor = nil
                        return true
                    },
                    onDelete: { id in
                        guard onDelete(id) else { return false }
                        self.editor = nil
                        return true
                    }
                )
                .id(editor)
            } else {
                list
            }
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(GPUPalette.ink)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                GPUConfigurationBackButton(help: "返回 GPU 监控", action: onBack)
                Text("服务器设置")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 3)
                GPUConfigurationButton("添加", icon: "plus", primary: true) { editor = .add }
            }
            .frame(height: 31)
            if let error {
                GPUConfigurationError(message: error)
            }
            if servers.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(GPUPalette.moss)
                        .accessibilityHidden(true)
                    Text("尚未配置服务器").font(.system(size: 13, weight: .semibold))
                    Text("添加要监控的 NVIDIA GPU 服务器。")
                        .font(.system(size: 11))
                        .foregroundStyle(GPUPalette.subdued)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(GPUPalette.paper, in: RoundedRectangle(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(GPUPalette.rule) }
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(servers, id: \.id) { server in
                            serverRow(server)
                        }
                    }
                    .padding(.trailing, 3)
                }
                .scrollIndicators(.visible)
            }
        }
    }

    private func serverRow(_ server: GPUServerConfiguration) -> some View {
        let address = server.port == 22 ? server.destination : "\(server.destination) · \(server.port)"
        return Button {
            editor = .edit(server.id)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "server.rack")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GPUPalette.subdued)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(server.name).font(.system(size: 12, weight: .semibold))
                    Text(address).font(.system(size: 10)).foregroundStyle(GPUPalette.subdued)
                }
                .lineLimit(1)
                .truncationMode(.middle)
                Spacer(minLength: 3)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(GPUPalette.subdued)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .frame(height: 41)
            .background(GPUPalette.paper, in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(GPUPalette.rule) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(server.name)
        .accessibilityValue(address)
        .accessibilityHint("编辑服务器")
        .help(address)
    }
}

private struct GPUWatchServerEditor: View {
    let server: GPUServerConfiguration?
    let hasPassword: Bool
    let error: String?
    let onBack: () -> Void
    let onSave: (GPUServerConfiguration, GPUCredentialChange) -> Bool
    let onDelete: (UUID) -> Bool

    @State private var draft: GPUWatchServerDraft
    @State private var password = ""
    @State private var removePassword = false
    @State private var passwordForJumps: Bool
    @State private var confirmsDelete = false

    init(server: GPUServerConfiguration?, hasPassword: Bool, error: String?,
         onBack: @escaping () -> Void, onSave: @escaping (GPUServerConfiguration, GPUCredentialChange) -> Bool,
         onDelete: @escaping (UUID) -> Bool) {
        self.server = server
        self.hasPassword = hasPassword
        self.error = error
        self.onBack = onBack
        self.onSave = onSave
        self.onDelete = onDelete
        _draft = State(initialValue: GPUWatchServerDraft(server))
        _passwordForJumps = State(initialValue: server?.passwordForJumps ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                GPUConfigurationBackButton(help: "返回服务器列表", action: onBack)
                Text(server == nil ? "添加服务器" : "编辑服务器")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 3)
                GPUConfigurationButton("保存", icon: "checkmark", primary: true, action: save)
                    .disabled(proposedConfiguration == nil || confirmsDelete)
            }
            .frame(height: 31)

            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    fields.disabled(confirmsDelete)
                    if let error {
                        GPUConfigurationError(message: error)
                    } else if let validation = draft.validation {
                        Text(validation)
                            .font(.system(size: 10))
                            .foregroundStyle(GPUPalette.subdued)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.trailing, 4)
                .padding(.bottom, 2)
            }
            .scrollIndicators(.visible)

            if let server {
                deletionControls(server)
            }
        }
        .onSubmit(save)
        .onDisappear { password = "" }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 5) {
            fieldRow("名称") {
                TextField("显示名称", text: $draft.name)
                    .accessibilityLabel("服务器名称")
            }
            fieldRow("SSH 地址") {
                TextField("主机、SSH 别名或用户@主机", text: $draft.destination)
                    .accessibilityLabel("SSH 地址")
            }
            fieldRow("端口") {
                TextField("22", text: $draft.port)
                    .frame(width: 46)
                    .accessibilityLabel("SSH 端口")
                    .accessibilityHint("1 至 65535")
                Text("跳板")
                    .font(.system(size: 10, weight: .medium))
                    .accessibilityHidden(true)
                TextField("SSH 跳板，选填", text: $draft.jump)
                    .accessibilityLabel("SSH 跳板，选填")
                    .help("支持主机、SSH 别名或逗号分隔的跳板链")
            }
            fieldRow("SSH 密码") {
                SecureField(hasPassword ? "留空保留已存密码" : "选填，可使用 SSH 密钥", text: $password)
                    .accessibilityLabel("SSH 密码，选填")
                    .help(hasPassword ? "留空保留钥匙串里的密码。"
                          : "留空可使用本机 SSH 密钥或代理。填写的密码保存在系统钥匙串。")
                    .disabled(removePassword)
            }
            if hasPassword {
                Toggle("移除已保存密码", isOn: $removePassword)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10))
                    .padding(.leading, 60)
                    .onChange(of: removePassword) { removing in
                        if removing { password = "" }
                    }
            }
            if canUsePasswordForJumps {
                Toggle("跳板共用此密码", isOn: $passwordForJumps)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10))
                    .padding(.leading, 60)
            }
        }
        .controlSize(.small)
    }

    private func fieldRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 55, alignment: .leading)
                .accessibilityHidden(true)
            content()
        }
        .frame(height: 24)
    }

    private func deletionControls(_ server: GPUServerConfiguration) -> some View {
        HStack(spacing: 6) {
            if confirmsDelete {
                Text("删除服务器及其保存的密码？")
                    .font(.system(size: 10))
                    .foregroundStyle(GPUPalette.warning)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                GPUConfigurationButton("取消") { confirmsDelete = false }
                GPUConfigurationButton("确认删除", destructive: true) { _ = onDelete(server.id) }
            } else {
                GPUConfigurationButton("删除服务器", icon: "trash", destructive: true) { confirmsDelete = true }
                Spacer(minLength: 0)
            }
        }
        .padding(.bottom, 3)
    }

    private var canUsePasswordForJumps: Bool {
        !draft.jump.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !removePassword && (hasPassword || !password.isEmpty)
    }

    private var proposedConfiguration: GPUServerConfiguration? {
        draft.validConfiguration(passwordForJumps: canUsePasswordForJumps && passwordForJumps)
    }

    private func save() {
        guard !confirmsDelete, let configuration = proposedConfiguration else { return }
        let change: GPUCredentialChange
        if hasPassword && removePassword {
            change = .remove
        } else if password.isEmpty {
            change = .unchanged
        } else {
            change = .set(password)
        }
        if onSave(configuration, change) { password = "" }
    }
}

private struct GPUWatchServerDraft {
    let id: UUID
    var name: String
    var destination: String
    var port: String
    var jump: String

    init(_ server: GPUServerConfiguration?) {
        id = server?.id ?? UUID()
        name = server?.name ?? ""
        destination = server?.destination ?? ""
        port = String(server?.port ?? 22)
        jump = server?.jump ?? ""
    }

    var validation: String? {
        if trimmed(name).isEmpty || trimmed(destination).isEmpty { return "请填写名称和 SSH 地址。" }
        guard let configuration = configurationWithValidPort() else { return "端口请输入 1–65535。" }
        if !configuration.isValid { return "请检查名称、SSH 地址或跳板格式。" }
        return nil
    }

    func validConfiguration(passwordForJumps: Bool) -> GPUServerConfiguration? {
        guard let configuration = configurationWithValidPort(passwordForJumps: passwordForJumps),
              configuration.isValid else { return nil }
        return configuration
    }

    private func configurationWithValidPort(passwordForJumps: Bool = false) -> GPUServerConfiguration? {
        guard let port = Int(trimmed(port)), (1...65535).contains(port) else { return nil }
        return GPUServerConfiguration(id: id, name: trimmed(name), destination: trimmed(destination),
                                      port: port, jump: trimmed(jump), passwordForJumps: passwordForJumps)
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct GPUConfigurationBackButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(GPUPalette.paper, in: RoundedRectangle(cornerRadius: 4))
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(GPUPalette.rule) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(help)
        .help(help)
    }
}

private struct GPUConfigurationButton: View {
    let title: String
    let icon: String?
    let primary: Bool
    let destructive: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, icon: String? = nil, primary: Bool = false,
         destructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.primary = primary
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(role: destructive ? .destructive : nil, action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).accessibilityHidden(true) }
                Text(title)
            }
            .font(.system(size: 11, weight: .medium))
            .fixedSize()
            .padding(.horizontal, 7)
            .frame(height: 24)
            .foregroundStyle(primary && enabled ? GPUPalette.highlight
                             : destructive ? GPUPalette.warning : GPUPalette.ink)
            .background(primary && enabled ? GPUPalette.moss : GPUPalette.paper,
                        in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(GPUPalette.rule) }
            .opacity(enabled ? 1 : 0.60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct GPUConfigurationError: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(GPUPalette.warning)
            .fixedSize(horizontal: false, vertical: true)
    }
}
