import XCTest
@testable import Plan

final class AlarmTests: XCTestCase {

    private func event(start: String, end: String = "", allDay: Bool, alarm: Int? = nil) -> PlanItem {
        var it = PlanItem()
        it.type = .event
        it.title = "测试日程"
        it.date = "2026-12-22"
        it.start = start
        it.end = end
        it.allDay = allDay
        it.eventAlarmMinutes = alarm
        return it
    }

    func testTimedEventDefaultAlarm() {
        let plan = EventAlarmPlanner.plan(for: event(start: "09:00", end: "10:00", allDay: false))
        XCTAssertEqual(plan?.relativeOffset, -15 * 60)
        XCTAssertNil(plan?.absoluteDate)
    }

    func testTimedEventCustomAlarms() {
        XCTAssertEqual(EventAlarmPlanner.plan(for: event(start: "09:00", allDay: false, alarm: 0))?.relativeOffset, 0)
        XCTAssertEqual(EventAlarmPlanner.plan(for: event(start: "09:00", allDay: false, alarm: 5))?.relativeOffset, -300)
        XCTAssertEqual(EventAlarmPlanner.plan(for: event(start: "09:00", allDay: false, alarm: 60))?.relativeOffset, -3600)
        XCTAssertEqual(EventAlarmPlanner.plan(for: event(start: "09:00", allDay: false, alarm: 1440))?.relativeOffset, -86400)
        XCTAssertNil(EventAlarmPlanner.plan(for: event(start: "09:00", allDay: false, alarm: -1)))
    }

    func testAllDayEventAlarms() {
        let cal = DateUtil.cal
        // 默认：当天 09:00
        let p = EventAlarmPlanner.plan(for: event(start: "", allDay: true))
        XCTAssertNil(p?.relativeOffset)
        var c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: p?.absoluteDate ?? Date())
        XCTAssertEqual(c.year, 2026)
        XCTAssertEqual(c.month, 12)
        XCTAssertEqual(c.day, 22)
        XCTAssertEqual(c.hour, 9)
        XCTAssertEqual(c.minute, 0)

        // -2：当天 09:00
        let p2 = EventAlarmPlanner.plan(for: event(start: "", allDay: true, alarm: -2))
        c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: p2?.absoluteDate ?? Date())
        XCTAssertEqual(c.day, 22)
        XCTAssertEqual(c.hour, 9)

        // -3：前一天 20:00
        let p3 = EventAlarmPlanner.plan(for: event(start: "", allDay: true, alarm: -3))
        c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: p3?.absoluteDate ?? Date())
        XCTAssertEqual(c.month, 12)
        XCTAssertEqual(c.day, 21)
        XCTAssertEqual(c.hour, 20)
        XCTAssertEqual(c.minute, 0)

        // 不提醒
        XCTAssertNil(EventAlarmPlanner.plan(for: event(start: "", allDay: true, alarm: -1)))
    }

    func testTodoAndMissingDateHaveNoEventAlarm() {
        var todo = PlanItem()
        todo.type = .todo
        todo.start = "09:00"
        XCTAssertNil(EventAlarmPlanner.plan(for: todo))

        var noDate = PlanItem()
        noDate.type = .event
        noDate.title = "无日期"
        noDate.date = ""
        noDate.allDay = true
        XCTAssertNil(EventAlarmPlanner.plan(for: noDate))
    }

    func testPlanItemAlarmFieldBackwardCompatible() throws {
        var it = PlanItem()
        it.type = .event
        it.title = "高数课"
        it.date = "2026-12-22"
        it.start = "09:00"
        it.end = "10:00"
        it.allDay = false
        let data = try JSONEncoder().encode(it)
        let json = String(data: data, encoding: .utf8) ?? ""
        // nil 时不写进 JSON（老数据结构兼容）；解码回来仍是 nil（= 默认提醒）
        XCTAssertFalse(json.contains("eventAlarmMinutes"))
        let back = try JSONDecoder().decode(PlanItem.self, from: data)
        XCTAssertNil(back.eventAlarmMinutes)

        it.eventAlarmMinutes = 30
        let back2 = try JSONDecoder().decode(PlanItem.self, from: try JSONEncoder().encode(it))
        XCTAssertEqual(back2.eventAlarmMinutes, 30)
    }

    func testSettingsAlarmMigratedCompat() throws {
        let old = try JSONDecoder().decode(Settings.self, from: Data("{\"autoWriteNative\":true}".utf8))
        XCTAssertFalse(old.eventAlarmMigrated)
        var s = Settings()
        s.eventAlarmMigrated = true
        let back = try JSONDecoder().decode(Settings.self, from: try JSONEncoder().encode(s))
        XCTAssertTrue(back.eventAlarmMigrated)
    }
}
