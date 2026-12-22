import Foundation
import EventKit

/// 把日程的「提醒（闹钟）」设置换算成 EventKit 的提醒时间：
/// - 有具体开始时间：提前 N 分钟（相对偏移），0 = 开始时，默认提前 15 分钟；
/// - 全天日程：默认当天 09:00，选「前一天 20:00」= -3；-1 一律表示不提醒。
enum EventAlarmPlanner {
    struct Plan: Equatable {
        /// 相对开始时间的偏移（秒），负数=提前；与 absoluteDate 二选一
        let relativeOffset: TimeInterval?
        /// 绝对提醒时间（全天日程用）
        let absoluteDate: Date?
    }

    static let defaultTimedMinutes = 15

    static func plan(for item: PlanItem) -> Plan? {
        if item.type != .event { return nil }
        let mins = item.eventAlarmMinutes
        if mins == -1 { return nil }
        if item.allDay || item.start.isEmpty {
            guard let day = DateUtil.parseDate(item.date) else { return nil }
            let startOfDay = DateUtil.cal.startOfDay(for: day)
            if mins == -3, let d = DateUtil.cal.date(byAdding: .hour, value: -4, to: startOfDay) {
                return Plan(relativeOffset: nil, absoluteDate: d) // 前一天 20:00
            }
            if let d = DateUtil.cal.date(byAdding: .hour, value: 9, to: startOfDay) {
                return Plan(relativeOffset: nil, absoluteDate: d) // 当天 09:00
            }
            return nil
        }
        let before = max(0, mins ?? defaultTimedMinutes)
        return Plan(relativeOffset: -Double(before) * 60, absoluteDate: nil)
    }
}

/// 直接通过 EventKit 读写系统「提醒事项」和「日历」（原生 App 的优势：不用快捷指令）
final class NativeSync {
    static let shared = NativeSync()
    let store = EKEventStore()

    enum SyncError: LocalizedError {
        case noPermission(String)
        case noList
        case noCalendar
        case badDate

        var errorDescription: String? {
            switch self {
            case .noPermission(let what): return "没有\(what)权限，请到 设置 → 隐私与安全性 里允许"
            case .noList: return "找不到可写入的提醒列表"
            case .noCalendar: return "找不到可写入的日历"
            case .badDate: return "日期格式不对"
            }
        }
    }

    // MARK: 权限

