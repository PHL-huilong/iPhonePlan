import XCTest
@testable import Plan

final class AIServiceTests: XCTestCase {

    func testNormalizeTimeAndDate() {
        XCTAssertEqual(AIService.normalizeTime("9:05"), "09:05")
        XCTAssertEqual(AIService.normalizeTime("18:00"), "18:00")
        XCTAssertEqual(AIService.normalizeTime("24:00"), "")
        XCTAssertEqual(AIService.normalizeTime("abc"), "")
        XCTAssertEqual(AIService.normalizeTime(nil), "")
        XCTAssertEqual(AIService.normalizeDate("2026/12/25"), "2026-12-25")
        XCTAssertEqual(AIService.normalizeDate("2026-12-25"), "2026-12-25")
        XCTAssertEqual(AIService.normalizeDate("2026-02-30"), "")
        XCTAssertEqual(AIService.normalizeDate(""), "")
    }

    func testMakeDraftEventDefaults() {
        let d = AIService.makeDraft(typeStr: "event", title: "高数课", dateStr: "2026-12-22", startStr: "8:00",
                                    endStr: "", categoryStr: "study", important: false, repeatStr: "none",
                                    location: "教1-203", notes: "")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.title, "高数课")
        XCTAssertEqual(d.date, "2026-12-22")
        XCTAssertEqual(d.start, "08:00")
        XCTAssertEqual(d.end, "09:00")
        XCTAssertEqual(d.category, .study)
        XCTAssertEqual(d.location, "教1-203")
        XCTAssertFalse(d.allDay)
    }

    func testMakeDraftEventEndBeforeStartFixed() {
        let d = AIService.makeDraft(typeStr: "event", title: "开会", dateStr: "2026-12-22", startStr: "15:00",
                                    endStr: "14:00", categoryStr: "club", important: true, repeatStr: "",
                                    location: nil, notes: nil)
        XCTAssertEqual(d.end, "16:00")
        XCTAssertEqual(d.category, .club)
        XCTAssertTrue(d.important)
    }

    func testMakeDraftTodoKeepsTitleAndClearsEnd() {
        let d = AIService.makeDraft(typeStr: "todo", title: "取快递", dateStr: "", startStr: "18:00",
                                    endStr: "19:00", categoryStr: "life", important: true, repeatStr: "daily",
                                    location: "驿站", notes: "顺路")
        XCTAssertEqual(d.type, .todo)
        XCTAssertEqual(d.start, "18:00")
        XCTAssertEqual(d.end, "")
        XCTAssertEqual(d.location, "")
        XCTAssertEqual(d.notes, "顺路")
        XCTAssertEqual(d.repeatRule, .daily)
        XCTAssertEqual(d.date, DateUtil.todayStr())
        XCTAssertEqual(d.category, .life)
        XCTAssertTrue(d.important)
    }

    func testExtractJSONStripsFencesAndProse() {
        XCTAssertEqual(AIService.extractJSON("```json\n{\"a\":1}\n```"), "{\"a\":1}")
        XCTAssertEqual(AIService.extractJSON("好的：{\"a\":1}"), "{\"a\":1}")
        XCTAssertEqual(AIService.extractJSON("  {\"reply\":\"hi\"}  "), "{\"reply\":\"hi\"}")
    }

    func testAIActionLenientDecode() throws {
        let json = "{\"action\":\"update\",\"id\":\"abc\",\"important\":\"true\",\"start\":\"9:30\",\"wholeDay\":false}"
        let a = try JSONDecoder().decode(AIAction.self, from: Data(json.utf8))
        XCTAssertEqual(a.action, "update")
        XCTAssertEqual(a.id, "abc")
        XCTAssertEqual(a.important, true)
        XCTAssertEqual(a.start, "9:30")
        XCTAssertNil(a.title)
    }

    func testAIActionDecodesNulls() throws {
        let json = "{\"action\":\"add\",\"type\":\"todo\",\"title\":\"背单词\",\"date\":null,\"repeat\":null,\"category\":\"study\"}"
        let a = try JSONDecoder().decode(AIAction.self, from: Data(json.utf8))
        XCTAssertEqual(a.title, "背单词")
        XCTAssertNil(a.date)
        XCTAssertEqual(a.category, "study")
        let d = AIService.draftFrom(a)
        XCTAssertEqual(d?.title, "背单词")
        XCTAssertEqual(d?.type, .todo)
    }

    func testChatPayloadDecode() throws {
        let json = "{\"reply\":\"好的\",\"actions\":[{\"action\":\"add\",\"type\":\"todo\",\"title\":\"背单词\",\"date\":\"2026-12-22\"},{\"action\":\"complete\",\"id\":\"xyz\"}]}"
        let p = try JSONDecoder().decode(AIChatPayload.self, from: Data(json.utf8))
        XCTAssertEqual(p.reply, "好的")
        XCTAssertEqual(p.actions?.count, 2)
        XCTAssertEqual(p.actions?.first?.title, "背单词")
        XCTAssertEqual(p.actions?.last?.action, "complete")
    }

    func testChatPayloadWithoutActions() throws {
        let p = try JSONDecoder().decode(AIChatPayload.self, from: Data("{\"reply\":\"今天没有安排\"}".utf8))
        XCTAssertEqual(p.reply, "今天没有安排")
        XCTAssertNil(p.actions)
    }

    func testSettingsBackwardCompatibleDecode() throws {
        let old = "{\"autoWriteNative\":false,\"defaultDuration\":90,\"defaultReminderTime\":\"08:30\",\"defaultListName\":\"学习\",\"defaultCalendarName\":\"\",\"tourDone\":true}"
        let s = try JSONDecoder().decode(Settings.self, from: Data(old.utf8))
        XCTAssertFalse(s.autoWriteNative)
        XCTAssertEqual(s.defaultDuration, 90)
        XCTAssertEqual(s.defaultReminderTime, "08:30")
        XCTAssertEqual(s.defaultListName, "学习")
        XCTAssertTrue(s.tourDone)
        XCTAssertFalse(s.aiEnabled)
        XCTAssertEqual(s.aiBaseURL, "https://api.deepseek.com")
        XCTAssertEqual(s.aiModel, "deepseek-chat")
        XCTAssertTrue(s.aiParseQuickAdd)
    }

    func testSettingsRoundTripWithAI() throws {
        var s = Settings()
        s.aiEnabled = true
        s.aiModel = "deepseek-chat"
        s.aiParseQuickAdd = false
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(Settings.self, from: data)
        XCTAssertEqual(back, s)
    }

    func testRepeatFromAndCategoryFrom() {
        XCTAssertEqual(AIService.repeatFrom("daily"), .daily)
        XCTAssertEqual(AIService.repeatFrom("每周"), .weekly)
        XCTAssertEqual(AIService.repeatFrom("weekday"), .weekday)
        XCTAssertEqual(AIService.repeatFrom("monthly"), .monthly)
        XCTAssertEqual(AIService.repeatFrom(""), .none)
        XCTAssertEqual(AIService.repeatFrom("bogus"), .none)
        XCTAssertEqual(AIService.categoryFrom("club", title: "背单词"), .club)
        XCTAssertEqual(AIService.categoryFrom("unknown", title: "背单词"), .study)
        XCTAssertEqual(AIService.categoryFrom("unknown", title: "随便写写"), .other)
    }

    func testEndpointBuilder() {
        XCTAssertEqual(AIService.endpoint("https://api.deepseek.com")?.absoluteString, "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(AIService.endpoint("https://api.deepseek.com/")?.absoluteString, "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(AIService.endpoint("https://api.openai.com/v1")?.absoluteString, "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(AIService.endpoint("https://x.com/v1/chat/completions")?.absoluteString, "https://x.com/v1/chat/completions")
        XCTAssertNil(AIService.endpoint("   "))
    }
}
