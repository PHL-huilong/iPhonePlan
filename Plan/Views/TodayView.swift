import SwiftUI

struct TodayView: View {
    @EnvironmentObject var store: PlanStore
    let onOpenSettings: () -> Void
    let onOpenAI: (String) -> Void

    @State private var editorTarget: EditorTarget? = nil
    @State private var showDoneToday = false
    @State private var doneOpenID: String? = nil
    @State private var eventOpenID: String? = nil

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
                    subtitle: "今天 \(evs.count) 项日程 · \(overdue.count + todays.count + anytime.count) 件待办",
                    trailing: AnyView(
                        Button {
                            onOpenAI("给我今天的简报：今天要做什么、哪些已逾期、各要注意什么，简短一点。")
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color(hex: 0x9db8ff))
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(Color.card))
                                .overlay(Circle().strokeBorder(Color.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    )
                )

                // 快捷入口（手工快速添加框已去掉：添加/提问/修改统一在底部「AI」页一句话完成）
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        aiShortcut("✨ 今日简报") {
                            onOpenAI("给我今天的简报：今天要做什么、哪些已逾期、各要注意什么，简短一点。")
                        }
                        aiShortcut("📝 今日复盘") {
                            onOpenAI("帮我复盘今天：完成了什么、没完成什么，给点鼓励和建议，简短一点。")
                        }
                        aiShortcut("＋ 一句话记") {
                            onOpenAI("")
                        }
                        Spacer(minLength: 0)
                    }
                    if !store.aiConfigured {
                        Text("AI 还没开启：到「设置 → AI 智能助手」填好 API Key，就能在底部「AI」页一句话记计划、提问或改计划。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.appText3)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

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
                            SwipeEventCard(
                                item: it,
                                openID: $eventOpenID,
                                onOpen: { editorTarget = .existing(it.id) },
                                onDelete: { store.delete(id: it.id) }
                            )
                        }
                    }
                }

                // 待办
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "待办")
                    if !overdue.isEmpty {
                        SectionHeader(title: "已逾期", count: overdue.count, tint: Color(hex: 0xff8a82))
                        TodoList(items: overdue, onToggle: { store.toggleDone(id: $0) }, onOpen: { editorTarget = .existing($0) }, onDelete: { store.delete(id: $0) })
                    }
                    SectionHeader(title: "今日待办", count: todays.count, actionTitle: "＋ 新建待办", action: {
                        editorTarget = .new(.todo)
                    })
                    if todays.isEmpty {
                        EmptyLine(text: "今天没有待办")
                    } else {
                        TodoList(items: todays, onToggle: { store.toggleDone(id: $0) }, onOpen: { editorTarget = .existing($0) }, onDelete: { store.delete(id: $0) })
                    }
                    if !anytime.isEmpty {
                        SectionHeader(title: "随时", count: anytime.count)
                        TodoList(items: anytime, onToggle: { store.toggleDone(id: $0) }, onOpen: { editorTarget = .existing($0) }, onDelete: { store.delete(id: $0) })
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

    private func aiShortcut(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(hex: 0xc5d6ff))
                .padding(.horizontal, 11)
                .frame(height: 32)
                .background(Capsule().fill(Color.accent.opacity(0.16)))
                .overlay(Capsule().strokeBorder(Color.accent.opacity(0.32), lineWidth: 1))
        }
        .buttonStyle(.plain)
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
                    ForEach(Array(doneToday.enumerated()), id: \.element.id) { idx, it in
                        SwipeTodoRow(
                            item: it,
                            showTopLine: idx > 0,
                            openID: $doneOpenID,
                            onToggle: { store.toggleDone(id: it.id) },
                            onOpen: { editorTarget = .existing(it.id) },
                            onDelete: { store.delete(id: it.id) }
                        )
                    }
                    ForEach(Array(histToday.enumerated()), id: \.element.id) { idx, h in
                        if !doneToday.isEmpty || idx > 0 {
                            Rectangle().fill(Color.line).frame(height: 1).padding(.leading, 49)
                        }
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