    func reminderStatus() -> EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .reminder) }
    func eventStatus() -> EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }

    var remindersAuthorized: Bool { reminderStatus() == .fullAccess }
    var eventsAuthorized: Bool { eventStatus() == .fullAccess || eventStatus() == .writeOnly }

    @discardableResult
    func requestReminders() async -> Bool {
        do {
            return try await store.requestFullAccessToReminders()
        } catch {
            return false
        }
    }

    @discardableResult
    func requestEvents() async -> Bool {
        do {
            return try await store.requestFullAccessToEvents()
        } catch {
            return false
        }
    }

    // MARK: 列表 / 日历选择

    func reminderCalendar(named name: String) -> EKCalendar? {
        let cals = store.calendars(for: .reminder).filter { $0.allowsContentModifications }
        if !name.isEmpty, let m = cals.first(where: { $0.title == name }) { return m }
        if let def = store.defaultCalendarForNewReminders() { return def }
        return cals.first
    }

    func eventCalendar(named name: String) -> EKCalendar? {
        let cals = store.calendars(for: .event).filter { $0.allowsContentModifications }
        if !name.isEmpty, let m = cals.first(where: { $0.title == name }) { return m }
        if let def = store.defaultCalendarForNewEvents { return def }
        return cals.first
    }

    func reminderListNames() -> [String] {
        store.calendars(for: .reminder).filter { $0.allowsContentModifications }.map { $0.title }
    }

    func calendarNames() -> [String] {
        store.calendars(for: .event).filter { $0.allowsContentModifications }.map { $0.title }
    }

    // MARK: 写提醒事项

    /// 写入或更新一条提醒事项；返回 EventKit 标识（没有权限/没有列表时返回 nil）
    func writeReminder(for item: PlanItem, listName: String, defaultTime: String) async throws -> String? {
        if !remindersAuthorized {
            let ok = await requestReminders()
            if !ok && !remindersAuthorized { return nil }
        }
        let reminder: EKReminder
        var isNew = false
        if let id = item.reminderIdentifier, let existing = store.calendarItem(withIdentifier: id) as? EKReminder {
            reminder = existing
        } else {
            reminder = EKReminder(eventStore: store)
            isNew = true
        }
        guard let cal = isNew ? reminderCalendar(named: listName) : (reminder.calendar ?? reminderCalendar(named: listName)) else {
            throw SyncError.noList
        }
        reminder.calendar = cal
        reminder.title = item.title
        reminder.notes = item.notes.isEmpty ? nil : item.notes
        reminder.priority = item.important ? 1 : 0
        reminder.dueDateComponents = nil
        reminder.alarms = nil

        if !item.date.isEmpty {
            let time = item.start.isEmpty ? defaultTime : item.start
            if let d = DateUtil.dateTime(date: item.date, time: time) {
                let comps = DateUtil.cal.dateComponents([.year, .month, .day, .hour, .minute], from: d)
                reminder.dueDateComponents = comps
                reminder.addAlarm(EKAlarm(absoluteDate: d))
            }
        }
        reminder.isCompleted = item.done
        try store.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
    }

    // MARK: 写日历

    /// 写入或更新一条日历日程；返回 EventKit 标识（没有权限/没有日历时返回 nil）
    func writeEvent(for item: PlanItem, calendarName: String, defaultDuration: Int) async throws -> String? {
        if !eventsAuthorized {
            let ok = await requestEvents()
            if !ok && !eventsAuthorized { return nil }
        }
        return try writeEventNow(for: item, calendarName: calendarName, defaultDuration: defaultDuration)
    }

    /// 同步写入/更新日历日程（已经拿到日历权限时用；不申请权限、不等 Task 调度）。
    /// 编辑已有日程时在保存的同一刻立刻写进苹果「日历」，没有延迟。
    @discardableResult
    func writeEventNow(for item: PlanItem, calendarName: String, defaultDuration: Int) throws -> String? {
        guard eventsAuthorized else { return nil }
        let event: EKEvent
        var isNew = false
        if let id = item.eventIdentifier, let existing = store.calendarItem(withIdentifier: id) as? EKEvent {
            event = existing
        } else {
            event = EKEvent(eventStore: store)
            isNew = true
        }
        guard let cal = isNew ? eventCalendar(named: calendarName) : (event.calendar ?? eventCalendar(named: calendarName)) else {
            throw SyncError.noCalendar
        }
        event.calendar = cal
        event.title = item.title
        guard let day = DateUtil.parseDate(item.date) else { throw SyncError.badDate }

        if item.allDay || item.start.isEmpty {
            let startOfDay = DateUtil.cal.startOfDay(for: day)
            event.isAllDay = true
            event.startDate = startOfDay
            event.endDate = DateUtil.cal.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(86400)
        } else {
            guard let s = DateUtil.dateTime(date: item.date, time: item.start) else { throw SyncError.badDate }
            let endStr = item.end.isEmpty ? DateUtil.addMinutes(item.start, defaultDuration) : item.end
            let e = DateUtil.dateTime(date: item.date, time: endStr) ?? s.addingTimeInterval(TimeInterval((defaultDuration > 0 ? defaultDuration : 60) * 60))
            event.isAllDay = false
            event.startDate = s
            event.endDate = max(e, s.addingTimeInterval(60))
        }
        event.location = item.location.isEmpty ? nil : item.location
        event.notes = item.notes.isEmpty ? nil : item.notes
        // 日程提醒（闹钟）：和待办一样到点由系统通知；先清掉旧的再按设置加
        event.alarms = nil
        if let plan = EventAlarmPlanner.plan(for: item) {
            if let rel = plan.relativeOffset {
                event.addAlarm(EKAlarm(relativeOffset: rel))
            } else if let abs = plan.absoluteDate {
                event.addAlarm(EKAlarm(absoluteDate: abs))
            }
        }
        try store.save(event, span: .thisEvent, commit: true)
        return event.calendarItemIdentifier
    }

    // MARK: 完成 / 删除

    func markReminderCompleted(_ identifier: String) async {
        guard let rem = store.calendarItem(withIdentifier: identifier) as? EKReminder else { return }
        rem.isCompleted = true
        try? store.save(rem, commit: true)
    }

    func removeReminder(_ identifier: String) {
        guard let rem = store.calendarItem(withIdentifier: identifier) as? EKReminder else { return }
        try? store.remove(rem, commit: true)
    }

    func removeEvent(_ identifier: String) {
        guard let ev = store.calendarItem(withIdentifier: identifier) as? EKEvent else { return }
        try? store.remove(ev, span: .thisEvent, commit: true)
    }
}
