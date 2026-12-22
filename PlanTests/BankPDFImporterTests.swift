import XCTest
@testable import Plan

final class BankPDFImporterTests: XCTestCase {

    // 按真实中国农业银行「账户活期交易明细清单」PDF 抽出来的文字结构（含折行、正数收入/利息行）
    private let bankText = """
    户名：测试
    账户：6228****8174
    币种：人民币
    汇钞标识：本币
    起止日期：20261201-20261222
    电子流水号：26122212532122010803
    交易日期
    交易时间
    交易摘要
    交易金额
    本次余额
    对手信息
    日 志 号
    交易渠道
    交易附言
    20261222
    125156
    校园卡
    -50.00
    152.80
    安徽工商职业学院
    2006910146
    电子商务
    电商支付-JF261222125148792502工商职业学院一卡通
    2635358
    20261222
    094215
    支付宝
    -1.00
    202.80
    彭辉龙
    F054087456
    电子商务
    NA|2026122230405226550520090301407|支付宝小荷包-自动
    攒
    20261221
    利息税
    +0.00
    244.00
    --
    1
    个人活期结息
    20261221
    结息
    +0.03
    244.00
    --
    1
    个人活期结息
    20261219
    192616
    支付宝
    +34.80
    304.57
    揭阳市聪荣贸易有
    限公司
    J163391834
    电子商务
    NB2026121930085026740520090201108
    20261219
    192607
    支付宝
    -34.80
    269.77
    揭阳市聪荣贸易有
    限公司
    F163841326
    电子商务
    NA2026121930081447570520090300400揭阳市聪荣贸易有
    限公司
    20261219
    190147
    微信支付
    -14.00
    304.57
    刘丙万
    G159608661
    电子商务
    NA2026121975201618456757510301304扫二维码付款
    中国农业银行账户活期交易明细清单
    第1页，共3页
    """

    func testIsPDFMagic() {
        XCTAssertTrue(BankPDFImporter.isPDF(Data("%PDF-1.4".utf8)))
        XCTAssertFalse(BankPDFImporter.isPDF(Data("PK\u{03}\u{04}".utf8)))
        XCTAssertFalse(BankPDFImporter.isPDF(Data("交易时间,金额".utf8)))
    }

    func testTokenHelpers() {
        XCTAssertTrue(BankPDFImporter.isDateToken("20261222"))
        XCTAssertFalse(BankPDFImporter.isDateToken("125156"))
        XCTAssertFalse(BankPDFImporter.isDateToken("2026122"))
        XCTAssertTrue(BankPDFImporter.isTimeToken("094215"))
        XCTAssertFalse(BankPDFImporter.isTimeToken("20261222"))
        XCTAssertTrue(BankPDFImporter.isSignedAmount("-50.00"))
        XCTAssertTrue(BankPDFImporter.isSignedAmount("+0.03"))
        XCTAssertFalse(BankPDFImporter.isSignedAmount("50.00"))
        XCTAssertFalse(BankPDFImporter.isSignedAmount("-"))
        XCTAssertTrue(BankPDFImporter.isPlainAmount("152.80"))
        XCTAssertFalse(BankPDFImporter.isPlainAmount("152.8"))
        XCTAssertTrue(BankPDFImporter.isAlnumToken("F054087456"))
        XCTAssertFalse(BankPDFImporter.isAlnumToken("彭辉龙"))
    }

    func testParseBankStatementText() {
        let res = BankPDFImporter.parse(text: bankText, today: "2026-12-22")
        // 7 条流水：支出 4 条；利息税、结息、支付宝入账 +34.80 共 3 条正数被跳过
        XCTAssertEqual(res.scannedRows, 7)
        XCTAssertEqual(res.drafts.count, 4)
        XCTAssertEqual(res.skippedRows, 3)

        XCTAssertEqual(res.drafts[0].date, "2026-12-22")
        XCTAssertEqual(res.drafts[0].amount, 50.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[0].note, "安徽工商职业学院")
        XCTAssertEqual(res.drafts[0].category, .life) // 校园卡 / 一卡通
        XCTAssertEqual(res.drafts[0].ref, "bank:20261222|125156|2006910146")

        XCTAssertEqual(res.drafts[1].amount, 1.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[1].note, "彭辉龙")
        XCTAssertEqual(res.drafts[1].ref, "bank:20261222|094215|F054087456")

        // 折行的对手信息拼接完整
        XCTAssertEqual(res.drafts[2].date, "2026-12-19")
        XCTAssertEqual(res.drafts[2].amount, 34.8, accuracy: 0.001)
        XCTAssertEqual(res.drafts[2].note, "揭阳市聪荣贸易有限公司")
        XCTAssertEqual(res.drafts[2].ref, "bank:20261219|192607|F163841326")

        XCTAssertEqual(res.drafts[3].amount, 14.0, accuracy: 0.001)
        XCTAssertEqual(res.drafts[3].note, "刘丙万")
        XCTAssertEqual(res.drafts[3].ref, "bank:20261219|190147|G159608661")

        let total = res.drafts.reduce(0) { $0 + $1.amount }
        XCTAssertEqual(total, 99.8, accuracy: 0.001)
    }

    func testParseGarbageReturnsEmpty() {
        let res = BankPDFImporter.parse(text: "随便一段文字 没有任何流水 12345", today: "2026-12-22")
        XCTAssertEqual(res.scannedRows, 0)
        XCTAssertTrue(res.drafts.isEmpty)
    }
}
