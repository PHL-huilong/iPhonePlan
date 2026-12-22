import Foundation
import SwiftUI

// MARK: - 基础枚举

enum ItemType: String, Codable {
    case todo, event
}

enum PlanCategory: String, Codable, CaseIterable, Identifiable {
    case study, club, life, other
    var id: String { rawValue }
    var name: String {
        switch self {
        case .study: return "学习"
        case .club: return "社团"
        case .life: return "生活"
        case .other: return "其他"
        }
    }
    var color: Color {
        switch self {
        case .study: return Color(hex: 0x6a93ff)
        case .club: return Color(hex: 0xb58cff)
        case .life: return Color(hex: 0x46d6a8)
        case .other: return Color(hex: 0xffb454)
        }
    }
}

enum RepeatRule: String, Codable, CaseIterable, Identifiable {
    case none, daily, weekly, weekday, monthly
    var id: String { rawValue }
    var name: String {
        switch self {
        case .none: return "不重复"
        case .daily: return "每天"
        case .weekly: return "每周"
        case .weekday: return "工作日（周一至周五）"
        case .monthly: return "每月"
        }
    }
    var shortName: String {
        switch self {
        case .none: return ""
        case .daily: return "每天"
        case .weekly: return "每周"
        case .weekday: return "工作日"
        case .monthly: return "每月"
        }
    }
}

enum ParseMode: String, CaseIterable, Identifiable {
    case auto, todo, event
    var id: String { rawValue }
    var name: String {
        switch self {
        case .auto: return "自动"
        case .todo: return "待办"
        case .event: return "日程"
        }
    }
}

// MARK: - 数据模型

struct PlanItem: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var type: ItemType = .todo
    var title: String = ""
    var notes: String = ""
    var location: String = ""
    /// "yyyy-MM-dd"；待办可为空（随时）
    var date: String = ""
    /// "HH:mm"；待办为提醒时间，日程为开始时间
    var start: String = ""
    /// "HH:mm"；仅日程
    var end: String = ""
    var allDay: Bool = true
    var category: PlanCategory = .other
    var important: Bool = false
    var repeatRule: RepeatRule = .none
    var done: Bool = false
    var doneAt: Date? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    /// 写入原生后保存的 EventKit 标识
    var reminderIdentifier: String? = nil
    var eventIdentifier: String? = nil
    /// 写入后又被改动，原生里还是旧内容
    var syncDirty: Bool = false
    /// 日程提醒（闹钟）设置：nil = 默认（有时间：提前 15 分钟；全天：当天 09:00）；
    /// -1 = 不提醒；0 = 开始时；>0 = 提前 N 分钟；全天专用：-2 = 当天 09:00，-3 = 前一天 20:00
    var eventAlarmMinutes: Int? = nil

    var isSynced: Bool {
        type == .todo ? reminderIdentifier != nil : eventIdentifier != nil
    }
}

struct HistoryEntry: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String = ""
    var date: String = ""
    var category: PlanCategory = .other
    var completedAt: Date = Date()
}

struct Settings: Codable, Equatable {
    var autoWriteNative: Bool = true
    var defaultDuration: Int = 60
    var defaultReminderTime: String = "09:00"
    var defaultListName: String = ""
    var defaultCalendarName: String = ""
    var tourDone: Bool = false

    // AI 智能助手（DeepSeek / OpenAI 兼容接口；API Key 存在本机钥匙串，不写进这里）
    var aiEnabled: Bool = false
    var aiBaseURL: String = "https://api.deepseek.com"
    var aiModel: String = "deepseek-chat"
    var aiParseQuickAdd: Bool = true
    // 识图（给 AI 发截图/图片）用的模型与地址：留空 = 用上面同一套
    var aiVisionModel: String = ""
    var aiVisionBaseURL: String = ""
    /// 老版本已经写进日历的日程有没有批量补过一次「默认提醒」
    var eventAlarmMigrated: Bool = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case autoWriteNative, defaultDuration, defaultReminderTime, defaultListName, defaultCalendarName, tourDone
        case aiEnabled, aiBaseURL, aiModel, aiParseQuickAdd, aiVisionModel, aiVisionBaseURL
        case eventAlarmMigrated
    }

    // 旧版本存档里没有新字段，缺失时用默认值，避免升级后读不出老数据
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        autoWriteNative = (try? c.decodeIfPresent(Bool.self, forKey: .autoWriteNative)) ?? true
        defaultDuration = (try? c.decodeIfPresent(Int.self, forKey: .defaultDuration)) ?? 60
        defaultReminderTime = (try? c.decodeIfPresent(String.self, forKey: .defaultReminderTime)) ?? "09:00"
        defaultListName = (try? c.decodeIfPresent(String.self, forKey: .defaultListName)) ?? ""
        defaultCalendarName = (try? c.decodeIfPresent(String.self, forKey: .defaultCalendarName)) ?? ""
        tourDone = (try? c.decodeIfPresent(Bool.self, forKey: .tourDone)) ?? false
        aiEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .aiEnabled)) ?? false
        aiBaseURL = (try? c.decodeIfPresent(String.self, forKey: .aiBaseURL)) ?? "https://api.deepseek.com"
        aiModel = (try? c.decodeIfPresent(String.self, forKey: .aiModel)) ?? "deepseek-chat"
        aiParseQuickAdd = (try? c.decodeIfPresent(Bool.self, forKey: .aiParseQuickAdd)) ?? true
        aiVisionModel = (try? c.decodeIfPresent(String.self, forKey: .aiVisionModel)) ?? ""
        aiVisionBaseURL = (try? c.decodeIfPresent(String.self, forKey: .aiVisionBaseURL)) ?? ""
        eventAlarmMigrated = (try? c.decodeIfPresent(Bool.self, forKey: .eventAlarmMigrated)) ?? false
    }
}

