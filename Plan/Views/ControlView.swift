import SwiftUI
import Charts
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// 「控制」页：一句话 / 账单截图 → AI 自动记账 → 表格 + 每日趋势图 + AI 分析消费习惯
struct ControlView: View {
    @EnvironmentObject var store: PlanStore

    @State private var input = ""
    @State private var sending = false
    @State private var analyzing = false
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var showPhotoPicker = false
    @State private var pickedVideo: PhotosPickerItem? = nil
    @State private var showVideoPicker = false
    @State private var showFileImporter = false
    @FocusState private var inputFocused: Bool
    @State private var period: TrendPeriod = .week
    @State private var editingRecord: ExpenseRecord? = nil
    @State private var openRecordID: String? = nil
    @State private var showAIChat = false
    @State private var categoryDetail: CategoryDetailTarget? = nil
    @State private var confirmClearExpenses = false

    enum TrendPeriod: String, CaseIterable, Identifiable {
        case week = "本周"
        case month = "本月"
        var id: String { rawValue }
    }

    private let maxImagesPerSend = 9

    var body: some View {
        let today = DateUtil.todayStr()
        let expenses = store.expenses
        let wStart = ExpenseStats.weekStart(today)
        let wEnd = DateUtil.addDays(wStart, 6)
        let elapsedWeek = DateUtil.diffDays(today, wStart) + 1
        let lwStart = DateUtil.addDays(wStart, -7)
        let lwEnd = DateUtil.addDays(lwStart, 6)
        let lwSameEnd = DateUtil.addDays(lwStart, max(0, elapsedWeek - 1))
        let p2wStart = DateUtil.addDays(lwStart, -7)
        let p2wEnd = DateUtil.addDays(p2wStart, 6)

        let mStart = ExpenseStats.monthStart(today)
        let elapsedMonth = max(1, ExpenseStats.dayOfMonth(today))
        let pmStart = ExpenseStats.prevMonthStart(today)
        let pmEnd = ExpenseStats.monthEnd(pmStart)
        let lastMonthDays = max(1, DateUtil.diffDays(pmEnd, pmStart) + 1)
        let pmSameEnd = min(DateUtil.addDays(pmStart, elapsedMonth - 1), pmEnd)
        let ppStart = ExpenseStats.prevMonthStart(pmStart)
        let ppEnd = ExpenseStats.monthEnd(ppStart)
        let ppSameEnd = min(DateUtil.addDays(ppStart, lastMonthDays - 1), ppEnd)

        let td = ExpenseStats.dayTotal(expenses, on: today)
        let weekAmount = ExpenseStats.total(expenses, from: wStart, to: today)
        let lwSame = ExpenseStats.total(expenses, from: lwStart, to: lwSameEnd)
        let lwAmount = ExpenseStats.total(expenses, from: lwStart, to: lwEnd)
        let p2wAmount = ExpenseStats.total(expenses, from: p2wStart, to: p2wEnd)
        let monthAmount = ExpenseStats.total(expenses, from: mStart, to: today)
        let pmSame = ExpenseStats.total(expenses, from: pmStart, to: pmSameEnd)
        let pmAmount = ExpenseStats.total(expenses, from: pmStart, to: pmEnd)
        let ppSame = ExpenseStats.total(expenses, from: ppStart, to: ppSameEnd)

        let compareRows: [CompareRow] = [
            CompareRow(title: "本周", period: ExpenseStats.period(expenses, from: wStart, to: today, days: elapsedWeek), previous: lwSame),
            CompareRow(title: "上周", period: ExpenseStats.period(expenses, from: lwStart, to: lwEnd, days: 7), previous: p2wAmount),
            CompareRow(title: "本月", period: ExpenseStats.period(expenses, from: mStart, to: today, days: elapsedMonth), previous: pmSame),
            CompareRow(title: "上月", period: ExpenseStats.period(expenses, from: pmStart, to: pmEnd, days: lastMonthDays), previous: ppSame),
        ]

        let trendDates: [String] = period == .week
            ? ExpenseStats.dateRange(from: wStart, to: wEnd)
            : ExpenseStats.dateRange(from: mStart, to: today)
        let trendSeries = ExpenseStats.dayTotals(expenses, dates: trendDates)
        let trendTotal = trendSeries.reduce(0) { $0 + $1.amount }
        let trendDailyAvg = trendTotal / Double(max(1, trendDates.count))

        let catFrom = period == .week ? wStart : mStart
        let catTo = period == .week ? wEnd : today
        let cats = ExpenseStats.categoryTotals(expenses, from: catFrom, to: catTo)
        let catTotal = cats.reduce(0) { $0 + $1.amount }

        let sortedRecent = expenses.sorted { a, b in
            if a.date != b.date { return a.date > b.date }
            return a.createdAt > b.createdAt
        }
        let recordGroups = groupByDate(Array(sortedRecent.prefix(60)))

        GeometryReader { geo in
        ZStack(alignment: .top) {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader(
                        title: "控制",
                        subtitle: expenses.isEmpty ? "花销记录 · AI 帮你分析花钱习惯" : "已记 \(expenses.count) 笔 · 今日 \(ExpenseStats.money(td.amount))",
                        trailing: AnyView(HStack(spacing: 6) { chatButton; importBillButton })
                    )

                    if expenses.isEmpty {
                        emptyGuide
                    } else {
                        summaryCards(todayAmount: td.amount, todayCount: td.count,
                                     weekAmount: weekAmount, weekPrev: lwSame,
                                     monthAmount: monthAmount, monthPrev: pmSame)
                        trendCard(series: trendSeries, total: trendTotal, dailyAvg: trendDailyAvg)
                        compareTable(rows: compareRows)
                        dailyTable(series: trendSeries)
                        categoryCard(cats: cats, total: catTotal, from: catFrom, to: catTo)
                    }

                    insightCard

                    if !recordGroups.isEmpty {
                        recordsSection(groups: recordGroups)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .simultaneousGesture(TapGesture().onEnded { inputFocused = false })

            inputBar
        }
        .appBackground()
        .fileImporter(
            isPresented: $showFileImporter,
            // 用 .item 不按文件类型灰掉：微信/支付宝解压出来的文件可能是 .csv 也可能是 .xlsx，甚至 UTI 识别不出来
            allowedContentTypes: [.item]
        ) { result in
            switch result {
            case .success(let url):
                inputFocused = false
                Task {
                    sending = true
                    let msg = await store.importExpensesFromBill(at: url)
                    sending = false
                    store.showToast(msg, 4600)
                }
            case .failure(let err):
                store.showToast("选择文件失败：\(err.localizedDescription)", 3200)
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedItems, matching: .images)
        .photosPicker(isPresented: $showVideoPicker, selection: $pickedVideo, matching: .videos)
        .onChange(of: pickedVideo) { _, item in
            guard let item else { return }
            pickedVideo = nil
            Task { await handleVideo(item) }
        }
        .onChange(of: pickedItems) { _, items in
            guard !items.isEmpty else { return }
            let queue = Array(items.prefix(maxImagesPerSend))
            if items.count > maxImagesPerSend {
                store.showToast("一次最多识别 \(maxImagesPerSend) 张图")
            }
            Task {
                defer { pickedItems = [] }
                var imgs: [UIImage] = []
                for item in queue {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        imgs.append(img)
                    }
                }
                guard !imgs.isEmpty else {
                    store.showToast("图片读取失败，换几张试试")
                    return
                }
                inputFocused = false
                sending = true
                let msg = await store.addExpensesFromImages(imgs)
                sending = false
                if !msg.isEmpty { store.showToast(msg, 3600) }
            }
        }
        .sheet(item: $editingRecord) { rec in
            ExpenseEditorSheet(record: rec).environmentObject(store)
        }
        .sheet(item: $categoryDetail) { target in
            CategoryDetailSheet(target: target).environmentObject(store)
        }
        .alert("清空全部花销记录？", isPresented: $confirmClearExpenses) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { store.clearAllExpenses() }
        } message: {
            Text("会删掉全部花销记录和 AI 分析结果（待办、日程不受影响）。清空后可以重新导入微信 / 支付宝账单，数字最准。")
        }

        // 「问 AI」弹出的图层：从页面上方滑下来，专门放 AI 管家的问答
        if showAIChat {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .onTapGesture { closeAIChat() }
                .transition(.opacity)
            ControlAIChatPanel(onClose: { closeAIChat() })
                .frame(height: max(320, geo.size.height * 0.78))
                .frame(maxWidth: .infinity)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
        }
        .animation(.easeOut(duration: 0.24), value: showAIChat)
        }
    }

