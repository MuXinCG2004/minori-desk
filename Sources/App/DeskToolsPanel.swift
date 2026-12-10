import AppKit
import SwiftUI

struct DeskToolsState: Equatable {
    let phase: String
    let countdown: String?
    let isPaused: Bool
    let staysAwake: Bool
    let isMuted: Bool
    let voiceEnabled: Bool
    let noiseEnabled: Bool
    let noiseUnavailable: Bool
    let noiseVolumeIndex: Int?
    let scaleIndex: Int
    let autoTea: Bool
    let isStudying: Bool
    let isTimedBreak: Bool
    let focusSettings: PomodoroSettings
}

enum DeskToolAction {
    case startFocus(PomodoroSettings), pauseFocus, skipPhase, endFocus
    case tasks, gpu, captureReference, openLatestReference, stayAwake
    case toggleMute, toggleVoice, toggleNoise, selectNoiseVolume(Int), selectScale(Int), toggleAutoTea
    case focusHistory, saySomething, speakOfficial, playMotion(Motion)
}

private enum DeskToolsPage {
    case tools, settings, interactions, pomodoro, todo, gpu

    var title: String {
        switch self {
        case .tools: return "实乃理的书桌"
        case .settings, .interactions: return "书桌设置"
        case .pomodoro: return "番茄钟"
        case .todo: return "待办"
        case .gpu: return "GPU 监控"
        }
    }
}

@MainActor
final class DeskToolsPanel {
    private let window = DeskToolsWindow(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: true
    )
    private var model: DeskToolsModel?
    private var anchor = NSRect.zero
    private var screen: NSScreen?
    private var localMonitor: Any?
    private var globalMonitor: Any?

    var isVisible: Bool { window.isVisible }

    func bringForward() {
        guard isVisible else { return }
        window.makeKeyAndOrderFront(nil)
    }

    func openSettings() {
        showPage(.settings)
        bringForward()
    }

    init() {
        window.title = "实乃理的书桌"
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.isMovable = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.onCancel = { [weak self] in self?.close() }
    }

    func toggle(beside anchor: NSRect, on screen: NSScreen?, scale: CGFloat, state: DeskToolsState,
                todoContent: @escaping () -> AnyView, gpuContent: @escaping () -> AnyView,
                onAction: @escaping (DeskToolAction) -> Void) {
        if isVisible {
            close()
            return
        }

        self.anchor = anchor
        self.screen = screen
        let model = DeskToolsModel(state: state, scale: scale)
        self.model = model
        window.contentView = NSHostingView(rootView: DeskToolsBoard(
            model: model,
            todoContent: todoContent,
            gpuContent: gpuContent,
            onClose: { [weak self] in self?.close() },
            onReferenceToggle: { [weak self] in self?.toggleReference() },
            onPageChange: { [weak self] in self?.showPage($0) },
            onAction: onAction
        ))
        resize()
        window.makeKeyAndOrderFront(nil)
        monitorOutsideClicks()
    }

    func update(_ state: DeskToolsState) {
        guard let model, model.state != state else { return }
        let previousHeight = model.height
        if model.state.focusSettings != state.focusSettings {
            model.focusDraft = DeskFocusDraft(state.focusSettings)
        }
        model.state = state
        if model.height != previousHeight { resize() }
    }

    func reposition(from previousAnchor: NSRect, beside anchor: NSRect, on screen: NSScreen?, scale: CGFloat) {
        guard let model else { return }
        if self.anchor == previousAnchor {
            self.anchor = anchor
            self.screen = screen
        }
        model.scale = scale
        resize()
    }

    func close() {
        window.orderOut(nil)
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
        window.contentView = nil
        model = nil
        screen = nil
    }

    private func toggleReference() {
        guard let model else { return }
        model.referenceExpanded.toggle()
        resize()
    }

    private func showPage(_ page: DeskToolsPage) {
        guard let model, model.page != page else { return }
        let previousHeight = model.height
        model.page = page
        if model.height != previousHeight { resize() }
    }

