import Foundation
import SwiftUI
import UIKit

// MARK: - 花销模型（「控制」页）

enum ExpenseCategory: String, Codable, CaseIterable, Identifiable {
    case food, transport, shopping, study, fun, life, other

    var id: String { rawValue }

    var name: String {
        switch self {
        case .food: return "餐饮"
        case .transport: return "交通"
        case .shopping: return "购物"
        case .study: return "学习"
        case .fun: return "娱乐"
        case .life: return "生活"
        case .other: return "其他"
        }
    }

    var icon: String {
        switch self {
        case .food: return "fork.knife"
        case .transport: return "bus.fill"
        case .shopping: return "bag.fill"
        case .study: return "book.fill"
        case .fun: return "gamecontroller.fill"
        case .life: return "house.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .food: return Color(hex: 0xff9f43)
        case .transport: return Color(hex: 0x4fc3f7)
        case .shopping: return Color(hex: 0xf472b6)
        case .study: return Color(hex: 0x5e8bff)
        case .fun: return Color(hex: 0x8d6bff)
        case .life: return Color(hex: 0x32d74b)
        case .other: return Color(hex: 0x9aa0b4)
        }
    }

    static func from(_ s: String?) -> ExpenseCategory {
        let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch t {
        case "food", "餐饮", "吃饭", "吃", "饮食": return .food
        case "transport", "交通", "出行": return .transport
        case "shopping", "购物", "买东西": return .shopping
        case "study", "学习", "学业": return .study
        case "fun", "娱乐", "玩乐": return .fun
        case "life", "生活", "日常": return .life
        default: return .other
        }
    }
}

struct ExpenseRecord: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    /// "yyyy-MM-dd"
    var date: String = ""
    var amount: Double = 0
    var category: ExpenseCategory = .other
    var note: String = ""
    var createdAt: Date = Date()
    /// 导入来源标识（微信/支付宝账单的交易单号或指纹），用于去重；手动记的为空
    var ref: String = ""

    init(id: String = UUID().uuidString, date: String = "", amount: Double = 0,
         category: ExpenseCategory = .other, note: String = "", createdAt: Date = Date(), ref: String = "") {
        self.id = id
        self.date = date
        self.amount = amount
        self.category = category
        self.note = note
        self.createdAt = createdAt
        self.ref = ref
    }

    enum CodingKeys: String, CodingKey { case id, date, amount, category, note, createdAt, ref }

    /// 手动兼容旧版 expenses.json（旧文件里没有 ref 字段）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
        amount = try c.decodeIfPresent(Double.self, forKey: .amount) ?? 0
        category = try c.decodeIfPresent(ExpenseCategory.self, forKey: .category) ?? .other
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        ref = try c.decodeIfPresent(String.self, forKey: .ref) ?? ""
    }
}

/// 解析出来、还没入库的一笔花销
struct ExpenseDraft: Equatable {
    var date: String
    var amount: Double
    var category: ExpenseCategory
    var note: String
    /// 账单导入时的去重标识（交易单号/指纹）；其它来源为空
    var ref: String = ""
}

// MARK: - 统计

enum ExpenseStats {

    struct DayTotal: Identifiable, Equatable {
        let date: String
        let amount: Double
        let count: Int
        var id: String { date }
    }

    struct CategoryTotal: Identifiable, Equatable {
        let category: ExpenseCategory
        let amount: Double
        let count: Int
        var id: String { category.rawValue }
    }

    struct Period: Equatable {
        let start: String
        let end: String
        let amount: Double
        let count: Int
        let days: Int
        var dailyAverage: Double { days > 0 ? amount / Double(days) : 0 }
    }

    static func money(_ v: Double) -> String {
        let n = NSNumber(value: (v * 100).rounded() / 100)
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US_POSIX")
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        return "¥" + (f.string(from: n) ?? plainNumber(v))
    }

    static func plainNumber(_ v: Double) -> String {
        var t = String(format: "%.2f", (v * 100).rounded() / 100)
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }

    // MARK: 日期范围

    /// 本周一（周一为一周开始）
    static func weekStart(_ ds: String) -> String {
        let fromMon = (DateUtil.weekdayIndex(ds) + 6) % 7
        return DateUtil.addDays(ds, -fromMon)
    }

    static func monthStart(_ ds: String) -> String {
        guard ds.count >= 7 else { return ds }
        return String(ds.prefix(7)) + "-01"
    }

    static func monthEnd(_ ds: String) -> String {
        let p = ds.split(separator: "-")
        guard p.count >= 2, let y = Int(p[0]), let m = Int(p[1]) else { return ds }
        return "\(p[0])-\(p[1])-\(DateUtil.pad2(DateUtil.daysInMonth(y, m)))"
    }

    static func prevMonthStart(_ ds: String) -> String {
        let p = ds.split(separator: "-")
        guard p.count >= 2, var y = Int(p[0]), var m = Int(p[1]) else { return ds }
        m -= 1
        if m < 1 { m = 12; y -= 1 }
        return "\(y)-\(DateUtil.pad2(m))-01"
    }

    static func dayOfMonth(_ ds: String) -> Int {
        Int(ds.split(separator: "-").last ?? "1") ?? 1
    }

    static func dateRange(from start: String, to end: String) -> [String] {
        guard DateUtil.isValidDate(start), DateUtil.isValidDate(end), start <= end else { return [] }
        var out: [String] = []
        var cur = start
        var n = 0
        while cur <= end && n < 400 {
            out.append(cur)
            cur = DateUtil.addDays(cur, 1)
            n += 1
        }
        return out
    }

    // MARK: 汇总

    static func filtered(_ expenses: [ExpenseRecord], from: String, to: String) -> [ExpenseRecord] {
        expenses.filter { $0.date >= from && $0.date <= to }
    }

    static func total(_ expenses: [ExpenseRecord], from: String, to: String) -> Double {
        filtered(expenses, from: from, to: to).reduce(0) { $0 + $1.amount }
    }