    // MARK: - 新手引导

    private var chatButton: some View {
        Button {
            inputFocused = false
            showAIChat = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                Text("问 AI")
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Color(hex: 0xc5d6ff))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Capsule().fill(Color.accent.opacity(0.16)))
            .overlay(Capsule().strokeBorder(Color.accent.opacity(0.32), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(sending)
        .accessibilityLabel("打开 AI 管家问答")
    }

    private func closeAIChat() {
        inputFocused = false
        showAIChat = false
    }

    private var importBillButton: some View {
        Button {
            inputFocused = false
            showFileImporter = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "square.and.arrow.down")
                Text("导入账单")
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Color(hex: 0xc5d6ff))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Capsule().fill(Color.accent.opacity(0.16)))
            .overlay(Capsule().strokeBorder(Color.accent.opacity(0.32), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(sending)
        .accessibilityLabel("导入微信或支付宝账单文件")
    }

    private var emptyGuide: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accent)
                Text("怎么用「控制」页？")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(Color.appText)
            }
            Text("把每天的花销告诉 AI，像聊天一样记一笔，剩下的它帮你整理成表格、趋势图和分析。")
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 7) {
                guideLine("在下面输入「午饭 15」「昨天打车 23.5」「买书 45，奶茶 12」")
                guideLine("点左下角图标，发微信 / 支付宝账单截图（最多 9 张），或 1 分钟内的付款录屏 / 账单视频，AI 自动认金额并记账")
                guideLine("想一条不漏：点右上角「导入账单」，选微信 / 支付宝导出的官方账单（CSV 或 Excel .xlsx 都支持，用于个人对账那个），或者银行导出的流水 PDF（如农业银行账户活期交易明细清单），自动识别支出、分类、去重")
                guideLine("导出方法：微信 我 → 服务 → 钱包 → 账单 → 常见问题 → 下载账单 → 用于个人对账；支付宝 我的 → 账单 → 右上角 … → 开具交易流水证明 → 用于个人对账。收到的压缩包先在「文件」里解压，把里面的表格文件存到手机后在这里导入")
                guideLine("自动生成：今日 / 本周 / 本月金额、周期对比表、每日趋势图、分类占比")
                guideLine("点「让 AI 分析我的花销」，总结金额变化、消费习惯和省钱建议")
                guideLine("点任意一条记录可改金额 / 分类 / 日期，左滑可删除")
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.accent.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.accent.opacity(0.28), lineWidth: 1))
            if !store.aiConfigured {
                Text("提示：目前还没配置 AI Key（设置 → AI 智能助手）。不配也能记「午饭 15」这种简单说法，配好后能听懂更复杂的句子和账单截图。")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.appText3)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .cardStyle(radius: 18)
    }

    private func guideLine(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("·").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.accent)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Color.appText2).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 概览卡片

    private func summaryCards(todayAmount: Double, todayCount: Int,
                              weekAmount: Double, weekPrev: Double,
                              monthAmount: Double, monthPrev: Double) -> some View {
        HStack(spacing: 8) {
            statCard(title: "今日", amount: todayAmount, caption: "\(todayCount) 笔")
            statCard(title: "本周", amount: weekAmount, caption: "较上周同期 \(ExpenseStats.changeText(current: weekAmount, previous: weekPrev))")
            statCard(title: "本月", amount: monthAmount, caption: "较上月同期 \(ExpenseStats.changeText(current: monthAmount, previous: monthPrev))")
        }
    }

    private func statCard(title: String, amount: Double, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.appText2)
            Text(ExpenseStats.money(amount))
                .font(.system(size: 18, weight: .heavy))
                .foregroundStyle(Color.appText)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(caption.contains("↑") ? Color(hex: 0xff8a82) : (caption.contains("↓") ? Color(hex: 0x6fd68b) : Color.appText3))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .cardStyle(radius: 15)
    }

    // MARK: - 每日趋势图

    private func trendCard(series: [ExpenseStats.DayTotal], total: Double, dailyAvg: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("每天的趋势")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.appText)
                Spacer()
                Picker("周期", selection: $period) {
                    ForEach(TrendPeriod.allCases) { p in
                        Text(p.rawValue).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 128)
            }
            if total <= 0 {
                Text(period == .week ? "本周还没有花销记录" : "本月还没有花销记录")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appText3)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
            } else {
                Chart(series) { d in
                    BarMark(
                        x: .value("日期", trendLabel(d.date)),
                        y: .value("金额", d.amount)
                    )
                    .foregroundStyle(Color.accent)
                    .cornerRadius(3)
                }
                .frame(height: 150)
            }
            HStack {
                Text("合计 \(ExpenseStats.money(total))")
                Spacer()
                Text("日均 \(ExpenseStats.money(dailyAvg))")
            }
            .font(.system(size: 12))
            .foregroundStyle(Color.appText2)
        }
        .padding(12)
        .cardStyle(radius: 16)
    }

    private func trendLabel(_ date: String) -> String {
        if period == .week {
            return DateUtil.weekendName(date).replacingOccurrences(of: "周", with: "")
        }
        return "\(ExpenseStats.dayOfMonth(date))"
    }

    // MARK: - 周期对比表

    struct CompareRow: Identifiable {
        let title: String
        let period: ExpenseStats.Period
        let previous: Double
        var id: String { title }
    }

    private func compareTable(rows: [CompareRow]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("周期对比")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.appText)
            Grid(horizontalSpacing: 6, verticalSpacing: 9) {
                GridRow {
                    tableCell("周期", .leading, color: .appText3, weight: .semibold)
                    tableCell("金额", .trailing, color: .appText3, weight: .semibold)
                    tableCell("笔数", .trailing, color: .appText3, weight: .semibold)
                    tableCell("日均", .trailing, color: .appText3, weight: .semibold)
                    tableCell("较上期", .trailing, color: .appText3, weight: .semibold)
                }
                ForEach(rows) { r in
                    GridRow {
                        tableCell(r.title, .leading, weight: .semibold)
                        tableCell(ExpenseStats.money(r.period.amount), .trailing)
                        tableCell("\(r.period.count)", .trailing)
                        tableCell(ExpenseStats.money(r.period.dailyAverage), .trailing)
                        tableCell(ExpenseStats.changeText(current: r.period.amount, previous: r.previous), .trailing)
                    }
                }
            }
            .padding(12)
            .cardStyle(radius: 16)
        }
    }

    // MARK: - 每日明细表

    private func dailyTable(series: [ExpenseStats.DayTotal]) -> some View {
        let expenses = store.expenses
        return VStack(alignment: .leading, spacing: 10) {
            Text("每日明细 · \(period.rawValue)")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.appText)
            VStack(spacing: 0) {
                Grid(horizontalSpacing: 6, verticalSpacing: 9) {
                    GridRow {
                        tableCell("日期", .leading, color: .appText3, weight: .semibold)
                        tableCell("星期", .leading, color: .appText3, weight: .semibold)
                        tableCell("金额", .trailing, color: .appText3, weight: .semibold)
                        tableCell("笔数", .trailing, color: .appText3, weight: .semibold)
                        tableCell("较前日", .trailing, color: .appText3, weight: .semibold)
                    }
                    ForEach(series) { d in
                        let prev = ExpenseStats.dayTotal(expenses, on: DateUtil.addDays(d.date, -1)).amount
                        let isToday = d.date == DateUtil.todayStr()
                        GridRow {
                            tableCell(shortDate(d.date), .leading, color: isToday ? Color.accent : Color.appText, weight: isToday ? .bold : .regular)
                            tableCell(DateUtil.weekendName(d.date), .leading)
                            tableCell(ExpenseStats.money(d.amount), .trailing)
                            tableCell("\(d.count)", .trailing)
                            tableCell(ExpenseStats.changeText(current: d.amount, previous: prev), .trailing, color: .appText2)
                        }
                    }
                }
                .padding(12)
            }
            .cardStyle(radius: 16)
        }
    }

    private func tableCell(_ text: String, _ alignment: Alignment, color: Color = .appText, weight: Font.Weight = .regular) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: alignment)
    }

    // MARK: - 分类占比

    private func categoryCard(cats: [ExpenseStats.CategoryTotal], total: Double, from: String, to: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("分类占比 · \(period.rawValue)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.appText)
                Spacer()
                if !cats.isEmpty {
                    Text("点分类看明细")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appText3)
                }
            }
            if cats.isEmpty {
                Text("这段时间还没有花销记录")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appText3)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            } else {
                ForEach(cats) { c in
                    let pct = total > 0 ? c.amount / total * 100 : 0
                    Button {
                        inputFocused = false
                        categoryDetail = CategoryDetailTarget(category: c.category, period: period.rawValue, from: from, to: to)
                    } label: {
                        VStack(spacing: 5) {
                            HStack(spacing: 8) {
                                Image(systemName: c.category.icon)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(c.category.color)
                                    .frame(width: 18)
                                Text(c.category.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Color.appText)
                                Text("\(c.count) 笔")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color.appText3)
                                Spacer(minLength: 4)
                                Text(ExpenseStats.money(c.amount))
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Color.appText)
                                Text(String(format: "%.0f%%", pct))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color.appText3)
                                    .frame(width: 36, alignment: .trailing)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.appText3)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.06))
                                    Capsule()
                                        .fill(c.category.color)
                                        .frame(width: max(4, g.size.width * CGFloat(min(1, max(0, pct / 100)))))
                                }
                            }
                            .frame(height: 6)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看\(c.category.name)明细")
                }
            }
        }
        .padding(12)
        .cardStyle(radius: 16)
    }

    // MARK: - AI 分析

    private var insightCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accent)
                Text("AI 分析")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.appText)
                Spacer()
            }
            if analyzing {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("AI 正在分析你的花销…")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.appText2)
                }
            } else if store.expenseInsight.isEmpty {
                Text("让 AI 结合本周 / 上周 / 本月 / 上月的数据、每天的趋势和分类占比，帮你总结金额变化、消费习惯，并给出几条省钱的建议。")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.appText2)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(store.expenseInsight)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.appText)
                    .lineSpacing(5)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                runAnalysis()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    Text(store.expenseInsight.isEmpty ? "让 AI 分析我的花销" : "重新分析")
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [.accent, .accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                )
            }
            .buttonStyle(.plain)
            .disabled(analyzing || sending || store.expenses.isEmpty)
            .opacity((analyzing || sending || store.expenses.isEmpty) ? 0.5 : 1)
        }
        .padding(12)
        .cardStyle(radius: 16)
    }

    private func runAnalysis() {
        guard !analyzing, !sending else { return }
        inputFocused = false
        analyzing = true
        Task {
            let msg = await store.analyzeExpenses()
            analyzing = false
            if msg.hasPrefix("⚠️") || msg.hasPrefix("AI ") || msg.hasPrefix("还没有") {
                store.showToast(msg, 3600)
            }
        }
    }

    // MARK: - 明细列表

    struct ExpenseDayGroup: Identifiable {
        let date: String
        let items: [ExpenseRecord]
        var id: String { date }
    }

    private func groupByDate(_ list: [ExpenseRecord]) -> [ExpenseDayGroup] {
        var order: [String] = []
        var map: [String: [ExpenseRecord]] = [:]
        for r in list {
            if map[r.date] == nil { order.append(r.date) }
            map[r.date, default: []].append(r)
        }
        return order.map { ExpenseDayGroup(date: $0, items: map[$0] ?? []) }
    }

    private func recordsSection(groups: [ExpenseDayGroup]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("明细")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.appText)
                Text("\(store.expenses.count) 笔")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.appText3)
                Spacer()
                if store.expenses.count > 60 {
                    Text("显示最近 60 笔")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appText3)
                }
                Button {
                    confirmClearExpenses = true
                } label: {
                    Text("清空全部")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xff8a82))
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xff453a).opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Text(dayTitle(g.date))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.appText2)
                        Text(DateUtil.weekendName(g.date))
                            .font(.system(size: 12))
                            .foregroundStyle(Color.appText3)
                        Spacer()
                        Text("合计 \(ExpenseStats.money(g.items.reduce(0) { $0 + $1.amount }))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.appText2)
                    }
                    .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        ForEach(Array(g.items.enumerated()), id: \.element.id) { idx, r in
                            SwipeRow(rowID: r.id, openID: $openRecordID, onTap: { _ in
                                if openRecordID != nil {
                                    closeSwipeRow($openRecordID)
                                } else {
                                    editingRecord = r
                                }
                            }, onDelete: {
                                store.deleteExpense(id: r.id)
                            }) {
                                ExpenseLine(record: r, showTopLine: idx > 0)
                            }
                        }
                    }
                    .background(Color.card)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(Color.line, lineWidth: 1)
                    )
                }
            }
        }
    }

    private func dayTitle(_ ds: String) -> String {
        let today = DateUtil.todayStr()
        if ds == today { return "今天 · \(shortDate(ds))" }
        if ds == DateUtil.addDays(today, -1) { return "昨天 · \(shortDate(ds))" }
        return shortDate(ds)
    }

    // MARK: - 底部输入栏

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Menu {
                Button {
                    // 等菜单收起后再弹系统相册选择器，否则会被菜单的收起动画吞掉
                    inputFocused = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openPhotoPicker()
                    }
                } label: {
                    Label("从相册选账单截图 / 图片", systemImage: "photo.on.rectangle")
                }
                Button {
                    inputFocused = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openVideoPicker()
                    }
                } label: {
                    Label("从相册选视频（1 分钟内）", systemImage: "video")
                }
            } label: {
                Image(systemName: "doc.text.viewfinder")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x9db8ff))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color.card))
                    .overlay(Circle().strokeBorder(Color.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(sending)
            .accessibilityLabel("发账单截图或视频给 AI 记账")

            TextField("记一笔：午饭 15 · 打车 23.5 · 也可以发账单截图/视频", text: $input, axis: .vertical)
                .focused($inputFocused)
                .lineLimit(1...4)
                .font(.system(size: 15))
                .foregroundStyle(Color.appText)
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color(hex: 0x090a12).opacity(0.78)))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))

            Button {
                let t = input
                Task { await submit(t) }
            } label: {
                ZStack {
                    Circle().fill(LinearGradient(colors: [.accent, .accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                    if sending {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 42, height: 42)
                .opacity(canSend ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        // 键盘收起时给底部标签栏让位；键盘弹出时标签栏已收起，输入栏直接贴着键盘
        .padding(.bottom, inputFocused ? 8 : 78)
        .animation(.easeOut(duration: 0.2), value: inputFocused)
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(Rectangle().fill(Color.line).frame(height: 1), alignment: .top)
    }

    private var canSend: Bool {
        !sending && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit(_ text: String) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !sending else { return }
        input = ""
        inputFocused = false
        sending = true
        let msg = await store.addExpensesFromText(t)
        sending = false
        if !msg.isEmpty { store.showToast(msg, 3200) }
    }

    private func openPhotoPicker() {
        pickedItems = []
        if inputFocused {
            inputFocused = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showPhotoPicker = true
            }
        } else {
            showPhotoPicker = true
        }
    }

    private func openVideoPicker() {
        pickedVideo = nil
        if inputFocused {
            inputFocused = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showVideoPicker = true
            }
        } else {
            showVideoPicker = true
        }
    }

    /// 收到视频：检查 ≤ 1 分钟 → 本地均匀截几帧画面 → 让 AI 识别里面的消费记录并记账（只取画面，不含声音）
    private func handleVideo(_ item: PhotosPickerItem) async {
        guard !sending else { return }
        inputFocused = false
        sending = true
        do {
            guard let video = try await item.loadTransferable(type: PickedVideoFile.self) else {
                sending = false
                store.showToast("视频读取失败，换一个试试", 3000)
                return
            }
            defer { try? FileManager.default.removeItem(at: video.url) }
            let dur = await VideoFrames.duration(of: video.url)
            guard VideoFrames.isWithinLimit(dur) else {
                sending = false
                if dur > VideoFrames.maxDuration + VideoFrames.durationTolerance {
                    store.showToast("这个视频有 \(Int(dur.rounded())) 秒，超过 1 分钟了\n先剪到 1 分钟以内再发", 3600)
                } else {
                    store.showToast("视频读取失败，换一个试试", 3000)
                }
                return
            }
            let frames = await VideoFrames.extractFrames(from: video.url)
            guard !frames.isEmpty else {
                sending = false
                store.showToast("没能从这个视频里读取画面", 3000)
                return
            }
            let msg = await store.addExpensesFromVideo(frames, duration: dur)
            sending = false
            if !msg.isEmpty { store.showToast(msg, 3800) }
        } catch {
            sending = false
            store.showToast("视频读取失败：\(error.localizedDescription)", 3400)
        }
    }
}

// MARK: - 花销行

private func shortDate(_ ds: String) -> String {
    let p = ds.split(separator: "-")
    guard p.count == 3, let m = Int(p[1]), let d = Int(p[2]) else { return ds }
    return "\(m)月\(d)日"
}

private struct ExpenseLine: View {
    let record: ExpenseRecord
    var showTopLine: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            if showTopLine {
                Rectangle()
                    .fill(Color.line)
                    .frame(height: 1)
                    .padding(.leading, 56)
            }
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(record.category.color.opacity(0.18))
                        .frame(width: 34, height: 34)
                    Image(systemName: record.category.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(record.category.color)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.note.isEmpty ? record.category.name : record.note)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Color.appText)
                        .lineLimit(1)
                    Text(record.note.isEmpty ? shortDate(record.date) : "\(record.category.name) · \(shortDate(record.date))")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.appText2)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(ExpenseStats.money(record.amount))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.appText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .background(Color.card)
    }
}

