import Foundation
import PDFKit

/// 导入银行导出的「账户活期交易明细清单」PDF（例如 中国农业银行 手机银行导出的流水）。
/// 用系统 PDFKit 读文字 → 按 token 流解析每笔流水 → 只导入支出（金额为负数的行）。
enum BankPDFImporter {

    static func isPDF(_ data: Data) -> Bool {
        data.starts(with: Array("%PDF".utf8))
    }

    /// 用 PDFKit 把 PDF 每页文字抽出来拼在一起；扫描件/加密读不了返回 nil
    static func extractText(_ data: Data) -> String? {
        guard let doc = PDFDocument(data: data), !doc.isLocked else { return nil }
        var parts: [String] = []
        for i in 0..<doc.pageCount {
            if let s = doc.page(at: i)?.string { parts.append(s) }
        }
        let text = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    // MARK: token 判断

    static func isDateToken(_ s: String) -> Bool {
        guard s.count == 8 else { return false }
        guard s.allSatisfy({ $0.isNumber }) else { return false }
        return s.hasPrefix("19") || s.hasPrefix("20")
    }

    static func isTimeToken(_ s: String) -> Bool {
        s.count == 6 && s.allSatisfy { $0.isNumber }
    }

    static func isSignedAmount(_ s: String) -> Bool {
        guard let first = s.first, first == "+" || first == "-" else { return false }
        let rest = s.dropFirst()
        guard !rest.isEmpty else { return false }
        let parts = rest.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let intPart = parts.first, !intPart.isEmpty, intPart.allSatisfy({ $0.isNumber }) else { return false }
        if parts.count == 2 {
            let frac = parts[1]
            guard !frac.isEmpty, frac.count <= 2, frac.allSatisfy({ $0.isNumber }) else { return false }
        }
        return true
    }

    static func isPlainAmount(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[0].allSatisfy({ $0.isNumber }) else { return false }
        return parts[1].count == 2 && parts[1].allSatisfy({ $0.isNumber })
    }

    static func isAlnumToken(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// 解析 PDF 抽出来的文字（token 流：交易日期 时间 摘要 金额 余额 对手 日志号 渠道 附言…）
    static func parse(text: String, today: String = DateUtil.todayStr()) -> BillImporter.Result {
        let tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var drafts: [ExpenseDraft] = []
        var scanned = 0
        var skipped = 0

        var i = 0
        while i < tokens.count {
            guard isDateToken(tokens[i]) else {
                i += 1
                continue
            }
            let dateRaw = tokens[i]
            let ds = "\(dateRaw.prefix(4))-\(dateRaw.dropFirst(4).prefix(2))-\(dateRaw.dropFirst(6).prefix(2))"
            guard DateUtil.isValidDate(ds) else {
                i += 1
                continue
            }
            var j = i + 1
            var time = ""
            if j < tokens.count, isTimeToken(tokens[j]) {
                time = tokens[j]
                j += 1
            }
            // 交易摘要（可能没有时间这一列，如 利息税/结息）
            var summaryParts: [String] = []
            while j < tokens.count, !isSignedAmount(tokens[j]), !isDateToken(tokens[j]) {
                summaryParts.append(tokens[j])
                j += 1
            }
            guard j < tokens.count, isSignedAmount(tokens[j]) else {
                i += 1
                continue
            }
            let amountStr = tokens[j]
            j += 1
            // 本次余额
            if j < tokens.count, isPlainAmount(tokens[j]) { j += 1 }
            // 剩下的到下一个日期之前：对手信息 / 日志号 / 交易渠道 / 交易附言（可能折行）
            var k = j
            while k < tokens.count, !isDateToken(tokens[k]) { k += 1 }
            let tail = Array(tokens[j..<k])
            i = k
            scanned += 1

            let signed = Double(amountStr) ?? 0
            // 只导入支出（负数）；收入 / 退款入账 / 利息等正数都跳过
            guard signed < 0 else {
                skipped += 1
                continue
            }
            let absAmt = ((-signed) * 100).rounded() / 100
            guard absAmt > 0, absAmt <= 10_000_000 else {
                skipped += 1
                continue
            }

            // 找「日志号」：一般是 6 位以上的纯字母数字（如 2006910146 / F054087456 / M260492227）；
            // 利息行的日志号是 "1" 这种短数字，后面紧跟「个人活期结息」这类渠道文字
            var refIdx: Int? = nil
            for idx in 0..<tail.count {
                let t = tail[idx]
                if isAlnumToken(t) && t.count >= 6 {
                    refIdx = idx
                    break
                }
            }
            if refIdx == nil {
                for idx in 0..<tail.count {
                    let t = tail[idx]
                    if isAlnumToken(t) && idx + 1 < tail.count {
                        let nx = tail[idx + 1]
                        if nx.contains("电子") || nx.contains("渠道") || nx.contains("柜面") || nx.contains("结息") {
                            refIdx = idx
                            break
                        }
                    }
                }
            }

            var counterparty = ""
            var ref = ""
            var channel = ""
            var memo = ""
            if let ri = refIdx, ri < tail.count {
                counterparty = tail[0..<ri].joined()
                ref = tail[ri]
                if ri + 1 < tail.count { channel = tail[ri + 1] }
                if ri + 2 < tail.count { memo = tail[(ri + 2)...].joined() }
            } else {
                counterparty = tail.joined()
            }
            let summary = summaryParts.joined()
            _ = channel

            var note = counterparty.trimmingCharacters(in: .whitespacesAndNewlines)
            if note.isEmpty || note == "--" || note == "-" {
                note = memo.isEmpty ? summary : memo
            }
            note = note.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if note.count > 60 { note = String(note.prefix(60)) }
            let cat = ExpenseAI.inferExpenseCategory([note, summary, memo].joined(separator: " "))

            let fp: String
            if ref.isEmpty {
                fp = "bank:" + dateRaw + "|" + time + "|" + amountStr + "|" + note
            } else {
                fp = "bank:" + dateRaw + "|" + time + "|" + ref
            }
            drafts.append(ExpenseDraft(date: ds, amount: absAmt, category: cat, note: note, ref: fp))
        }
        return BillImporter.Result(drafts: drafts, scannedRows: scanned, skippedRows: skipped)
    }
}
