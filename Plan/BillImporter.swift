import Foundation
import CoreFoundation

/// 导入微信 / 支付宝导出的官方账单 CSV：一条不漏地识别支出、自动分类、按交易单号去重。
/// 只处理「支出」；跳过收入、不计收支、交易关闭/失败/全额退款等。
enum BillImporter {

    struct Result {
        /// 识别出来的支出（还没入库）
        var drafts: [ExpenseDraft]
        /// 时间列合法的数据行数
        var scannedRows: Int
        /// 其中被跳过（收入 / 非支出 / 关闭 / 退款等）的行数
        var skippedRows: Int
    }

    /// 尝试 UTF-8、GB18030（微信/支付宝导出常见 GBK）、UTF-16
    static func decode(_ data: Data) -> String? {
        if data.isEmpty { return nil }
        if let s = String(data: data, encoding: .utf8) { return s }
        let cf = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        let nsEnc = CFStringConvertEncodingToNSStringEncoding(cf)
        if let s = String(data: data, encoding: String.Encoding(rawValue: nsEnc)) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        return nil
    }

    /// 解析一行 CSV（支持双引号包裹、引号里的逗号和 "" 转义），并清掉 Excel 防科学计数法的反引号
    static func parseCSVLine(_ line: String) -> [String] {
        var cells: [String] = []
        var cur = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        cur.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    cur.append(ch)
                }
            } else {
                if ch == "\"" {
                    inQuotes = true
                } else if ch == "," {
                    cells.append(cur)
                    cur = ""
                } else {
                    cur.append(ch)
                }
            }
            i += 1
        }
        cells.append(cur)
        return cells.map { c in
            var t = c.trimmingCharacters(in: .whitespacesAndNewlines)
            while t.hasPrefix("`") { t.removeFirst() }
            if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
            return t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func parseAmount(_ s: String) -> Double {
        var t = s
        for junk in ["¥", "￥", ",", "，", "元", " ", "\u{00A0}"] {
            t = t.replacingOccurrences(of: junk, with: "")
        }
        return Double(t) ?? 0
    }

    private static func usable(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && t != "/" && t != "-" && t != "—" && t != "无"
    }

    static func parse(data: Data, today: String = DateUtil.todayStr()) -> Result {
        // 银行导出的流水 PDF（如农业银行「账户活期交易明细清单」）
        if BankPDFImporter.isPDF(data) {
            guard let text = BankPDFImporter.extractText(data) else {
                return Result(drafts: [], scannedRows: 0, skippedRows: 0)
            }
            return BankPDFImporter.parse(text: text, today: today)
        }
        // .xlsx（本质是 zip）：直接读表格
        if XLSXReader.isZip(data) {
            if let rows = XLSXReader.readRows(from: data) {
                return parse(rows: rows, today: today)
            }
            return Result(drafts: [], scannedRows: 0, skippedRows: 0)
        }
        guard let text = decode(data) else {
            return Result(drafts: [], scannedRows: 0, skippedRows: 0)
        }
        return parse(text: text, today: today)
    }

    static func parse(text: String, today: String = DateUtil.todayStr()) -> Result {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        let rows = lines.map { parseCSVLine($0) }
        return parse(rows: rows, today: today)
    }

    /// 表格行（CSV 切好的行 或 XLSX 读出来的行）→ 支出草稿
    static func parse(rows: [[String]], today: String = DateUtil.todayStr()) -> Result {
        // 1) 找表头行：同时有 交易时间/付款时间、金额、收/支 三列
        var headerIndex: Int? = nil
        var header: [String] = []
        for (idx, cells) in rows.enumerated() {
            if cells.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            let hasTime = cells.contains { $0.contains("交易时间") || $0.contains("付款时间") || $0.contains("交易创建时间") }
            let hasAmount = cells.contains { $0.contains("金额") && !$0.contains("退款") }
            let hasDir = cells.contains { $0.contains("收/支") || $0 == "收支" }
            if hasTime && hasAmount && hasDir {
                header = cells
                headerIndex = idx
                break
            }
        }
        guard let hIdx = headerIndex else {
            return Result(drafts: [], scannedRows: 0, skippedRows: 0)
        }

        func col(_ keys: [String], exclude: [String] = []) -> Int? {
            for k in keys {
                if let i = header.firstIndex(where: { h in
                    h.contains(k) && !exclude.contains(where: { h.contains($0) })
                }) { return i }
            }
            return nil
        }

        let timeCol = col(["交易时间", "付款时间", "交易创建时间", "交易成功时间"])
        let amountCol = col(["金额"], exclude: ["退款", "服务费"])
        let dirCol = col(["收/支", "收支"])
        let statusCol = col(["当前状态", "交易状态"])
        let goodsCol = col(["商品名称", "商品说明", "商品"])
        let partyCol = col(["交易对方"])
        let typeCol = col(["交易类型", "类型"])
        let refundCol = col(["成功退款"], exclude: ["金额"])
        let idCol = col(["交易单号", "交易订单号", "交易号"], exclude: ["商家"])

        var drafts: [ExpenseDraft] = []
        var scanned = 0
        var skipped = 0

        if hIdx + 1 < rows.count {
            for row in rows[(hIdx + 1)...] {
                if row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { continue }
                let cells = row
                guard let ti = timeCol, ti < cells.count else { continue }
                let timeStr = cells[ti]
                guard timeStr.count >= 10 else { continue }
                let dateStr = String(timeStr.prefix(10))
                guard DateUtil.isValidDate(dateStr) else { continue }
                scanned += 1

                func cell(_ i: Int?) -> String {
                    guard let i, i >= 0, i < cells.count else { return "" }
                    return cells[i]
                }

                let dir = cell(dirCol)
                guard dir.contains("支出") else { skipped += 1; continue }

                var amount = parseAmount(cell(amountCol))
                guard amount > 0, amount.isFinite, amount <= 1_000_000 else { skipped += 1; continue }

                let status = cell(statusCol)
                if !status.isEmpty {
                    let bad = ["关闭", "失败", "等待", "取消", "未付款", "还款"]
                    if bad.contains(where: { status.contains($0) }) { skipped += 1; continue }
                }
                let refund = parseAmount(cell(refundCol))
                if status.contains("退款") || refund > 0 {
                    if refund >= amount && refund > 0 { skipped += 1; continue }
                    if status.contains("退款") && refund <= 0 { skipped += 1; continue }
                    if refund > 0 && refund < amount { amount -= refund }
                }
                guard amount > 0 else { skipped += 1; continue }

                let goods = cell(goodsCol)
                let party = cell(partyCol)
                let type = cell(typeCol)
                // 微信扫码/转账的「商品」列只是「收款方备注:二维码收款」「转账备注:微信转账」这类模板话，
                // 这时用「交易对方」（商户名 / 对方名字）当备注更清楚
                let genericGoods = goods.hasPrefix("收款方备注") || goods.hasPrefix("转账备注") || goods.hasPrefix("对方备注")
                let goodNote = usable(goods) && !genericGoods
                var note = goodNote ? goods : (usable(party) ? party : (usable(type) ? type : "花销"))
                note = note.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                if note.count > 60 { note = String(note.prefix(60)) }
                let cat = ExpenseAI.inferExpenseCategory(note + " " + party + " " + type)

                let refRaw = cell(idCol)
                let ref: String
                if refRaw.count >= 6 && refRaw.allSatisfy({ $0.isNumber || $0.isLetter }) {
                    ref = "bill:" + refRaw
                } else {
                    ref = "bill:" + dateStr + "|" + String(format: "%.2f", amount) + "|" + note + "|" + timeStr
                }
                let amt = (amount * 100).rounded() / 100
                drafts.append(ExpenseDraft(date: dateStr, amount: amt, category: cat, note: note, ref: ref))
            }
        }
        return Result(drafts: drafts, scannedRows: scanned, skippedRows: skipped)
    }
}