    private func resize() {
        guard let model else { return }
        let size = NSSize(width: DeskToolsBoard.width * model.scale, height: model.height * model.scale)
        let visible = (screen ?? NSScreen.main)?.visibleFrame
        let gap: CGFloat = 12
        let left: CGFloat = anchor.minX - size.width - gap
        let right: CGFloat = anchor.maxX + gap
        var x = left
        var y = anchor.midY - size.height / 2
        if let visible {
            let margin: CGFloat = 8
            let minX = visible.minX + margin
            let maxX = max(minX, visible.maxX - size.width - margin)
            let minY = visible.minY + margin
            let maxY = max(minY, visible.maxY - size.height - margin)
            if anchor.minY >= visible.maxY - 4 {
                x = anchor.maxX - size.width
                y = anchor.minY - size.height - gap
            } else if left < minX, right <= maxX || anchor.midX < visible.midX {
                x = right
            }
            x = min(max(x, minX), maxX)
            y = min(max(y, minY), maxY)
        }
        window.setFrame(NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: size), display: true)
    }

    private func monitorOutsideClicks() {
        let mouseDown: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseDown.union(.keyDown)) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53, event.window === self.window else { return event }
                self.close()
                return nil
            }
            let pointer = NSEvent.mouseLocation
            if event.window === self.window || self.anchor.contains(pointer) || self.isInMenuBar(pointer) {
                return event
            }
            if let level = event.window?.level, level.rawValue >= NSWindow.Level.statusBar.rawValue {
                return event
            }
            self.close()
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDown) { [weak self] _ in
            let pointer = NSEvent.mouseLocation
            DispatchQueue.main.async {
                guard let self, !self.isInMenuBar(pointer) else { return }
                self.close()
            }
        }
    }

    private func isInMenuBar(_ point: NSPoint) -> Bool {
        NSScreen.screens.contains { $0.frame.contains(point) && point.y >= $0.visibleFrame.maxY }
    }
}

private final class DeskToolsWindow: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

private final class DeskToolsModel: ObservableObject {
    @Published var state: DeskToolsState
    @Published var focusDraft: DeskFocusDraft
    @Published var referenceExpanded = false
    @Published var scale: CGFloat
    @Published var page = DeskToolsPage.tools

    var height: CGFloat {
        guard page == .tools else { return 302 }
        return 302 + (state.countdown == nil ? 0 : 39) + (referenceExpanded ? 34 : 0)
    }

    init(state: DeskToolsState, scale: CGFloat) {
        self.state = state
        focusDraft = DeskFocusDraft(state.focusSettings)
        self.scale = scale
    }
}

private struct DeskFocusDraft {
    var focusMinutes: String
    var restMinutes: String
    var rounds: String

    init(_ settings: PomodoroSettings) {
        focusMinutes = String(settings.focusMinutes)
        restMinutes = String(settings.restMinutes)
        rounds = String(settings.rounds)
    }

    var settings: PomodoroSettings? {
        guard let focus = Self.number(focusMinutes, in: PomodoroSettings.focusRange),
              let rest = Self.number(restMinutes, in: PomodoroSettings.restRange),
              let rounds = Self.number(rounds, in: PomodoroSettings.roundRange) else { return nil }
        return PomodoroSettings(focusMinutes: focus, restMinutes: rest, rounds: rounds)
    }

    static func number(_ input: String, in range: ClosedRange<Int>) -> Int? {
        let normalized = input.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? input
        guard let value = Int(normalized.trimmingCharacters(in: .whitespacesAndNewlines)),
              range.contains(value) else { return nil }
        return value
    }
}

private enum DeskDurationMode: CaseIterable {
    case focus, rest

    var title: String { self == .focus ? "专注" : "休息" }

    var range: ClosedRange<Int> {
        self == .focus ? PomodoroSettings.focusRange : PomodoroSettings.restRange
    }

    var minutes: WritableKeyPath<DeskFocusDraft, String> {
        self == .focus ? \.focusMinutes : \.restMinutes
    }
}

private struct DeskDurationDrag {
    static let limit = 135.0
    private var angle: Double?

    static func angle(for minutes: Int, in range: ClosedRange<Int>) -> Double {
        let progress = Double(minutes - range.lowerBound) / Double(max(1, range.upperBound - range.lowerBound))
        return (2 * progress - 1) * limit
    }

