import XCTest
@testable import Plan

final class OverlapTests: XCTestCase {

    func testParseOverlapPairs() {
        let content = """
        {"pairs":[{"n":0,"e":3},{"n":1,"e":99},{"n":2}]}
        """
        let pairs = ExpenseAI.parseOverlapPairs(content, newCount: 5, existingCount: 10)
        XCTAssertEqual(pairs?.count, 1)
        XCTAssertEqual(pairs?.first?.n, 0)
        XCTAssertEqual(pairs?.first?.e, 3)

        XCTAssertEqual(ExpenseAI.parseOverlapPairs("{\"pairs\":[]}", newCount: 5, existingCount: 10)?.count, 0)
        XCTAssertNil(ExpenseAI.parseOverlapPairs("这根本不是 JSON", newCount: 5, existingCount: 10))
    }

    func testParseOverlapPairsRejectsOutOfRange() {
        let content = "{\"pairs\":[{\"n\":-1,\"e\":0},{\"n\":5,\"e\":0},{\"n\":0,\"e\":-2}]}"
        let pairs = ExpenseAI.parseOverlapPairs(content, newCount: 5, existingCount: 3)
        XCTAssertEqual(pairs?.count, 0)
    }

    func testFilterOverlapPairs() {
        let new = [
            ExpenseDraft(date: "2026-12-19", amount: 14, category: .other, note: "刘丙万"),
            ExpenseDraft(date: "2026-12-20", amount: 10, category: .food, note: "午饭"),
            ExpenseDraft(date: "2026-12-19", amount: 14, category: .other, note: "徐鹏飞"),
        ]
        let existing = [
            ExpenseRecord(date: "2026-12-19", amount: 14, category: .food, note: "蚌全面馆"),
            ExpenseRecord(date: "2026-12-19", amount: 14, category: .food, note: "芳心便利店"),
            ExpenseRecord(date: "2026-12-21", amount: 10, category: .food, note: "其他消费"),
        ]
        let raw: [(n: Int, e: Int)] = [(0, 0), (2, 1), (1, 2), (1, 0), (0, 1), (0, 5)]
        let filtered = ExpenseAI.filterOverlapPairs(raw, newDrafts: new, existing: existing)
        // (1,2)/(1,0) 日期或金额不符；(0,5) 越界；n=0 只保留第一次
        XCTAssertEqual(filtered.map { $0.n }, [0, 2])
        XCTAssertEqual(filtered.map { $0.e }, [0, 1])
    }

    func testOverlapUserTextFormat() {
        let text = ExpenseAI.overlapUserText(
            new: [(index: 0, date: "2026-12-19", amount: 14, note: "刘丙万")],
            existing: [(index: 3, date: "2026-12-19", amount: 14, note: "蚌全面馆")]
        )
        XCTAssertTrue(text.contains("E3|2026-12-19|¥14|蚌全面馆"))
        XCTAssertTrue(text.contains("N0|2026-12-19|¥14|刘丙万"))
        XCTAssertTrue(text.contains("\"pairs\""))
        XCTAssertTrue(ExpenseAI.overlapSystemPrompt.contains("宁可少配"))
    }

    func testParseCategorizeReply() {
        let content = """
        {"cats":[{"i":0,"category":"food"},{"i":1,"category":"transport"},{"i":2,"category":"unknown-x"},{"i":9,"category":"fun"}]}
        """
        let map = ExpenseAI.parseCategorizeReply(content, count: 3)
        XCTAssertEqual(map?[0], .food)
        XCTAssertEqual(map?[1], .transport)
        XCTAssertEqual(map?[2], .other)
        XCTAssertNil(map?[9])
        XCTAssertNil(ExpenseAI.parseCategorizeReply("不是 JSON", count: 3))
        XCTAssertNil(ExpenseAI.parseCategorizeReply("{\"cats\":[]}", count: 3))
    }
}
