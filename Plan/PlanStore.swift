import Foundation
import SwiftUI

@MainActor
final class PlanStore: ObservableObject {
    static let shared = PlanStore()

    @Published var items: [PlanItem] = []
    @Published var history: [HistoryEntry] = []
    @Published var settings: Settings = Settings()
    @Published var toastMessage: String? = nil
    /// 从「今天」页点 AI 按钮时带过去、让 AI 页自动发送的提示词
    @Published var pendingAIPrompt: String? = nil
    /// 「控制」页的花销记录（单独存 expenses.json，不动原来的 data.json）
    @Published var expenses: [ExpenseRecord] = []
    /// 「控制」页最近一次 AI 分析结果
    @Published var expenseInsight: String = ""

    private var toastTask: Task<Void, Never>? = nil

    private init() {
        load()
        loadExpenses()
    }

    // MARK: 持久化（Application Support/Plan/data.json）

    private struct Persisted: Codable {
        var items: [PlanItem] = []
        var history: [HistoryEntry] = []
        var settings: Settings = Settings()
    }

    private var dirURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Plan", isDirectory: true)
    }
    private var fileURL: URL { dirURL.appendingPathComponent("data.json") }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Persisted(items: items, history: history, settings: settings))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("persist failed: \(error)")
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let p = try? JSONDecoder().decode(Persisted.self, from: data) else { return }
        items = p.items
        history = p.history
        settings = p.settings
    }

    func updateSettings(_ change: (inout Settings) -> Void) {
        change(&settings)
        persist()
    }

    // MARK: 花销记录持久化（Application Support/Plan/expenses.json）

    private struct PersistedExpenses: Codable {
        var expenses: [ExpenseRecord] = []
        var insight: String = ""
    }

    private var expensesFileURL: URL { dirURL.appendingPathComponent("expenses.json") }

    private func loadExpenses() {
        guard let data = try? Data(contentsOf: expensesFileURL),
              let p = try? JSONDecoder().decode(PersistedExpenses.self, from: data) else { return }
        expenses = p.expenses
        expenseInsight = p.insight
    }

    private func persistExpenses() {
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(PersistedExpenses(expenses: expenses, insight: expenseInsight))
            try data.write(to: expensesFileURL, options: .atomic)
        } catch {
            print("persist expenses failed: \(error)")
        }
    }

    // MARK: 花销记录增删改

    @discardableResult
    func addExpenses(_ drafts: [ExpenseDraft]) -> [ExpenseRecord] {
        var added: [ExpenseRecord] = []
        for d in drafts {
            let amt = (d.amount * 100).rounded() / 100
            guard amt > 0, amt.isFinite else { continue }
            let date = DateUtil.isValidDate(d.date) ? d.date : DateUtil.todayStr()
            let r = ExpenseRecord(date: date, amount: amt, category: d.category,
                                  note: d.note.trimmingCharacters(in: .whitespacesAndNewlines),
                                  ref: d.ref)
            expenses.append(r)
            added.append(r)
        }
        if !added.isEmpty { persistExpenses() }
        return added
    }

    func updateExpense(_ edited: ExpenseRecord) {
        guard let idx = expenses.firstIndex(where: { $0.id == edited.id }) else { return }
        var it = edited
        it.amount = (max(0, it.amount) * 100).rounded() / 100
        it.note = it.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !DateUtil.isValidDate(it.date) { it.date = DateUtil.todayStr() }
        expenses[idx] = it
        persistExpenses()
        showToast("已保存")
    }

    func deleteExpense(id: String) {
        guard let idx = expenses.firstIndex(where: { $0.id == id }) else { return }
        let it = expenses.remove(at: idx)
        persistExpenses()
        showToast("已删除「\(it.note.isEmpty ? it.category.name : it.note)」")
    }

    func setExpenseInsight(_ text: String) {
        expenseInsight = text
        persistExpenses()
    }

    func clearAllExpenses() {
        expenses.removeAll()
        expenseInsight = ""
        persistExpenses()
        showToast("已清空花销记录")
    }

    // MARK: 轻提示

    func showToast(_ msg: String, _ ms: UInt64 = 2200) {
        toastMessage = msg
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: ms * 1_000_000)
            if Task.isCancelled { return }
            if self?.toastMessage == msg { self?.toastMessage = nil }
        }
    }

    // MARK: 启动

    func bootstrap() async {
        guard settings.autoWriteNative else { return }
        if NativeSync.shared.reminderStatus() == .notDetermined {
            _ = await NativeSync.shared.requestReminders()
        }
        if NativeSync.shared.eventStatus() == .notDetermined {
            _ = await NativeSync.shared.requestEvents()
        }
        if (NativeSync.shared.remindersAuthorized || NativeSync.shared.eventsAuthorized), !pendingSyncItems.isEmpty {
            await syncPending(silent: true)
        }
        // 老版本写进日历的日程没有闹钟提醒：升级后自动补写一遍（默认提前 15 分钟 / 全天当天 09:00），只做一次
        if !settings.eventAlarmMigrated, NativeSync.shared.eventsAuthorized {
            let syncedEvents = items.filter { $0.type == .event && $0.isSynced }
            for ev in syncedEvents {
                await syncItem(id: ev.id)
            }
            updateSettings { $0.eventAlarmMigrated = true }
        }
    }

    // MARK: 增删改

    @discardableResult
    func add(draft: ParsedDraft, autoSync: Bool = true) -> PlanItem {
        var it = PlanItem()
        it.type = draft.type
        it.title = draft.title
        it.notes = draft.notes
        it.location = draft.type == .event ? draft.location : ""
        it.date = draft.date
        it.start = draft.start
        it.end = draft.type == .event ? draft.end : ""
        it.allDay = draft.start.isEmpty
        if draft.type == .event && it.date.isEmpty { it.date = DateUtil.todayStr() }
        if draft.type == .todo && draft.repeatRule != .none && it.date.isEmpty { it.date = DateUtil.todayStr() }
        it.category = draft.category
        it.important = draft.important
        it.repeatRule = draft.repeatRule
        items.append(it)
        settings.tourDone = true
        persist()
        showToast("已添加：\(summaryLabel(it))")
        if autoSync && settings.autoWriteNative {
            Task { await syncItem(id: it.id) }
        }
        return it
    }

    func saveItem(_ edited: PlanItem, isNew: Bool) {
        if isNew {
            var it = edited
            it.id = UUID().uuidString
            it.createdAt = Date()
            it.updatedAt = Date()
            it.reminderIdentifier = nil
            it.eventIdentifier = nil
            it.syncDirty = false
            if it.type == .event && it.date.isEmpty { it.date = DateUtil.todayStr() }
            if it.type == .todo && it.repeatRule != .none && it.date.isEmpty { it.date = DateUtil.todayStr() }
            if it.type == .todo { it.end = "" }
            it.allDay = it.start.isEmpty
            items.append(it)
            settings.tourDone = true
            persist()
            showToast("已添加：\(summaryLabel(it))")
            if settings.autoWriteNative {
                Task { await syncItem(id: it.id) }
            }
            return
        }

        guard let idx = items.firstIndex(where: { $0.id == edited.id }) else { return }
        let old = items[idx]
        var it = edited
        it.updatedAt = Date()
        if it.type == .todo { it.end = ""; it.location = "" }
        if it.type == .event && it.date.isEmpty { it.date = DateUtil.todayStr() }
        if it.type == .todo && it.repeatRule != .none && it.date.isEmpty { it.date = DateUtil.todayStr() }
        it.allDay = it.start.isEmpty

        let typeChanged = old.type != it.type
        let coreChanged = typeChanged || old.title != it.title || old.notes != it.notes || old.location != it.location
            || old.date != it.date || old.start != it.start || old.end != it.end || old.allDay != it.allDay
            || old.important != it.important || old.repeatRule != it.repeatRule
            || old.eventAlarmMinutes != it.eventAlarmMinutes

        if typeChanged {
            if let rid = old.reminderIdentifier { NativeSync.shared.removeReminder(rid) }
            if let eid = old.eventIdentifier { NativeSync.shared.removeEvent(eid) }
            it.reminderIdentifier = nil
            it.eventIdentifier = nil
            it.syncDirty = false
        } else if coreChanged && old.isSynced {
            // 日程：保存的同一刻就写进苹果「日历」，不等后台 Task 调度（之前会有一点点延迟）
            if it.type == .event && settings.autoWriteNative && NativeSync.shared.eventsAuthorized {
                do {
                    if let eid = try NativeSync.shared.writeEventNow(for: it, calendarName: settings.defaultCalendarName, defaultDuration: settings.defaultDuration) {
                        it.eventIdentifier = eid
                        it.syncDirty = false
                    } else {
                        it.syncDirty = true
                    }
                } catch {
                    it.syncDirty = true
                }
            } else {
                it.syncDirty = true
            }
        }

        items[idx] = it
        persist()
        showToast(coreChanged && it.syncDirty ? "已保存 · 正在重新写入原生" : "已保存")
        if coreChanged && settings.autoWriteNative && it.syncDirty {
            Task { await syncItem(id: it.id) }
        }
    }

    func toggleDone(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        var it = items[idx]
        guard it.type == .todo else { return }

        if it.done {
            it.done = false
            it.doneAt = nil
            it.updatedAt = Date()
            items[idx] = it
            persist()
            showToast("已恢复为未完成")
            if settings.autoWriteNative { Task { await syncItem(id: id) } }
            return
        }

        if it.repeatRule != .none {
            let today = DateUtil.todayStr()
            let anchor = it.date.isEmpty ? today : it.date
            history.insert(HistoryEntry(title: it.title, date: anchor, category: it.category, completedAt: Date()), at: 0)
            if history.count > 500 { history = Array(history.prefix(500)) }
            it.date = nextRepeatDate(it.repeatRule, anchor: anchor, after: today)
            it.updatedAt = Date()
            items[idx] = it
            persist()
            showToast("已完成本次，下次：\(DateUtil.dateMeta(it.date))")
            if settings.autoWriteNative { Task { await syncItem(id: id) } }
        } else {
            it.done = true
            it.doneAt = Date()
            it.updatedAt = Date()
            items[idx] = it
            persist()
            showToast("已完成 ✓")
            if let rid = it.reminderIdentifier {
                Task { await NativeSync.shared.markReminderCompleted(rid) }
            }
        }
    }

    func delete(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let it = items.remove(at: idx)
        persist()
        if let rid = it.reminderIdentifier { NativeSync.shared.removeReminder(rid) }
        if let eid = it.eventIdentifier { NativeSync.shared.removeEvent(eid) }
        showToast("已删除「\(it.title)」")
    }

    func clearCompleted() {
        items.removeAll { $0.type == .todo && $0.done && $0.repeatRule == .none }
        history.removeAll()
        persist()
        showToast("已清空已完成")
    }

    func clearAll() {
        items.removeAll()
        history.removeAll()
        persist()
        showToast("已清空全部数据")
    }

    // MARK: 写入原生

    var pendingSyncItems: [PlanItem] {
        items.filter { !($0.type == .todo && $0.done && $0.repeatRule == .none) && (!$0.isSynced || $0.syncDirty) }
    }

    func syncItem(id: String) async {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items[idx]
        if item.type == .todo && item.done && item.repeatRule == .none { return }
        do {
            if item.type == .todo {
                let rid = try await NativeSync.shared.writeReminder(
                    for: item, listName: settings.defaultListName, defaultTime: settings.defaultReminderTime)
                if let i = items.firstIndex(where: { $0.id == id }) {
                    if let rid {
                        items[i].reminderIdentifier = rid
                        items[i].syncDirty = false
                        persist()
                    } else if !NativeSync.shared.remindersAuthorized {
                        showToast("没有「提醒事项」权限，未写入原生")
                    }
                }
            } else {
                let eid = try await NativeSync.shared.writeEvent(
                    for: item, calendarName: settings.defaultCalendarName, defaultDuration: settings.defaultDuration)
                if let i = items.firstIndex(where: { $0.id == id }) {
                    if let eid {
                        items[i].eventIdentifier = eid
                        items[i].syncDirty = false
                        persist()
                    } else if !NativeSync.shared.eventsAuthorized {
                        showToast("没有「日历」权限，未写入原生")
                    }
                }
            }
        } catch {
            showToast("写入原生失败：\(error.localizedDescription)")
        }
    }

    func syncPending(silent: Bool = false) async {
        let pending = pendingSyncItems
        if pending.isEmpty { return }
        for it in pending {
            await syncItem(id: it.id)
        }
        if !silent { showToast("已写入原生 \(pending.count) 条") }
    }

    // MARK: 查询

    func events(on ds: String) -> [PlanItem] {
        items
            .filter { $0.type == .event && occursOnEvent($0, ds) }
            .sorted { a, b in
                let at = (a.allDay || a.start.isEmpty) ? -1 : (DateUtil.minutesOf(a.start) ?? -1)
                let bt = (b.allDay || b.start.isEmpty) ? -1 : (DateUtil.minutesOf(b.start) ?? -1)
                if at != bt { return at < bt }
                return a.title.localizedCompare(b.title) == .orderedAscending
            }
    }

    func exportJSON() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let p = Persisted(items: items, history: history, settings: settings)
        guard let data = try? enc.encode(p), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }
}
