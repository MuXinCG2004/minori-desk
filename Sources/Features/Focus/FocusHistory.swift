import AppKit
import SwiftUI

private struct FocusDay: Identifiable {
    let id: Date
    var minutes = 0
    var rounds = 0

    static func week(from records: [FocusRecord], at now: Date, calendar: Calendar = .current) -> [Self] {
        let today = calendar.startOfDay(for: now)
        let dates = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let earliest = dates.first ?? today
        var days = dates.map { Self(id: $0) }
        for record in records where record.endedAt >= earliest && record.endedAt <= now {
            let day = calendar.startOfDay(for: record.endedAt)
            guard let index = dates.firstIndex(of: day) else { continue }
            days[index].minutes += record.minutes
            days[index].rounds += 1
        }
        return days
    }
}

final class FocusHistory: NSObject {
    private static let historyKey = "completedFocusHistory"
    private let defaults: UserDefaults
    private var records: [FocusRecord]
    private var window: NSWindow?
    private var content: NSHostingController<FocusHistoryView>?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        records = (defaults.data(forKey: Self.historyKey)
            .flatMap { try? JSONDecoder().decode([FocusRecord].self, from: $0) } ?? [])
            .filter { (1...180).contains($0.minutes) }
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(calendarChanged(_:)),
                                               name: .NSCalendarDayChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(calendarChanged(_:)),
                                               name: .NSSystemTimeZoneDidChange, object: nil)
    }

    func record(_ completed: [FocusRecord]) {
        guard !completed.isEmpty else { return }
        records.append(contentsOf: completed)
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: Self.historyKey)
        }
        refresh()
    }

    func show() {
        if window == nil {
            let content = NSHostingController(rootView: makeView())
            let window = NSWindow(contentViewController: content)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.title = "专注记录"
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 440, height: 280))
            window.center()
            self.content = content
            self.window = window
        } else {
            refresh()
        }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func calendarChanged(_ notification: Notification) {
        refresh()
    }

    private func refresh() {
        content?.rootView = makeView()
    }

    private func makeView() -> FocusHistoryView {
        FocusHistoryView(days: FocusDay.week(from: records, at: .now))
    }
}

private struct FocusHistoryView: View {
    let days: [FocusDay]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 20) {
                summary("今天", minutes: days.last?.minutes ?? 0, rounds: days.last?.rounds ?? 0)
                Divider()
                summary("最近 7 天", minutes: days.reduce(0) { $0 + $1.minutes },
                        rounds: days.reduce(0) { $0 + $1.rounds })
            }
            .frame(height: 51)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("每日专注时长")
                    .font(.headline)
                HStack(spacing: 8) {
                    ForEach(days) { day in
                        column(for: day)
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func summary(_ title: String, minutes: Int, rounds: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("\(rounds) 轮 · \(minutes) 分钟")
                .font(.system(size: 20, weight: .semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func column(for day: FocusDay) -> some View {
        let isToday = day.id == days.last?.id
        let date = day.id.formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh_CN")))
        let label = isToday ? "今天" : date
        let peak = max(1, days.map(\.minutes).max() ?? 0)
        let height = max(2, 74 * CGFloat(day.minutes) / CGFloat(peak))
        let color: Color = day.minutes == 0 ? .secondary.opacity(0.25) : .accentColor.opacity(isToday ? 1 : 0.55)

        return VStack(spacing: 6) {
            Text("\(day.minutes) 分钟")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            RoundedRectangle(cornerRadius: 4)
                .fill(color)
                .frame(width: 22, height: height)
                .frame(height: 74, alignment: .bottom)
            Text(label)
                .font(.caption.weight(isToday ? .semibold : .regular))
        }
        .frame(maxWidth: .infinity)
        .help("\(date) · \(day.rounds) 轮 · \(day.minutes) 分钟")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label)，\(day.rounds) 轮，\(day.minutes) 分钟")
    }
}