// MARK: - 编辑花销

struct ExpenseEditorSheet: View {
    @EnvironmentObject var store: PlanStore
    @Environment(\.dismiss) private var dismiss
    @State private var record: ExpenseRecord
    @State private var amountText: String

    init(record: ExpenseRecord) {
        _record = State(initialValue: record)
        _amountText = State(initialValue: ExpenseStats.plainNumber(record.amount))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 6) {
                        Text("¥")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color.appText2)
                        TextField("0", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 22, weight: .bold))
                    }
                } header: {
                    Text("金额")
                }

                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                        ForEach(ExpenseCategory.allCases) { c in
                            Button {
                                record.category = c
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: c.icon).font(.system(size: 12))
                                    Text(c.name).font(.system(size: 13, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .foregroundStyle(record.category == c ? c.color : Color.appText2)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(record.category == c ? c.color.opacity(0.18) : Color.white.opacity(0.05)))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(record.category == c ? c.color.opacity(0.6) : Color.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("分类")
                }

                Section {
                    DatePicker("日期", selection: dateBinding, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                } header: {
                    Text("日期")
                }

                Section {
                    TextField("备注（比如：午饭、打车）", text: $record.note)
                } header: {
                    Text("备注")
                }

                Section {
                    Button(role: .destructive) {
                        store.deleteExpense(id: record.id)
                        dismiss()
                    } label: {
                        Text("删除这条记录")
                    }
                }
            }
            .navigationTitle("编辑花销")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }.fontWeight(.semibold)
                }
            }
        }
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { DateUtil.parseDate(record.date) ?? Date() },
            set: { record.date = DateUtil.fmtDate($0) }
        )
    }

    private func save() {
        let cleaned = amountText
            .replacingOccurrences(of: "¥", with: "")
            .replacingOccurrences(of: "￥", with: "")
            .replacingOccurrences(of: "元", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let amt = Double(cleaned), amt > 0, amt <= 1_000_000 else {
            store.showToast("金额不对，填一个大于 0 的数字")
            return
        }
        record.amount = amt
        store.updateExpense(record)
        dismiss()
    }
}

