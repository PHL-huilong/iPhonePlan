import Foundation
import Security
import UIKit

// MARK: - 钥匙串（只存 API Key，不写进任何文件）

enum KeychainStore {
    private static let service = "com.phlhuilong.plan.ai"
    private static let account = "api-key"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    @discardableResult
    static func save(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(baseQuery as CFDictionary)
        guard !trimmed.isEmpty else { return true }
        var add = baseQuery
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data, let s = String(data: data, encoding: .utf8) else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    static func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    static var hasKey: Bool { read() != nil }

    static func masked() -> String {
        guard let k = read() else { return "" }
        if k.count <= 10 { return String(repeating: "•", count: min(max(k.count, 4), 8)) }
        return String(k.prefix(5)) + "…" + String(k.suffix(4))
    }
}

// MARK: - 错误

enum AIError: LocalizedError {
    case notConfigured
    case badURL
    case http(Int, String)
    case emptyReply
    case badJSON
    case network(Int)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "AI 还没配置好（设置 → AI 智能助手）"
        case .badURL:
            return "API 地址格式不对（应形如 https://api.deepseek.com）"
        case .http(let code, let msg):
            switch code {
            case 401: return "API Key 无效或已失效（401）"
            case 402: return "DeepSeek 账户余额不足（402）"
            case 429: return "请求太频繁，稍后再试（429）"
            default:
                let short = msg.count > 140 ? String(msg.prefix(140)) + "…" : msg
                return "AI 接口出错（HTTP \(code)）\(short)"
            }
        case .emptyReply:
            return "AI 没有返回内容，再试一次"
        case .badJSON:
            return "AI 返回的内容没看懂，再试一次"
        case .network(let code):
            switch code {
            case NSURLErrorNotConnectedToInternet: return "没有网络，检查一下 Wi-Fi / 流量"
            case NSURLErrorTimedOut: return "请求超时，稍后再试"
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost: return "连不上 AI 服务器（检查 API 地址或网络）"
            default: return "网络错误（\(code)）"
            }
        }
    }
}

// MARK: - 模型返回的“动作”（AI 助手修改数据用）

struct AIAction: Codable {
    var action: String?
    var id: String?
    var type: String?
    var title: String?
    var date: String?
    var start: String?
    var end: String?
    var allDay: Bool?
    var category: String?
    var important: Bool?
    var repeatRule: String?
    var location: String?
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case action, id, type, title, date, start, end, allDay, category, important, location, notes
        case repeatRule = "repeat"
    }

    init() {}

    // 宽松解码：模型偶尔把 bool 写成字符串、数字写成字符串，也尽量接住
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func str(_ k: CodingKeys) -> String? {
            if let v = try? c.decode(String.self, forKey: k) { return v }
            if let v = try? c.decode(Int.self, forKey: k) { return String(v) }
            if let v = try? c.decode(Double.self, forKey: k) { return String(v) }
            if let v = try? c.decode(Bool.self, forKey: k) { return v ? "true" : "false" }
            return nil
        }
        func bool(_ k: CodingKeys) -> Bool? {
            if let v = try? c.decode(Bool.self, forKey: k) { return v }
            if let v = try? c.decode(String.self, forKey: k) {
                let t = v.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if ["true", "1", "yes", "是"].contains(t) { return true }
                if ["false", "0", "no", "否", ""].contains(t) { return false }
            }
            if let v = try? c.decode(Int.self, forKey: k) { return v != 0 }
            return nil
        }
        action = str(.action)
        id = str(.id)
        type = str(.type)
        title = str(.title)
        date = str(.date)
        start = str(.start)
        end = str(.end)
        allDay = bool(.allDay)
        category = str(.category)
        important = bool(.important)
        repeatRule = str(.repeatRule)
        location = str(.location)
        notes = str(.notes)
    }
}

struct AIChatPayload: Decodable {
    var reply: String?
    var actions: [AIAction]?
}

