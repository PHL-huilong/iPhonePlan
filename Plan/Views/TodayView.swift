import SwiftUI

struct TodayView: View {
    @EnvironmentObject var store: PlanStore
    let onOpenSettings: () -> Void

    @State private var input: String = ""
    @State private var mode: ParseMode = .auto
    @State private var catOverride: PlanCategory? = nil
    @State private var editorTarget: EditorTarget? = nil
    @State private var showDoneToday = false
    @FocusState private var inputFocused: Bool

    private var draft: ParsedDraft {
        QuickAddParser.parse(input, mode: mode, catOverride: catOverride)
    }

    var body: some View {
        let today = DateUtil.todayStr()
        let evs = store.events(on: today)
        let openTodos = store.items.filter { $0.type == .todo && !$0.done }
        let overdue = openTodos
            .filter { !$0.date.isEmpty && $0.date < today }
            .sorted { ($0.date + $0.start) < ($1.date + $1.start) }
        let todays = openTodos
            .filter { $0.date == today }
            .sorted { a, b in
                if a.important != b.important { return a.important && !b.important }
                return (DateUtil.minutesOf(a.start) ?? 1440) < (DateUtil.minutesOf(b.start) ?? 1440)
            }
        let anytime = openTodos.filter { $0.date.isEmpty }
        let doneToday = store.items.filter { it in
            guard it.type == .todo, it.done, let d = it.doneAt else { return false }
            return DateUtil.fmtDate(d) == today
        }
        let histToday = store.history.filter { DateUtil.fmtDate($0.completedAt) == today }
        let pending = store.pendingSyncItems.count

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(
                    title: "今天",
                    subtitle: "今天 \(evs.count) 项日程 · \(overdue.count + todays.count + anytime.count) 件待办"
                )

                quickAddCard

                if pending > 0 {
                    syncBanner(count: pending)
                }

                // 今日日程
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "今日日程", count: evs.count, actionTitle: "＋ 新建日程", action: {
                        editorTarget = .new(.event)
                    })
                    if evs.isEmpty {
                        EmptyLine(text: "今天没有日程安排")
                    } else {
                        ForEach(evs) { it in
                            EventCard(item: it)
                                .contentShape(Rectangle())
                                .onTapGesture { editorTarget = .existing(it.id) }
                        }
                    }
                }

                // 待办
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "待办")
                    if !overdue.isEmpty {
                        SectionHeader(title: "已逾期", count: overdue.count, tint: Color(hex: 0xff8a82))
                        TodoList(items: overdue, onToggle: { store.toggleDone(id: $0) }, onOpen: { editorTarget = .existing($0) })
                    }
                    SectionHeader(title: "今日待办", count: todays.count, actionTitle: "＋ 新建待办", action: {
                        editorTarget = .new(.todo)
                    })
                    if todays.isEmpty {
                        EmptyLine(text: "今天没有待办")
                    } else {
                        TodoList(items: todays, onToggle: { store.toggleDone(id: $0) }, onOpen: { editorTarget = .existing($0) })
                    }
                    if !anytime.isEmpty {
                        SectionHeader(title: "随时", count: anytime.count)
                        TodoList(items: anytime, onToggle: { store.toggleDone(id: $0) }, onOpen: { editorTarget = .existing($0) })
                    }
                    if !doneToday.isEmpty || !histToday.isEmpty {
                        doneTodaySection(doneToday: doneToday, histToday: histToday)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .appBackground()
        .sheet(item: $editorTarget) { target in
            EditorView(target: target).environmentObject(store)
        }
    }

    // MARK: 快速添加

    private var quickAddCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("说一句：明天 8:00 高数课", text: $input)
                    .focused($inputFocused)
                    .submitLabel(.done)
                    .onSubmit { addFromInput() }
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.appText)
                    .padding(.horizontal, 13)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(hex: 0x090a12).opacity(0.72)))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))

                Button(action: addFromInput) {
                    Text("添加")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(LinearGradient(colors: [.accent, .accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                        )
                }
                .buttonStyle(.plain)
            }

            DraftPreview(draft: draft)

            HStack(spacing: 8) {
                Picker("类型", selection: $mode) {
                    ForEach(ParseMode.allCases) { m in
                        Text(m.name).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 150)

                Button(action: cycleCategory) {
                    HStack(spacing: 5) {
                        if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Circle().fill(draft.category.color).frame(width: 8, height: 8)
                        }
                        Text(categoryChipText)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(catOverride?.color ?? Color.appText2)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Capsule().fill(Color(hex: 0x090a12).opacity(0.55)))
                    .overlay(Capsule().strokeBorder(Color.line, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                Button("更多…") { openMore() }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accent)
                    .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.card)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [Color.accent.opacity(0.16), Color.accent2.opacity(0.08)], startPoint: .top, endPoint: .bottom))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.accent.opacity(0.32), lineWidth: 1)
        )
    }

    private var categoryChipText: String {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "分类：自动" }
        return catOverride != nil ? "分类·\(draft.category.name)" : "自动·\(draft.category.name)"
    }

    private func cycleCategory() {
        let order: [PlanCategory?] = [nil, .study, .club, .life, .other]
        if let cur = catOverride, let i = order.firstIndex(of: cur) {
            catOverride = order[(i + 1) % order.count]
        } else {
            catOverride = .study
        }
    }

    private func addFromInput() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            inputFocused = true
            return
        }
        let d = QuickAddParser.parse(input, mode: mode, catOverride: catOverride)
        guard !d.title.isEmpty else {
            store.showToast("加上要做什么，例如：明天 8:00 高数课")
            inputFocused = true
            return
        }
        store.add(draft: d)
        input = ""
        catOverride = nil
        inputFocused = true
    }

    private func openMore() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            editorTarget = .new(.todo)
            return
        }
        let d = QuickAddParser.parse(input, mode: mode, catOverride: catOverride)
        guard !d.title.isEmpty else {
            store.showToast("先写上要做什么")
            inputFocused = true
            return
        }
        editorTarget = .draft(d)
    }

    private func syncBanner(count: Int) -> some View {
        HStack(spacing: 10) {
            Text("有 \(count) 条还没有写入苹果原生")
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: 0xffd28f))
            Spacer(minLength: 4)
            Button {
                Task { await store.syncPending() }
            } label: {
                Text("写入原生")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appText)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.card2))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.warn.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.warn.opacity(0.30), lineWidth: 1))
    }

    @ViewBuilder
    private func doneTodaySection(doneToday: [PlanItem], histToday: [HistoryEntry]) -> some View {
        let n = doneToday.count + histToday.count
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showDoneToday.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(showDoneToday ? "▾" : "▸")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.appText3)
                    Text("今天已完成 \(n) 项")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.appText2)
                    Spacer()
                }
                .padding(.horizontal, 4)
                .padding(.top, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showDoneToday {
                VStack(spacing: 0) {
                    ForEach(doneToday) { it in
                        TodoRow(item: it, onToggle: { store.toggleDone(id: it.id) }, onTap: { editorTarget = .existing(it.id) })
                        Rectangle().fill(Color.line).frame(height: 1).padding(.leading, 49)
                    }
                    ForEach(histToday) { h in
                        HistoryRow(entry: h)
                    }
                }
                .background(Color.card)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
            }
        }
    }
}