// MARK: - 分类明细跳转目标

struct CategoryDetailTarget: Identifiable {
    let category: ExpenseCategory
    let period: String
    let from: String
    let to: String
    var id: String { "\(category.rawValue)|\(period)|\(from)|\(to)" }
}

// MARK: - 分类明细页（点分类占比里的某一类 → 把同一类的花销放一块看）

struct CategoryDetailSheet: View {
    @EnvironmentObject var store: PlanStore
    @Environment(\.dismiss) private var dismiss
    let target: CategoryDetailTarget
    @State private var editingRecord: ExpenseRecord? = nil
    @State private var openRecordID: String? = nil

    private struct DayGroup: Identifiable {
        let date: String
        let items: [ExpenseRecord]
        var id: String { date }
    }

    private var records: [ExpenseRecord] {
        store.expenses
            .filter { $0.category == target.category && $0.date >= target.from && $0.date <= target.to }
            .sorted { a, b in
                if a.date != b.date { return a.date > b.date }
                return a.createdAt > b.createdAt
            }
    }

    private func grouped(_ list: [ExpenseRecord]) -> [DayGroup] {
        var order: [String] = []
        var map: [String: [ExpenseRecord]] = [:]
        for r in list {
            if map[r.date] == nil { order.append(r.date) }
            map[r.date, default: []].append(r)
        }
        return order.map { DayGroup(date: $0, items: map[$0] ?? []) }
    }