/// 自然语言解析结果（也用于「更多…」打开编辑框时预填）
struct ParsedDraft: Equatable {
    var type: ItemType = .todo
    var title: String = ""
    var date: String = ""
    var dateExplicit: Bool = false
    var start: String = ""
    var end: String = ""
    var allDay: Bool = true
    var category: PlanCategory = .other
    var important: Bool = false
    var location: String = ""
    var repeatRule: RepeatRule = .none
    var notes: String = ""
    var durationMin: Int = 0
    var hasClock: Bool = false
    var periodDefault: Bool = false
    var raw: String = ""
}

// MARK: - 日期时间工具（全部按手机本地时间）

enum DateUtil {
    static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "zh_CN")
        c.timeZone = TimeZone.current
        return c
    }

    static func pad2(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    static func fmtDate(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(pad2(c.month ?? 1))-\(pad2(c.day ?? 1))"
    }

    static func parseDate(_ s: String) -> Date? {
        let parts = s.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var comp = DateComponents()
        comp.year = parts[0]
        comp.month = parts[1]
        comp.day = parts[2]
        comp.hour = 12
        return cal.date(from: comp)
    }

    static func isValidDate(_ s: String) -> Bool {
        guard s.count == 10, let d = parseDate(s) else { return false }
        return fmtDate(d) == s
    }

    static func todayStr(_ now: Date = Date()) -> String { fmtDate(now) }

    static func addDays(_ s: String, _ n: Int) -> String {
        guard let d = parseDate(s), let r = cal.date(byAdding: .day, value: n, to: d) else { return s }
        return fmtDate(r)
    }

    static func diffDays(_ a: String, _ b: String) -> Int {
        guard let da = parseDate(a), let db = parseDate(b) else { return 0 }
        let ca = cal.startOfDay(for: da)
        let cb = cal.startOfDay(for: db)
        return cal.dateComponents([.day], from: cb, to: ca).day ?? 0
    }

    /// 与 JS 的 getDay() 一致：0=周日 … 6=周六
    static func weekdayIndex(_ s: String) -> Int {
        guard let d = parseDate(s) else { return 0 }
        return cal.component(.weekday, from: d) - 1
    }

    static func daysInMonth(_ year: Int, _ month: Int) -> Int {
        var comp = DateComponents()
        comp.year = year
        comp.month = month
        comp.day = 1
        comp.hour = 12
        guard let d = cal.date(from: comp), let r = cal.range(of: .day, in: .month, for: d) else { return 30 }
        return r.count
    }

    static func minutesOf(_ t: String) -> Int? {
        let parts = t.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }

    static func fmtMinutes(_ minutes: Int) -> String {
        let v = max(0, Swift.min(23 * 60 + 59, minutes))
        return "\(pad2(v / 60)):\(pad2(v % 60))"
    }

    static func addMinutes(_ t: String, _ n: Int) -> String {
        guard let v = minutesOf(t) else { return t }
        return fmtMinutes(v + n)
    }

    /// "yyyy-MM-dd" + "HH:mm" → 本地 Date
    static func dateTime(date: String, time: String) -> Date? {
        let d = date.split(separator: "-").compactMap { Int($0) }
        let t = time.split(separator: ":").compactMap { Int($0) }
        guard d.count == 3, t.count == 2 else { return nil }
        var comp = DateComponents()
        comp.year = d[0]; comp.month = d[1]; comp.day = d[2]
        comp.hour = t[0]; comp.minute = t[1]; comp.second = 0
        return cal.date(from: comp)
    }

    static let weekNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    static func weekendName(_ ds: String) -> String {
        weekNames[weekdayIndex(ds) % 7]
    }

    static func dateShort(_ ds: String) -> String {
        let diff = diffDays(ds, todayStr())
        if diff == 0 { return "今天" }
        if diff == 1 { return "明天" }
        if diff == 2 { return "后天" }
        if diff == -1 { return "昨天" }
        guard let d = parseDate(ds) else { return ds }
        let c = cal.dateComponents([.year, .month, .day], from: d)
        let md = "\(c.month ?? 0)月\(c.day ?? 0)日"
        let y = c.year ?? 0
        let thisYear = cal.component(.year, from: Date())
        return y != thisYear ? "\(y)年\(md)" : md
    }

    static func dateMeta(_ ds: String) -> String {
        let diff = diffDays(ds, todayStr())
        if diff == 0 { return "今天" }
        if diff == 1 { return "明天" }
        if diff == 2 { return "后天" }
        if diff == -1 { return "昨天" }
        guard let d = parseDate(ds) else { return ds }
        let c = cal.dateComponents([.year, .month, .day], from: d)
        let md = "\(c.month ?? 0)月\(c.day ?? 0)日 \(weekendName(ds))"
        let y = c.year ?? 0
        let thisYear = cal.component(.year, from: Date())
        return y != thisYear ? "\(y)年\(md)" : md
    }

    static func dateLabel(_ ds: String) -> String {
        let diff = diffDays(ds, todayStr())
        let rel: String
        switch diff {
        case 0: rel = "今天"
        case 1: rel = "明天"
        case 2: rel = "后天"
        case -1: rel = "昨天"
        default: rel = ""
        }
        guard let d = parseDate(ds) else { return ds }
        let c = cal.dateComponents([.year, .month, .day], from: d)
        let y = (c.year ?? 0) != cal.component(.year, from: Date()) ? "\(c.year ?? 0)年" : ""
        let base = "\(y)\(c.month ?? 0)月\(c.day ?? 0)日 \(weekendName(ds))"
        return rel.isEmpty ? base : "\(rel) \(base)"
    }

    static func fmtStamp(_ ts: Date) -> String {
        let c = cal.dateComponents([.month, .day, .hour, .minute], from: ts)
        return "\(c.month ?? 0)月\(c.day ?? 0)日 \(pad2(c.hour ?? 0)):\(pad2(c.minute ?? 0))"
    }
}

