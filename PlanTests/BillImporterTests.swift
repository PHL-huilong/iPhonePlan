import XCTest
import CoreFoundation
@testable import Plan

final class BillImporterTests: XCTestCase {

    private let wechatCSV = """
    微信支付账单明细,,,,,,,,,,
    微信昵称：[测试],,,,,,,,,,
    起始时间：[2026-12-01 00:00:00] 终止时间：[2026-12-31 00:00:00],,,,,,,,,,
    导出类型：[全部],,,,,,,,,,
    ,,,,,,,,,,
    ----------------------微信支付账单明细列表--------------------,,,,,,,,,,
    交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
    `2026-12-21 12:30:00,商户消费,某某餐厅,"午饭,加蛋",支出,¥15.50,零钱,支付成功,4200001234567890,10001,/
    2026-12-21 09:00:00,商户消费,老板,红包,收入,¥100.00,零钱,已存入零钱,4200001234567891,10002,/
    2026-12-20 18:00:00,商户消费,滴滴出行,打车,支出,¥23.50,零钱,支付成功,4200001234567892,10003,/
    2026-12-19 12:00:00,商户消费,某商城,买衣服,支出,¥99.00,零钱,已全额退款,4200001234567893,10004,/
    2026-12-18 10:00:00,转账,张三,/,/,¥50.00,零钱,已收钱,4200001234567894,10005,/
    """

    private let alipayCSV = """
    支付宝交易记录明细查询
    账号:[test@example.com]
    起始日期:[2026-12-01 00:00:00]    终止日期:[2026-12-31 00:00:00]
    ---------------------------------交易记录明细列表------------------------------------
    交易号,商家订单号,交易创建时间,付款时间,最近修改时间,交易来源地,类型,交易对方,商品名称,金额（元）,收/支,交易状态,服务费（元）,成功退款（元）,备注,资金状态,
    2026122112001,SH001,2026-12-21 12:00:00,2026-12-21 12:00:05,2026-12-21 12:00:05,其他,即时到账交易,某某超市,日用品,45.00,支出,交易成功,0.00,0.00,,已支出,
    2026122112002,SH002,2026-12-21 08:00:00,2026-12-21 08:00:05,2026-12-21 08:00:05,其他,即时到账交易,张三,转账,200.00,收入,交易成功,0.00,0.00,,已收入,
    2026122012003,SH003,2026-12-20 20:00:00,2026-12-20 20:00:05,2026-12-20 20:00:05,其他,即时到账交易,某书店,教材,88.00,支出,交易成功,0.00,0.00,,已支出,
    2026121912004,SH004,2026-12-19 20:00:00,2026-12-19 20:00:05,2026-12-19 20:00:05,其他,即时到账交易,某影院,电影票,60.00,支出,交易成功,0.00,30.00,,已支出,
    2026121812005,SH005,2026-12-18 20:00:00,2026-12-18 20:00:05,2026-12-18 20:00:05,其他,即时到账交易,某游戏,充值,68.00,支出,交易关闭,0.00,0.00,,未支出,
    2026121712006,SH006,2026-12-17 20:00:00,2026-12-17 20:00:05,2026-12-17 20:00:05,其他,即时到账交易,余额宝,转入,500.00,不计收支,交易成功,0.00,0.00,,资金转移,
    """

    func testParseCSVLineHandlesQuotesAndBacktick() {
        let cells = BillImporter.parseCSVLine("`2026-12-21 12:30:00,商户,\"午饭,加蛋\",支出,\"他说\"\"好\"\"\"")
        XCTAssertEqual(cells.count, 5)
        XCTAssertEqual(cells[0], "2026-12-21 12:30:00")
        XCTAssertEqual(cells[2], "午饭,加蛋")
        XCTAssertEqual(cells[4], "他说\"好\"")
    }

    func testWeChatBillImport() {
        let res = BillImporter.parse(text: wechatCSV, today: "2026-12-22")
        XCTAssertEqual(res.scannedRows, 5)
        XCTAssertEqual(res.drafts.count, 2)
        XCTAssertEqual(res.skippedRows, 3)

        XCTAssertEqual(res.drafts[0].date, "2026-12-21")
        XCTAssertEqual(res.drafts[0].amount, 15.5, accuracy: 0.001)
        XCTAssertEqual(res.drafts[0].note, "午饭,加蛋")
        XCTAssertEqual(res.drafts[0].category, .food)
        XCTAssertEqual(res.drafts[0].ref, "bill:4200001234567890")

        XCTAssertEqual(res.drafts[1].date, "2026-12-20")
        XCTAssertEqual(res.drafts[1].amount, 23.5, accuracy: 0.001)
        XCTAssertEqual(res.drafts[1].category, .transport)
        XCTAssertEqual(res.drafts[1].ref, "bill:4200001234567892")
    }

    func testAlipayBillImport() {
        let res = BillImporter.parse(text: alipayCSV, today: "2026-12-22")
        XCTAssertEqual(res.scannedRows, 6)
        XCTAssertEqual(res.drafts.count, 3)
        XCTAssertEqual(res.skippedRows, 3)

        XCTAssertEqual(res.drafts[0].date, "2026-12-21")
        XCTAssertEqual(res.drafts[0].amount, 45.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[0].category, .shopping)
        XCTAssertEqual(res.drafts[0].ref, "bill:2026122112001")

        XCTAssertEqual(res.drafts[1].amount, 88.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[1].category, .study)

        // 部分退款 30 → 实付 30
        XCTAssertEqual(res.drafts[2].amount, 30.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[2].category, .fun)
    }

    func testUnknownFileReturnsEmpty() {
        let res = BillImporter.parse(text: "随便一些文字\n没有账单表格", today: "2026-12-22")
        XCTAssertEqual(res.scannedRows, 0)
        XCTAssertTrue(res.drafts.isEmpty)
    }

    func testDecodeUTF8AndGB18030() {
        let s = "交易时间,交易对方,金额\n2026-12-21,午饭,15.00"
        XCTAssertEqual(BillImporter.decode(Data(s.utf8)), s)
        // 带 BOM 的 UTF-8
        var bom = Data([0xEF, 0xBB, 0xBF])
        bom.append(Data(s.utf8))
        XCTAssertEqual(BillImporter.decode(bom)?.contains("2026-12-21"), true)

        let cf = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        let nsEnc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
        if let gb = s.data(using: nsEnc) {
            XCTAssertEqual(BillImporter.decode(gb), s)
        } else {
            XCTFail("无法生成 GB18030 测试数据")
        }
    }

    func testExpenseRecordBackwardCompatibleWithoutRef() throws {
        let old = "{\"id\":\"x\",\"date\":\"2026-12-21\",\"amount\":12.5,\"category\":\"food\",\"note\":\"午饭\"}"
        let r = try JSONDecoder().decode(ExpenseRecord.self, from: Data(old.utf8))
        XCTAssertEqual(r.id, "x")
        XCTAssertEqual(r.amount, 12.5, accuracy: 0.001)
        XCTAssertEqual(r.category, .food)
        XCTAssertEqual(r.ref, "")
    }

    func testExpenseRecordRefRoundtrip() throws {
        let r = ExpenseRecord(date: "2026-12-21", amount: 15.5, category: .food, note: "午饭", ref: "bill:123456")
        let data = try JSONEncoder().encode([r])
        let back = try JSONDecoder().decode([ExpenseRecord].self, from: data)
        XCTAssertEqual(back.count, 1)
        XCTAssertEqual(back[0].ref, "bill:123456")
        XCTAssertEqual(back[0], r)
    }
}