    var body: some View {
        let list = records
        let groups = grouped(list)
        let total = list.reduce(0) { $0 + $1.amount }
        let cat = target.category
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(cat.color.opacity(0.2))
                                .frame(width: 46, height: 46)
                            Image(systemName: cat.icon)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(cat.color)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(cat.name) · \(target.period)")
                                .font(.system(size: 17, weight: .heavy))
                                .foregroundStyle(Color.appText)
                            Text("\(shortDate(target.from)) – \(shortDate(target.to)) · \(list.count) 笔")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Color.appText2)
                        }
                        Spacer(minLength: 4)
                        Text(ExpenseStats.money(total))
                            .font(.system(size: 19, weight: .heavy))
                            .foregroundStyle(Color.appText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .padding(14)
                    .cardStyle(radius: 16)

                    if list.isEmpty {
                        Text("这段时间没有「\(cat.name)」的花销")
                            .font(.system(size: 13.5))
                            .foregroundStyle(Color.appText3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    } else {
                        Text("同一类的花销都放在这里 · 点一条可改，左滑可删除")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.appText3)
                            .padding(.horizontal, 4)
                        ForEach(groups) { g in
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 6) {
                                    Text(dayTitle(g.date))
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(Color.appText2)
                                    Text(DateUtil.weekendName(g.date))
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color.appText3)
                                    Spacer()
                                    Text("合计 \(ExpenseStats.money(g.items.reduce(0) { $0 + $1.amount }))")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Color.appText2)
                                }
                                .padding(.horizontal, 4)
                                VStack(spacing: 0) {
                                    ForEach(Array(g.items.enumerated()), id: \.element.id) { idx, r in
                                        SwipeRow(rowID: r.id, openID: $openRecordID, onTap: { _ in
                                            if openRecordID != nil {
                                                closeSwipeRow($openRecordID)
                                            } else {
                                                editingRecord = r
                                            }
                                        }, onDelete: {
                                            store.deleteExpense(id: r.id)
                                        }) {
                                            ExpenseLine(record: r, showTopLine: idx > 0)
                                        }
                                    }
                                }
                                .background(Color.card)
                                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .strokeBorder(Color.line, lineWidth: 1)
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .background(Color.appBg.ignoresSafeArea())
            .navigationTitle("\(cat.name)明细")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $editingRecord) { rec in
                ExpenseEditorSheet(record: rec).environmentObject(store)
            }
        }
        .preferredColorScheme(.dark)
        .tint(Color.accent)
    }

    private func dayTitle(_ ds: String) -> String {
        let today = DateUtil.todayStr()
        if ds == today { return "今天 · \(shortDate(ds))" }
        if ds == DateUtil.addDays(today, -1) { return "昨天 · \(shortDate(ds))" }
        return shortDate(ds)
    }
}