    mutating func update(at location: CGPoint, in size: CGSize, range: ClosedRange<Int>) -> Int? {
        let offsetX = location.x - size.width / 2
        let offsetY = location.y - size.height / 2
        guard hypot(offsetX, offsetY) >= min(size.width, size.height) * 0.20 else { return nil }
        let raw = Double(atan2(offsetX, -offsetY)) * 180 / .pi
        let limit = Self.limit
        let travel: Double
        if let angle {
            // Keep the drag continuous through ±180° before clamping it to the active arc.
            travel = raw + 360 * ((angle - raw) / 360).rounded()
        } else {
            guard abs(raw) <= limit + 9 else { return nil }
            travel = raw
        }
        angle = travel
        let position = min(limit, max(-limit, travel))
        let progress = (position + limit) / (2 * limit)
        let minutes = Double(range.upperBound - range.lowerBound) * progress
        return range.lowerBound + Int(minutes.rounded())
    }

    mutating func reset() {
        angle = nil
    }
}

private struct DeskDurationDial: View {
    let title: String
    let range: ClosedRange<Int>
    let minutes: Int?
    let ink: Color
    let walnut: Color
    let moss: Color
    let cream: Color
    let onChange: (Int) -> Void

    @State private var drag = DeskDurationDrag()
    @GestureState private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Canvas { context, size in
                    let limit = DeskDurationDrag.limit
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let radius = min(size.width, size.height) * 0.36
                    var ticks = Path()
                    for index in 0...18 {
                        let angle = -limit + Double(index) / 18 * 2 * limit
                        let outer = radius + (index.isMultiple(of: 3) ? 10 : 8)
                        ticks.move(to: point(angle, around: center, radius: radius + 5))
                        ticks.addLine(to: point(angle, around: center, radius: outer))
                    }
                    context.stroke(ticks, with: .color(walnut.opacity(0.42)), lineWidth: 1)
                    context.stroke(arc(from: -limit, to: limit, around: center, radius: radius),
                                   with: .color(walnut.opacity(0.19)), style: StrokeStyle(lineWidth: 5, lineCap: .round))

                    if let minutes {
                        let angle = DeskDurationDrag.angle(for: minutes, in: range)
                        context.stroke(arc(from: -limit, to: angle, around: center, radius: radius),
                                       with: .color(moss), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        let knob = point(angle, around: center, radius: radius)
                        let size: CGFloat = dragging ? 13 : 11
                        let bounds = CGRect(x: knob.x - size / 2, y: knob.y - size / 2, width: size, height: size)
                        context.fill(Path(ellipseIn: bounds), with: .color(moss))
                        context.stroke(Path(ellipseIn: bounds.insetBy(dx: 1, dy: 1)), with: .color(cream), lineWidth: 1.3)
                    }
                }
                VStack(spacing: 1) {
                    Text(minutes.map(String.init) ?? "—")
                        .font(.system(size: 30, weight: .semibold, design: .monospaced))
                        .foregroundStyle(ink)
                    Text("分钟")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(walnut)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, dragging, _ in dragging = true }
                    .onChanged { value in
                        if let next = drag.update(at: value.location, in: geometry.size, range: range) {
                            onChange(next)
                        }
                    }
                    .onEnded { _ in drag.reset() }
            )
            .onChange(of: dragging) { active in
                if !active { drag.reset() }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)时长旋钮")
        .accessibilityValue(minutes.map { "\($0) 分钟" } ?? "无效")
        .accessibilityAdjustableAction { direction in
            guard let minutes else { onChange(range.lowerBound); return }
            switch direction {
            case .increment: onChange(min(range.upperBound, minutes + 1))
            case .decrement: onChange(max(range.lowerBound, minutes - 1))
            @unknown default: break
            }
        }
    }

    private func point(_ angle: Double, around center: CGPoint, radius: CGFloat) -> CGPoint {
        let radians = angle * .pi / 180
        return CGPoint(x: center.x + CGFloat(sin(radians)) * radius,
                       y: center.y - CGFloat(cos(radians)) * radius)
    }

    private func arc(from start: Double, to end: Double, around center: CGPoint, radius: CGFloat) -> Path {
        let segments = max(1, Int(abs(end - start) / 4))
        var path = Path()
        path.move(to: point(start, around: center, radius: radius))
        for segment in 1...segments {
            let angle = start + (end - start) * Double(segment) / Double(segments)
            path.addLine(to: point(angle, around: center, radius: radius))
        }
        return path
    }
}

