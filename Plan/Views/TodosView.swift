import SwiftUI

struct TodosView: View {
    @EnvironmentObject var store: PlanStore
    @State private var showDone = false
    @State private var catFilter: PlanCategory? = nil
    @State private var editorTarget: EditorTarget? = nil
    @State private var confirmClear = false
    @State private var doneOpenID: String? = nil

    var body: some View {
        let today = DateUtil.todayStr()
        let allOpen = store.items.filter { $0.type == .todo && !$0.done }
        let allDone = store.items.filter { $0.type == .todo && $0.done }
        let filteredOpen = allOpen.filter { catFilter == nil || $0.category == catFilter }
        let filteredDone = allDone.filter { catFilter == nil || $0.category == catFilter }
        let filteredHist = store.history.filter { catFilter == nil || $0.category == catFilter }

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScreenHeader(
                    title: "待办",
                    subtitle: "未完成 \(allOpen.count) 件 · 已完成 \(allDone.count + store.history.count) 件"
                )

                Picker("筛选", selection: $showDone) {
                    Text("未完成 \(allOpen.count)").tag(false)
                    Text("已完成 \(allDone.count + store.history.count)").tag(true)
                }
                .pickerStyle(.segmented)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        FilterChip(title: "全部", color: nil, selected: catFilter == nil) { catFilter = nil }
                        ForEach(PlanCategory.allCases) { c in
                            FilterChip(title: c.name, color: c.color, selected: catFilter == c) { catFilter = c }
                        }
                    }
                    .padding(.vertical, 1)
                }

                if !showDone {
                    let overdue = filteredOpen.filter { !$0.date.isEmpty && $0.date < today }.sorted { ($0.date + $0.start) < ($1.date + $1.start) }
                    let todays = filteredOpen.filter { $0.date == today }
                    let tomorrow = DateUtil.addDays(today, 1)
                    let tmrw = filteredOpen.filter { $0.date == tomorrow }
                    let later = filteredOpen.filter { !$0.date.isEmpty && $0.date > tomorrow }.sorted { ($0.date + $0.start) < ($1.date + $1.start) }
                    let anytime = filteredOpen.filter { $0.date.isEmpty }

                    let any = !(overdue.isEmpty && todays.isEmpty && tmrw.isEmpty && later.isEmpty && anytime.isEmpty)
                    if !any {
                        emptyState(icon: "🎉", text: allOpen.isEmpty ? "没有未完成的待办\n去「今天」页用一句话添加吧" : "这个分类下没有未完成的待办")
                    } else {
                        group("已逾期", overdue, tint: Color(hex: 0xff8a82))
                        group("今天", todays)
                        group("明天", tmrw)
                        group("以后", later)
                        group("随时", anytime)
                    }
                } else {
                    let done = filteredDone.sorted { ($0.doneAt ?? Date.distantPast) > ($1.doneAt ?? Date.distantPast) }
                    let hist = filteredHist.sorted { $0.completedAt > $1.completedAt }
                    let total = done.count + hist.count
                    if total == 0 {
                        emptyState(icon: "🗂️", text: "还没有已完成的待办")
                    } else {
                        SectionHeader(title: "已完成", count: total, actionTitle: "清空已完成", action: { confirmClear = true })
                        VStack(spacing: 0) {
                            ForEach(Array(done.enumerated()), id: \.element.id) { idx, it in
                                SwipeTodoRow(
                                    item: it,
                                    showTopLine: idx > 0,
                                    openID: $doneOpenID,
                                    onToggle: { store.toggleDone(id: it.id) },
                                    onOpen: { editorTarget = .existing(it.id) },
                                    onDelete: { store.delete(id: it.id) }
                                )
                            }
                            ForEach(Array(hist.enumerated()), id: \.element.id) { idx, h in
                                if !done.isEmpty || idx > 0 {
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
            .padding(.horizontal, 14)
            .padding(.bottom, 120)
        }
        .appBackground()
        .sheet(item: $editorTarget) { target in
            EditorView(target: target).environmentObject(store)
        }
        .alert("清空已完成？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { store.clearCompleted() }
        } message: {
            Text("会清掉已完成的待办和重复任务的完成记录；原生提醒事项里已完成的条目不受影响。")
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ items: [PlanItem], tint: Color = .appText2) -> some View {
        if !items.isEmpty {
            SectionHeader(title: title, count: items.count, tint: tint)
            TodoList(items: items, onToggle: { store.toggleDone(id: $0) }, onOpen: { editorTarget = .existing($0) }, onDelete: { store.delete(id: $0) })
        }
    }

    private func emptyState(icon: String, text: String) -> some View {
        VStack(spacing: 8) {
            Text(icon).font(.system(size: 34))
            Text(text)
                .font(.system(size: 13.5))
                .foregroundStyle(Color.appText2)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}
