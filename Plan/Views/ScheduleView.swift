import SwiftUI

struct ScheduleView: View {
    @EnvironmentObject var store: PlanStore
    @State private var editorTarget: EditorTarget? = nil
    @State private var openID: String? = nil

    private struct DayGroup: Identifiable {
        let date: String
        let items: [PlanItem]
        var id: String { date }
    }

    private func buildGroups() -> [DayGroup] {
        let today = DateUtil.todayStr()
        var groups: [DayGroup] = []
        for i in 0...30 {
            let ds = DateUtil.addDays(today, i)
            let evs = store.events(on: ds)
            if !evs.isEmpty { groups.append(DayGroup(date: ds, items: evs)) }
        }
        return groups
    }

    var body: some View {
        let groups = buildGroups()
        let today = DateUtil.todayStr()
        let hasRepeat = store.items.contains { $0.type == .event && $0.repeatRule != .none }

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "日程", subtitle: "未来 30 天 · \(groups.reduce(0) { $0 + $1.items.count }) 项日程")

                if groups.isEmpty {
                    VStack(spacing: 8) {
                        Text("📅").font(.system(size: 34))
                        (Text("未来 30 天没有日程\n").font(.system(size: 13.5)) +
                         Text("在「今天」页输入「明天 8:00 高数课」试试").font(.system(size: 13.5)).foregroundStyle(Color.appText2))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Color.appText)
                            .lineSpacing(4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 8) {
                            dayHead(g.date, today: today, count: g.items.count)
                            ForEach(g.items) { it in
                                SwipeEventCard(
                                    item: it,
                                    openID: $openID,
                                    onOpen: { editorTarget = .existing(it.id) },
                                    onDelete: { store.delete(id: it.id) }
                                )
                            }
                        }
                    }
                    if hasRepeat {
                        Text("↻ 重复日程在 App 里按规律展开；写入苹果日历时是普通日程，原生里的重复请在日历 App 里设置。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.appText3)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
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
    }

    private func dayHead(_ ds: String, today: String, count: Int) -> some View {
        let diff = DateUtil.diffDays(ds, today)
        let c = DateUtil.cal.dateComponents([.month, .day], from: DateUtil.parseDate(ds) ?? Date())
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(c.month ?? 0)月\(c.day ?? 0)日")
                .font(.system(size: 15.5, weight: .heavy))
                .foregroundStyle(Color.appText)
            Text(DateUtil.weekendName(ds))
                .font(.system(size: 12.5))
                .foregroundStyle(Color.appText2)
            if diff == 0 {
                Text("今天")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 1)
                    .background(Capsule().fill(Color.accent))
            } else if diff == 1 {
                Text("明天")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(hex: 0xa9c0ff))
                    .padding(.horizontal, 7).padding(.vertical, 1)
                    .background(Capsule().fill(Color.accent.opacity(0.22)))
            }
            Spacer()
            Text("\(count) 项")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.appText3)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }
}
