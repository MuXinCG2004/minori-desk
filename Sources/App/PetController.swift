import AppKit
import OSLog
import SwiftUI

@MainActor
final class PetController: NSObject, NSApplicationDelegate {
    private let art: PetArt
    init(art: PetArt) { self.art = art }
    private let defaults = UserDefaults.standard
    private lazy var pet = PetView(art: art)
    @MainActor private lazy var taskPanel: TodoPanel = {
        let tasks = TodoPanel()
        tasks.onFeedback = { [weak self] kind in self?.animateFeature(kind) }
        return tasks
    }()
    private lazy var focusHistory = FocusHistory(defaults: defaults)
    @MainActor private lazy var gpuWatchPanel: GPUWatchPanel = {
        let watch = GPUWatchPanel()
        watch.onFeedback = { [weak self] kind in self?.animateFeature(kind) }
        return watch
    }()
    @MainActor private lazy var borrowedWindow: BorrowedWindow = {
        let reference = BorrowedWindow()
        reference.onFeedback = { [weak self] kind in self?.animateFeature(kind) }
        return reference
    }()
    private let stayAwake = StayAwake()
    private lazy var deskTools = DeskToolsPanel()
    private let windowLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "local.hanasato.minori.pet",
                                   category: "DesktopPetWindow")
    private var panel: PetPanel!
    private var status: NSStatusItem!
    private var timer: Timer?
    private var wantsPetVisible = true
    private var nextVisibilityCheck: TimeInterval = 0
    private var desktopRecovery: Task<Void, Never>?
    private var focusTimer: Timer?
    private var session: Pomodoro?
    private var focusSettings = PomodoroSettings.standard
    private var isMuted = false
    private var noiseEnabled = true
    private var nextFocusReminder = 0.0
    private var lastFocusReminder: Int?
    private var noiseUnavailable = false
    private lazy var whiteNoise = WhiteNoise()
    private let voice = PetVoice()
    private var voiceEnabled = true
    private var noiseVolume: Float = 0.15
    private let noiseVolumeLevels: [Float] = [0.15, 0.28, 0.45]
    private var scaleIndex = 1
    private var chatter = true
    private var motion = Motion.idle
    private var motionStart = 0.0
    private var phaseAnimationStart = -TimeInterval.infinity
    private var hasWorkDesk = false
    private var breakReadingStart = 0.0
    private var queuedRestMotion: Motion?
    private var phaseSpeechPending = false
    private var lastLineByMotion: [Motion: Int] = [:]
    private var lastOfficialLine: Int?
    private var speechEnd = 0.0
    private var nextChatter = 0.0
    private let scales: [(pet: CGFloat, tools: CGFloat)] = [
        (1.25, 0.78), (1.6, 0.88), (2.05, 1)
    ]
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var isStudying: Bool { session?.phase == .focus }
    private var isTimedBreak: Bool { session?.phase == .rest }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeApplicationMenu()
        defaults.register(defaults: [
            "scaleIndex": 1, "chatter": true, "muted": false, "noiseEnabled": true,
            "noiseVolume": 0.15, "voiceEnabled": true,
            "focusMinutes": 25, "restMinutes": 5, "focusRounds": 4
        ])
        scaleIndex = min(max(0, defaults.integer(forKey: "scaleIndex")), scales.count - 1)
        chatter = defaults.bool(forKey: "chatter")
        isMuted = defaults.bool(forKey: "muted")
        voiceEnabled = defaults.bool(forKey: "voiceEnabled")
        noiseEnabled = defaults.bool(forKey: "noiseEnabled")
        noiseVolume = min(1, max(0, defaults.float(forKey: "noiseVolume")))
        let stored = PomodoroSettings(focusMinutes: defaults.integer(forKey: "focusMinutes"),
                                     restMinutes: defaults.integer(forKey: "restMinutes"),
                                     rounds: defaults.integer(forKey: "focusRounds"))
        if stored.isValid { focusSettings = stored }

        let size = petSize
        panel = PetPanel(contentRect: CGRect(origin: .zero, size: size),
                         styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        panel.title = "花里实乃理"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.level = .floating
        panel.contentView = pet
        panel.setContentSize(size)

        pet.onTap = { [weak self] part in self?.tap(part) }
        pet.onMove = { [weak self] in self?.ensurePositionAndSave() }
        pet.onMenu = { [weak self] in self?.makeMenu() ?? NSMenu() }
        pet.onTools = { [weak self] in self?.toggleDeskTools() }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = Self.menuIcon()
        status.button?.imagePosition = .imageLeading
        status.button?.target = self
        status.button?.action = #selector(statusItemPressed(_:))
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateStatusCountdown()

        for name in [NSApplication.didChangeScreenParametersNotification, NSApplication.didUnhideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(desktopChanged), name: name, object: NSApp)
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(desktopChanged),
                                                               name: name, object: nil)
        }
        if let storedPosition = defaults.string(forKey: "position") {
            panel.setFrameOrigin(NSPointFromString(storedPosition))
            ensurePositionAndSave()
        } else {
            resetPosition()
        }
        breakReadingStart = now
        showPet()
        speak(.restReading, duration: 3.6)
        gpuWatchPanel.loadSettings()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard panel != nil, !borrowedWindow.isSelectingRegion else { return false }
        if sender.isHidden { sender.unhideWithoutActivation() }
        if wantsPetVisible {
            recoverPetWindow(bringForward: true)
        } else {
            showPet()
        }
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(menuItem("打开功能板", #selector(openDeskTools)))
        menu.addItem(menuItem("设置…", #selector(openSettings)))
        menu.addItem(.separator())
        menu.addItem(menuItem("召回实乃理", #selector(recallPet)))
        menu.addItem(menuItem(wantsPetVisible ? "隐藏实乃理" : "显示实乃理", #selector(togglePet)))
        return menu
    }

    @MainActor func applicationWillTerminate(_ notification: Notification) {
        desktopRecovery?.cancel()
        borrowedWindow.cancel()
        stopVoice()
        advanceFocus()
        try? stayAwake.setEnabled(false)
    }

    private var petSize: CGSize {
        let scale = scales[scaleIndex].pet
        return CGSize(width: CGFloat(PetArt.width) * scale, height: CGFloat(PetArt.height) * scale)
    }

    private func showPet() {
        guard !borrowedWindow.isSelectingRegion else { return }
        wantsPetVisible = true
        ensurePositionAndSave()
        panel.orderFrontRegardless()
        scheduleInteraction()
        tick()
        if timer == nil {
            let pulse = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            pulse.tolerance = 0.005
            RunLoop.main.add(pulse, forMode: .common)
            timer = pulse
        }
    }

    @objc private func togglePet() {
        guard !borrowedWindow.isSelectingRegion else { return }
        if wantsPetVisible {
            wantsPetVisible = false
            deskTools.close()
            panel.orderOut(nil)
            timer?.invalidate()
            timer = nil
            pet.line = nil
            stopVoice()
        } else {
            showPet()
        }
    }

    private func tick() {
        guard wantsPetVisible, !borrowedWindow.isSelectingRegion else { return }
        let time = now
        if time >= nextVisibilityCheck {
            nextVisibilityCheck = time + 2
            recoverPetWindow(bringForward: false)
        }
        guard panel.isVisible else { return }
        whiteNoise.setDucked(voice.isPlaying)
        if motion != .idle && time - motionStart >= actionDuration(motion) {
            breakReadingStart = time
            motion = .idle
            motionStart = time
            pet.waveTime = nil
        }
        updateDeskAnimation(at: time)
        speakPhaseIfReady()
        if canStartRestMotion(at: time) {
            if let action = queuedRestMotion {
                queuedRestMotion = nil
                if !isTimedBreak || action == .tea { startRestMotion(action, at: time) }
            } else if chatter && pet.line == nil && time >= nextChatter {
                startRestMotion(.tea, at: time)
            }
        }
        let elapsed = time - motionStart
        let inPhase = time - phaseAnimationStart
        let frame: ArtFrame
        if hasWorkDesk {
            if inPhase < PetArt.deskTransitionDuration {
                frame = art.workStartFrame(at: inPhase)
            } else {
                frame = art.studyFrame(at: inPhase - PetArt.deskTransitionDuration)
            }
        } else if inPhase < PetArt.deskTransitionDuration {
            frame = art.breakStartFrame(at: inPhase)
        } else if motion == .tea {
            frame = art.restTeaFrame(at: elapsed)
        } else if motion == .idle {
            frame = art.restFrame(at: time - breakReadingStart)
        } else {
            frame = art.frame(for: motion, at: elapsed)
        }
        let isWaving = !hasWorkDesk && motion == .wave
        if pet.sprite?.image !== frame.image || isWaving {
            pet.sprite = frame
            pet.waveTime = isWaving ? elapsed : nil
            pet.needsDisplay = true
        }
        if pet.line != nil {
            if time >= speechEnd {
                pet.line = nil
                pet.needsDisplay = true
            } else if speechEnd - time < 0.25 {
                pet.bubbleOpacity = (speechEnd - time) / 0.25
                pet.needsDisplay = true
            }
        }
        pet.updateFeedback(at: time)
        pet.updatePointer()
    }

    private func animateFeature(_ kind: PetFeedback) {
        guard panel?.isVisible == true else { return }
        pet.playFeedback(kind, at: now)
    }

    private func tap(_ part: PetPart) {
        if isStudying {
            remindToFocus()
            return
        }
        if part == .tea {
            play(.tea)
        } else if pet.line == nil {
            speak(.restReading, duration: 3.6)
        }
    }

    private func play(_ action: Motion) {
        guard !isStudying else { remindToFocus(); return }
        guard !isTimedBreak || action == .tea else { return }
        queuedRestMotion = action
        if !wantsPetVisible { showPet() }
    }

    private func startRestMotion(_ action: Motion, at time: TimeInterval) {
        motion = action
        motionStart = time
        if action == .idle {
            breakReadingStart = motionStart
            pet.line = nil
            stopVoice()
            pet.waveTime = nil
            pet.needsDisplay = true
        } else if action == .tea {
            speak(.restTea, duration: PetArt.restTeaDuration)
        } else {
            speak(for: action, duration: max(3.1, actionDuration(action)))
        }
    }

    private func canStartRestMotion(at time: TimeInterval) -> Bool {
        !isStudying && !hasWorkDesk && motion == .idle && time >= breakReadingStart
            && !BookTurn.isTurning(at: time - breakReadingStart)
    }

    private func actionDuration(_ action: Motion) -> TimeInterval {
        action == .tea ? PetArt.restTeaDuration : art.duration(of: action)
    }

    private func speak(for motion: Motion, duration: TimeInterval = 5.6) {
        if !wantsPetVisible { showPet() }
        let lines = Dialogue.lines(for: motion)
        let options = lines.indices.filter { $0 != lastLineByMotion[motion] }
        let index = options.randomElement() ?? 0
        lastLineByMotion[motion] = index
        speak(lines[index], duration: duration)
    }

    private func speak(_ phrase: Dialogue, duration: TimeInterval = 5.6) {
        let audioDuration: TimeInterval
        if !isMuted, voiceEnabled, panel.isVisible, let cue = phrase.voiceCue,
           let playback = voice.play(cue) {
            audioDuration = playback + 0.25
            whiteNoise.setDucked(true)
        } else {
            audioDuration = 0
            stopVoice()
        }
        pet.line = phrase.text
        pet.bubbleOpacity = 1
        pet.needsDisplay = true
        speechEnd = now + max(duration, audioDuration)
        scheduleInteraction(after: speechEnd)
    }

    private func stopVoice() {
        voice.stop()
        whiteNoise.setDucked(false)
    }

    private func scheduleInteraction(after time: TimeInterval? = nil) {
        let interval: ClosedRange<Double> = isTimedBreak ? 30...48 : 70...110
        nextChatter = (time ?? now) + Double.random(in: interval)
    }

    private func remindToFocus() {
        guard now >= nextFocusReminder else { return }
        if session?.isPaused == true {
            speak(.focusPaused, duration: 3.8)
        } else {
            let lines = Dialogue.focusReminders
            let index = lines.indices.filter { $0 != lastFocusReminder }.randomElement() ?? 0
            lastFocusReminder = index
            speak(lines[index], duration: 3.8)
        }
        nextFocusReminder = max(now + 4, speechEnd)
    }

    private func beginFocus(_ settings: PomodoroSettings) {
        advanceFocus()
        focusSettings = settings
        defaults.set(settings.focusMinutes, forKey: "focusMinutes")
        defaults.set(settings.restMinutes, forKey: "restMinutes")
        defaults.set(settings.rounds, forKey: "focusRounds")
        if !wantsPetVisible { showPet() }
        session = Pomodoro(settings: settings, now: Date())
        if focusTimer == nil {
            let clock = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFocusClock() }
            }
            clock.tolerance = 0.05
            RunLoop.main.add(clock, forMode: .common)
            focusTimer = clock
        }
        phaseChanged()
    }

    private func updateFocusClock() {
        if advanceFocus() { phaseChanged() }
        updateStatusCountdown()
    }

    @discardableResult
    private func advanceFocus() -> Bool {
        let changed = session?.update(at: .now) == true
        recordCompletedFocus()
        return changed
    }

    private func recordCompletedFocus() {
        if let completed = session?.takeCompletedFocus(), !completed.isEmpty {
            focusHistory.record(completed)
        }
    }

    private func showFocusHistory() {
        updateFocusClock()
        focusHistory.show()
        animateFeature(.focusHistory)
    }

    private func phaseChanged() {
        stopVoice()
        if isStudying { queuedRestMotion = nil }
        phaseSpeechPending = session != nil && panel.isVisible
        nextFocusReminder = 0
        pet.line = nil
        pet.needsDisplay = true
        updateNoise()
        updateStatusCountdown()
        scheduleInteraction()
        if session?.phase == .completed { stopFocusClock() }
        tick()
    }

    private func updateDeskAnimation(at time: TimeInterval) {
        guard hasWorkDesk != isStudying else { return }
        let duration = PetArt.deskTransitionDuration
        let elapsed = time - phaseAnimationStart
        if elapsed >= duration {
            if hasWorkDesk {
                guard art.canLeaveStudy(at: elapsed - duration) else { return }
            } else if motion == .practice {
                // Manual writing uses the same cels as focus, so it can continue in place.
                phaseAnimationStart = time - art.focusProgressDuringDiary(at: time - motionStart)
                hasWorkDesk = true
                motion = .idle
                return
            } else {
                guard motion == .idle, !BookTurn.isTurning(at: time - breakReadingStart) else { return }
            }
        }
        // Reverse an in-progress desk change from the position already on screen.
        phaseAnimationStart = time - (duration - min(duration, elapsed))
        breakReadingStart = phaseAnimationStart + duration
        hasWorkDesk = isStudying
    }

    private func speakPhaseIfReady() {
        guard phaseSpeechPending, hasWorkDesk == isStudying, let session else { return }
        phaseSpeechPending = false
        switch session.phase {
        case .focus:
            speak(session.isPaused ? .focusPaused : .focusStart, duration: 3.6)
            nextFocusReminder = speechEnd
        case .rest: speak(.restStart, duration: 3.6)
        case .completed: speak(.focusFinished, duration: 5)
        }
    }

    private func updateStatusCountdown() {
        let title: String
        let statusDescription: String
        if let session, session.phase != .completed {
            let seconds = session.remaining(at: Date())
            title = String(format: "%d:%02d", seconds / 60, seconds % 60)
            let stage = session.phase == .focus ? "专注" : "休息"
            let pause = session.isPaused ? " · 已暂停" : ""
            statusDescription = "\(stage) \(title) · \(session.round)/\(session.settings.rounds) 轮\(pause)"
        } else {
            title = ""
            statusDescription = "花里实乃理 · 休息中"
        }
        let tooltip = isMuted ? "\(statusDescription) · 已静音" : statusDescription
        if status.button?.title != title { status.button?.title = title }
        if status.button?.toolTip != tooltip {
            status.button?.toolTip = tooltip
            status.button?.setAccessibilityLabel(tooltip)
        }
        if deskTools.isVisible { deskTools.update(deskToolsState(countdown: title)) }
    }

    private func pauseOrResumeFocus() {
        let oldPhase = session?.phase
        let oldRound = session?.round
        let wasPaused = session?.isPaused
        session?.togglePause(at: Date())
        recordCompletedFocus()
        if session?.phase != oldPhase || session?.round != oldRound {
            phaseChanged()
        } else {
            updateNoise()
            updateStatusCountdown()
            if isStudying, session?.isPaused != wasPaused {
                if session?.isPaused == true, panel.isVisible {
                    speak(.focusPaused, duration: 3.8)
                    nextFocusReminder = speechEnd
                } else {
                    stopVoice()
                    nextFocusReminder = 0
                    pet.line = nil
                    pet.needsDisplay = true
                }
            }
        }
    }

    private func skipFocusPhase() {
        session?.skip(at: Date())
        recordCompletedFocus()
        phaseChanged()
    }

    private func endFocus() {
        advanceFocus()
        session = nil
        stopFocusClock()
        phaseChanged()
    }

    private func stopFocusClock() {
        focusTimer?.invalidate()
        focusTimer = nil
    }

    private func updateNoise() {
        let play = !isMuted && noiseEnabled && isStudying && session?.isPaused == false
        if play { whiteNoise.setVolume(noiseVolume) }
        let available = whiteNoise.setPlaying(play)
        noiseUnavailable = play && !available
    }

    @objc private func toggleMute() {
        isMuted.toggle()
        defaults.set(isMuted, forKey: "muted")
        if isMuted {
            whiteNoise.stopImmediately()
            stopVoice()
        }
        updateNoise()
        updateStatusCountdown()
        animateFeature(isMuted ? .noiseDisabled : .noiseEnabled)
    }

    private func toggleNoise() {
        noiseEnabled.toggle()
        defaults.set(noiseEnabled, forKey: "noiseEnabled")
        updateNoise()
        if !noiseUnavailable { animateFeature(noiseEnabled ? .noiseEnabled : .noiseDisabled) }
    }

    private func chooseNoiseVolume(_ index: Int) {
        guard noiseVolumeLevels.indices.contains(index) else { return }
        let selected = noiseVolumeLevels[index]
        guard selected != noiseVolume else { return }
        noiseVolume = selected
        defaults.set(noiseVolume, forKey: "noiseVolume")
        whiteNoise.setVolume(noiseVolume)
        animateFeature(.noiseVolume)
    }

    private func ensurePositionAndSave() {
        let frame = panel.frame
        let screen = NSScreen.screens.max {
            Self.overlap(frame, $0.frame) < Self.overlap(frame, $1.frame)
        }
        guard let screen, Self.overlap(frame, screen.frame) > 0 else {
            resetPosition()
            return
        }
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: min(max(frame.minX, visible.minX), max(visible.minX, visible.maxX - frame.width)),
            y: min(max(frame.minY, visible.minY), max(visible.minY, visible.maxY - frame.height))
        )
        if frame.origin != origin { panel.setFrameOrigin(origin) }
        savePetPosition()
    }

    private static func overlap(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }

    @objc nonisolated private func desktopChanged() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.deskTools.close()
            self.desktopRecovery?.cancel()
            self.desktopRecovery = Task { [weak self] in
                // Spaces and display reconfiguration can report the change before the new desktop settles.
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                self?.recoverPetWindow(bringForward: true)
            }
        }
    }

    private func recoverPetWindow(bringForward: Bool) {
        guard wantsPetVisible, !borrowedWindow.isSelectingRegion, !NSApp.isHidden else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let offscreen = !screens.contains { Self.overlap(panel.frame, $0.frame) > 0 }
        let missing = !panel.isVisible || !panel.isOnActiveSpace || offscreen
        guard bringForward || missing else { return }
        if missing {
            windowLog.info("Recovering window. Ordered in: \(self.panel.isVisible). On active desktop: \(self.panel.isOnActiveSpace). Offscreen: \(offscreen).")
        }
        ensurePositionAndSave()
        panel.orderFrontRegardless()
    }

    private var screenUnderPointer: NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
    }

    private func resetPosition(on screen: NSScreen? = nil) {
        guard let area = (screen ?? screenUnderPointer)?.visibleFrame else { return }
        let frame = panel.frame
        panel.setFrameOrigin(NSPoint(x: max(area.minX, area.maxX - frame.width - 10),
                                    y: max(area.minY, min(area.minY + 8, area.maxY - frame.height))))
        savePetPosition()
    }

    private func savePetPosition() {
        let position = NSStringFromPoint(panel.frame.origin)
        if defaults.string(forKey: "position") != position { defaults.set(position, forKey: "position") }
    }

    @objc private func recallPet() {
        guard !borrowedWindow.isSelectingRegion else { return }
        deskTools.close()
        resetPosition(on: screenUnderPointer)
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        showPet()
    }

    @objc private func statusItemPressed(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            deskTools.close()
            NSMenu.popUpContextMenu(makeMenu(), with: event, for: sender)
        } else {
            toggleDeskTools(from: sender)
        }
    }

    @objc private func openDeskTools() {
        guard panel != nil, !borrowedWindow.isSelectingRegion else { return }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if deskTools.isVisible {
            deskTools.bringForward()
            return
        }
        let canAnchorToPet = panel.isVisible && panel.isOnActiveSpace && panel.screen != nil
        let sender = canAnchorToPet ? nil : status.button
        toggleDeskTools(from: sender)
    }

    @objc private func openSettings() {
        guard !borrowedWindow.isSelectingRegion else { return }
        NSApp.activate(ignoringOtherApps: true)
        openDeskTools()
        deskTools.openSettings()
    }

    private func toggleDeskTools(from sender: NSStatusBarButton? = nil) {
        guard !borrowedWindow.isSelectingRegion else { return }
        if sender != nil { recoverPetWindow(bringForward: false) }
        let statusScreen = sender?.window?.screen
        let anchor: NSRect
        let screen: NSScreen?
        if panel.isVisible, panel.isOnActiveSpace, let petScreen = panel.screen,
           statusScreen == nil || petScreen == statusScreen {
            anchor = panel.frame
            screen = petScreen
        } else if let sender, let statusWindow = sender.window {
            anchor = statusWindow.convertToScreen(sender.convert(sender.bounds, to: nil))
            screen = statusWindow.screen ?? screenUnderPointer
        } else {
            return
        }
        deskTools.toggle(beside: anchor, on: screen, scale: scales[scaleIndex].tools, state: deskToolsState(),
                         todoContent: { [weak self] in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(self.taskPanel.deskContent())
        }, gpuContent: { [weak self] in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(self.gpuWatchPanel.deskContent())
        }) { [weak self] action in
            self?.performDeskTool(action)
        }
    }

    private func deskToolsState(countdown: String? = nil) -> DeskToolsState {
        let active = session.flatMap { $0.phase == .completed ? nil : $0 }
        let phase = active.map { timer in
            let label = timer.phase == .focus ? "专注" : "休息"
            return "\(label) · \(timer.round)/\(timer.settings.rounds) 轮"
        } ?? "休息中"
        let remaining = active.map { timer in
            if let countdown { return countdown }
            let seconds = timer.remaining(at: Date())
            return String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
        return DeskToolsState(phase: phase,
                              countdown: remaining,
                              isPaused: active?.isPaused == true,
                              staysAwake: stayAwake.isEnabled,
                              isMuted: isMuted,
                              voiceEnabled: voiceEnabled,
                              noiseEnabled: noiseEnabled,
                              noiseUnavailable: noiseUnavailable,
                              noiseVolumeIndex: noiseVolumeLevels.firstIndex { abs($0 - noiseVolume) < 0.001 },
                              scaleIndex: scaleIndex,
                              autoTea: chatter,
                              isStudying: isStudying,
                              isTimedBreak: isTimedBreak,
                              focusSettings: focusSettings)
    }

    private func performDeskTool(_ action: DeskToolAction) {
        switch action {
        case .startFocus(let settings):
            guard settings.isValid, session == nil || session?.phase == .completed else { return }
            beginFocus(settings)
        case .pauseFocus:
            pauseOrResumeFocus()
        case .skipPhase:
            skipFocusPhase()
        case .endFocus:
            endFocus()
        case .tasks:
            animateFeature(.todoOpened)
        case .gpu:
            animateFeature(.gpuOpened)
        case .captureReference:
            captureReference()
        case .openLatestReference:
            deskTools.close()
            openLatestReference()
        case .stayAwake:
            toggleStayAwake()
        case .toggleMute:
            toggleMute()
        case .toggleVoice:
            toggleVoice()
        case .toggleNoise:
            toggleNoise()
        case .selectNoiseVolume(let index):
            chooseNoiseVolume(index)
        case .selectScale(let index):
            chooseScale(index)
        case .toggleAutoTea:
            toggleChatter()
        case .focusHistory:
            deskTools.close()
            showFocusHistory()
        case .saySomething:
            saySomething()
        case .speakOfficial:
            speakOfficial()
        case .playMotion(let motion):
            play(motion)
        }
        if deskTools.isVisible { deskTools.update(deskToolsState()) }
    }

    private func toggleVoice() {
        voiceEnabled.toggle()
        defaults.set(voiceEnabled, forKey: "voiceEnabled")
        if !voiceEnabled { stopVoice() }
    }

    private func chooseScale(_ index: Int) {
        guard scales.indices.contains(index), scaleIndex != index else { return }
        let oldFrame = panel.frame
        scaleIndex = index
        defaults.set(scaleIndex, forKey: "scaleIndex")
        panel.setFrame(CGRect(
            origin: CGPoint(x: oldFrame.maxX - petSize.width, y: oldFrame.minY),
            size: petSize
        ), display: true)
        ensurePositionAndSave()
        deskTools.reposition(from: oldFrame, beside: panel.frame,
                             on: panel.screen, scale: scales[scaleIndex].tools)
    }

    private func toggleChatter() {
        chatter.toggle()
        defaults.set(chatter, forKey: "chatter")
        scheduleInteraction()
    }

    private func saySomething() {
        if isStudying {
            remindToFocus()
        } else {
            speak(.restReading, duration: 3.6)
        }
    }

    private func speakOfficial() {
        guard !isStudying else { remindToFocus(); return }
        if !wantsPetVisible { showPet() }
        let lines = Dialogue.official
        let index = lines.indices.filter { $0 != lastOfficialLine }.randomElement() ?? 0
        lastOfficialLine = index
        speak(lines[index])
    }

    @objc private func exitPet() { NSApp.terminate(nil) }

    @objc private func showAbout() {
        guard !borrowedWindow.isSelectingRegion else { return }
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func hideApplication() {
        guard !borrowedWindow.isSelectingRegion else { return }
        deskTools.close()
        NSApp.hide(nil)
    }

    private func captureReference() {
        deskTools.close()
        Task { [weak self] in
            // Allow the workspace to clear the tools window before selecting a region.
            await withCheckedContinuation { continuation in
                RunLoop.main.perform(inModes: [.default]) {
                    continuation.resume()
                }
            }
            guard let self else { return }
            self.borrowedWindow.capture(hiding: self.panel) { [weak self] in
                self?.recoverPetWindow(bringForward: false)
            }
        }
    }

    private func openLatestReference() {
        borrowedWindow.openLatest()
    }

    private func toggleStayAwake() {
        do {
            try stayAwake.setEnabled(!stayAwake.isEnabled)
            animateFeature(stayAwake.isEnabled ? .stayAwakeEnabled : .stayAwakeDisabled)
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "无法更改保持唤醒设置"
            alert.informativeText = (error as? LocalizedError)?.errorDescription ?? ""
            alert.addButton(withTitle: "关闭")
            alert.runModal()
        }
    }

    private func menuItem(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    private func makeApplicationMenu() -> NSMenu {
        let menu = NSMenu()
        let application = NSMenu(title: "花里实乃理")
        application.addItem(menuItem("关于花里实乃理", #selector(showAbout)))
        application.addItem(.separator())
        application.addItem(menuItem("设置…", #selector(openSettings), key: ","))
        application.addItem(menuItem("打开功能板", #selector(openDeskTools)))
        application.addItem(.separator())
        application.addItem(menuItem("隐藏花里实乃理", #selector(hideApplication), key: "h"))
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)),
                                    keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        hideOthers.target = NSApp
        application.addItem(hideOthers)
        let showAll = NSMenuItem(title: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)),
                                 keyEquivalent: "")
        showAll.target = NSApp
        application.addItem(showAll)
        application.addItem(.separator())
        application.addItem(menuItem("退出花里实乃理", #selector(exitPet), key: "q"))
        let applicationItem = NSMenuItem(title: application.title, action: nil, keyEquivalent: "")
        menu.addItem(applicationItem)
        menu.setSubmenu(application, for: applicationItem)

        let edit = NSMenu(title: "编辑")
        edit.addItem(NSMenuItem(title: "撤销", action: NSSelectorFromString("undo:"), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "重做", action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        let editItem = NSMenuItem(title: edit.title, action: nil, keyEquivalent: "")
        menu.addItem(editItem)
        menu.setSubmenu(edit, for: editItem)
        return menu
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "花里实乃理")
        menu.addItem(menuItem("打开功能板", #selector(openDeskTools)))
        menu.addItem(menuItem(isMuted ? "解除静音" : "静音", #selector(toggleMute)))
        menu.addItem(.separator())
        menu.addItem(menuItem("召回实乃理", #selector(recallPet)))
        menu.addItem(menuItem(wantsPetVisible ? "隐藏实乃理" : "显示实乃理", #selector(togglePet)))
        menu.addItem(.separator())
        menu.addItem(menuItem("退出实乃理", #selector(exitPet)))
        return menu
    }

    private static func menuIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let p = PixelPainter(ctx: ctx)
            p.flower(7, 6, petals: 0x000000, center: 0x000000)
            p.rect(0x000000, 7, 9, 2, 6)
            p.poly(0x000000, [8,12, 11,9, 14,9, 14,11, 11,13, 8,13])
            ctx.setBlendMode(.clear)
            p.rect(0x000000, 6, 5, 3, 3)
            return true
        }
        image.isTemplate = true
        return image
    }
}
