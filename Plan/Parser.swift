import Foundation

/// 自然语言快速添加解析（和网页版 06_手机计划/app.js 的规则一致）
/// 例：明天 8:00 高数课 / 周三 14:00-16:00 社团活动 @图书馆 / 周五 18:00 取快递 #生活
enum QuickAddParser {

    // MARK: 正则小工具

    private struct RegexBox {
        let re: NSRegularExpression
        init(_ pattern: String, options: NSRegularExpression.Options = []) {
            // 模式都是代码里写死的常量，编译失败属于开发错误
            self.re = try! NSRegularExpression(pattern: pattern, options: options)
        }
        func matches(_ s: String) -> Bool {
            let ns = s as NSString
            return re.firstMatch(in: s, options: [], range: NSRange(location: 0, length: ns.length)) != nil
        }
    }

    /// 在 rest 里找第一个匹配：返回捕获组数组（[0] 是整段），并把匹配到的部分替换成一个空格
    private static func take(_ pattern: String, _ rest: inout String) -> [String]? {
        let re = RegexBox(pattern).re
        let ns = rest as NSString
        guard let m = re.firstMatch(in: rest, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        var groups: [String] = []
        for i in 0..<m.numberOfRanges {
            let r = m.range(at: i)
            groups.append(r.location != NSNotFound ? ns.substring(with: r) : "")
        }
        rest = ns.replacingCharacters(in: m.range(at: 0), with: " ")
        return groups
    }

    private static let trimSet = CharacterSet(charactersIn: " ,.;:、。；：-~·!！")
    private static func trimPunct(_ s: String) -> String {
        s.trimmingCharacters(in: trimSet)
    }

    private static func normalizeFullWidth(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if u.value >= 0xFF01 && u.value <= 0xFF5E, let mapped = UnicodeScalar(u.value - 0xFEE0) {
                out.append(mapped)
            } else if u.value == 0x3000 {
                out.append(" ")
            } else {
                out.append(u)
            }
        }
        return String(out)
    }

    private static func wdNumber(_ s: String) -> Int? {
        switch s {
        case "一", "1": return 1
        case "二", "2": return 2
        case "三", "3": return 3
        case "四", "4": return 4
        case "五", "5": return 5
        case "六", "6": return 6
        case "日", "天", "7": return 7
        default: return nil
        }
    }

