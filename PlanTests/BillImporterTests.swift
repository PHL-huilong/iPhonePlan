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

    func testXLSXBillImport() throws {
        let b64 = """
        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
        """
        let data = try XCTUnwrap(Data(base64Encoded: b64, options: .ignoreUnknownCharacters))
        XCTAssertTrue(XLSXReader.isZip(data))
        let res = BillImporter.parse(data: data, today: "2026-12-22")
        XCTAssertEqual(res.scannedRows, 4)
        XCTAssertEqual(res.drafts.count, 2)
        XCTAssertEqual(res.drafts[0].date, "2026-12-21")
        XCTAssertEqual(res.drafts[0].amount, 15.5, accuracy: 0.001)
        XCTAssertEqual(res.drafts[0].note, "午饭")
        XCTAssertEqual(res.drafts[0].category, .food)
        XCTAssertEqual(res.drafts[0].ref, "bill:4200001234567890")
        XCTAssertEqual(res.drafts[1].amount, 23.5, accuracy: 0.001)
        XCTAssertEqual(res.drafts[1].category, .transport)
    }

    func testZipThatIsNotXLSXReturnsNothing() {
        // 随便一个非 xlsx 的 PK 开头数据不应崩溃
        let bogus = Data([0x50, 0x4B, 0x03, 0x04, 0x00, 0x01, 0x02])
        let res = BillImporter.parse(data: bogus, today: "2026-12-22")
        XCTAssertEqual(res.scannedRows, 0)
        XCTAssertTrue(res.drafts.isEmpty)
    }

    func testExcelSerialToDateString() {
        XCTAssertEqual(XLSXReader.excelSerialToString(46375.792905092596), "2026-12-19 19:01:47")
        XCTAssertEqual(XLSXReader.excelSerialToString(46357.93837962963), "2026-12-01 22:31:16")
        XCTAssertEqual(XLSXReader.excelSerialToString(0), "")
        XCTAssertEqual(XLSXReader.excelSerialToString(-5), "")
    }

    func testDateFormatDetection() {
        XCTAssertTrue(XLSXReader.isDateFormat(numFmtId: 14, code: nil))
        XCTAssertTrue(XLSXReader.isDateFormat(numFmtId: 164, code: "yyyy-mm-dd hh:mm:ss"))
        XCTAssertTrue(XLSXReader.isDateFormat(numFmtId: 165, code: "m/d/yy h:mm"))
        XCTAssertFalse(XLSXReader.isDateFormat(numFmtId: 165, code: "¥#,##0.00"))
        XCTAssertFalse(XLSXReader.isDateFormat(numFmtId: 0, code: nil))
    }

    func testWeChatStyleXLSXWithSerialDates() throws {
        let b64 = """
        UEsDBBQAAAAIALENll0Sckq7lQAAAMEAAAAPAAAAeGwvd29ya2Jvb2sueG1sNY5LDsIwDESvEnlPXVgghJJ0h8QaOEBoTFu1cao4
        4nN7UkRXM56x9aybd5jUk5IMkQ1sqxoUcRv9wJ2B2/W0OYCS7Ni7KTIZ+JBAY/UrpvEe46jKOYuBPuf5iChtT8FJFWfi0jxiCi6X
        MXUocyLnpSfKYcJdXe8xuIHB6l8mf1XsQsFcFr8t6EXPvnwGaDWuq7jy7RdQSwMEFAAAAAgAsQ2WXT8vUwgjAQAAjQIAAA0AAAB4
        bC9zdHlsZXMueG1srZLRTsMgFIZfhbBbN3DZFrO0XYzJEm+8cSbesnK6NuEcGmDaPZAv4pNJ167q5oUmcsN/gP87P4Rk1aBhL+B8
        ZSnl1xPJGVBudUW7lD9t1uMbznxQpJWxBCk/gOerLPHhYOCxBAgsAsinvAyhXgrh8xJQ+YmtgeJOYR2qEEu3E752oLRvTWjEVMqF
        QFURzxLa4xqDZ7ndU0j5dFhi3XSvY7TFjLMOd2d1mySOMeJYa1aWS8Sl91z8aJx/N76/ja5GIzmRsj0v+uZZkoMxz8WQYhZTNMUX
        kGwxNMjKmF5urdPg+qIpOiHO3H3+X/uZqmtzeNjjFtz6mD4yLqh/y9Qxb021IwQ6ArNEnUr26lS9gebUSDTFxR3m/3MH0b91VJ8/
        KfsAUEsDBBQAAAAIALENll1dnrjS8wIAAPcGAAAUAAAAeGwvc2hhcmVkU3RyaW5ncy54bWyVlU1T2kAYx79KJid60OzmhQQG8NCZ
        XttDe+p4YDRVZiRYEjvtzZeC+ILaAspYsZXxhU5VtCIIKH6Z7CY59St0A2htEjqV4QD7/+0+/+fJfyehkffxKeqdnFRjCSVMw2FA
        U7IylhiPKRNh+tXLZ0MSTalaVBmPTiUUOUx/kFV6JBJSVY0iOxU1TE9q2nSQYdSxSTkeVYcT07JClDeJZDyqkb/JCUadTsrRcXVS
        lrX4FMMC4Gfi0ZhCU2OJGUUL07yfpmaU2NsZ+en9AikRi4S0COqc6rd7OF/V20WzdoiyBVxcM9rpEKNFQozN/MUVL42js1/X26/x
        5YpZLYw6MfOygY5W8Fbd2qrZGAtY/xBkhwCkAAh2v6OU0c7gk7IbYlkKwCDkgrzgOhhVr9Fiyzhvo90Vew9KVayFSs/xAPiRBVLn
        vHGcN0/P0E3BKeJ8HaUOyFGQIBQHhgFAqQU3VSVlCcX1KcGL0q9O8OyR3trHxRxhgc0OOLAH9frw1noD8dZQtYk3m64+C2mUm/No
        kCH2ncvW4ierXPIRa088miWRIQXQ9bqrxk0OLWWN5TqedVXqe8sW0HrDwxvONAZo+4v4ouJysfRDb60a7Zrxbc62c9xxJXJ71c5K
        qWwdpn1oI2POH6DWlkc7dbLZbqdbJ3h/ak/wftQuj+kd/WrbytXNvVU0XzFzH1F2zydBkXfVQ42f5s0xya9TEDgIAQAs7w8AINnJ
        hSwMsCzHS6wEAqKTt2EIRA7AOxYAXmAlyEExACHv5BnXgJYv0O2C3rlFme9kMoP8CECEf2qwnMD5ARcQuf/xI5AFyJPfUHD5954C
        Lq3h+UPKZ6xt6s2Sa3q9Tf1HZe1vmLUmXj6w8rPeF9cV6y916/O5xyNBJ0WCe8t2Y0Cwu+s3JoGHH/hInvUOP65nSDPucXTw7g5J
        HAnWvzTztExuz4CrmtlAy1+dGi903fiJx55LURS5bvZ44GSfv7hjoCgATiSBkKDA8eLDlDHk1RX5DVBLAwQUAAAACACxDZZd6gpi
        pRQCAAAdCgAAGAAAAHhsL3dvcmtzaGVldHMvc2hlZXQxLnhtbI2W246bMBCGXwVxXzA+YVfAqu12t4fb9gFQQjdRA0QYZdu3r5tI
        jj0zVL1AMvwfxsxnG5qHX+MpuwyLO85Tm1cFy7Nh2s374/TS5t+/Pb0xeebWftr3p3ka2vz34PKHrnmdl5/uMAxr5u+fXJsf1vX8
        tizd7jCMvSvm8zD55Me8jP3qT5eX0p2Xod9fbxpPJWdMl2N/nPKuuV577Ne+a5b5NVv8OPzV3d/GuyrP1jZ3/vzSsaa8dE2584fn
        AswDzCO4omERYBHBnIZlgGUECxpWAVYRLGlYB1hHsKLhOsB1BGsaNgE2EVzTsA2wjWBDw1VkJdZiA34N3ydhxdL0Q5pWafqYpjxN
        P6apSNOnNJVp+pymKk0/palO089pWqfplzQ1afo1Te1Gae9z2Dczd1sBfvZoUauittwyxSxXVsNa3+h44nNUcYJBdScYVH2CQQ5u
        jNhwQPQgoQmCUdAHwWhohWBq6IZgtib/fePwTWTIWF5xqzkWJP5DEMFYKIhgkCCCQYLEPwURPSBBBIMEYUYwKIhgKiiIeNaWoPtm
        7ZupIFkYc7NDCJJ4GBwKIhgBBRGMhIIIRkFBMhIEi/ZM9aChIIKpoSCCMVAQwVgoCDObgu4fSN+EgmqmmZamkoZDQQo9QqIVRDBo
        iyMYtIIwg1eQigTxQkFDuAtsiBiKgIYIRkJDBKOgIeKVoKEy+gMrw69d9wdQSwECFAAUAAAACACxDZZdEnJKu5UAAADBAAAADwAA
        AAAAAAAAAAAAgAEAAAAAeGwvd29ya2Jvb2sueG1sUEsBAhQAFAAAAAgAsQ2WXT8vUwgjAQAAjQIAAA0AAAAAAAAAAAAAAIABwgAA
        AHhsL3N0eWxlcy54bWxQSwECFAAUAAAACACxDZZdXZ640vMCAAD3BgAAFAAAAAAAAAAAAAAAgAEQAgAAeGwvc2hhcmVkU3RyaW5n
        cy54bWxQSwECFAAUAAAACACxDZZd6gpipRQCAAAdCgAAGAAAAAAAAAAAAAAAgAE1BQAAeGwvd29ya3NoZWV0cy9zaGVldDEueG1s
        UEsFBgAAAAAEAAQAAAEAAH8HAAAAAA==
        """
        let data = try XCTUnwrap(Data(base64Encoded: b64, options: .ignoreUnknownCharacters))
        let res = BillImporter.parse(data: data, today: "2026-12-22")
        XCTAssertEqual(res.scannedRows, 4)
        XCTAssertEqual(res.drafts.count, 3)
        XCTAssertEqual(res.skippedRows, 1)

        XCTAssertEqual(res.drafts[0].date, "2026-12-19")
        XCTAssertEqual(res.drafts[0].amount, 14.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[0].note, "蚌全面馆(合肥店)") // 商品是「收款方备注:…」时用交易对方
        XCTAssertEqual(res.drafts[0].category, .food)
        XCTAssertEqual(res.drafts[0].ref, "bill:53110002469008202612192234828097")

        XCTAssertEqual(res.drafts[1].date, "2026-12-19")
        XCTAssertEqual(res.drafts[1].amount, 14.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[1].note, "芳心便利店")

        XCTAssertEqual(res.drafts[2].date, "2026-12-18")
        XCTAssertEqual(res.drafts[2].amount, 2.5, accuracy: 0.001)
        XCTAssertEqual(res.drafts[2].note, "松果出行订单")
        XCTAssertEqual(res.drafts[2].category, .transport)
    }

    func testAlipayNewFormatWithTabsAndTrailingComma() {
        let csv = """
        ------------------------------------------------------------------------------------
        导出信息：
        共5笔记录
        ------------------------支付宝支付科技有限公司  电子客户回单------------------------
        交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号,商家订单号,备注,
        2026-12-22 00:44:06,生活服务,U净,wux***@midea.com.cn,U净自助,支出,0.00,红包,交易成功,2026122223001445201423318129\t,90882026122200440650235\t,,
        2026-12-21 22:16:18,教育培训,杭州深度求索,dee***@deepseek.com,DeepSeek-API服务,支出,10.00,农业银行储蓄卡(8174),交易成功,2026122123001445201424819199\t,alipaywapb37\t,,
        2026-12-21 09:43:05,日用百货,禧德商贸,/,智能货柜消费_农夫山泉,支出,1.80,余额,交易关闭,202612211000,ab1,,
        2026-12-20 09:43:05,日用百货,某超市,/,日用品,支出,5.00,余额,交易关闭,202612201000,ab2,,
        2026-12-19 09:43:05,转账,张三,/,转账,收入,20.00,余额,交易成功,202612191000,ab3,,
        """
        let res = BillImporter.parse(text: csv, today: "2026-12-22")
        XCTAssertEqual(res.scannedRows, 5)
        XCTAssertEqual(res.drafts.count, 1)
        XCTAssertEqual(res.drafts[0].date, "2026-12-21")
        XCTAssertEqual(res.drafts[0].amount, 10.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[0].note, "DeepSeek-API服务")
        XCTAssertEqual(res.drafts[0].ref, "bill:2026122123001445201424819199") // 订单号后面的 \t 被去掉
    }
}
