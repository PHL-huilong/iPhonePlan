import XCTest
@testable import Plan

final class ExpenseTests: XCTestCase {

    // 2026-12-21 是周一（方便测“本周”）
    private let today = "2026-12-21"

    func testCategoryFromStrings() {
        XCTAssertEqual(ExpenseCategory.from("food"), .food)
        XCTAssertEqual(ExpenseCategory.from("餐饮"), .food)
        XCTAssertEqual(ExpenseCategory.from("TRANSPORT"), .transport)
        XCTAssertEqual(ExpenseCategory.from("购物"), .shopping)
        XCTAssertEqual(ExpenseCategory.from("study"), .study)
        XCTAssertEqual(ExpenseCategory.from("fun"), .fun)
        XCTAssertEqual(ExpenseCategory.from("life"), .life)
        XCTAssertEqual(ExpenseCategory.from("unknown"), .other)
        XCTAssertEqual(ExpenseCategory.from(nil), .other)
    }

    func testInferCategoryKeywords() {
        XCTAssertEqual(ExpenseAI.inferExpenseCategory("午饭"), .food)
        XCTAssertEqual(ExpenseAI.inferExpenseCategory("奶茶"), .food)
        XCTAssertEqual(ExpenseAI.inferExpenseCategory("打车回学校"), .transport)
        XCTAssertEqual(ExpenseAI.inferExpenseCategory("买书"), .study)
        XCTAssertEqual(ExpenseAI.inferExpenseCategory("看电影"), .fun)
        XCTAssertEqual(ExpenseAI.inferExpenseCategory("交话费"), .life)
        XCTAssertEqual(ExpenseAI.inferExpenseCategory("买衣服"), .shopping)
        XCTAssertEqual(ExpenseAI.inferExpenseCategory("随便花"), .other)
    }