private struct DeskToolsBoard: View {
    static let width: CGFloat = 312

    @ObservedObject var model: DeskToolsModel
    let todoContent: () -> AnyView
    let gpuContent: () -> AnyView
    let onClose: () -> Void
    let onReferenceToggle: () -> Void
    let onPageChange: (DeskToolsPage) -> Void
    let onAction: (DeskToolAction) -> Void
    @State private var durationMode = DeskDurationMode.focus

    private let ink = Color(red: 0.26, green: 0.17, blue: 0.12)
    private let subdued = Color(red: 0.41, green: 0.29, blue: 0.21)
    private let cream = Color(red: 1, green: 0.95, blue: 0.84)
    private let walnut = Color(red: 0.33, green: 0.21, blue: 0.14)
    private let gold = Color(red: 0.87, green: 0.66, blue: 0.36)
    private let moss = Color(red: 0.31, green: 0.40, blue: 0.27)
    private let inputError = Color(red: 0.62, green: 0.20, blue: 0.16)

    var body: some View {
        VStack(spacing: 0) {
            heading
            Group {
                switch model.page {
                case .tools:
                    tools
                        .padding(.horizontal, 12)
                case .settings, .interactions:
                    VStack(spacing: 0) {
                        pageTabs
                        if model.page == .settings {
                            settings
                        } else {
                            interactions
                        }
                    }
                    .padding(.horizontal, 12)
                case .pomodoro:
                    embeddedPage {
                        if let countdown = model.state.countdown {
                            focusClock(countdown)
                        } else {
                            focusSetup
                        }
                    }
                case .todo:
                    embeddedPage { todoContent() }
                case .gpu:
                    embeddedPage { gpuContent() }
                }
            }
            .padding(.top, 5)
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(width: Self.width, height: model.height)
        .background {
            ZStack {
                Rectangle().fill(ink)
                Rectangle().fill(walnut).padding(2)
                Rectangle().strokeBorder(gold.opacity(0.70), lineWidth: 1).padding(5)
                Rectangle().fill(cream).padding(8)
                paperGrain.padding(9)
                cornerBrackets
            }
        }
        .foregroundStyle(ink)
        .scaleEffect(model.scale)
        .frame(width: Self.width * model.scale, height: model.height * model.scale)
    }

    private func embeddedPage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .environment(\.colorScheme, .light)
            .tint(moss)
            .frame(width: 274, height: 225, alignment: .topLeading)
            .clipped()
    }

