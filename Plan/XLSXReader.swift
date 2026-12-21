import Foundation
import Compression

/// 极简 XLSX（Excel .xlsx）读取器：只为了导入微信 / 支付宝导出的账单表格。
/// 不依赖第三方库：自己读 ZIP 中央目录 + Compression 框架解压 + 正则取 sharedStrings / sheet1 的单元格。
enum XLSXReader {

    struct Entry {
        let name: String
        let method: UInt16
        let compSize: Int
        let uncompSize: Int
        let localOffset: Int
    }

    static func isZip(_ data: Data) -> Bool {
        data.count >= 4 && data[data.startIndex] == 0x50 && data[data.startIndex + 1] == 0x4B
            && data[data.startIndex + 2] == 0x03 && data[data.startIndex + 3] == 0x04
    }

    // MARK: 小端读取

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
        guard i + 1 < b.count else { return 0 }
        return UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        guard i + 3 < b.count else { return 0 }
        return UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    // MARK: ZIP 目录 / 解压

    static func entries(_ bytes: [UInt8]) -> [Entry] {
        guard bytes.count > 22 else { return [] }
        var eocd = -1
        let minPos = max(0, bytes.count - 22 - 65535)
        var i = bytes.count - 22
        while i >= minPos {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0 else { return [] }
        let count = Int(u16(bytes, eocd + 10))
        var off = Int(u32(bytes, eocd + 16))
        var out: [Entry] = []
        for _ in 0..<count {
            guard off + 46 <= bytes.count,
                  bytes[off] == 0x50, bytes[off + 1] == 0x4B, bytes[off + 2] == 0x01, bytes[off + 3] == 0x02 else { break }
            let method = u16(bytes, off + 10)
            let compSize = Int(u32(bytes, off + 20))
            let uncompSize = Int(u32(bytes, off + 24))
            let nameLen = Int(u16(bytes, off + 28))
            let extraLen = Int(u16(bytes, off + 30))
            let commentLen = Int(u16(bytes, off + 32))
            let localOff = Int(u32(bytes, off + 42))
            if off + 46 + nameLen <= bytes.count {
                let name = String(bytes: bytes[(off + 46)..<(off + 46 + nameLen)], encoding: .utf8) ?? ""
                out.append(Entry(name: name, method: method, compSize: compSize, uncompSize: uncompSize, localOffset: localOff))
            }
            off += 46 + nameLen + extraLen + commentLen
        }
        return out
    }

    static func extract(_ entry: Entry, from bytes: [UInt8]) -> Data? {
        let lo = entry.localOffset
        guard lo + 30 <= bytes.count,
              bytes[lo] == 0x50, bytes[lo + 1] == 0x4B, bytes[lo + 2] == 0x03, bytes[lo + 3] == 0x04 else { return nil }
        let nameLen = Int(u16(bytes, lo + 26))
        let extraLen = Int(u16(bytes, lo + 28))
        let start = lo + 30 + nameLen + extraLen
        guard start >= 0, entry.compSize >= 0, start + entry.compSize <= bytes.count else { return nil }
        let comp = Array(bytes[start..<(start + entry.compSize)])
        if entry.method == 0 { return Data(comp) }
        guard entry.method == 8, !comp.isEmpty else { return nil }

        var cap = max(entry.uncompSize, comp.count * 4, 4096)
        for _ in 0..<4 {
            var out = [UInt8](repeating: 0, count: cap)
            let n = out.withUnsafeMutableBufferPointer { dst -> Int in
                comp.withUnsafeBufferPointer { src -> Int in
                    guard let dp = dst.baseAddress, let sp = src.baseAddress else { return 0 }
                    return compression_decode_buffer(dp, cap, sp, comp.count, nil, COMPRESSION_ZLIB)
                }
            }
            if n > 0 { return Data(out[0..<n]) }
            cap *= 2
        }
        return nil
    }

    // MARK: XML 工具

    static func xmlUnescape(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
        return t
    }

    private static func firstGroups(_ pattern: String, in text: String, group: Int = 1,
                                    options: NSRegularExpression.Options = [.dotMatchesLineSeparators]) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        let ms = re.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        return ms.map { m in
            guard group < m.numberOfRanges, m.range(at: group).location != NSNotFound else { return "" }
            return ns.substring(with: m.range(at: group))
        }
    }