    func testDateRangeHelpers() {
        // 2026-12-21 周一
        XCTAssertEqual(DateUtil.weekdayIndex("2026-12-21"), 1)
        XCTAssertEqual(ExpenseStats.weekStart("2026-12-21"), "2026-12-21")
        XCTAssertEqual(ExpenseStats.weekStart("2026-12-27"), "2026-12-21") // 周日仍属本周
        XCTAssertEqual(ExpenseStats.monthStart("2026-12-21"), "2026-12-01")
        XCTAssertEqual(ExpenseStats.monthEnd("2026-12-21"), "2026-12-31")
        XCTAssertEqual(ExpenseStats.monthEnd("2024-02-10"), "2024-02-29")
        XCTAssertEqual(ExpenseStats.prevMonthStart("2026-12-21"), "2026-11-01")
        XCTAssertEqual(ExpenseStats.prevMonthStart("2026-01-05"), "2025-12-01")
        XCTAssertEqual(ExpenseStats.dateRange(from: "2026-12-30", to: "2027-01-02"),
                       ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02"])
        XCTAssertEqual(ExpenseStats.dayOfMonth("2026-12-21"), 21)
    }

    func testStatsTotalsAndChanges() {
        let list = [
            ExpenseRecord(date: "2026-12-20", amount: 20, category: .food, note: "奶茶"),
            ExpenseRecord(date: "2026-12-21", amount: 15.5, category: .food, note: "午饭"),
            ExpenseRecord(date: "2026-12-21", amount: 23.5, category: .transport, note: "打车"),
            ExpenseRecord(date: "2026-12-15", amount: 40, category: .study, note: "买书"),
            ExpenseRecord(date: "2026-11-21", amount: 10, category: .food, note: "上月同期"),
            ExpenseRecord(date: "2026-11-10", amount: 30, category: .life, note: "上月"),
        ]
        XCTAssertEqual(ExpenseStats.total(list, from: "2026-12-21", to: "2026-12-21"), 39.0, accuracy: 0.001)
        XCTAssertEqual(ExpenseStats.total(list, from: "2026-12-21", to: "2026-12-27"), 39.0, accuracy: 0.001)
        XCTAssertEqual(ExpenseStats.count(list, from: "2026-12-21", to: "2026-12-27"), 2)
        // 上周（12-14 ~ 12-20）：20 + 40
        XCTAssertEqual(ExpenseStats.total(list, from: "2026-12-14", to: "2026-12-20"), 60.0, accuracy: 0.001)

        let days = ExpenseStats.dayTotals(list, dates: ["2026-12-20", "2026-12-21", "2026-12-22"])
        XCTAssertEqual(days.count, 3)
        XCTAssertEqual(days[0].amount, 20.0, accuracy: 0.001)
        XCTAssertEqual(days[1].amount, 39.0, accuracy: 0.001)
        XCTAssertEqual(days[1].count, 2)
        XCTAssertEqual(days[2].amount, 0.0, accuracy: 0.001)

        let cats = ExpenseStats.categoryTotals(list, from: "2026-12-21", to: "2026-12-27")
        XCTAssertEqual(cats.first?.category, .transport) // 23.5 > 15.5
        XCTAssertEqual(cats.count, 2)

        XCTAssertEqual(ExpenseStats.changeText(current: 39, previous: 60), "↓35%")
        XCTAssertEqual(ExpenseStats.changeText(current: 120, previous: 60), "↑100%")
        XCTAssertEqual(ExpenseStats.changeText(current: 60, previous: 60), "持平")
        XCTAssertEqual(ExpenseStats.changeText(current: 10, previous: 0), "新增")
        XCTAssertEqual(ExpenseStats.changeText(current: 0, previous: 0), "—")
        XCTAssertNil(ExpenseStats.changePercent(current: 10, previous: 0))
    }

    func testMoneyFormatting() {
        XCTAssertEqual(ExpenseStats.money(15), "¥15")
        XCTAssertEqual(ExpenseStats.money(15.5), "¥15.5")
        XCTAssertEqual(ExpenseStats.money(1234.56), "¥1,234.56")
        XCTAssertEqual(ExpenseStats.money(0), "¥0")
        XCTAssertEqual(ExpenseStats.plainNumber(15), "15")
        XCTAssertEqual(ExpenseStats.plainNumber(15.5), "15.5")
        XCTAssertEqual(ExpenseStats.plainNumber(15.00), "15")
        XCTAssertEqual(ExpenseStats.plainNumber(0.10), "0.1")
    }

    func testLocalParseSimple() {
        let drafts = ExpenseAI.localParseExpenses("午饭 15", today: today)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts.first?.amount ?? 0, 15, accuracy: 0.001)
        XCTAssertEqual(drafts.first?.category, .food)
        XCTAssertEqual(drafts.first?.date, today)
        XCTAssertEqual(drafts.first?.note, "午饭")
    }

    func testLocalParseYesterdayAndMultiple() {
        let drafts = ExpenseAI.localParseExpenses("昨天打车 23.5", today: today)
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts.first?.amount ?? 0, 23.5, accuracy: 0.001)
        XCTAssertEqual(drafts.first?.category, .transport)
        XCTAssertEqual(drafts.first?.date, "2026-12-20")
        XCTAssertEqual(drafts.first?.note, "打车")

