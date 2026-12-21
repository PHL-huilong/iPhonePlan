import XCTest
@testable import Plan

final class ParserTests: XCTestCase {

    /// 固定「现在」= 2026-12-21（周一）10:00
    private var now: Date {
        DateUtil.dateTime(date: "2026-12-21", time: "10:00") ?? Date()
    }

    private func parse(_ s: String, mode: ParseMode = .auto, cat: PlanCategory? = nil) -> ParsedDraft {
        QuickAddParser.parse(s, mode: mode, catOverride: cat, now: now)
    }

    // MARK: 基础

    func testTomorrowClass() {
        let d = parse("明天 8:00 高数课")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.date, "2026-12-22")
        XCTAssertEqual(d.start, "08:00")
        XCTAssertEqual(d.end, "09:00")
        XCTAssertEqual(d.title, "高数课")
        XCTAssertEqual(d.category, .study)
        XCTAssertFalse(d.allDay)
    }

    func testTimeRangeWithLocation() {
        let d = parse("周三 14:00-16:00 社团活动 @图书馆 #社团")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.date, "2026-12-23")
        XCTAssertEqual(d.start, "14:00")
        XCTAssertEqual(d.end, "16:00")
        XCTAssertEqual(d.location, "图书馆")
        XCTAssertEqual(d.category, .club)
        XCTAssertEqual(d.title, "社团活动")
    }

    func testNextMondayReport() {
        let d = parse("下周一 交实验报告")
        XCTAssertEqual(d.type, .todo)
        XCTAssertEqual(d.date, "2026-12-28")
        XCTAssertEqual(d.start, "")
        XCTAssertEqual(d.title, "交实验报告")
        XCTAssertEqual(d.category, .study)
    }

    func testFridayErrand() {
        let d = parse("周五 18:00 取快递")
        XCTAssertEqual(d.type, .todo)
        XCTAssertEqual(d.date, "2026-12-25")
        XCTAssertEqual(d.start, "18:00")
        XCTAssertEqual(d.title, "取快递")
        XCTAssertEqual(d.category, .life)
    }

    func testDayAfterTomorrowHomework() {
        let d = parse("后天 交作业")
        XCTAssertEqual(d.type, .todo)
        XCTAssertEqual(d.date, "2026-12-23")
        XCTAssertEqual(d.start, "")
        XCTAssertEqual(d.category, .study)
    }

    func testExamAllDay() {
        let d = parse("12月25日 期末考试")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.date, "2026-12-25")
        XCTAssertTrue(d.allDay)
        XCTAssertEqual(d.category, .study)
    }

    func testTonightMeeting() {
        let d = parse("今晚7点 社团开会")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.date, "2026-12-21")
        XCTAssertEqual(d.start, "19:00")
        XCTAssertEqual(d.end, "20:00")
        XCTAssertEqual(d.category, .club)
    }

    func testThreeDaysLater() {
        let d = parse("三天后 体检")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.date, "2026-12-24")
        XCTAssertTrue(d.allDay)
    }

    func testHalfPast() {
        let d = parse("8点半 开会")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.start, "08:30")
        XCTAssertEqual(d.end, "09:30")
    }

    func testDurationOnlyStaysTodo() {
        let d = parse("1小时 复习高数")
        XCTAssertEqual(d.type, .todo)
        XCTAssertEqual(d.date, "")
        XCTAssertEqual(d.durationMin, 60)
        XCTAssertEqual(d.title, "复习高数")
    }

    func testAfternoonRange() {
        let d = parse("下午3点到5点 社团活动")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.start, "15:00")
        XCTAssertEqual(d.end, "17:00")
    }

    func testImportantAndTag() {
        let d = parse("! 明天 9:00 交作业 #学习")
        XCTAssertTrue(d.important)
        XCTAssertEqual(d.category, .study)
        XCTAssertEqual(d.title, "交作业")
        XCTAssertEqual(d.start, "09:00")
        XCTAssertEqual(d.type, .todo)
    }

    func testSlashDate() {
        let d = parse("12/25 买礼物")
        XCTAssertEqual(d.date, "2026-12-25")
        XCTAssertEqual(d.type, .todo)
        XCTAssertEqual(d.category, .life)
    }

    func testFullDate() {
        let d = parse("2027-01-05 09:00 考试")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.date, "2027-01-05")
        XCTAssertEqual(d.start, "09:00")
        XCTAssertEqual(d.end, "10:00")
    }

    func testDayOnly() {
        let d = parse("25号 交房租")
        XCTAssertEqual(d.date, "2026-12-25")
        XCTAssertEqual(d.type, .todo)
    }

    func testSundayAndNextNextWeek() {
        XCTAssertEqual(parse("周日 8:00 高数课").date, "2026-12-27")
        let d = parse("下下周三 14:00 开会")
        XCTAssertEqual(d.date, "2027-01-06")
        XCTAssertEqual(d.start, "14:00")
    }

    func testNoDateIsAnytime() {
        let d = parse("交作业")
        XCTAssertEqual(d.type, .todo)
        XCTAssertEqual(d.date, "")
        XCTAssertEqual(d.title, "交作业")
    }

    // MARK: 重复

    func testDailyRepeat() {
        let d = parse("每天 7:30 背单词")
        XCTAssertEqual(d.repeatRule, .daily)
        XCTAssertEqual(d.start, "07:30")
        XCTAssertEqual(d.date, "2026-12-21")
        XCTAssertEqual(d.title, "背单词")
        XCTAssertEqual(d.type, .todo)
    }

    func testWeeklyRepeat() {
        let d = parse("每周三 14:00-16:00 社团活动")
        XCTAssertEqual(d.repeatRule, .weekly)
        XCTAssertEqual(d.date, "2026-12-23")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.start, "14:00")
        XCTAssertEqual(d.title, "社团活动")
    }

    func testMonthlyRepeat() {
        let d = parse("每月25号 交房租")
        XCTAssertEqual(d.repeatRule, .monthly)
        XCTAssertEqual(d.date, "2026-12-25")
        XCTAssertEqual(d.title, "交房租")
    }

    func testWeekdayRepeat() {
        let d = parse("工作日 8:00 早读")
        XCTAssertEqual(d.repeatRule, .weekday)
        XCTAssertEqual(d.start, "08:00")
        XCTAssertEqual(d.title, "早读")
    }

    // MARK: 模式 / 杂项

    func testModeOverrides() {
        let a = parse("明天 8:00 高数课", mode: .todo)
        XCTAssertEqual(a.type, .todo)
        XCTAssertEqual(a.start, "08:00")
        XCTAssertEqual(a.date, "2026-12-22")

        let b = parse("明天 交作业", mode: .event)
        XCTAssertEqual(b.type, .event)
        XCTAssertTrue(b.allDay)
        XCTAssertEqual(b.date, "2026-12-22")
    }

    func testMorningEveningAndBuildingNumber() {
        let a = parse("明早8点跑步")
        XCTAssertEqual(a.date, "2026-12-22")
        XCTAssertEqual(a.start, "08:00")
        XCTAssertEqual(a.type, .event)
        XCTAssertEqual(a.title, "跑步")

        let b = parse("晚上8点到10点 排练")
        XCTAssertEqual(b.start, "20:00")
        XCTAssertEqual(b.end, "22:00")
        XCTAssertEqual(b.type, .event)

        let c = parse("3号楼 取快递")
        XCTAssertEqual(c.date, "")
        XCTAssertTrue(c.title.contains("3号楼"))
    }

    func testFullWidthInput() {
        let d = parse("明天 8：00 高数课")
        XCTAssertEqual(d.type, .event)
        XCTAssertEqual(d.start, "08:00")
        XCTAssertEqual(d.title, "高数课")
    }

    func testCategoryOverride() {
        let d = parse("明天 8:00 高数课", catOverride: .life)
        XCTAssertEqual(d.category, .life)
    }

    // MARK: 重复规则计算

    func testOccursOnWeeklyEvent() {
        var item = PlanItem()
        item.type = .event
        item.date = "2026-12-23"
        item.repeatRule = .weekly
        XCTAssertTrue(occursOnEvent(item, "2026-12-23"))
        XCTAssertTrue(occursOnEvent(item, "2026-12-30"))
        XCTAssertFalse(occursOnEvent(item, "2026-12-24"))
        XCTAssertFalse(occursOnEvent(item, "2026-12-16"))
    }

    func testNextRepeatDate() {
        XCTAssertEqual(nextRepeatDate(.daily, anchor: "2026-12-21", after: "2026-12-21"), "2026-12-22")
        XCTAssertEqual(nextRepeatDate(.daily, anchor: "2026-12-18", after: "2026-12-21"), "2026-12-22")
        // 2026-12-25 周五 → 下一个工作日是周一 12-28
        XCTAssertEqual(nextRepeatDate(.weekday, anchor: "2026-12-25", after: "2026-12-25"), "2026-12-28")
        // 1 月 31 日 → 2 月 28 日（2027 非闰年）
        XCTAssertEqual(nextRepeatDate(.monthly, anchor: "2027-01-31", after: "2027-01-31"), "2027-02-28")
    }

    func testSummaryAndDateHelpers() {
        XCTAssertEqual(DateUtil.addDays("2026-12-31", 1), "2027-01-01")
        XCTAssertEqual(DateUtil.weekdayIndex("2026-12-21"), 1) // 周一
        XCTAssertEqual(DateUtil.addMinutes("08:00", 100), "09:40")
        XCTAssertEqual(DateUtil.fmtMinutes(19 * 60 + 30), "19:30")
        XCTAssertTrue(DateUtil.isValidDate("2026-12-21"))
        XCTAssertFalse(DateUtil.isValidDate("2026-02-30"))
    }
}
