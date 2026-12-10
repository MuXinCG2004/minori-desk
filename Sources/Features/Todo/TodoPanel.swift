import Foundation
import SwiftUI

final class TodoPanel {
    private let model = TodoPanelModel()

    var onFeedback: ((PetFeedback) -> Void)? {
        get { model.onFeedback }
        set { model.onFeedback = newValue }
    }

    @MainActor func deskContent() -> some View {
        TodoPanelView(model: model)
    }
}

private final class TodoPanelModel: ObservableObject {
    @Published private(set) var tasks: [Todo] = []
    @Published private(set) var now = Date()
    @Published private(set) var readError: String?
    @Published var actionError: String?
    var onFeedback: ((PetFeedback) -> Void)?

    var recentCompletion: (task: Todo, action: WidgetCompletion)? {
        TodoList.recentWidgetCompletion(in: tasks, at: now)
    }

    func reload() {
        do {
            tasks = try TodoStore.shared().loadApplyingAutoArchive().tasks
            readError = nil
        } catch {
            readError = (error as? LocalizedError)?.errorDescription ?? "无法读取待办文件。"
        }
        updateTime()
    }

    func updateTime() {
        now = .now
    }

    func add(_ title: String) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        return mutate(.todoAdded) { $0.append(Todo(title: title)) }
    }

    func complete(_ taskID: String) {
        mutate(.todoCompleted) { tasks in
            let now = Date()
            try TodoList.complete(taskID, in: &tasks, now: now, widgetCompletion: WidgetCompletion(now: now))
        }
    }

    func undo(_ action: WidgetCompletion, for taskID: String) {
        mutate(.todoReopened) { TodoList.undoWidgetCompletion(action.id, taskID: taskID, in: &$0) }
    }

    func save(_ draft: TodoDraft) -> Bool {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        let deadline = draft.hasDeadline ? draft.deadline : nil
        return mutate { tasks in
            guard TodoList.availableTask(draft.id, in: tasks) != nil else { throw TodoError.unavailableTask }
            TodoList.update(draft.id, in: &tasks) { task in
                task.title = title
                task.priority = draft.priority
                if task.deadline != deadline {
                    task.deadline = deadline
                    if task.repeatMode == .monthly {
                        task.repeatAnchorDay = deadline.map { Calendar.current.component(.day, from: $0) }
                    }
                }
            }
        }
    }

    @discardableResult
    private func mutate(_ feedback: PetFeedback? = nil, _ work: (inout [Todo]) throws -> Void) -> Bool {
        do {
            let changed = try TodoStore.shared().change { tasks in
                let previous = tasks
                try work(&tasks)
                return tasks != previous
            }
            reload()
            if let feedback, changed, readError == nil { onFeedback?(feedback) }
            return true
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? "无法保存待办改动。"
            return false
        }
    }
}

private struct TodoDraft {
    let id: String
    var title: String
    var priority: Priority
    var hasDeadline: Bool
    var deadline: Date

    init(_ task: Todo) {
        id = task.id
        title = task.title
        priority = task.priority
        hasDeadline = task.deadline != nil
        deadline = task.deadline ?? Date().addingTimeInterval(3_600)
    }
}

private extension Priority {
    var label: String {
        switch self {
        case .none: "无"
        case .low: "低"
        case .medium: "中"
        case .high: "高"
        }
    }
}

private struct TodoPanelView: View {
    @ObservedObject var model: TodoPanelModel
    @State private var newTitle = ""
    @State private var checklistID: String?
    @State private var draft: TodoDraft?