        let multi = ExpenseAI.localParseExpenses("买书 45，奶茶 12", today: today)
        XCTAssertEqual(multi.count, 2)
        XCTAssertEqual(multi.map { $0.amount }, [45, 12])
        XCTAssertEqual(multi[0].category, .study)
        XCTAssertEqual(multi[1].category, .food)
    }

    func testLocalParseAmountFirstAndSuffixWords() {
        let d1 = ExpenseAI.localParseExpenses("15 午饭", today: today)
        XCTAssertEqual(d1.count, 1)
        XCTAssertEqual(d1.first?.amount ?? 0, 15, accuracy: 0.001)
        XCTAssertEqual(d1.first?.note, "午饭")

        let d2 = ExpenseAI.localParseExpenses("今天午饭花了15元", today: today)
        XCTAssertEqual(d2.count, 1)
        XCTAssertEqual(d2.first?.amount ?? 0, 15, accuracy: 0.001)
        XCTAssertEqual(d2.first?.note, "午饭")

        // 数量词不算金额
        let d3 = ExpenseAI.localParseExpenses("买了3个苹果 15元", today: today)
        XCTAssertEqual(d3.count, 1)
        XCTAssertEqual(d3.first?.amount ?? 0, 15, accuracy: 0.001)
    }

    func testLocalParseExplicitDateNotTreatedAsAmount() {
        let d = ExpenseAI.localParseExpenses("12月25日 买礼物 45", today: today)
        XCTAssertEqual(d.count, 1)
        XCTAssertEqual(d.first?.amount ?? 0, 45, accuracy: 0.001)
        XCTAssertEqual(d.first?.date, "2026-12-25")
        XCTAssertEqual(d.first?.category, .shopping)
    }

    func testLocalParseNoAmount() {
        XCTAssertTrue(ExpenseAI.localParseExpenses("今天天气真好", today: today).isEmpty)
        XCTAssertTrue(ExpenseAI.localParseExpenses("", today: today).isEmpty)
    }

    func testAIPayloadDecodingAndNormalize() {
        let json = """
        {"reply":"记好啦","records":[
          {"amount":15.5,"category":"food","note":"午饭","date":"2026-12-21"},
          {"amount":"23.5","category":"交通","title":"打车","date":""},
          {"amount":0,"category":"food","note":"无效金额"},
          {"amount":45,"category":"","note":"买书","date":"2026/12/25"},
          {"amount":12,"category":"shopping","note":"奶茶","date":"昨天"}
        ]}
        """
        guard let parsed = ExpenseAI.parseReply(json, today: today) else {
            XCTFail("parse failed")
            return
        }
        XCTAssertEqual(parsed.reply, "记好啦")
        XCTAssertEqual(parsed.drafts.count, 4) // amount=0 被丢掉
        XCTAssertEqual(parsed.drafts[0].amount, 15.5, accuracy: 0.001)
        XCTAssertEqual(parsed.drafts[0].category, .food)
        XCTAssertEqual(parsed.drafts[0].date, "2026-12-21")
        XCTAssertEqual(parsed.drafts[1].amount, 23.5, accuracy: 0.001)
        XCTAssertEqual(parsed.drafts[1].category, .transport)
        XCTAssertEqual(parsed.drafts[1].note, "打车")
        XCTAssertEqual(parsed.drafts[1].date, today)
        XCTAssertEqual(parsed.drafts[2].category, .study) // 分类为空 → 按备注推断
        XCTAssertEqual(parsed.drafts[2].date, "2026-12-25")
        XCTAssertEqual(parsed.drafts[3].date, "2026-12-20")
        XCTAssertNil(ExpenseAI.parseReply("完全不是 JSON", today: today))
    }

    func testAnalysisContextContainsPeriods() {
        let list = [
            ExpenseRecord(date: "2026-12-21", amount: 15, category: .food, note: "午饭"),
            ExpenseRecord(date: "2026-12-20", amount: 20, category: .food, note: "奶茶"),
            ExpenseRecord(date: "2026-12-10", amount: 40, category: .study, note: "买书"),
            ExpenseRecord(date: "2026-11-15", amount: 30, category: .life, note: "话费"),
        ]
        let ctx = ExpenseAI.analysisContext(expenses: list, today: today)
        XCTAssertTrue(ctx.contains("今天：2026-12-21"))
        XCTAssertTrue(ctx.contains("本周"))
        XCTAssertTrue(ctx.contains("上周同期"))
        XCTAssertTrue(ctx.contains("本月"))
        XCTAssertTrue(ctx.contains("上月"))
        XCTAssertTrue(ctx.contains("最近 30 天每日趋势"))
        XCTAssertTrue(ctx.contains("分类"))
        XCTAssertTrue(ctx.contains("午饭"))
    }

    func testExpenseRecordCodableRoundtrip() throws {
        let r = ExpenseRecord(date: "2026-12-21", amount: 15.5, category: .food, note: "午饭")
        let data = try JSONEncoder().encode([r])
        let back = try JSONDecoder().decode([ExpenseRecord].self, from: data)
        XCTAssertEqual(back, [r])
    }
}