    private var tools: some View {
        VStack(spacing: 0) {
            row(DeskToolsPage.pomodoro.title, icon: .clock, color: walnut) {
                HStack(spacing: 7) {
                    if let countdown = model.state.countdown {
                        Text(model.state.phase)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(subdued)
                            .lineLimit(1)
                            .fixedSize()
                        Text(countdown)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .foregroundStyle(moss)
                    }
                    chevron
                }
            } action: {
                onPageChange(.pomodoro)
            }

            if model.state.countdown != nil {
                focusControls()
                    .padding(.leading, 35)
                    .frame(height: 39, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            rule
            row(DeskToolsPage.todo.title, icon: .list, color: moss) { chevron } action: {
                onPageChange(.todo)
                onAction(.tasks)
            }
            rule
            row("GPU 监控", icon: .meter, color: walnut) { chevron } action: {
                onPageChange(.gpu)
                onAction(.gpu)
            }
            rule
            row("参考图", icon: .reference, color: walnut) {
                Image(systemName: model.referenceExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(subdued)
            } action: {
                onReferenceToggle()
            }
            if model.referenceExpanded {
                HStack(spacing: 6) {
                    chip("区域截图", icon: "camera", action: .captureReference)
                    chip("打开最近一张", icon: "rectangle.on.rectangle", action: .openLatestReference)
                }
                .padding(.leading, 35)
                .frame(height: 34, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            rule
            row("保持唤醒", icon: .lamp, color: moss) {
                awakeIndicator
            } action: {
                onAction(.stayAwake)
            }
        }
    }

    private var focusSetup: some View {
        let canStart = model.focusDraft.settings != nil
        let mode = durationMode
        let minutes = Binding(
            get: { model.focusDraft[keyPath: mode.minutes] },
            set: { text in
                if text != model.focusDraft[keyPath: mode.minutes] {
                    model.focusDraft[keyPath: mode.minutes] = text
                }
            }
        )
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                ForEach(DeskDurationMode.allCases, id: \.self) { durationTab($0) }
            }
            HStack(spacing: 12) {
                DeskDurationDial(
                    title: mode.title, range: mode.range,
                    minutes: DeskFocusDraft.number(minutes.wrappedValue, in: mode.range),
                    ink: ink, walnut: walnut, moss: moss, cream: cream,
                    onChange: { minutes.wrappedValue = String($0) }
                )
                .id(mode)
                .frame(width: 126, height: 126)
                VStack(spacing: 9) {
                    focusField("精确分钟", text: minutes, unit: "分钟", range: mode.range,
                               accessibilityLabel: "\(mode.title)时长")
                        .id(mode)
                    rule
                    focusField("轮数", text: $model.focusDraft.rounds, unit: "轮", range: PomodoroSettings.roundRange)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(height: 126)
            Text("请输入范围内的整数。")
                .font(.system(size: 11))
                .foregroundStyle(inputError)
                .opacity(canStart ? 0 : 1)
                .accessibilityHidden(canStart)
                .frame(maxWidth: .infinity)
                .frame(height: 14)
            Button(action: startFocus) {
                Label("开始专注", systemImage: "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(canStart ? cream : subdued)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(canStart ? moss : walnut.opacity(0.12))
                    .contentShape(Rectangle())
            }
            .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.12)))
            .disabled(!canStart)
        }
        .padding(.horizontal, 6)
        .padding(.top, 5)
        .onSubmit(startFocus)
    }

    private func durationTab(_ mode: DeskDurationMode) -> some View {
        let selected = mode == durationMode
        let minutes = DeskFocusDraft.number(model.focusDraft[keyPath: mode.minutes], in: mode.range)
        return Button {
            durationMode = mode
        } label: {
            HStack(spacing: 6) {
                Text(mode.title).font(.system(size: 12, weight: .semibold))
                Text(minutes.map { "\($0) 分钟" } ?? "需修正")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(minutes == nil ? inputError : subdued)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(selected ? moss.opacity(0.12) : Color.clear)
            .overlay(Rectangle().strokeBorder(selected ? moss.opacity(0.56) : walnut.opacity(0.18)))
            .contentShape(Rectangle())
        }
        .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.08)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func focusField(_ title: String, text: Binding<String>, unit: String,
                            range: ClosedRange<Int>, accessibilityLabel: String? = nil) -> some View {
        let valid = DeskFocusDraft.number(text.wrappedValue, in: range) != nil
        let hint = "\(range.lowerBound)–\(range.upperBound) \(unit)"
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                TextField("", text: text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 5)
                    .frame(width: 49, height: 22)
                    .background(Color.white.opacity(0.48))
                    .overlay(Rectangle().strokeBorder(valid ? walnut.opacity(0.35) : inputError))
                    .accessibilityLabel(accessibilityLabel ?? title)
                    .accessibilityHint(hint)
            }
            Text(hint)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(valid ? subdued : inputError)
                .accessibilityHidden(true)
        }
    }

    private func startFocus() {
        guard model.state.countdown == nil, let settings = model.focusDraft.settings else { return }
        model.focusDraft = DeskFocusDraft(settings)
        onAction(.startFocus(settings))
    }

    private func focusClock(_ countdown: String) -> some View {
        VStack(spacing: 15) {
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    Text(model.state.phase)
                        .font(.system(size: 13, weight: .semibold))
                    if model.state.isPaused {
                        Text("已暂停")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(walnut.opacity(0.08))
                    }
                }
                .foregroundStyle(subdued)
                Text(countdown)
                    .font(.system(size: 44, weight: .semibold, design: .monospaced))
                    .foregroundStyle(moss)
                    .accessibilityLabel("剩余时间 \(countdown)")
            }
            .frame(maxWidth: .infinity)
            .frame(height: 128)
            .background(walnut.opacity(0.04))
            .overlay(Rectangle().strokeBorder(walnut.opacity(0.20)))
            focusControls(height: 31)
        }
        .padding(.horizontal, 6)
        .padding(.top, 12)
    }

