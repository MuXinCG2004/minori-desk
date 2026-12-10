import SwiftUI

struct GPUWatchPanelView: View {
    let state: GPUWatchSnapshotState?
    let now: Date
    let isCollecting: Bool
    let configurationError: String?
    let refresh: () -> Void
    let openConfiguration: () -> Void

    @State private var expandedServerID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            toolbar
            if let configurationError {
                Label(configurationError, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GPUPalette.warning)
                    .lineLimit(2)
                    .help(configurationError)
            }
            content
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(GPUPalette.ink)
    }

    private var toolbar: some View {
        HStack(spacing: 5) {
            if case .ready(let snapshot) = state {
                let current = snapshot.servers.lazy.filter {
                    $0.sample != nil && $0.warning == nil && !$0.isStale(at: now, staleAfter: snapshot.staleAfter)
                }.count
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(snapshot.servers.count) 台服务器")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(current) 台数据可用")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(GPUPalette.subdued)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 3)
            toolbarButton(isCollecting ? "采集中" : "刷新", icon: "arrow.clockwise",
                          help: isCollecting ? "正在采集 GPU 数据" : "采集最新的 GPU 数据", action: refresh)
                .disabled(isCollecting)
            toolbarButton("设置", icon: "gearshape", help: "添加或编辑服务器",
                          accessibilityLabel: "服务器设置", action: openConfiguration)
        }
        .frame(height: 32)
    }

    private func toolbarButton(_ title: String, icon: String, help: String,
                               accessibilityLabel: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .medium))
                .labelStyle(.titleAndIcon)
                .fixedSize()
                .padding(.horizontal, 7)
                .frame(height: 25)
                .background(GPUPalette.paper, in: RoundedRectangle(cornerRadius: 4))
                .overlay {
                    RoundedRectangle(cornerRadius: 4).strokeBorder(GPUPalette.rule)
                        .allowsHitTesting(false)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel ?? title)
        .help(help)
    }

    @ViewBuilder private var content: some View {
        switch state {
        case nil:
            loading
        case .missing where isCollecting, .unreadable where isCollecting:
            loading
        case .missing:
            empty("暂无 GPU 数据", detail: "点击「刷新」开始采集，或通过「设置」检查服务器。")
        case .empty:
            empty("尚未配置服务器", detail: "通过「设置」添加 NVIDIA GPU 服务器。")
        case .unreadable:
            empty("无法读取 GPU 数据", detail: "请检查服务器设置，再点击「刷新」重试。")
        case .ready(let snapshot):
            serverList(snapshot)
        }
    }

    private var loading: some View {
        VStack(spacing: 7) {
            if isCollecting { ProgressView().controlSize(.small) }
            Text(isCollecting ? "正在采集 GPU 数据…" : "正在读取服务器设置…").font(.caption)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func serverList(_ snapshot: GPUWatchSnapshot) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(snapshot.servers) { server in
                        GPUWatchServerCard(server: server,
                                           stale: server.isStale(at: now, staleAfter: snapshot.staleAfter),
                                           expanded: expandedServerID == server.id) {
                            expandedServerID = expandedServerID == server.id ? nil : server.id
                        }
                        .id(server.id)
                    }
                }
                .padding(.trailing, 3)
                .padding(.bottom, 2)
            }
            .scrollIndicators(.visible)
            .onChange(of: expandedServerID) { id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { scroll.scrollTo(id, anchor: .top) }
            }
        }
    }

    private func empty(_ title: String, detail: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: "server.rack")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(GPUPalette.moss)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(GPUPalette.subdued)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GPUPalette.paper, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(GPUPalette.rule) }
    }
}

private struct GPUWatchServerCard: View {
    let server: GPUServerSnapshot
    let stale: Bool
    let expanded: Bool
    let toggle: () -> Void

    private var status: (label: String, color: Color) {
        if server.issue == .setup { return ("待配置", GPUPalette.warning) }
        if server.warning != nil { return ("采集异常", GPUPalette.warning) }
        if stale { return ("数据过期", GPUPalette.warning) }
        guard let sample = server.sample else { return ("待采集", GPUPalette.subdued) }
        if sample.devices.isEmpty { return ("无 GPU", GPUPalette.subdued) }
        return ("\(sample.devices.count) 张 GPU", GPUPalette.moss)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 7) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GPUPalette.subdued)
                        .accessibilityHidden(true)
                    Text(server.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 2)
                    Text(status.label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(status.color)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(status.color.opacity(0.10), in: Capsule())
                        .fixedSize()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(GPUPalette.subdued)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 8)
                .frame(height: 31)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(server.name)
            .accessibilityValue(server.warning ?? status.label)
            .accessibilityHint(expanded ? "收起服务器详情" : "展开服务器详情")
            .help(server.name)

            if expanded {
                detail
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }
        }
        .background(expanded ? GPUPalette.highlight : GPUPalette.paper,
                    in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5).strokeBorder(expanded ? GPUPalette.selectedRule : GPUPalette.rule)
                .allowsHitTesting(false)
        }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 6) {
            GPUPalette.rule.frame(height: 1)
            if let warning = server.warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(GPUPalette.warning)
                if server.issue == .hostKey {
                    Text("核对服务器指纹后，在终端用 SSH 确认主机密钥，再点击「刷新」。")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let sample = server.sample {
                Label("采集于 \(sample.date.formatted(Self.sampleDate))", systemImage: "clock")
                if stale {
                    Text("数据已过期").foregroundStyle(GPUPalette.warning)
                }
                if sample.devices.isEmpty {
                    Text("本次采集未发现 NVIDIA GPU。")
                }
                ForEach(sample.devices) { device in
                    GPUPalette.rule.frame(height: 1)
                    deviceRow(device)
                }
            } else {
                Text(server.warning == nil ? "正在等待首次采集。" : "暂无可显示的数据。")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(GPUPalette.subdued)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deviceRow(_ device: GPUReading) -> some View {
        let name = "\(device.index) · \(device.name)"
        let occupancy = stale || server.warning != nil ? .unknown : device.occupancy
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(name)
                    .fontWeight(.semibold)
                    .foregroundStyle(GPUPalette.ink)
                    .lineLimit(1)
                    .help(name)
                Spacer(minLength: 2)
                Text(occupancy.label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(occupancy == .occupied ? GPUPalette.moss : GPUPalette.subdued)
                    .fixedSize()
            }
            HStack(spacing: 10) {
                metric("利用率", device.utilizationText)
                metric("显存", device.memoryText)
                metric("温度", device.temperature.map { "\($0) °C" } ?? "—")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10))
            Text(value)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(GPUPalette.ink)
                .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let sampleDate = Date.FormatStyle.dateTime.month().day()
        .hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "zh_CN"))
}

enum GPUPalette {
    static let ink = Color(red: 0.26, green: 0.17, blue: 0.12)
    static let subdued = Color(red: 0.43, green: 0.31, blue: 0.23)
    static let moss = Color(red: 0.31, green: 0.40, blue: 0.27)
    static let warning = Color(red: 0.64, green: 0.25, blue: 0.11)
    static let paper = Color(red: 0.99, green: 0.93, blue: 0.81)
    static let highlight = Color(red: 1, green: 0.97, blue: 0.89)
    static let rule = Color(red: 0.56, green: 0.38, blue: 0.24).opacity(0.27)
    static let selectedRule = Color(red: 0.48, green: 0.36, blue: 0.23).opacity(0.48)
}