    var body: some View {
        let recent = model.recentCompletion
        VStack(alignment: .leading, spacing: 8) {
            if let editing = Binding($draft) {
                editor(editing)
            } else {
                listContent(recent: recent)
            }

            if let error = model.actionError {
                HStack(spacing: 6) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .lineLimit(2)
                        .help(error)
                    Spacer(minLength: 0)
                    Button {
                        model.actionError = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("关闭提示")
                }
                .font(.caption)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { model.reload() }
        .onReceive(DistributedNotificationCenter.default().publisher(for: TodoStore.changed).receive(on: RunLoop.main)) { _ in
            model.reload()
        }
        .task(id: model.now) {
            let delay = recent.map { $0.action.expiresAt.timeIntervalSinceNow } ?? 30
            do {
                try await Task.sleep(for: .seconds(min(30, max(0, delay))))
                model.updateTime()
            } catch {}
        }
    }

    @ViewBuilder
    private func listContent(recent: (task: Todo, action: WidgetCompletion)?) -> some View {
        HStack(spacing: 8) {
            TextField("新待办名称", text: $newTitle)
                .onSubmit(add)
                .accessibilityLabel("新待办名称")
            Button("添加", action: add)
                .buttonStyle(.borderedProminent)
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.readError != nil)
        }
        .controlSize(.small)

        if let error = model.readError {
            VStack(alignment: .leading, spacing: 8) {
                Label("无法读取待办", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text(error)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .help(error)
                Button("重试", action: model.reload)
                Spacer()
            }
        } else {
            taskList
            if let recent {
                HStack {
                    Text("已完成 · \(recent.task.title)")
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("撤销完成") { model.undo(recent.action, for: recent.task.id) }
                        .help("完成后 5 分钟内可以撤销")
                }
                .font(.callout)
                .controlSize(.small)
            }
        }
    }

    private func editor(_ editing: Binding<TodoDraft>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("编辑待办").font(.headline)
            TextField("待办名称", text: editing.title)
                .accessibilityLabel("待办名称")
                .onSubmit { save(editing.wrappedValue) }
            Picker("优先级", selection: editing.priority) {
                ForEach(Priority.allCases, id: \.self) { priority in
                    Text(priority.label).tag(priority)
                }
            }
            Toggle("设置截止时间", isOn: editing.hasDeadline)
            if editing.wrappedValue.hasDeadline {
                DatePicker("截止时间", selection: editing.deadline, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "zh_CN"))
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("取消") { draft = nil }
                Button("保存") { save(editing.wrappedValue) }
                    .buttonStyle(.borderedProminent)
                    .disabled(editing.wrappedValue.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .controlSize(.small)
    }

    private func add() {
        guard model.readError == nil, model.add(newTitle) else { return }
        newTitle = ""
        checklistID = nil
    }

    private func save(_ editing: TodoDraft) {
        if model.save(editing) { draft = nil }
    }

    @ViewBuilder private var taskList: some View {
        if let checklistID {
            HStack {
                Button {
                    self.checklistID = nil
                } label: {
                    Label("返回", systemImage: "chevron.left")
                }
                Spacer()
            }
            if let parent = TodoList.availableTask(checklistID, in: model.tasks) {
                rows(TodoList.checklist(parent), isChecklist: true)
            } else {
                emptyState("这条待办已不在列表中")
            }
        } else {
            let items = TodoList.overview(model.tasks, now: model.now)
            if items.isEmpty {
                emptyState("暂无待办")
            } else {
                rows(items)
            }
        }
    }

    private func emptyState(_ message: String) -> some View {
        Text(message)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rows(_ rows: [TodoRow], isChecklist: Bool = false) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    taskRow(row, isChecklist: isChecklist)
                    if row.id != rows.last?.id { Divider() }
                }
            }
            .padding(.trailing, 7)
        }
    }

    private func taskRow(_ row: TodoRow, isChecklist: Bool) -> some View {
        let task = row.task
        return HStack(spacing: 5) {
            if task.done {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                    .accessibilityLabel("已完成")
            } else {
                rowAction(row, isChecklist: isChecklist)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).lineLimit(2)
                if let detail = taskDetail(row, isChecklist: isChecklist) {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button {
                draft = TodoDraft(task)
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("编辑「\(task.title)」")
            .help("编辑待办")
        }
        .font(.callout)
        .padding(.vertical, 4)
        .padding(.leading, isChecklist ? CGFloat(min(row.depth, 5)) * 8 : 0)
    }

    private func rowAction(_ row: TodoRow, isChecklist: Bool) -> some View {
        let hasChildren = row.task.hasOpenChildren
        return Button {
            if hasChildren { checklistID = row.id } else { model.complete(row.id) }
        } label: {
            Image(systemName: hasChildren ? "list.bullet.indent" : "circle")
                .font(.system(size: 15))
                .frame(width: 22, height: 23)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(isChecklist && hasChildren)
        .accessibilityLabel(hasChildren ? "查看「\(row.task.title)」的子任务" : "完成「\(row.task.title)」")
        .help(hasChildren ? (isChecklist ? "请先完成子任务" : "查看子任务") : "完成待办")
    }

    private func taskDetail(_ row: TodoRow, isChecklist: Bool) -> String? {
        var parts: [String] = []
        if let parent = row.parentTitle, !isChecklist { parts.append(parent) }
        if row.task.priority != .none { parts.append("\(row.task.priority.label)优先级") }
        if let deadline = row.task.deadline {
            let date = Self.dayStyle.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            let text = deadline.formatted(date)
            parts.append(deadline < model.now && !row.task.done ? "已逾期 \(text)" : text)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static let dayStyle = Date.FormatStyle.dateTime.month().day().locale(Locale(identifier: "zh_CN"))
}