// MARK: - 重复规则

/// rule 是否在 anchor 之后的某天 ds 发生
func repeatMatches(_ rule: RepeatRule, anchor: String, date ds: String) -> Bool {
    if rule == .none { return ds == anchor }
    if ds < anchor { return false }
    switch rule {
    case .none:
        return ds == anchor
    case .daily:
        return true
    case .weekly:
        return DateUtil.weekdayIndex(ds) == DateUtil.weekdayIndex(anchor)
    case .weekday:
        let w = DateUtil.weekdayIndex(ds)
        return w >= 1 && w <= 5
    case .monthly:
        guard let a = DateUtil.parseDate(anchor), let d = DateUtil.parseDate(ds) else { return false }
        let ac = DateUtil.cal.dateComponents([.day], from: a)
        let dc = DateUtil.cal.dateComponents([.year, .month, .day], from: d)
        let anchorDay = ac.day ?? 1
        let dim = DateUtil.daysInMonth(dc.year ?? 2026, dc.month ?? 1)
        return (dc.day ?? 1) == min(anchorDay, dim)
    }
}

func occursOnEvent(_ item: PlanItem, _ ds: String) -> Bool {
    if item.type != .event || item.date.isEmpty { return false }
    if item.repeatRule != .none { return repeatMatches(item.repeatRule, anchor: item.date, date: ds) }
    return item.date == ds
}

/// anchor 之后、严格晚于 after 的下一次发生日期
func nextRepeatDate(_ rule: RepeatRule, anchor: String, after: String) -> String {
    if rule == .none { return anchor }
    var d = DateUtil.addDays(anchor, 1)
    var guardCount = 0
    while !(repeatMatches(rule, anchor: anchor, date: d) && d > after) && guardCount < 800 {
        d = DateUtil.addDays(d, 1)
        guardCount += 1
    }
    return d
}

// MARK: - 条目摘要 / 预览文案

func whenText(_ d: ParsedDraft) -> String {
    if d.type == .event {
        return DateUtil.dateLabel(d.date) + " " + (d.allDay ? "全天" : "\(d.start)–\(d.end)")
    }
    if d.date.isEmpty { return "随时（不设日期）" }
    return DateUtil.dateLabel(d.date) + " " + (d.start.isEmpty ? "全天" : d.start)
}

func summaryLabel(_ item: PlanItem) -> String {
    if item.type == .event {
        let t = item.allDay || item.start.isEmpty ? "全天" : item.start + (item.end.isEmpty ? "" : "–\(item.end)")
        return "\(DateUtil.dateShort(item.date)) \(t) \(item.title)"
    }
    if item.date.isEmpty { return "随时 \(item.title)" }
    return "\(DateUtil.dateShort(item.date)) \(item.start.isEmpty ? "全天" : item.start) \(item.title)"
}