    private func focusControls(height: CGFloat = 24) -> some View {
        HStack(spacing: 6) {
            chip(model.state.isPaused ? "继续" : "暂停",
                 icon: model.state.isPaused ? "play.fill" : "pause.fill", action: .pauseFocus, height: height)
            chip("跳过", icon: "forward.end.fill", action: .skipPhase, height: height)
            chip("结束", icon: "stop.fill", action: .endFocus, height: height)
        }
    }

    private var heading: some View {
        HStack(spacing: 8) {
            if model.page == .tools {
                DeskPixelIcon(.clover, color: gold, scale: 2)
                    .accessibilityHidden(true)
            } else {
                headingButton("返回功能栏", icon: "chevron.left") { onPageChange(.tools) }
            }
            Text(model.page.title)
                .font(.system(size: 19, weight: .semibold, design: .serif))
                .tracking(1.1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 4) {
                headingButton(model.state.isMuted ? "解除静音" : "一键静音",
                              icon: model.state.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                              selected: model.state.isMuted) { onAction(.toggleMute) }
                if model.page == .tools {
                    headingButton("打开设置", icon: "gearshape") { onPageChange(.settings) }
                }
                headingButton("关闭功能面板", icon: "xmark", help: "关闭（Esc）", action: onClose)
            }
        }
        .foregroundStyle(cream)
        .padding(.horizontal, 14)
        .frame(height: 51)
        .background {
            Rectangle().fill(walnut)
            Rectangle().strokeBorder(gold.opacity(0.45), lineWidth: 1).padding(3)
        }
    }