    static func count(_ expenses: [ExpenseRecord], from: String, to: String) -> Int {
        filtered(expenses, from: from, to: to).count
    }

    static func period(_ expenses: [ExpenseRecord], from: String, to: String, days: Int) -> Period {
        Period(start: from, end: to,
               amount: total(expenses, from: from, to: to),
               count: count(expenses, from: from, to: to),
               days: max(1, days))
    }

    static func dayTotal(_ expenses: [ExpenseRecord], on date: String) -> DayTotal {
        let list = expenses.filter { $0.date == date }
        return DayTotal(date: date, amount: list.reduce(0) { $0 + $1.amount }, count: list.count)
    }

    static func dayTotals(_ expenses: [ExpenseRecord], dates: [String]) -> [DayTotal] {
        var amt: [String: Double] = [:]
        var cnt: [String: Int] = [:]
        let wanted = Set(dates)
        for e in expenses where wanted.contains(e.date) {
            amt[e.date, default: 0] += e.amount
            cnt[e.date, default: 0] += 1
        }
        return dates.map { DayTotal(date: $0, amount: amt[$0] ?? 0, count: cnt[$0] ?? 0) }
    }

    static func categoryTotals(_ expenses: [ExpenseRecord], from: String, to: String) -> [CategoryTotal] {
        var amt: [ExpenseCategory: Double] = [:]
        var cnt: [ExpenseCategory: Int] = [:]
        for e in filtered(expenses, from: from, to: to) {
            amt[e.category, default: 0] += e.amount
            cnt[e.category, default: 0] += 1
        }
        return ExpenseCategory.allCases.compactMap { c in
            guard let a = amt[c], a > 0 else { return nil }
            return CategoryTotal(category: c, amount: a, count: cnt[c] ?? 0)
        }.sorted { $0.amount > $1.amount }
    }

    static func changePercent(current: Double, previous: Double) -> Double? {
        guard previous > 0 else { return nil }
        return (current - previous) / previous * 100
    }

    /// "↑12%" / "↓8%" / "持平" / "新增" / "—"
    static func changeText(current: Double, previous: Double) -> String {
        if previous <= 0 { return current > 0 ? "新增" : "—" }
        guard let p = changePercent(current: current, previous: previous) else { return "—" }
        if abs(p) < 0.5 { return "持平" }
        return (p > 0 ? "↑" : "↓") + String(format: "%.0f", abs(p)) + "%"
    }
}

// MARK: - 花销的 AI 解析 / 本地兜底解析 / 分析数据

enum ExpenseAI {

    struct RegexMatch {
        let full: String
        let groups: [String]
        /// 1-based 捕获组
        func group(_ i: Int) -> String { i >= 1 && i - 1 < groups.count ? groups[i - 1] : "" }
    }