    private static func cnNumber(_ s: String) -> Int {
        if let n = Int(s) { return n }
        let map: [Character: Int] = ["零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        if s == "十" { return 10 }
        if s.contains("十") {
            let parts = s.split(separator: "十", omittingEmptySubsequences: false).map(String.init)
            let a = parts.first.flatMap { $0.first }.flatMap { map[$0] } ?? 1
            let b = parts.count > 1 ? (parts[1].first.flatMap { map[$0] } ?? 0) : 0
            return a * 10 + b
        }
        return s.first.flatMap { map[$0] } ?? 1
    }

    // MARK: 关键词

    static let EVENT_WORDS = "(上课|课程|补课|听课|网课|课|会议|开会|例会|班会|讲座|考试|小测|测验|测试|面试|比赛|决赛|初赛|复赛|训练|培训|晚自习|自习|活动|社团|值班|锻炼|跑步|健身|聚会|演出|晚会|体检|答辩|彩排|排练|志愿|典礼|升旗|查寝|签到|讨论班)"
    static let STUDY_WORDS = "(作业|考试|复习|预习|背单词|单词|学习|高数|数学|英语|物理|电工|思政|实验报告|论文|网课|自习|课堂|笔记|刷题|习题|试卷|读书|阅读|练字|听力|四级|六级|考级|知识点|背诵)"
    static let CLUB_WORDS = "(社团|开会|例会|班会|活动|比赛|训练|值班|志愿|晚会|排练|彩排|签到|大智小成|协会|学生会|考核)"
    static let LIFE_WORDS = "(买|快递|取件|寄件|吃饭|午饭|晚饭|早饭|理发|缴费|交费|充值|还书|借书|洗衣服|医院|药|银行|取钱|车票|回家|洗澡|起床|睡觉|跑步|健身|锻炼|运动|领|拿|带)"

    static func inferCategory(_ text: String) -> PlanCategory {
        if RegexBox(STUDY_WORDS).matches(text) { return .study }
        if RegexBox(CLUB_WORDS).matches(text) { return .club }
        if RegexBox(LIFE_WORDS).matches(text) { return .life }
        return .other
    }

    // MARK: 主解析

    static func parse(_ raw: String, mode: ParseMode = .auto, catOverride: PlanCategory? = nil, now: Date = Date()) -> ParsedDraft {
        var out = ParsedDraft()
        out.raw = raw

        var rest = normalizeFullWidth(raw).trimmingCharacters(in: .whitespacesAndNewlines)

        let cnow = DateUtil.cal.dateComponents([.year, .month, .day, .weekday], from: now)
        let year = cnow.year ?? 2026
        let month = cnow.month ?? 1
        let day = cnow.day ?? 1
        let todayIdx = ((cnow.weekday ?? 1) + 5) % 7   // 周一=0 … 周日=6
        let today = DateUtil.fmtDate(now)

        // ---- 标签：#分类、@地点、开头 ! 重要 ----
        var tagCategory: PlanCategory? = nil
        var important = false
        var location = ""

        if let m = take("#(学习|社团|生活|其他)\\s*", &rest) {
            switch m[1] {
            case "学习": tagCategory = .study
            case "社团": tagCategory = .club
            case "生活": tagCategory = .life
            default: tagCategory = .other
            }
        }
        if let m = take("@([^\\s#@]+)", &rest) {
            location = m[1].trimmingCharacters(in: CharacterSet(charactersIn: ",，。.;；:：!！"))
        }
        if take("^!\\s*", &rest) != nil { important = true }

        // ---- 日期 ----
        var dateStr = ""
        var dateExplicit = false

        func setDate(_ y: Int, _ mo: Int, _ da: Int) -> Bool {
            if mo >= 1 && mo <= 12 && da >= 1 && da <= DateUtil.daysInMonth(y, mo) {
                dateStr = "\(y)-\(DateUtil.pad2(mo))-\(DateUtil.pad2(da))"
                return true
            }
            return false
        }

        // 重复：每天 / 每周三 / 工作日 / 每月25号
        var repeatRule: RepeatRule = .none
        if take("每个?工作日|工作日", &rest) != nil {
            repeatRule = .weekday
        } else if take("每天|每日", &rest) != nil {
            repeatRule = .daily
        } else if let m = take("每(?:周|星期|礼拜)([一二三四五六日天1-7])?", &rest) {
            repeatRule = .weekly
            if let wd = wdNumber(m[1]) {
                let target = wd - 1
                let monday = DateUtil.addDays(today, -todayIdx)
                var ds = DateUtil.addDays(monday, target)
                if ds < today { ds = DateUtil.addDays(ds, 7) }
                dateStr = ds
                dateExplicit = true
            }
        } else if let m = take("每(?:个)?月\\s*(\\d{1,2})\\s*[号日]?", &rest) {
            repeatRule = .monthly
            let da = Int(m[1]) ?? 1
            var y = year
            var mo = month
            if da < day { mo += 1; if mo > 12 { mo = 1; y += 1 } }
            if setDate(y, mo, da) { dateExplicit = true }
        }

        // 1) 2026年12月25日 / 2026-12-25 / 2026.12.25 / 2026/12/25
        if dateStr.isEmpty, let m = take("(\\d{4})\\s*[年\\/\\-.]\\s*(\\d{1,2})\\s*[月\\/\\-.]\\s*(\\d{1,2})\\s*[日号]?", &rest) {
            if setDate(Int(m[1]) ?? 0, Int(m[2]) ?? 0, Int(m[3]) ?? 0) { dateExplicit = true }
        }
        // 2) 12月25日 / 12月25号
        if dateStr.isEmpty, let m = take("(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*[日号]?", &rest) {
            let mo = Int(m[1]) ?? 0
            let da = Int(m[2]) ?? 0
            if setDate(year, mo, da) {
                if dateStr < today { _ = setDate(year + 1, mo, da) }
                dateExplicit = true
            }
        }
        // 3) 12/25
        if dateStr.isEmpty, let m = take("(?<![\\d:])(\\d{1,2})/(\\d{1,2})(?![\\d:])", &rest) {
            let mo = Int(m[1]) ?? 0
            let da = Int(m[2]) ?? 0
            if setDate(year, mo, da) {
                if dateStr < today { _ = setDate(year + 1, mo, da) }
                dateExplicit = true
            }
        }
        // 4) 今早 / 今晚 / 明早 / 明晚 / 后早 / 后晚
        var periodWord = ""
        if dateStr.isEmpty, let m = take("(今|明|后)(早|晚)", &rest) {
            let off = m[1] == "今" ? 0 : (m[1] == "明" ? 1 : 2)
            dateStr = DateUtil.addDays(today, off)
            dateExplicit = true
            periodWord = m[2] == "早" ? "早上" : "晚上"
        }
        // 5) 今天 / 明天 / 后天 / 大后天
        if dateStr.isEmpty, let m = take("(大后天|后天|明天|明日|今天|今日)", &rest) {
            let off: Int
            switch m[1] {
            case "大后天": off = 3
            case "后天": off = 2
            case "明天", "明日": off = 1
            default: off = 0
            }
            dateStr = DateUtil.addDays(today, off)
            dateExplicit = true
        }
        // 6) 周三 / 下周一 / 本周五 / 星期日 / 礼拜天
        if dateStr.isEmpty, let m = take("(下下|下|这|本)?(?:周|星期|礼拜)([一二三四五六日天1-7])", &rest) {
            if let wd = wdNumber(m[2]) {
                let target = wd - 1
                let monday = DateUtil.addDays(today, -todayIdx)
                let weekOff = m[1] == "下下" ? 2 : (m[1] == "下" ? 1 : 0)
                var ds = DateUtil.addDays(monday, weekOff * 7 + target)
                if m[1].isEmpty && ds < today { ds = DateUtil.addDays(ds, 7) }
                dateStr = ds
                dateExplicit = true
            }
        }
        // 7) 3天后 / 三天后 / 十五天后
        if dateStr.isEmpty, let m = take("([一二两三四五六七八九十\\d]{1,3})\\s*天后", &rest) {
            dateStr = DateUtil.addDays(today, cnNumber(m[1]))
            dateExplicit = true
        }
        // 8) 25号（排除 3号楼 / 2号线 之类）
        if dateStr.isEmpty, let m = take("(\\d{1,2})\\s*号(?!楼|线|门|房|座|馆|院|班|机|车|窗口|口)", &rest) {
            let da = Int(m[1]) ?? 0
            var y = year
            var mo = month
            if da < day { mo += 1; if mo > 12 { mo = 1; y += 1 } }
            if setDate(y, mo, da) { dateExplicit = true }
        }

        // ---- 时段词 ----
        if periodWord.isEmpty, let m = take("(凌晨|清晨|早上|早晨|上午|中午|下午|傍晚|晚上|夜里|夜晚)", &rest) {
            periodWord = m[1]
        }

        // ---- 时间 ----
        let TOKEN = "(\\d{1,2})\\s*(?::\\s*(\\d{2})|(?:点|时)\\s*(半|\\d{1,2})?\\s*分?)"

        func toHM(_ g1: String, _ g2: String, _ g3: String) -> (h: Int, m: Int)? {
            guard let h = Int(g1) else { return nil }
            var mi = 0
            if !g2.isEmpty, let v = Int(g2) {
                mi = v
            } else if g3 == "半" {
                mi = 30
            } else if !g3.isEmpty, let v = Int(g3) {
                mi = v
            }
            if h > 24 || mi > 59 { return nil }
            return (h == 24 ? 0 : h, mi)
        }

        func applyPeriod(_ h: Int, _ p: String) -> Int {
            if p.isEmpty { return h }
            if p == "凌晨" { return h == 12 ? 0 : h }
            if p == "中午" { return (h >= 1 && h <= 6) ? h + 12 : h }
            if ["下午", "傍晚", "晚上", "夜里", "夜晚"].contains(p) { return h < 12 ? h + 12 : h }
            return h
        }

        var startHm: (h: Int, m: Int)? = nil
        var endHm: (h: Int, m: Int)? = nil
        var hasRange = false
        var hasClock = false

        // 时间段：8:00-9:40 / 8点到9点半 / 14:00~16:00
        if let m = take(TOKEN + "\\s*(?:-|~|到|至)\\s*" + TOKEN, &rest),
           let a0 = toHM(m[1], m[2], m[3]), let b0 = toHM(m[4], m[5], m[6]) {
            startHm = (h: applyPeriod(a0.h, periodWord), m: a0.m)
            endHm = (h: applyPeriod(b0.h, periodWord), m: b0.m)
            hasRange = true
            hasClock = true
        }
        // 单个时间：8:00 / 8点 / 8点半 / 8点30分 / 20:30
        if startHm == nil, let m = take(TOKEN, &rest), let a0 = toHM(m[1], m[2], m[3]) {
            startHm = (h: applyPeriod(a0.h, periodWord), m: a0.m)
            hasClock = true
        }
        // 时长：1小时 / 1.5小时 / 90分钟 / 半个小时
        var durationMin = 0
        if take("半\\s*个?\\s*小时", &rest) != nil {
            durationMin = 30
        } else if let m = take("(\\d+(?:\\.\\d+)?)\\s*个?\\s*(分钟|分|小时|钟头)", &rest) {
            let v = Double(m[1]) ?? 0
            durationMin = Int(((m[2] == "分钟" || m[2] == "分") ? v : v * 60).rounded())
        } else if let m = take("([一二两三四五六七八九十])\\s*个?\\s*小时", &rest) {
            durationMin = cnNumber(m[1]) * 60
        }
        if durationMin > 24 * 60 { durationMin = 0 }

        // ---- 拼出 start / end ----
        let periodDefaults: [String: String] = [
            "凌晨": "00:00", "清晨": "06:30", "早上": "07:00", "早晨": "07:00", "上午": "09:00",
            "中午": "12:00", "下午": "14:00", "傍晚": "18:00", "晚上": "19:00", "夜里": "22:00", "夜晚": "22:00",
        ]
        let periodDef = periodWord.isEmpty ? "" : (periodDefaults[periodWord] ?? "")
        var start = ""
        var end = ""
        var periodDefault = false
        if let s = startHm {
            start = DateUtil.fmtMinutes(s.h * 60 + s.m)
            if let e = endHm { end = DateUtil.fmtMinutes(e.h * 60 + e.m) }
        } else if !periodDef.isEmpty {
            start = periodDef
            periodDefault = true
        }

        // ---- 标题 ----
        var title = rest.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        title = trimPunct(title)
        if hasClock || dateExplicit {
            if take("^(从|于)\\s*", &title) != nil {
                title = trimPunct(title)
            }
        }

        // ---- 判断待办 / 日程 ----
        let looksEvent = RegexBox(EVENT_WORDS).matches(title)
        var type: ItemType
        if mode == .todo {
            type = .todo
        } else if mode == .event {
            type = .event
        } else {
            type = (hasRange || (durationMin > 0 && hasClock) || looksEvent) ? .event : .todo
        }

        var finalDate = ""
        var finalStart = start
        var finalEnd = end
        var finalAllDay = finalStart.isEmpty

        if type == .event {
            finalDate = dateStr.isEmpty ? today : dateStr
            if !finalStart.isEmpty {
                finalAllDay = false
                let defDur = durationMin > 0 ? durationMin : 60
                if finalEnd.isEmpty {
                    finalEnd = DateUtil.addMinutes(finalStart, defDur)
                } else if let s = DateUtil.minutesOf(finalStart), let e = DateUtil.minutesOf(finalEnd), e <= s {
                    finalEnd = DateUtil.addMinutes(finalStart, defDur)
                }
            } else {
                finalStart = ""
                finalEnd = ""
                finalAllDay = true
            }
        } else {
            if dateStr.isEmpty {
                finalDate = (hasClock || periodDefault) ? today : ""
            } else {
                finalDate = dateStr
            }
            finalEnd = ""
            finalAllDay = finalStart.isEmpty
        }

        out.type = type
        out.title = title
        out.date = finalDate
        out.dateExplicit = dateExplicit
        out.start = finalStart
        out.end = finalEnd
        out.allDay = finalAllDay
        out.repeatRule = repeatRule
        out.important = important
        out.location = location
        out.category = catOverride ?? tagCategory ?? inferCategory(title)
        out.durationMin = durationMin
        out.hasClock = hasClock
        out.periodDefault = periodDefault
        return out
    }
}