    private func headingButton(_ label: String, icon: String, selected: Bool = false,
                               help: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selected ? gold : cream)
                .frame(width: 24, height: 24)
                .background(selected ? gold.opacity(0.15) : Color.clear)
                .overlay(Rectangle().strokeBorder(gold.opacity(selected ? 0.80 : 0.43)))
        }
        .buttonStyle(DeskBoardButtonStyle(hover: gold.opacity(0.21)))
        .accessibilityLabel(label)
        .help(help ?? label)
    }

    private var pageTabs: some View {
        HStack(spacing: 0) {
            pageTab("设置", page: .settings)
            pageTab("动作与台词", page: .interactions)
        }
        .padding(.vertical, 4)
    }

    private func pageTab(_ title: String, page: DeskToolsPage) -> some View {
        let isSelected = model.page == page
        return Button {
            onPageChange(page)
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 25)
                .background(isSelected ? walnut.opacity(0.11) : Color.clear)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(isSelected ? walnut.opacity(0.60) : walnut.opacity(0.17))
                        .frame(height: isSelected ? 2 : 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.09)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var settings: some View {
        VStack(spacing: 0) {
            settingToggle("日语配音", isOn: model.state.voiceEnabled, action: .toggleVoice)
            rule
            settingToggle("专注环境音", isOn: model.state.noiseEnabled,
                          status: model.state.noiseUnavailable ? "不可用" : nil, action: .toggleNoise)
            rule
            settingChoices("环境音音量", options: ["低", "中", "高"],
                           selected: model.state.noiseVolumeIndex, action: DeskToolAction.selectNoiseVolume)
            rule
            settingChoices("桌宠大小", options: ["小", "标准", "大"],
                           selected: model.state.scaleIndex, action: DeskToolAction.selectScale)
            rule
            settingToggle("休息时自动喝茶", isOn: model.state.autoTea, action: .toggleAutoTea)
            rule
            Button {
                onAction(.focusHistory)
            } label: {
                HStack {
                    Text("专注记录")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    chevron
                }
                .padding(.horizontal, 4)
                .frame(height: 31)
                .contentShape(Rectangle())
            }
            .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.09)))
        }
    }

    private func settingToggle(_ title: String, isOn: Bool, status: String? = nil,
                               action: DeskToolAction) -> some View {
        let value = isOn ? "开启" : "关闭"
        return Button {
            onAction(action)
        } label: {
            HStack(spacing: 7) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 4)
                if let status {
                    Text(status).font(.system(size: 10)).foregroundStyle(subdued)
                }
                stateBadge(isOn)
            }
            .padding(.horizontal, 4)
            .frame(height: 31)
            .contentShape(Rectangle())
        }
        .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.09)))
        .accessibilityLabel(title)
        .accessibilityValue(status.map { "\(value)，\($0)" } ?? value)
    }

    private func settingChoices(_ title: String, options: [String], selected: Int?,
                                 action: @escaping (Int) -> DeskToolAction) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .accessibilityHidden(true)
            Spacer(minLength: 4)
            ForEach(options.indices, id: \.self) { index in
                let isSelected = selected == index
                Button {
                    onAction(action(index))
                } label: {
                    Text(options[index])
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isSelected ? moss : subdued)
                        .frame(width: 34, height: 21)
                        .background((isSelected ? moss : walnut).opacity(isSelected ? 0.12 : 0.03))
                        .overlay(Rectangle().strokeBorder((isSelected ? moss : walnut).opacity(0.35)))
                }
                .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.09)))
                .accessibilityLabel("\(title) \(options[index])")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 31)
    }

    private var interactions: some View {
        VStack(spacing: 7) {
            if model.state.isStudying {
                interactionButton("提醒我专注", icon: "bubble.left", action: .saySomething)
            } else {
                HStack(spacing: 6) {
                    interactionButton("说句话", icon: "bubble.left", action: .saySomething)
                    interactionButton("作品台词", icon: "quote.bubble", action: .speakOfficial)
                }
                rule
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 5) {
                    ForEach(model.state.isTimedBreak ? [.tea] : Motion.allCases, id: \.rawValue) { motion in
                        interactionButton(motion.title, icon: motionIcon(motion), action: .playMotion(motion))
                    }
                }
            }
        }
        .padding(.top, 7)
    }

    private func interactionButton(_ title: String, icon: String, action: DeskToolAction) -> some View {
        Button {
            onAction(action)
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 29)
                .background(Rectangle().strokeBorder(walnut.opacity(0.25)))
                .contentShape(Rectangle())
        }
        .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.09)))
    }

    private func motionIcon(_ motion: Motion) -> String {
        switch motion {
        case .idle: return "book"
        case .wave: return "hand.wave"
        case .practice: return "square.and.pencil"
        case .tea: return "cup.and.saucer"
        case .nap: return "moon.zzz"
        case .cheer: return "sparkles"
        case .stretch: return "figure.cooldown"
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(subdued)
            .accessibilityHidden(true)
    }

    private var rule: some View {
        Rectangle()
            .fill(walnut.opacity(0.17))
            .frame(height: 1)
    }

    private var awakeIndicator: some View {
        stateBadge(model.state.staysAwake)
    }

    private func stateBadge(_ enabled: Bool) -> some View {
        Text(enabled ? "开启" : "关闭")
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(enabled ? moss : subdued)
            .frame(width: 34, height: 19)
            .background((enabled ? moss : walnut).opacity(0.09))
            .overlay(Rectangle().strokeBorder((enabled ? moss : walnut).opacity(0.35)))
    }

    private func row<Trailing: View>(_ title: String, icon: DeskPixelIcon.Kind, color: Color,
                                    @ViewBuilder trailing: () -> Trailing,
                                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                DeskPixelIcon(icon, color: color, scale: 2)
                    .frame(width: 23)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 8)
                trailing()
            }
            .frame(height: 44)
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.09)))
    }

    private func chip(_ title: String, icon: String, action: DeskToolAction, height: CGFloat = 24) -> some View {
        Button {
            onAction(action)
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 6)
                .frame(height: height)
                .background(Rectangle().strokeBorder(walnut.opacity(0.25)))
                .contentShape(Rectangle())
        }
        .buttonStyle(DeskBoardButtonStyle(hover: walnut.opacity(0.11)))
    }

    private var paperGrain: some View {
        Canvas { context, size in
            var specks = Path()
            for y in stride(from: 2, to: Int(size.height), by: 4) {
                for x in stride(from: 2, to: Int(size.width), by: 5) {
                    let hash = (x * 31 + y * 53 + (x ^ y) * 17) % 23
                    if hash < 6 {
                        specks.addRect(CGRect(x: x + hash % 3, y: y + hash % 2, width: 1, height: 1))
                    }
                }
            }
            context.fill(specks, with: .color(walnut.opacity(0.12)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var cornerBrackets: some View {
        Canvas { context, size in
            var path = Path()
            path.addRect(CGRect(x: 3, y: 3, width: 9, height: 2))
            path.addRect(CGRect(x: 3, y: 5, width: 2, height: 7))
            path.addRect(CGRect(x: size.width - 12, y: 3, width: 9, height: 2))
            path.addRect(CGRect(x: size.width - 5, y: 5, width: 2, height: 7))
            path.addRect(CGRect(x: 3, y: size.height - 5, width: 9, height: 2))
            path.addRect(CGRect(x: 3, y: size.height - 12, width: 2, height: 7))
            path.addRect(CGRect(x: size.width - 12, y: size.height - 5, width: 9, height: 2))
            path.addRect(CGRect(x: size.width - 5, y: size.height - 12, width: 2, height: 7))
            context.fill(path, with: .color(gold))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DeskBoardButtonStyle: ButtonStyle {
    let hover: Color

    func makeBody(configuration: Configuration) -> some View {
        HighlightedLabel(configuration: configuration, hover: hover)
    }

    private struct HighlightedLabel: View {
        let configuration: Configuration
        let hover: Color
        @State private var pointerOver = false

        var body: some View {
            configuration.label
                .background(pointerOver || configuration.isPressed ? hover : Color.clear)
                .opacity(configuration.isPressed ? 0.74 : 1)
                .onHover { pointerOver = $0 }
        }
    }
}

private struct DeskPixelIcon: View {
    enum Kind {
        case clover, clock, list, meter, reference, lamp

        var mask: [String] {
            switch self {
            case .clover:
                ["...#.#...", "..#####..", "..#####..", ".##.#.##.", "####.####", "#########", ".##.#.##.", "....#....", "...#....."]
            case .clock:
                ["...###...", "..#...#..", ".#.....#.", "#...#...#", "#...#...#", "#...##..#", ".#.....#.", "..#...#..", "...###..."]
            case .list:
                [".#######.", ".#.....#.", ".#.#...#.", ".#..##.#.", ".#.....#.", ".#.###.#.", ".#.....#.", ".#.....#.", ".#######."]
            case .meter:
                ["..#.#.#..", ".#######.", "##.....##", ".#..#..#.", "##.#.#.##", ".#..#..#.", "##.....##", ".#######.", "..#.#.#.."]
            case .reference:
                ["..#######", "..#.....#", "######..#", "#....#..#", "#....####", "#..#.#...", "#.#..#...", "#....#...", "######..."]
            case .lamp:
                ["...###...", "..#...#..", "..#...#..", ".#.....#.", "#########", "....#....", "....#....", "....#....", "..#####.."]
            }
        }
    }

    let kind: Kind
    let color: Color
    let scale: CGFloat

    init(_ kind: Kind, color: Color, scale: CGFloat) {
        self.kind = kind
        self.color = color
        self.scale = scale
    }

    var body: some View {
        Canvas { context, _ in
            var path = Path()
            for (y, line) in kind.mask.enumerated() {
                for (x, pixel) in line.enumerated() where pixel == "#" {
                    path.addRect(CGRect(x: CGFloat(x) * scale, y: CGFloat(y) * scale, width: scale, height: scale))
                }
            }
            context.fill(path, with: .color(color))
        }
        .frame(width: 9 * scale, height: 9 * scale)
    }
}