    private static func columnIndex(_ letters: String) -> Int {
        var n = 0
        for ch in letters.uppercased() {
            guard let a = ch.asciiValue, a >= 65, a <= 90 else { continue }
            n = n * 26 + Int(a - 64)
        }
        return max(0, n - 1)
    }

    // MARK: 数字格式（识别 Excel 日期序号，如微信账单里的交易时间）

    private static func attr(_ name: String, in attrs: String) -> String? {
        let pattern = "\\b" + name + "=\"([^\"]*)\""
        return firstGroups(pattern, in: attrs, options: []).first
    }

    static func isDateFormat(numFmtId: Int, code: String?) -> Bool {
        if (14...22).contains(numFmtId) || (27...36).contains(numFmtId) || (45...47).contains(numFmtId) || (50...58).contains(numFmtId) {
            return true
        }
        guard let raw = code?.lowercased(), !raw.isEmpty else { return false }
        var c = raw
        if let re = try? NSRegularExpression(pattern: #"\[[^\]]*\]"#, options: []) {
            c = re.stringByReplacingMatches(in: c, options: [], range: NSRange(location: 0, length: (c as NSString).length), withTemplate: "")
        }
        c = c.replacingOccurrences(of: #""[^"]*""#, with: "", options: .regularExpression)
        c = c.replacingOccurrences(of: #"\\."#, with: "", options: .regularExpression)
        if c.contains("yy") { return true }
        if c.contains("d") && (c.contains("m") || c.contains("h")) { return true }
        if c.contains("h") && c.contains(":") { return true }
        return false
    }

    /// 读出所有「日期格式」的单元格样式下标（cellXfs 里的序号）
    static func dateStyleIndexes(stylesXML: String?) -> Set<Int> {
        guard let stylesXML, !stylesXML.isEmpty else { return [] }
        var codes: [Int: String] = [:]
        for attrs in firstGroups(#"<numFmt\b([^>]*?)(?:/>|>)"#, in: stylesXML, options: []) {
            if let idStr = attr("numFmtId", in: attrs), let id = Int(idStr) {
                codes[id] = attr("formatCode", in: attrs) ?? ""
            }
        }
        var result = Set<Int>()
        guard let xfs = firstGroups(#"<cellXfs\b[^>]*>(.*?)</cellXfs>"#, in: stylesXML).first else { return result }
        let xfAttrs = firstGroups(#"<xf\b([^>]*?)(?:/>|>)"#, in: xfs, options: [])
        for (idx, attrs) in xfAttrs.enumerated() {
            let id = Int(attr("numFmtId", in: attrs) ?? "0") ?? 0
            if isDateFormat(numFmtId: id, code: codes[id]) { result.insert(idx) }
        }
        return result
    }

    /// Excel 序列日期（1899-12-30 起的天数，小数部分是时间）→ "yyyy-MM-dd HH:mm:ss"
    static func excelSerialToString(_ serial: Double) -> String {
        guard serial.isFinite, serial > 0, serial < 2_958_465 else { return "" }
        let totalSeconds = serial * 86400.0
        let wholeDays = Int(floor(totalSeconds / 86400.0))
        let secsInDay = Int((totalSeconds - Double(wholeDays) * 86400.0).rounded())
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let base = cal.date(from: DateComponents(year: 1899, month: 12, day: 30)) else { return "" }
        let date = base.addingTimeInterval(Double(wholeDays) * 86400.0 + Double(secsInDay))
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return "\(c.year ?? 0)-\(DateUtil.pad2(c.month ?? 1))-\(DateUtil.pad2(c.day ?? 1)) \(DateUtil.pad2(c.hour ?? 0)):\(DateUtil.pad2(c.minute ?? 0)):\(DateUtil.pad2(c.second ?? 0))"
    }

    // MARK: 读表格 → 行（[[String]]）

    /// 读第一个工作表；不是合法 xlsx 返回 nil
    static func readRows(from data: Data) -> [[String]]? {
        let bytes = [UInt8](data)
        let all = entries(bytes)
        guard !all.isEmpty else { return nil }

        // 共享字符串表
        var shared: [String] = []
        if let ssEntry = all.first(where: { $0.name == "xl/sharedStrings.xml" }),
           let ssData = extract(ssEntry, from: bytes),
           let ssXML = String(data: ssData, encoding: .utf8) {
            let siList = firstGroups(#"<si\b[^>]*>(.*?)</si>"#, in: ssXML)
            for si in siList {
                let parts = firstGroups(#"<t\b[^>]*>(.*?)</t>"#, in: si)
                shared.append(xmlUnescape(parts.joined()))
            }
        }

        // 样式表：哪些样式是日期格式
        var dateStyles = Set<Int>()
        if let stEntry = all.first(where: { $0.name == "xl/styles.xml" }),
           let stData = extract(stEntry, from: bytes),
           let stXML = String(data: stData, encoding: .utf8) {
            dateStyles = dateStyleIndexes(stylesXML: stXML)
        }

        // 选第一个 worksheets/sheetN.xml
        let sheetEntries = all
            .filter { $0.name.hasPrefix("xl/worksheets/sheet") && $0.name.hasSuffix(".xml") }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard let sheetEntry = sheetEntries.first,
              let sheetData = extract(sheetEntry, from: bytes),
              let sheetXML = String(data: sheetData, encoding: .utf8) else { return nil }

        var rows: [[String]] = []
        let rowXMLs = firstGroups(#"<row\b[^>]*>(.*?)</row>"#, in: sheetXML)
        for rowXML in rowXMLs {
            var cells: [Int: String] = [:]
            var maxCol = -1
            let cellRegex = try? NSRegularExpression(pattern: #"<c\b([^>]*?)(?:/>|>(.*?)</c>)"#, options: [.dotMatchesLineSeparators])
            let ns = rowXML as NSString
            if let cellRegex {
                let ms = cellRegex.matches(in: rowXML, options: [], range: NSRange(location: 0, length: ns.length))
                for m in ms {
                    let attrs = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
                    let inner = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
                    let ref = firstGroups(#"r="([A-Za-z]+)\d+""#, in: attrs, options: []).first ?? ""
                    let col = columnIndex(ref)
                    let type = firstGroups(#"\bt="([^"]*)""#, in: attrs, options: []).first ?? ""
                    var value = ""
                    if type == "inlineStr" {
                        let ts = firstGroups(#"<t\b[^>]*>(.*?)</t>"#, in: inner, options: [.dotMatchesLineSeparators])
                        value = xmlUnescape(ts.joined())
                    } else {
                        let vs = firstGroups(#"<v\b[^>]*>(.*?)</v>"#, in: inner, options: [.dotMatchesLineSeparators])
                        let raw = vs.first ?? ""
                        if type == "s", let idx = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)), idx >= 0, idx < shared.count {
                            value = shared[idx]
                        } else if type.isEmpty || type == "n" {
                            // 数字单元格：如果样式是日期格式，把 Excel 序号转成 "yyyy-MM-dd HH:mm:ss"
                            let styleIdx = Int(firstGroups(#"\bs="([^"]*)""#, in: attrs, options: []).first ?? "") ?? -1
                            if dateStyles.contains(styleIdx), let serial = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)) {
                                let converted = excelSerialToString(serial)
                                if !converted.isEmpty { value = converted } else { value = xmlUnescape(raw) }
                            } else {
                                value = xmlUnescape(raw)
                            }
                        } else {
                            value = xmlUnescape(raw)
                        }
                    }
                    value = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if col >= 0 {
                        cells[col] = value
                        if col > maxCol { maxCol = col }
                    }
                }
            }
            guard maxCol >= 0 else {
                rows.append([])
                continue
            }
            rows.append((0...maxCol).map { cells[$0] ?? "" })
        }
        return rows
    }
}