// MARK: - AI 服务（DeepSeek / OpenAI 兼容 Chat Completions）

enum AIService {

    static func endpoint(_ base: String) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        guard !b.isEmpty else { return nil }
        if b.hasSuffix("/chat/completions") { return URL(string: b) }
        return URL(string: b + "/chat/completions")
    }

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 45
        cfg.timeoutIntervalForResource = 70
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    static func timeNowString(_ now: Date = Date()) -> String {
        let c = DateUtil.cal.dateComponents([.hour, .minute], from: now)
        return "\(DateUtil.pad2(c.hour ?? 0)):\(DateUtil.pad2(c.minute ?? 0))"
    }

    /// 通用调用：返回 assistant 的 content 文本。images 不为空时用视觉模型（OpenAI 兼容的 image_url 格式，可多张）。
    static func complete(system: String?, user: String, settings: Settings, key: String, jsonMode: Bool, images: [Data] = []) async throws -> String {
        guard !key.isEmpty else { throw AIError.notConfigured }
        let trimmedVisionBase = settings.aiVisionBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVisionModel = settings.aiVisionModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = (!images.isEmpty && !trimmedVisionBase.isEmpty) ? trimmedVisionBase : settings.aiBaseURL
        guard let url = endpoint(base) else { throw AIError.badURL }
        var model = settings.aiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !images.isEmpty && !trimmedVisionModel.isEmpty { model = trimmedVisionModel }
        if model.isEmpty { model = "deepseek-chat" }

        var messages: [[String: Any]] = []
        if let system, !system.isEmpty { messages.append(["role": "system", "content": system]) }
        if !images.isEmpty {
            messages.append(["role": "user", "content": visionContentParts(images: images, text: user)])
        } else {
            messages.append(["role": "user", "content": user])
        }
        var body: [String: Any] = [
            "model": model,
            "messages": messages,
            "temperature": 0.2,
            "stream": false,
        ]
        if jsonMode { body["response_format"] = ["type": "json_object"] }
        let data = try JSONSerialization.data(withJSONObject: body)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = data

        do {
            let (respData, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw AIError.emptyReply }
            if !(200...299).contains(http.statusCode) {
                var msg = String(data: respData, encoding: .utf8) ?? ""
                if let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
                   let err = obj["error"] as? [String: Any], let m = err["message"] as? String {
                    msg = m
                }
                throw AIError.http(http.statusCode, msg.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            guard let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any],
                  let content = message["content"] as? String,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AIError.emptyReply
            }
            return content
        } catch let e as AIError {
            throw e
        } catch {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain { throw AIError.network(ns.code) }
            throw error
        }
    }

    // MARK: 文本 → 规范值

    static func extractJSON(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            if let nl = t.firstIndex(of: "\n") { t = String(t[t.index(after: nl)...]) }
            if let r = t.range(of: "```", options: .backwards) { t = String(t[..<r.lowerBound]) }
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b {
            t = String(t[a...b])
        }
        return t
    }

    static func normalizeTime(_ s: String?) -> String {
        guard let raw = s?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return "" }
        let parts = raw.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]), h >= 0, h <= 23, m >= 0, m <= 59 else { return "" }
        return "\(DateUtil.pad2(h)):\(DateUtil.pad2(m))"
    }

    static func normalizeDate(_ s: String?) -> String {
        guard let raw = s?.trimmingCharacters(in: .whitespacesAndNewlines) else { return "" }
        let t = raw.replacingOccurrences(of: "/", with: "-")
        return DateUtil.isValidDate(t) ? t : ""
    }

    static func repeatFrom(_ s: String?) -> RepeatRule {
        switch (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "daily", "每天", "每日": return .daily
        case "weekly", "每周": return .weekly
        case "weekday", "weekdays", "工作日": return .weekday
        case "monthly", "每月": return .monthly
        default: return .none
        }
    }

    static func categoryFrom(_ s: String?, title: String) -> PlanCategory {
        switch (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "study", "学习": return .study
        case "club", "社团": return .club
        case "life", "生活": return .life
        case "other", "其他": return .other
        default: return QuickAddParser.inferCategory(title)
        }
    }

    static func repeatString(_ r: RepeatRule) -> String { r.rawValue }

    /// 把模型返回的字段整理成 App 内部的草稿（校验日期时间、补默认值）
    static func makeDraft(typeStr: String?, title: String, dateStr: String?, startStr: String?, endStr: String?,
                          categoryStr: String?, important: Bool, repeatStr: String?, location: String?, notes: String?) -> ParsedDraft {
        var d = ParsedDraft()
        let t = (typeStr ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isEvent = t == "event" || t == "日程"
        d.type = isEvent ? .event : .todo
        d.title = title
        d.notes = notes ?? ""
        d.category = categoryFrom(categoryStr, title: title)
        d.important = important
        d.repeatRule = repeatFrom(repeatStr)
        d.location = isEvent ? (location ?? "") : ""
        var date = normalizeDate(dateStr)
        var start = normalizeTime(startStr)
        var end = normalizeTime(endStr)
        if isEvent {
            if date.isEmpty { date = DateUtil.todayStr() }
            if start.isEmpty {
                start = ""
                end = ""
            } else if end.isEmpty || (DateUtil.minutesOf(end) ?? 0) <= (DateUtil.minutesOf(start) ?? 0) {
                end = DateUtil.addMinutes(start, 60)
            }
            d.date = date
            d.start = start
            d.end = end
            d.allDay = start.isEmpty
        } else {
            d.date = date
            d.start = start
            d.end = ""
            d.allDay = start.isEmpty
            if d.repeatRule != .none && d.date.isEmpty { d.date = DateUtil.todayStr() }
        }
        d.hasClock = !d.start.isEmpty
        return d
    }

    static func draftFrom(_ a: AIAction) -> ParsedDraft? {
        let title = (a.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return makeDraft(typeStr: a.type, title: title, dateStr: a.date, startStr: a.start, endStr: a.end,
                         categoryStr: a.category, important: a.important ?? false, repeatStr: a.repeatRule,
                         location: a.location, notes: a.notes)
    }

    // MARK: 更聪明的一句话录入

    static func parseQuickAdd(_ text: String, settings: Settings, key: String, now: Date = Date()) async throws -> ParsedDraft {
        let today = DateUtil.fmtDate(now)
        let system = """
        你是「计划」App 的一句话录入解析器。把用户输入解析成一条待办(todo)或日程(event)。
        只输出一个 JSON 对象，不要 markdown、不要解释。格式：
        {"type":"todo 或 event","title":"简明内容","date":"yyyy-MM-dd 或空字符串","start":"HH:mm 或空","end":"HH:mm 或空","allDay":false,"category":"study 或 club 或 life 或 other","important":false,"location":"","repeat":"none 或 daily 或 weekly 或 weekday 或 monthly"}
        规则：
        1. 有明确时间段、且占用一段时间的事（上课、开会、考试、活动、面试、聚会等）是 event；只是要做的一件事（交作业、取快递、买…）是 todo。
        2. event 没写结束时间时，end 设为 start 之后 1 小时；event 没写具体时间则 start/end 留空、allDay=true，date 默认今天。
        3. todo 的 start 是提醒时间（可为空）；没有日期时 date 可为空字符串（随时）。
        4. “提前X分钟 / 提前半小时提醒我”这类要求忽略（提醒会在开始时响）。
        5. category：学习=作业/考试/课/复习/背书；社团=社团/开会/例会/活动/比赛/值班；生活=买/快递/吃饭/出行/家务/医院；其余 other。
        6. 相对日期（明天、下周三、三天后…）按给出的“现在时间”换算成具体日期。
        """
        let user = "现在时间：\(today) \(DateUtil.weekendName(today)) \(timeNowString(now))。用户输入：\(text)"
        let content = try await complete(system: system, user: user, settings: settings, key: key, jsonMode: true)
        let json = extractJSON(content)
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AIError.badJSON
        }
        let title = ((obj["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw AIError.badJSON }
        func str(_ k: String) -> String? {
            if let s = obj[k] as? String { return s }
            if let b = obj[k] as? Bool { return b ? "true" : "false" }
            if let n = obj[k] as? NSNumber { return n.stringValue }
            return nil
        }
        let imp = (obj["important"] as? Bool) ?? ((str("important") ?? "").lowercased() == "true")
        var d = makeDraft(typeStr: str("type"), title: title, dateStr: str("date"), startStr: str("start"), endStr: str("end"),
                          categoryStr: str("category"), important: imp, repeatStr: str("repeat"),
                          location: str("location"), notes: str("notes"))
        d.raw = text
        return d
    }

    // MARK: AI 助手聊天

    static func chat(userText: String, contextLines: String, settings: Settings, key: String, now: Date = Date()) async throws -> (reply: String, actions: [AIAction]) {
        let today = DateUtil.fmtDate(now)
        let system = """
        你是「计划」App 里的 AI 助手，帮用户管理待办和日程。今天是 \(today) \(DateUtil.weekendName(today))，现在 \(timeNowString(now))。
        你只能输出一个 JSON 对象（不要 markdown、不要解释），格式：
        {"reply":"给用户的回答（简体中文，简洁友好，可少量换行）","actions":[]}
        actions 数组可以为空。每条 action 只能是下面几种之一：
        1) 添加：{"action":"add","type":"todo 或 event","title":"...","date":"yyyy-MM-dd 或空","start":"HH:mm 或空","end":"HH:mm 或空","category":"study 或 club 或 life 或 other","important":false,"repeat":"none 或 daily 或 weekly 或 weekday 或 monthly","location":"","notes":""}
        2) 修改：{"action":"update","id":"已有条目id","title":"可选","date":"可选","start":"可选","end":"可选","category":"可选","important":true,"repeat":"可选","location":"可选","notes":"可选"}（只放要改的字段）
        3) 完成待办：{"action":"complete","id":"..."}
        4) 删除：{"action":"delete","id":"..."}
        规则：
        - 回答“今天有什么 / 这周有啥没做完 / 什么时候…”这类问题，只根据下面「当前数据」回答，不要编造；actions 留空数组。
        - 要修改、完成、删除时，必须使用「当前数据」里真实存在的 id，不要自己造 id。
        - 用户要求“拆解任务 / 把某件事分成几步 / 安排复习计划”时：用多条 add 把步骤拆成具体可执行的小待办，title 简明，从今天起逐天合理分配日期（每天 1~2 条，确保在截止日前完成），并在 reply 里简要说明拆分思路。
        - 用户要添加待办/日程时用 add：有明确时间段且占用一段时间的事情用 event（没给结束时间默认 1 小时后），否则 todo。
        - reply 语气自然、简洁，像私人助理；不要提 JSON、actions 这些内部词。
        当前数据（每行：id|类型|标题|日期|时间|分类|重复|重要|完成|地点|备注）：
        \(contextLines.isEmpty ? "（暂无数据）" : contextLines)
        """
        let content = try await complete(system: system, user: userText, settings: settings, key: key, jsonMode: true)
        let json = extractJSON(content)
        if let data = json.data(using: .utf8), let payload = try? JSONDecoder().decode(AIChatPayload.self, from: data) {
            return (payload.reply ?? "", payload.actions ?? [])
        }
        // 兼容：模型没按 JSON 回、只回了一段文字时，直接当作回复
        let plain = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !plain.isEmpty && !plain.hasPrefix("{") {
            return (plain, [])
        }
        throw AIError.badJSON
    }

    static func testConnection(settings: Settings, key: String) async throws -> String {
        let content = try await complete(system: "你是连通性测试助手，只回复两个字：正常", user: "请回复：正常", settings: settings, key: key, jsonMode: false)
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 识图：别人发来的消息截图 → 读懂要做什么 → 自动记任务 + 建议

    /// OpenAI 兼容的多图消息内容：一段文字 + 多张 image_url（base64 data URL，按原顺序）
    static func visionContentParts(images: [Data], text: String) -> [[String: Any]] {
        var parts: [[String: Any]] = [["type": "text", "text": text]]
        for img in images {
            parts.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(img.base64EncodedString())"]])
        }
        return parts
    }

    /// 把照片/截图压到最长边 1280px 的 JPEG（够看清文字，又不至于太大）
    static func compressImageForAI(_ image: UIImage, maxSide: CGFloat = 1280, quality: CGFloat = 0.72) -> Data? {
        let w = image.size.width
        let h = image.size.height
        guard w > 0, h > 0 else { return nil }
        let scale = min(1, maxSide / max(w, h))
        let nw = max(1, (w * scale).rounded())
        let nh = max(1, (h * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: nw, height: nh), format: format)
        let resized = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: nw, height: nh))
            image.draw(in: CGRect(x: 0, y: 0, width: nw, height: nh))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    static func chatVision(images: [Data], userText: String, contextLines: String, settings: Settings, key: String, now: Date = Date()) async throws -> (reply: String, actions: [AIAction]) {
        let today = DateUtil.fmtDate(now)
        let count = max(1, images.count)
        let system = """
        你是「计划」App 里的 AI 助手。用户会发来一张或多张截图或照片（常见是别人给他发的微信/QQ 消息、群通知、通知栏、纸质通知、课程表等）。请按步骤处理：
        1. 先读懂图片里的文字和意图：是谁让用户做什么、有没有时间（几点、哪天、截止时间）、地点、要带什么。多张图可能是同一件事的连续上下文（比如一段聊天的几张截图、通知和课程表），也可能是好几件不同的事——都要分别看懂并处理。
        2. 把该做的事整理成待办/日程，用 actions 自动记到 App 里。能从图里看出的时间要换算成具体日期（以“现在时间”为准，例如“明天”“下周三下午”“今晚 8 点前”）；图里没写时间的，按合理程度安排（比如“截止周五”就提前一天提醒），并在 reply 里说明你的假设。
        3. reply 用简洁自然的中文，按这个结构：先一句话说“我看图里是：……”总结对方的要求；再说已记了哪些任务；最后给 1~3 条实用建议（提前准备什么、提醒时间、注意事项等）。如果图里根本没有可记的事情，就说明看到了什么并询问用户要不要记。
        只输出一个 JSON 对象（不要 markdown、不要解释），格式：
        {"reply":"给用户的回答","actions":[...]}
        actions 数组可为空。每条 action 只能是下面几种之一：
        1) 添加：{"action":"add","type":"todo 或 event","title":"...","date":"yyyy-MM-dd 或空","start":"HH:mm 或空","end":"HH:mm 或空","category":"study 或 club 或 life 或 other","important":false,"repeat":"none 或 daily 或 weekly 或 weekday 或 monthly","location":"","notes":""}
        2) 修改：{"action":"update","id":"已有条目id","title":"可选","date":"可选","start":"可选","end":"可选","category":"可选","important":true,"repeat":"可选","location":"可选","notes":"可选"}（只放要改的字段）
        3) 完成待办：{"action":"complete","id":"..."}
        4) 删除：{"action":"delete","id":"..."}
        规则：
        - 有明确时间段、且占用一段时间的事（上课、开会、考试、活动、面试、聚会等）用 event（没给结束时间默认 1 小时后）；只是要做的一件事用 todo。
        - category：学习=作业/考试/课/复习/背书；社团=社团/开会/例会/活动/比赛/值班；生活=买/快递/吃饭/出行/家务/医院；其余 other。重要/紧急的事情 important 设为 true。
        - 要修改、完成、删除时，必须使用「当前数据」里真实存在的 id，不要自己造 id。
        - 多张图里重复提到的同一件事只记一次，不要重复添加。
        - reply 不要提 JSON、actions 这些内部词；不要编造图片里没有的内容。
        今天是 \(today) \(DateUtil.weekendName(today))，现在 \(timeNowString(now))。
        当前数据（每行：id|类型|标题|日期|时间|分类|重复|重要|完成|地点|备注）：
        \(contextLines.isEmpty ? "（暂无数据）" : contextLines)
        """
        let note = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = (note.isEmpty ? "" : "用户附言：\(note)\n") + (count > 1 ? "请仔细阅读这 \(count) 张图片里的文字，按要求只输出 JSON。" : "请仔细阅读这张图片里的文字，按要求只输出 JSON。")
        // 视觉模型不一定支持 response_format=json_object，这里用普通模式 + 提示词约束，靠 extractJSON 解析
        let content = try await complete(system: system, user: user, settings: settings, key: key, jsonMode: false, images: images)
        let json = extractJSON(content)
        if let data = json.data(using: .utf8), let payload = try? JSONDecoder().decode(AIChatPayload.self, from: data) {
            return (payload.reply ?? "", payload.actions ?? [])
        }
        let plain = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !plain.isEmpty && !plain.hasPrefix("{") {
            return (plain, [])
        }
        throw AIError.badJSON
    }
}

// MARK: - PlanStore 的 AI 扩展

extension PlanStore {
    var aiKey: String { KeychainStore.read() ?? "" }
    var aiConfigured: Bool { settings.aiEnabled && !aiKey.isEmpty }

    func aiContextLines() -> String {
        let sorted = items.sorted { a, b in
            if a.done != b.done { return !a.done && b.done }
            let ad = a.date.isEmpty ? "9999-99-99" : a.date
            let bd = b.date.isEmpty ? "9999-99-99" : b.date
            if ad != bd { return ad < bd }
            return a.start < b.start
        }
        let lines: [String] = sorted.prefix(120).map { it in
            let time = it.start.isEmpty ? "" : (it.end.isEmpty ? it.start : "\(it.start)-\(it.end)")
            let note = it.notes.replacingOccurrences(of: "\n", with: " ").prefix(40)
            return [it.id, it.type.rawValue, it.title, it.date, time, it.category.rawValue, it.repeatRule.rawValue,
                    it.important ? "重要" : "", it.done ? "已完成" : "", it.location, String(note)].joined(separator: "|")
        }
        return (["今天：\(DateUtil.todayStr())"] + lines).joined(separator: "\n")
    }

    /// AI 助手：发一句话 → 模型答复 + 自动执行改数据的动作；返回要显示在聊天气泡里的文字
    func runAIChat(_ text: String) async -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard settings.aiEnabled else { return "AI 还没有开启：去「设置 → AI 智能助手」打开开关并填好 API Key。" }
        let key = aiKey
        guard !key.isEmpty else { return "还没有填 DeepSeek API Key：去「设置 → AI 智能助手」填一下。" }
        do {
            let res = try await AIService.chat(userText: trimmed, contextLines: aiContextLines(), settings: settings, key: key)
            var done: [String] = []
            for a in res.actions {
                if let msg = applyAIAction(a) { done.append(msg) }
            }
            var reply = res.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            if reply.isEmpty { reply = done.isEmpty ? "好的。" : "已完成。" }
            if !done.isEmpty {
                reply += "\n\n已执行：\n" + done.map { "· \($0)" }.joined(separator: "\n")
            }
            return reply
        } catch {
            return "⚠️ \(error.localizedDescription)"
        }
    }

    /// AI 助手（图片版）：发一张或多张截图/照片 → 模型读图 → 自动建任务并给建议；返回要显示在聊天气泡里的文字
    func runAIChatWithImages(_ images: [UIImage], note: String = "") async -> String {
        guard settings.aiEnabled else { return "AI 还没有开启：去「设置 → AI 智能助手」打开开关并填好 API Key。" }
        let key = aiKey
        guard !key.isEmpty else { return "还没有填 DeepSeek API Key：去「设置 → AI 智能助手」填一下。" }
        let jpegs = images.compactMap { AIService.compressImageForAI($0) }
        guard !jpegs.isEmpty else { return "⚠️ 图片读取失败，换一张试试" }
        do {
            let res = try await AIService.chatVision(images: jpegs, userText: note, contextLines: aiContextLines(), settings: settings, key: key)
            var done: [String] = []
            for a in res.actions {
                if let msg = applyAIAction(a) { done.append(msg) }
            }
            var reply = res.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            if reply.isEmpty {
                reply = done.isEmpty ? (jpegs.count > 1 ? "我看完这几张图了，不过没找到要记的事情。" : "我看完这张图了，不过没找到要记的事情。") : "看完了，已帮你记好。"
            }
            if !done.isEmpty {
                reply += "\n\n已执行：\n" + done.map { "· \($0)" }.joined(separator: "\n")
            }
            return reply
        } catch {
            var msg = error.localizedDescription
            if case AIError.http(let code, _) = error, code == 400 {
                msg += "。当前模型可能不支持识图：可在 设置 → AI 智能助手 → 视觉模型 / 视觉 API 地址 填一个支持图片输入的模型"
            }
            return "⚠️ \(msg)"
        }
    }

    /// 兼容旧调用：单张图片
    func runAIChatWithImage(_ image: UIImage, note: String = "") async -> String {
        await runAIChatWithImages([image], note: note)
    }

    /// 执行一条 AI 动作；返回给用户看的简短说明（失败返回 nil）
    func applyAIAction(_ a: AIAction) -> String? {
        let action = (a.action ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if action.isEmpty { return nil }
        switch action {
        case "add":
            guard let d = AIService.draftFrom(a) else { return nil }
            let it = add(draft: d)
            return "添加\(it.type == .todo ? "待办" : "日程")「\(it.title)」"
        case "update":
            guard let id = a.id, let idx = items.firstIndex(where: { $0.id == id }) else { return nil }
            var it = items[idx]
            if let v = a.title?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { it.title = v }
            if let v = a.date {
                let d = AIService.normalizeDate(v)
                if !d.isEmpty { it.date = d }
                else if v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && it.type == .todo { it.date = "" }
            }
            if let v = a.start {
                let t = AIService.normalizeTime(v)
                if t.isEmpty { it.start = ""; it.end = "" } else { it.start = t }
            }
            if let v = a.end {
                let t = AIService.normalizeTime(v)
                if !t.isEmpty { it.end = t }
            }
            if let v = a.category, let c = PlanCategory(rawValue: v.lowercased()) { it.category = c }
            if let v = a.important { it.important = v }
            if let v = a.repeatRule {
                if v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { it.repeatRule = .none }
                else { it.repeatRule = AIService.repeatFrom(v) }
            }
            if let v = a.location { it.location = v }
            if let v = a.notes { it.notes = v }
            it.allDay = it.start.isEmpty
            let name = it.title
            saveItem(it, isNew: false)
            return "修改「\(name)」"
        case "complete":
            guard let id = a.id, let it = items.first(where: { $0.id == id }), it.type == .todo else { return nil }
            if !it.done { toggleDone(id: id) }
            return "完成待办「\(it.title)」"
        case "delete":
            guard let id = a.id, let it = items.first(where: { $0.id == id }) else { return nil }
            delete(id: id)
            return "删除「\(it.title)」"
        default:
            return nil
        }
    }
}