    static func firstMatch(_ text: String, pattern: String) -> RegexMatch? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        let full = ns.substring(with: m.range)
        var groups: [String] = []
        for i in 1..<m.numberOfRanges {
            let r = m.range(at: i)
            groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
        }
        return RegexMatch(full: full, groups: groups)
    }

    // MARK: 提示词

    static func parseSystemPrompt(today: String, now: String) -> String {
        """
        你是「计划」App「控制」页的记账助手，负责把用户说的一句话里的花销整理成结构化记录。今天是 \(today) \(DateUtil.weekendName(today))，现在 \(now)。
        只输出一个 JSON 对象（不要 markdown、不要解释），格式：
        {"reply":"给用户的简短回应（比如已记了哪几笔）","records":[{"amount":12.5,"category":"food","note":"午饭","date":"yyyy-MM-dd"}]}
        规则：
        - amount 是正数（元），支持小数；一句话里可能有多笔花销，要拆成多条 records。
        - category 只能是 food(餐饮) / transport(交通) / shopping(购物) / study(学习) / fun(娱乐) / life(生活) / other(其他)。
        - note 用简短中文写清是什么花销（如“午饭”“打车”“买书”）。
        - date 根据“今天/昨天/前天/上周五/12月20日”等换算成具体日期（yyyy-MM-dd）；没说日期就用今天 \(today)。
        - 如果用户说的话里没有可记的花销（比如只是聊天、问问题），records 给空数组，在 reply 里友好说明并举例怎么记（比如「午饭 15」）。
        - reply 不要提 JSON、records 这些内部词，语气自然简洁。
        """
    }

    static func imageSystemPrompt(today: String, now: String) -> String {
        """
        你是「计划」App「控制」页的记账助手。用户会发来一张或多张截图、照片，或者一段视频的若干帧画面（微信/支付宝账单、付款成功页、收据、小票、订单详情、付款录屏等）。今天是 \(today) \(DateUtil.weekendName(today))，现在 \(now)。
        请识别图片里的消费/支出记录：一张图里可能有好几笔，多张图可能是不同账单，都要分别整理出来。
        只输出一个 JSON 对象（不要 markdown、不要解释），格式：
        {"reply":"给用户的简短回应","records":[{"amount":12.5,"category":"food","note":"午饭","date":"yyyy-MM-dd"}]}
        规则：
        - 只记花出去的支出；不记收入、转账收款、退款（除非明显是消费）。
        - amount 取实际支付金额（优惠后实付）；看不清金额的不要编，跳过并在 reply 里说明。
        - date 用账单上的交易日期；没有就用今天 \(today)。
        - category 只能是 food(餐饮) / transport(交通) / shopping(购物) / study(学习) / fun(娱乐) / life(生活) / other(其他)。
        - note 用简短中文写清是什么花销（商户名/商品名）。
        - 多张图里同一笔账单只记一次。reply 不要提 JSON、records 这些内部词。
        """
    }

    static let analysisSystemPrompt = """
    你是「计划」App「控制」页的记账分析助手。下面会给出用户的消费数据（按周期汇总、最近 30 天每日趋势、分类占比、最近明细）。
    请用简洁自然的中文（不要输出 JSON、不要 markdown 表格）给用户做一次分析，分这几块写：
    1. 金额变化：本周和上周同期比、本月和上月同期比，多了还是少了、大概多少；日均大概多少。
    2. 每天的趋势：哪几天花得多、有没有明显高峰或突然增加。
    3. 消费习惯：主要花在哪些类别、有没有规律（比如周末偏高、餐饮占比大）。
    4. 3~5 条具体可执行的省钱/控制消费建议（结合数据说，不要空泛）。
    如果记录很少（不到 3 笔），先说样本还少，再给简单观察和记账建议。金额用 ¥，保留合适的小数位；用短段落和「·」开头的要点，总长度控制在 300 字左右。
    """

    // MARK: AI 返回 JSON 的解码

    struct RecordPayload: Codable {
        var amount: Double?
        var category: String?
        var note: String?
        var title: String?
        var date: String?

        enum CodingKeys: String, CodingKey { case amount, category, note, title, date }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let d = try? c.decode(Double.self, forKey: .amount) {
                amount = d
            } else if let s = try? c.decode(String.self, forKey: .amount) {
                let cleaned = s.replacingOccurrences(of: "¥", with: "").replacingOccurrences(of: "￥", with: "")
                    .replacingOccurrences(of: "元", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                amount = Double(cleaned)
            } else {
                amount = nil
            }
            func str(_ k: CodingKeys) -> String? { (try? c.decode(String.self, forKey: k)) ?? nil }
            category = str(.category)
            note = str(.note)
            title = str(.title)
            date = str(.date)
        }
    }

    struct Payload: Codable {
        var reply: String?
        var records: [RecordPayload]?
    }

    static func normalizeDate(_ s: String?, today: String) -> String {
        guard let raw = s?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return today }
        switch raw {
        case "今天", "今日": return today
        case "昨天", "昨日", "昨晚": return DateUtil.addDays(today, -1)
        case "前天": return DateUtil.addDays(today, -2)
        default: break
        }
        let t = raw.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ".", with: "-")
        if DateUtil.isValidDate(t) { return t }
        if let m = firstMatch(raw, pattern: #"^(\d{1,2})[.\-/月](\d{1,2})[日号]?$"#),
           let mo = Int(m.group(1)), let d = Int(m.group(2)),
           let y = Int(today.prefix(4)) {
            let ds = "\(y)-\(DateUtil.pad2(mo))-\(DateUtil.pad2(d))"
            if DateUtil.isValidDate(ds) { return ds }
        }
        return today
    }

    /// 解析 AI 返回的 JSON → reply + 花销草稿；解析不了返回 nil
    static func parseReply(_ content: String, today: String) -> (reply: String, drafts: [ExpenseDraft])? {
        let json = AIService.extractJSON(content)
        guard let data = json.data(using: .utf8),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        var drafts: [ExpenseDraft] = []
        for r in payload.records ?? [] {
            guard let amt = r.amount, amt.isFinite, amt > 0, amt <= 1_000_000 else { continue }
            let rawNote = (r.note ?? r.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let catRaw = (r.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let cat: ExpenseCategory = catRaw.isEmpty ? inferExpenseCategory(rawNote) : ExpenseCategory.from(catRaw)
            let date = normalizeDate(r.date, today: today)
            let amount = (amt * 100).rounded() / 100
            drafts.append(ExpenseDraft(date: date, amount: amount, category: cat, note: rawNote))
        }
        let reply = (payload.reply ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (reply, drafts)
    }

    // MARK: 账单重叠识别（让 AI 对比不同来源的账单，找出同一次支付）

    static let overlapSystemPrompt = """
    你是记账对账助手。用户会从不同渠道导入同一段时间的账单（如银行流水、微信账单、支付宝账单、校园卡账单）。同一次消费可能同时出现在两份账单里，但写法不同：银行流水常显示「支付宝 / 财付通 / 微信支付」加对方姓名或商户名（甚至只显示收款人个人姓名），而微信/支付宝账单显示具体商户名或商品名；但它们的日期和金额（绝对值）是相同的。
    下面给出「已有记录 E」和「新导入 N」中日期与金额相同的候选（格式：编号|日期|金额|备注）。请判断哪些 (N,E) 对其实是同一次支付（重叠），并输出配对。
    注意：
    - 只有日期相同、金额相同才有可能配对；同一天同金额但确实不同的消费不要硬配（例如同一天有两笔 ¥14、已有记录里也正好有两笔，就按备注/商户名尽量一一对应；对不上就不要配）。
    - 宁可少配，不要乱配。
    - 只输出一个 JSON 对象：{"pairs":[{"n":0,"e":3}]}；没有重叠输出 {"pairs":[]}。不要解释、不要 markdown。
    """

    static func overlapUserText(new: [(index: Int, date: String, amount: Double, note: String)],
                                existing: [(index: Int, date: String, amount: Double, note: String)]) -> String {
        var lines: [String] = []
        lines.append("已有记录：")
        for e in existing {
            lines.append("E\(e.index)|\(e.date)|\(ExpenseStats.money(e.amount))|\(e.note)")
        }
        lines.append("")
        lines.append("新导入记录：")
        for n in new {
            lines.append("N\(n.index)|\(n.date)|\(ExpenseStats.money(n.amount))|\(n.note)")
        }
        lines.append("")
        lines.append("请输出 JSON：{\"pairs\":[{\"n\":新导入序号,\"e\":已有记录序号}]}；没有重叠就 {\"pairs\":[]}。")
        return lines.joined(separator: "\n")
    }

    private struct OverlapPayload: Codable {
        struct Pair: Codable {
            var n: Int?
            var e: Int?
        }
        var pairs: [Pair]?
    }

    /// 解析 AI 返回的重叠配对 JSON（做范围校验；日期/金额校验在 filterOverlapPairs）
    static func parseOverlapPairs(_ content: String, newCount: Int, existingCount: Int) -> [(n: Int, e: Int)]? {
        let json = AIService.extractJSON(content)
        guard let data = json.data(using: .utf8),
              let payload = try? JSONDecoder().decode(OverlapPayload.self, from: data) else { return nil }
        var out: [(n: Int, e: Int)] = []
        for p in payload.pairs ?? [] {
            guard let n = p.n, let e = p.e else { continue }
            guard n >= 0, n < newCount, e >= 0, e < existingCount else { continue }
            out.append((n, e))
        }
        return out
    }

    /// 只保留真正「同日期 + 同金额」的配对，并且一条新记录只跳过一次
    static func filterOverlapPairs(_ pairs: [(n: Int, e: Int)], newDrafts: [ExpenseDraft], existing: [ExpenseRecord]) -> [(n: Int, e: Int)] {
        var seenN = Set<Int>()
        var out: [(n: Int, e: Int)] = []
        for p in pairs {
            guard p.n >= 0, p.n < newDrafts.count, p.e >= 0, p.e < existing.count else { continue }
            guard !seenN.contains(p.n) else { continue }
            let a = newDrafts[p.n]
            let b = existing[p.e]
            guard a.date == b.date, abs(a.amount - b.amount) < 0.005 else { continue }
            seenN.insert(p.n)
            out.append(p)
        }
        return out
    }

    // MARK: 账单导入后让 AI 智能分类

    static let categorizeSystemPrompt = """
    你是记账分类助手。下面是一批从账单里导入的消费记录（格式：序号|备注）。请把每条分到以下 7 类之一：
    food(餐饮)、transport(交通)、shopping(购物)、study(学习)、fun(娱乐)、life(生活)、other(其他)。
    判断规则：
    - 看商户名、商品名猜用途：餐厅/食堂/奶茶/零食/便利店 → food；打车/公交/地铁/单车/铁路/出行 → transport；网购/服饰/日用/超市 → shopping；书/课/考试/培训/AI或软件学习服务 → study；游戏/电影/会员/娱乐(Steam/Valve等) → fun；校园卡/一卡通充值/话费/水电/房租/医疗/快递 → life。
    - 个人姓名（转账、扫码付款给个人）或完全看不出是什么的归 other。
    只输出一个 JSON 对象（不要解释、不要 markdown）：{"cats":[{"i":0,"category":"food"}]}，每条记录都要给出。
    """

    private struct CategorizePayload: Codable {
        struct Item: Codable {
            var i: Int?
            var category: String?
        }
        var cats: [Item]?
    }

    static func parseCategorizeReply(_ content: String, count: Int) -> [Int: ExpenseCategory]? {
        let json = AIService.extractJSON(content)
        guard let data = json.data(using: .utf8),
              let payload = try? JSONDecoder().decode(CategorizePayload.self, from: data) else { return nil }
        var out: [Int: ExpenseCategory] = [:]
        for item in payload.cats ?? [] {
            guard let i = item.i, i >= 0, i < count, let raw = item.category else { continue }
            out[i] = ExpenseCategory.from(raw)
        }
        return out.isEmpty ? nil : out
    }

    // MARK: 本地兜底解析（AI 未配置 / 断网时也能记简单的）

    static func inferExpenseCategory(_ text: String) -> ExpenseCategory {
        let t = text.lowercased()
        let table: [(ExpenseCategory, [String])] = [
            (.food, ["饭", "餐", "早饭", "午饭", "晚饭", "早餐", "午餐", "晚餐", "夜宵", "宵夜", "奶茶", "咖啡", "外卖", "水果", "零食", "饮料", "吃", "喝", "食堂", "聚餐", "烧烤", "火锅", "面包", "汉堡", "kfc", "麦当劳", "肯德基", "星巴克", "瑞幸", "蜜雪", "米线", "面条", "面馆", "包子", "小吃", "美团", "饿了么", "便利店", "沙县", "兰州拉面", "华莱士", "必胜客", "喜茶", "茶百道", "古茗", "霸王茶姬", "库迪", "天然水", "农夫山泉", "怡宝", "矿泉水", "可乐", "雪碧", "牛奶", "饮用水", "货柜", "烧饼", "早餐店"]),
            (.transport, ["打车", "滴滴", "地铁", "公交", "高铁", "火车", "机票", "车票", "加油", "油费", "停车", "单车", "出租车", "网约车", "交通", "高德", "曹操", "哈啰", "12306", "铁路", "携程", "飞猪", "同程", "航空", "出行"]),
            (.study, ["书", "课", "学习", "考试", "资料", "打印", "复印", "培训", "网课", "教材", "报名", "题库", "四六级", "雅思", "托福"]),
            (.fun, ["电影", "游戏", "娱乐", "ktv", "唱歌", "会员", "视频", "音乐", "门票", "演出", "演唱会", "密室", "桌游", "旅游", "玩", "steam", "valve", "爱奇艺", "腾讯视频", "b站", "哔哩"]),
            (.life, ["话费", "电费", "水费", "燃气", "房租", "住宿", "酒店", "理发", "医院", "药", "体检", "医保", "宽带", "物业", "快递", "生活", "洗衣", "水电", "校园卡", "一卡通"]),
            (.shopping, ["购物", "淘宝", "京东", "拼多多", "买", "衣服", "鞋", "裤", "日用", "纸巾", "洗发", "护肤", "化妆", "超市", "商场", "文具", "淘宝", "天猫", "唯品会", "得物"])
        ]
        for (cat, words) in table {
            for w in words where t.contains(w) { return cat }
        }
        return .other
    }

    static func cleanNote(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let junk = CharacterSet(charactersIn: " 　\t:：,，。.、;；-—~～!！?？()（）[]【】\"“”'‘’")
        t = t.trimmingCharacters(in: junk)
        let prefixes = ["一共花了", "总共花了", "花了", "花费", "用了", "用掉", "付了", "消费了", "消费", "支出了", "支出", "买了", "买", "一共", "总共", "共"]
        let suffixes = ["花了", "花", "用了", "用掉", "用", "付了", "付", "消费了", "消费", "支出了", "支出", "花费", "的钱", "钱"]
        var changed = true
        while changed {
            changed = false
            for p in prefixes where t.hasPrefix(p) {
                t = String(t.dropFirst(p.count)).trimmingCharacters(in: junk)
                changed = true
            }
        }
        changed = true
        while changed {
            changed = false
            for p in suffixes where t.hasSuffix(p) {
                t = String(t.dropLast(p.count)).trimmingCharacters(in: junk)
                changed = true
            }
        }
        return t
    }

    struct AmountCand {
        let value: Double
        let start: Int
        let end: Int
    }

    /// 本地兜底：从一句话里尽量抠出「日期 + 金额 + 备注」，支持一句话多笔（用换行/逗号/分号隔开，或「午饭 15 奶茶 12」）
    static func localParseExpenses(_ text: String, today: String = DateUtil.todayStr()) -> [ExpenseDraft] {
        var results: [ExpenseDraft] = []
        let separators = CharacterSet(charactersIn: "\n;；。，,、")
        let parts = text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let amountRe = try? NSRegularExpression(pattern: #"(?:[¥￥]\s*)?(\d+(?:\.\d{1,2})?)\s*(元|块钱|块|RMB|rmb)?"#)
        let unitPattern = #"^\s*(个|杯|份|件|斤|瓶|盒|袋|次|张|本|支|只|碗|串|天|小时|分钟|公里|km|岁|楼|层|号线|路|点|人|位)"#
        let relWords: [(String, Int)] = [("大前天", -3), ("前天", -2), ("昨天", -1), ("昨夜", -1), ("昨晚", -1), ("今日", 0), ("今天", 0), ("今晚", 0), ("今早", 0), ("刚才", 0)]

        for raw in parts {
            var seg = raw
            var date = today
            var hasExplicitDate = false

            // 1) 显式日期
            if let m = firstMatch(seg, pattern: #"(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})"#),
               let y = Int(m.group(1)), let mo = Int(m.group(2)), let d = Int(m.group(3)) {
                let ds = "\(y)-\(DateUtil.pad2(mo))-\(DateUtil.pad2(d))"
                if DateUtil.isValidDate(ds) { date = ds; hasExplicitDate = true }
                seg = seg.replacingOccurrences(of: m.full, with: " ")
            } else if let m = firstMatch(seg, pattern: #"(\d{1,2})月(\d{1,2})[日号]?"#),
                      let mo = Int(m.group(1)), let d = Int(m.group(2)), let y = Int(today.prefix(4)) {
                let ds = "\(y)-\(DateUtil.pad2(mo))-\(DateUtil.pad2(d))"
                if DateUtil.isValidDate(ds) { date = ds; hasExplicitDate = true }
                seg = seg.replacingOccurrences(of: m.full, with: " ")
            } else if let m = firstMatch(seg, pattern: #"(?<![\d.])(\d{1,2})-(\d{1,2})(?![\d.])"#),
                      let mo = Int(m.group(1)), let d = Int(m.group(2)), let y = Int(today.prefix(4)) {
                let ds = "\(y)-\(DateUtil.pad2(mo))-\(DateUtil.pad2(d))"
                if DateUtil.isValidDate(ds) { date = ds; hasExplicitDate = true }
                seg = seg.replacingOccurrences(of: m.full, with: " ")
            }

            // 2) 今天/昨天/前天…
            if !hasExplicitDate {
                for (w, off) in relWords where seg.contains(w) {
                    date = DateUtil.addDays(today, off)
                    seg = seg.replacingOccurrences(of: w, with: " ")
                    break
                }
            }

            // 3) 金额候选（排除「3个」「2杯」「8点」这类数量/时间）
            let ns = seg as NSString
            guard let re = amountRe else { continue }
            let matches = re.matches(in: seg, options: [], range: NSRange(location: 0, length: ns.length))
            var cands: [AmountCand] = []
            for m in matches {
                let numStr = ns.substring(with: m.range(at: 1))
                guard let val = Double(numStr), val > 0, val <= 1_000_000 else { continue }
                let endPos = m.range.location + m.range.length
                let suffix = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
                let full = ns.substring(with: m.range)
                let hasCurrency = !suffix.isEmpty || full.contains("¥") || full.contains("￥")
                if !hasCurrency && endPos < ns.length {
                    let rest = ns.substring(from: endPos)
                    if rest.range(of: unitPattern, options: .regularExpression) != nil { continue }
                }
                cands.append(AmountCand(value: val, start: m.range.location, end: endPos))
            }
            if cands.isEmpty { continue }

            // 4) 每笔金额前面的文字当备注；第一笔前面没字就用它后面的文字
            for (i, c) in cands.enumerated() {
                let from = i == 0 ? 0 : cands[i - 1].end
                var rawNote = (from <= c.start) ? ns.substring(with: NSRange(location: from, length: c.start - from)) : ""
                if i == 0 && rawNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let tailEnd = cands.count > 1 ? cands[1].start : ns.length
                    if c.end <= tailEnd {
                        rawNote = ns.substring(with: NSRange(location: c.end, length: tailEnd - c.end))
                    }
                }
                let note = cleanNote(rawNote)
                let cat = inferExpenseCategory(rawNote + " " + note)
                let amount = (c.value * 100).rounded() / 100
                results.append(ExpenseDraft(date: date, amount: amount, category: cat, note: note))
            }
        }
        return results
    }

    static func addedMessage(_ added: [ExpenseRecord]) -> String {
        guard !added.isEmpty else { return "没有可记的花销" }
        let items = added.prefix(4).map { "\($0.note.isEmpty ? $0.category.name : $0.note) \(ExpenseStats.money($0.amount))" }
        let more = added.count > 4 ? " 等" : ""
        return "已记 \(added.count) 笔：\n" + items.joined(separator: "、") + more
    }

    // MARK: 分析用的数据文本

    static func analysisContext(expenses: [ExpenseRecord], today: String, now: Date = Date()) -> String {
        let wStart = ExpenseStats.weekStart(today)
        let elapsedWeek = DateUtil.diffDays(today, wStart) + 1
        let lwStart = DateUtil.addDays(wStart, -7)
        let lwEnd = DateUtil.addDays(lwStart, 6)
        let lwSameEnd = DateUtil.addDays(lwStart, max(0, elapsedWeek - 1))

        let mStart = ExpenseStats.monthStart(today)
        let elapsedMonth = max(1, ExpenseStats.dayOfMonth(today))
        let pmStart = ExpenseStats.prevMonthStart(today)
        let pmEnd = ExpenseStats.monthEnd(pmStart)
        var pmSameEnd = DateUtil.addDays(pmStart, elapsedMonth - 1)
        if pmSameEnd > pmEnd { pmSameEnd = pmEnd }

        let allTotal = expenses.reduce(0) { $0 + $1.amount }
        var lines: [String] = []
        lines.append("今天：\(today) \(DateUtil.weekendName(today))，现在 \(AIService.timeNowString(now))")
        lines.append("全部记录：\(expenses.count) 笔，共 \(ExpenseStats.money(allTotal))")
        lines.append("")
        lines.append("【周期汇总】")
        let td = ExpenseStats.dayTotal(expenses, on: today)
        lines.append("今天：\(ExpenseStats.money(td.amount))（\(td.count) 笔）")
        let week = ExpenseStats.period(expenses, from: wStart, to: today, days: elapsedWeek)
        let lwSame = ExpenseStats.total(expenses, from: lwStart, to: lwSameEnd)
        let lwAll = ExpenseStats.total(expenses, from: lwStart, to: lwEnd)
        lines.append("本周（\(wStart)~\(today)，已过 \(elapsedWeek) 天）：\(ExpenseStats.money(week.amount))，\(week.count) 笔，日均 \(ExpenseStats.money(week.dailyAverage))")
        lines.append("上周同期（\(lwStart)~\(lwSameEnd)）：\(ExpenseStats.money(lwSame))（变化 \(ExpenseStats.changeText(current: week.amount, previous: lwSame))）")
        lines.append("上周整周（\(lwStart)~\(lwEnd)）：\(ExpenseStats.money(lwAll))")
        let month = ExpenseStats.period(expenses, from: mStart, to: today, days: elapsedMonth)
        let pmSame = ExpenseStats.total(expenses, from: pmStart, to: pmSameEnd)
        let pmAll = ExpenseStats.total(expenses, from: pmStart, to: pmEnd)
        lines.append("本月（\(mStart)~\(today)，已过 \(elapsedMonth) 天）：\(ExpenseStats.money(month.amount))，\(month.count) 笔，日均 \(ExpenseStats.money(month.dailyAverage))")
        lines.append("上月同期（\(pmStart)~\(pmSameEnd)）：\(ExpenseStats.money(pmSame))（变化 \(ExpenseStats.changeText(current: month.amount, previous: pmSame))）")
        lines.append("上月整月（\(pmStart)~\(pmEnd)）：\(ExpenseStats.money(pmAll))")
        lines.append("")

        lines.append("【最近 30 天每日趋势（日期 星期 金额 笔数）】")
        let days = ExpenseStats.dateRange(from: DateUtil.addDays(today, -29), to: today)
        for d in ExpenseStats.dayTotals(expenses, dates: days) {
            lines.append("\(d.date) \(DateUtil.weekendName(d.date)) \(ExpenseStats.money(d.amount)) \(d.count)笔")
        }
        lines.append("")

        let monthCats = ExpenseStats.categoryTotals(expenses, from: mStart, to: today)
        lines.append("【本月分类占比】")
        if monthCats.isEmpty {
            lines.append("（本月暂无）")
        } else {
            for c in monthCats {
                let pct = month.amount > 0 ? c.amount / month.amount * 100 : 0
                lines.append("\(c.category.name)：\(ExpenseStats.money(c.amount))（\(c.count) 笔，占 \(String(format: "%.0f", pct))%）")
            }
        }
        lines.append("")

        let weekCats = ExpenseStats.categoryTotals(expenses, from: wStart, to: today)
        lines.append("【本周分类】")
        if weekCats.isEmpty {
            lines.append("（本周暂无）")
        } else {
            for c in weekCats {
                lines.append("\(c.category.name)：\(ExpenseStats.money(c.amount))（\(c.count) 笔）")
            }
        }
        lines.append("")

        lines.append("【最近 30 笔明细（日期 分类 金额 备注）】")
        let recent = expenses.sorted { a, b in
            if a.date != b.date { return a.date > b.date }
            return a.createdAt > b.createdAt
        }.prefix(30)
        if recent.isEmpty { lines.append("（暂无记录）") }
        for e in recent {
            lines.append("\(e.date) \(e.category.name) \(ExpenseStats.money(e.amount)) \(e.note)")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - PlanStore 的「控制」页 AI 扩展

extension PlanStore {

    /// 一句话记账：AI 解析（失败/未配置则本地兜底）→ 存进 expenses；返回给用户看的提示文字
    func addExpensesFromText(_ raw: String) async -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        let today = DateUtil.todayStr()
        if aiConfigured {
            do {
                let content = try await AIService.complete(
                    system: ExpenseAI.parseSystemPrompt(today: today, now: AIService.timeNowString()),
                    user: text, settings: settings, key: aiKey, jsonMode: true)
                if let parsed = ExpenseAI.parseReply(content, today: today) {
                    if parsed.drafts.isEmpty {
                        return parsed.reply.isEmpty ? "没听出花了多少钱，换个说法试试，比如「午饭 15」" : parsed.reply
                    }
                    let added = addExpenses(parsed.drafts)
                    return ExpenseAI.addedMessage(added)
                }
            } catch {
                // 网络或模型出错：退回本地规则
            }
        }
        let drafts = ExpenseAI.localParseExpenses(text, today: today)
        if drafts.isEmpty {
            if aiConfigured {
                return "没听出金额（AI 暂时连不上）。可以这样说：「午饭 15」「昨天打车 23.5」"
            }
            return "没听出金额。可以这样说：「午饭 15」「昨天打车 23.5」；在 设置 → AI 智能助手 配好 API Key 后能听懂更复杂的说法"
        }
        let added = addExpenses(drafts)
        return ExpenseAI.addedMessage(added)
    }

    /// 发账单/付款截图给 AI，识别里面的花销并记下来
    func addExpensesFromImages(_ images: [UIImage], userText: String? = nil) async -> String {
        guard aiConfigured else { return "识图记账要先到 设置 → AI 智能助手 打开 AI 并填好 API Key" }
        let jpegs = images.compactMap { AIService.compressImageForAI($0) }
        guard !jpegs.isEmpty else { return "⚠️ 图片读取失败，换一张试试" }
        let today = DateUtil.todayStr()
        let prompt = userText ?? "请识别这些图片里的消费/付款记录，按要求只输出 JSON。"
        do {
            let content = try await AIService.complete(
                system: ExpenseAI.imageSystemPrompt(today: today, now: AIService.timeNowString()),
                user: prompt,
                settings: settings, key: aiKey, jsonMode: false, images: jpegs)
            if let parsed = ExpenseAI.parseReply(content, today: today) {
                if parsed.drafts.isEmpty {
                    return parsed.reply.isEmpty ? "图里没认出花销记录" : parsed.reply
                }
                let added = addExpenses(parsed.drafts)
                return ExpenseAI.addedMessage(added)
            }
            return "⚠️ AI 返回的内容看不懂，再试一次"
        } catch {
            var msg = error.localizedDescription
            if case AIError.http(let code, _) = error, code == 400 {
                msg += "。当前模型可能不支持识图：可在 设置 → AI 智能助手 → 视觉模型 / 视觉 API 地址 填一个支持图片的模型"
            }
            return "⚠️ \(msg)"
        }
    }

    /// 发一段视频（1 分钟内，本地已截成几帧画面）给 AI，识别里面的消费/付款记录并记账
    func addExpensesFromVideo(_ frames: [UIImage], duration: Double) async -> String {
        guard aiConfigured else { return "识图记账要先到 设置 → AI 智能助手 打开 AI 并填好 API Key" }
        guard !frames.isEmpty else { return "⚠️ 视频画面读取失败，换一个试试" }
        let use = Array(frames.prefix(8))
        let secs = max(1, Int(duration.rounded()))
        let step = max(1, Int((duration / Double(max(1, use.count))).rounded()))
        let hint = "这是用户发来的一段视频（约 \(secs) 秒）按时间顺序均匀截取的 \(use.count) 张画面（每张间隔约 \(step) 秒，只有画面、没有声音），可能是付款过程录屏、账单/订单页面、聊天记录或收据。请识别里面出现的消费/支出记录（同一笔在连续几帧里重复出现时只记一次），按要求只输出 JSON。"
        return await addExpensesFromImages(use, userText: hint)
    }

    /// 导入微信 / 支付宝导出的官方账单 CSV：自动识别支出、分类、去重后入库；返回给用户看的提示文字
    func importExpensesFromBill(at url: URL) async -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return "⚠️ 读不了这个文件，换一个试试" }
        let res = BillImporter.parse(data: data, today: DateUtil.todayStr())
        if res.drafts.isEmpty {
            if BankPDFImporter.isPDF(data) {
                if BankPDFImporter.extractText(data) == nil {
                    return "⚠️ 这个 PDF 读不出文字（可能是扫描图片），试着截图发给 AI 识别"
                }
                return "PDF 里没有找到可导入的支出流水（支持农业银行等账户活期交易明细清单类 PDF）"
            }
            if XLSXReader.isZip(data) && XLSXReader.readRows(from: data) == nil {
                return "这像是压缩包（.zip）或读不了的表格：请先解压出里面的账单文件（.csv 或 .xlsx）再导入"
            }
            if res.scannedRows == 0 { return "没在文件里找到账单表格（支持微信 / 支付宝导出的 CSV / XLSX 账单，以及银行流水 PDF）" }
            return "文件里有 \(res.scannedRows) 条记录，但没有可导入的支出"
        }
        var seen = Set(expenses.map { $0.ref }.filter { !$0.isEmpty })
        var fresh: [ExpenseDraft] = []
        var dup = 0
        for d in res.drafts {
            let key = d.ref.isEmpty
                ? "bill:" + d.date + "|" + String(format: "%.2f", d.amount) + "|" + d.note
                : d.ref
            if seen.contains(key) { dup += 1; continue }
            seen.insert(key)
            var dd = d
            dd.ref = key
            fresh.append(dd)
        }

        // 跨来源重叠：比如已导入支付宝账单，又导入银行流水——同一次支付两边都有。
        // 让 AI 对比「新记录 vs 已有记录」里日期+金额相同的候选，判断哪些其实是同一笔，自动跳过。
        var toAdd = fresh
        var aiOverlap = 0
        if aiConfigured, !toAdd.isEmpty, !expenses.isEmpty {
            let snapshot = expenses
            if let pairs = await detectBillOverlap(newDrafts: toAdd, existing: snapshot), !pairs.isEmpty {
                let skip = Set(pairs.map { $0.n })
                aiOverlap = skip.count
                toAdd = toAdd.enumerated().filter { !skip.contains($0.offset) }.map { $0.element }
            }
        }

        // 配了 AI 的话，再让 AI 按备注/商户把所有导入记录重新智能分一下类（失败保留本地关键词分类）
        if aiConfigured, !toAdd.isEmpty {
            toAdd = await categorizeImportedDraftsWithAI(toAdd)
        }
        let added = addExpenses(toAdd)
        let total = added.reduce(0) { $0 + $1.amount }
        var extra: [String] = []
        if aiOverlap > 0 { extra.append("AI 识别出 \(aiOverlap) 笔与已有记录重叠已跳过") }
        if dup > 0 { extra.append("跳过 \(dup) 笔之前已导入过的") }
        if res.skippedRows > 0 { extra.append("跳过 \(res.skippedRows) 笔收入 / 中性交易 / 关闭等") }
        var msg = "已从账单导入 \(added.count) 笔支出，共 \(ExpenseStats.money(total))"
        if !extra.isEmpty { msg += "（" + extra.joined(separator: "；") + "）" }
        if added.isEmpty && (dup > 0 || aiOverlap > 0) {
            if aiOverlap > 0 && dup == 0 {
                return "这份账单的支出已存在：AI 识别出 \(aiOverlap) 笔与已有记录重叠，没有新增"
            }
            if dup > 0 && aiOverlap == 0 {
                return "这份账单里的支出之前都导入过了（跳过 \(dup) 笔重复的）"
            }
            return "没有新增：\(aiOverlap) 笔与已有记录重叠，\(dup) 笔之前导入过"
        }
        return msg
    }

    /// 让 AI 对比新旧记录里「同日期 + 同金额」的候选，找出跨来源的同一笔支付；返回需要跳过的新记录配对 (n, e)
    func detectBillOverlap(newDrafts: [ExpenseDraft], existing: [ExpenseRecord]) async -> [(n: Int, e: Int)]? {
        guard aiConfigured, !newDrafts.isEmpty, !existing.isEmpty else { return nil }
        var newCands: [(index: Int, date: String, amount: Double, note: String)] = []
        for (i, d) in newDrafts.enumerated() {
            if existing.contains(where: { $0.date == d.date && abs($0.amount - d.amount) < 0.005 }) {
                newCands.append((i, d.date, d.amount, d.note))
            }
        }
        guard !newCands.isEmpty else { return nil }
        var oldCands: [(index: Int, date: String, amount: Double, note: String)] = []
        for (i, e) in existing.enumerated() {
            if newCands.contains(where: { $0.date == e.date && abs($0.amount - e.amount) < 0.005 }) {
                oldCands.append((i, e.date, e.amount, e.note))
            }
        }
        guard !oldCands.isEmpty else { return nil }
        let maxCand = 70
        if newCands.count > maxCand { newCands = Array(newCands.prefix(maxCand)) }
        if oldCands.count > maxCand { oldCands = Array(oldCands.prefix(maxCand)) }
        let prompt = ExpenseAI.overlapUserText(new: newCands, existing: oldCands)
        do {
            let content = try await AIService.complete(
                system: ExpenseAI.overlapSystemPrompt, user: prompt,
                settings: settings, key: aiKey, jsonMode: true)
            guard let raw = ExpenseAI.parseOverlapPairs(content, newCount: newDrafts.count, existingCount: existing.count) else { return nil }
            return ExpenseAI.filterOverlapPairs(raw, newDrafts: newDrafts, existing: existing)
        } catch {
            return nil
        }
    }

    /// 让 AI 把导入的账单记录按备注/商户重新智能分类；解析失败或没配 AI 时原样返回
    func categorizeImportedDraftsWithAI(_ drafts: [ExpenseDraft]) async -> [ExpenseDraft] {
        guard aiConfigured, !drafts.isEmpty else { return drafts }
        let batch = Array(drafts.enumerated().prefix(60))
        var lines: [String] = []
        for (i, d) in batch {
            let note = d.note.isEmpty ? d.category.name : d.note
            lines.append("\(i)|\(note)")
        }
        let user = "记录：\n" + lines.joined(separator: "\n") + "\n请只输出 JSON。"
        do {
            let content = try await AIService.complete(
                system: ExpenseAI.categorizeSystemPrompt, user: user,
                settings: settings, key: aiKey, jsonMode: true)
            guard let map = ExpenseAI.parseCategorizeReply(content, count: drafts.count) else { return drafts }
            var out = drafts
            for (i, cat) in map where i >= 0 && i < out.count {
                out[i].category = cat
            }
            return out
        } catch {
            return drafts
        }
    }

    /// 「控制」页 AI 管家问答：根据花销数据回答用户的问题（不写数据）
    func askExpensesQuestion(_ raw: String) async -> String {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return "" }
        guard aiConfigured else { return "AI 还没开启：去「设置 → AI 智能助手」打开并填好 API Key，我才能回答你。" }
        guard !expenses.isEmpty else { return "还没有花销记录，先在「控制」页记几笔（或导入账单）再来问我吧。" }
        let today = DateUtil.todayStr()
        let context = ExpenseAI.analysisContext(expenses: expenses, today: today)
        let system = """
        你是「计划」App「控制」页里的 AI 管家，专门根据下面用户的花销数据，回答他关于花钱、预算、消费习惯的问题。
        今天是 \(today) \(DateUtil.weekendName(today))，现在 \(AIService.timeNowString())。
        要求：
        - 只根据下面「消费数据」回答，不要编造没有的数据；数据不够就直说。
        - 回答简洁口语化，直接给结论和数字（金额用 ¥）；需要时用「·」分点，一般不超过 200 字。
        - 用户问「能不能买 / 还能花多少 / 月底大概花多少」时，可以结合本月已花金额、日均、剩余天数给出估算；不知道用户的收入或预算就说明这是按现有花销推算的。
        - 不要提 JSON、系统提示这些内部词。
        消费数据：
        \(context)
        """
        do {
            let reply = try await AIService.complete(system: system, user: q, settings: settings, key: aiKey, jsonMode: false)
            let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? "⚠️ AI 没返回内容，再试一次" : t
        } catch {
            return "⚠️ \(error.localizedDescription)"
        }
    }

    /// 让 AI 根据所有花销数据总结趋势、习惯和建议，结果存进 expenseInsight
    func analyzeExpenses() async -> String {
        guard aiConfigured else { return "AI 还没开启：去「设置 → AI 智能助手」打开并填好 API Key，我才能帮你分析" }
        guard !expenses.isEmpty else { return "还没有花销记录，先记几笔再分析吧" }
        let today = DateUtil.todayStr()
        let data = ExpenseAI.analysisContext(expenses: expenses, today: today)
        do {
            let reply = try await AIService.complete(
                system: ExpenseAI.analysisSystemPrompt, user: data,
                settings: settings, key: aiKey, jsonMode: false)
            let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return "⚠️ AI 没返回内容，再试一次" }
            setExpenseInsight(t)
            return t
        } catch {
            return "⚠️ \(error.localizedDescription)"
        }
    }
}
