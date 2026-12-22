import SwiftUI

enum EditorTarget: Identifiable {
    case existing(String)
    case draft(ParsedDraft)
    case new(ItemType)

    var id: String {
        switch self {
        case .existing(let id): return "e-\(id)"
        case .draft: return "draft"
        case .new(let t): return "new-\(t.rawValue)"
        }
    }
}

struct EditorView: View {
    @EnvironmentObject var store: PlanStore
    @Environment(\.dismiss) private var dismiss
    let target: EditorTarget

    @State private var item: PlanItem = PlanItem()
    @State private var isNew: Bool = true
    @State private var loaded: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("类型", selection: $item.type) {
                        Text("待办（提醒事项）").tag(ItemType.todo)
                        Text("日程（日历）").tag(ItemType.event)
                    }
                    .pickerStyle(.segmented)
                    TextField("要做什么", text: $item.title)
                        .font(.system(size: 16))
                }

                Section {
                    Toggle("设置日期", isOn: hasDateBinding)
                    if !item.date.isEmpty {
                        DatePicker("日期", selection: dateBinding, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "zh_CN"))
                        Toggle(item.type == .todo ? "设置提醒时间" : "设置开始时间", isOn: hasStartBinding)
                        if !item.start.isEmpty {
                            DatePicker(item.type == .todo ? "提醒时间" : "开始时间", selection: startBinding, displayedComponents: .hourAndMinute)
                                .environment(\.locale, Locale(identifier: "zh_CN"))
                        }
                    }
                    if item.type == .event && !item.start.isEmpty {
                        Toggle("设置结束时间", isOn: hasEndBinding)
                        if !item.end.isEmpty {
                            DatePicker("结束时间", selection: endBinding, displayedComponents: .hourAndMinute)
                                .environment(\.locale, Locale(identifier: "zh_CN"))
                        }
                    }
                    Text(timeHint)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.appText3)
                } header: {
                    Text("时间")
                }

                if item.type == .event {
                    Section {
                        Picker("提醒", selection: eventAlarmBinding) {
                            ForEach(eventAlarmOptions) { opt in
                                Text(opt.title).tag(opt.minutes)
                            }
                        }
                    } header: {
                        Text("闹钟提醒（写入苹果「日历」）")
                    } footer: {
                        Text(item.start.isEmpty
                             ? "全天日程默认当天 09:00 在苹果「日历」里提醒；选「不提醒」就不响。"
                             : "到点在苹果「日历」里推送提醒（和待办一样由系统通知）；也可以选不提醒。")
                    }
                }

                Section {
                    HStack(spacing: 7) {
                        ForEach(PlanCategory.allCases) { c in
                            Button {
                                item.category = c
                            } label: {
                                HStack(spacing: 4) {
                                    Circle().fill(c.color).frame(width: 7, height: 7)
                                    Text(c.name).font(.system(size: 13, weight: .semibold))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .foregroundStyle(item.category == c ? c.color : Color.appText2)
                                .background(Capsule().fill(item.category == c ? c.color.opacity(0.18) : Color.white.opacity(0.05)))
                                .overlay(Capsule().strokeBorder(item.category == c ? c.color.opacity(0.6) : Color.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                    Toggle("★ 标为重要", isOn: $item.important)
                    Picker("重复", selection: $item.repeatRule) {
                        ForEach(RepeatRule.allCases) { r in
                            Text(r.name).tag(r)
                        }
                    }
                } header: {
                    Text("分类")
                }

                if item.type == .event {
                    Section("地点 / 备注") {
                        TextField("地点（可选）", text: $item.location)
                        TextField("备注（可选）", text: $item.notes, axis: .vertical)
                            .lineLimit(2...5)
                    }
                } else {
                    Section("备注") {
                        TextField("备注（可选）", text: $item.notes, axis: .vertical)
                            .lineLimit(2...5)
                    }
                }

                Section("原生同步") {
                    syncSection
                }

                if !isNew && store.items.contains(where: { $0.id == item.id }) {
                    Section {
                        Button(role: .destructive) {
                            let id = item.id
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                store.delete(id: id)
                            }
                        } label: {
                            Text("删除这条\(item.type == .event ? "日程" : "待办")")
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.appBg)
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear(perform: loadIfNeeded)
        }
        .preferredColorScheme(.dark)
        .tint(Color.accent)
    }

    private var navTitle: String {
        let kind = item.type == .event ? "日程" : "待办"
        return (isNew ? "新建" : "编辑") + kind
    }

    private var timeHint: String {
        if item.type == .todo {
            return "不填时间：当天全天到期；填了时间：提醒事项会在那个时间提醒。"
        }
        return "不填开始时间 = 全天日程；结束时间不填，自动设为开始后 \(store.settings.defaultDuration) 分钟。"
    }

    // MARK: 加载

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        switch target {
        case .existing(let id):
            if let it = store.items.first(where: { $0.id == id }) {
                item = it
                isNew = false
            }
        case .draft(let d):
            var it = PlanItem()
            it.type = d.type
            it.title = d.title
            it.notes = d.notes
            it.location = d.type == .event ? d.location : ""
            it.date = d.date
            it.start = d.start
            it.end = d.type == .event ? d.end : ""
            it.allDay = d.start.isEmpty
            it.category = d.category
            it.important = d.important
            it.repeatRule = d.repeatRule
            if it.type == .event && it.date.isEmpty { it.date = DateUtil.todayStr() }
            item = it
            isNew = true
        case .new(let t):
            var it = PlanItem()
            it.type = t
            it.date = DateUtil.todayStr()
            item = it
            isNew = true
        }
    }

    // MARK: 绑定

    private var hasDateBinding: Binding<Bool> {
        Binding(get: { !item.date.isEmpty }, set: { on in
            if on {
                if item.date.isEmpty { item.date = DateUtil.todayStr() }
            } else {
                item.date = ""
                item.start = ""
                item.end = ""
            }
        })
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { DateUtil.parseDate(item.date) ?? Date() },
            set: { d in item.date = DateUtil.fmtDate(d) }
        )
    }

    private func timeBinding(_ keyPath: WritableKeyPath<PlanItem, String>, fallback: String) -> Binding<Date> {
        Binding(
            get: {
                let t = item[keyPath: keyPath]
                return DateUtil.dateTime(date: "2000-01-01", time: t.isEmpty ? fallback : t) ?? Date()
            },
            set: { d in
                let c = DateUtil.cal.dateComponents([.hour, .minute], from: d)
                item[keyPath: keyPath] = "\(DateUtil.pad2(c.hour ?? 9)):\(DateUtil.pad2(c.minute ?? 0))"
            }
        )
    }

    private var hasStartBinding: Binding<Bool> {
        Binding(get: { !item.start.isEmpty }, set: { on in
            if on {
                item.start = "09:00"
            } else {
                item.start = ""
                item.end = ""
            }
        })
    }

    private var startBinding: Binding<Date> { timeBinding(\.start, fallback: "09:00") }

    private var hasEndBinding: Binding<Bool> {
        Binding(get: { !item.end.isEmpty }, set: { on in
            if on {
                let s = item.start.isEmpty ? "09:00" : item.start
                item.end = DateUtil.addMinutes(s, store.settings.defaultDuration)
            } else {
                item.end = ""
            }
        })
    }

    private var endBinding: Binding<Date> { timeBinding(\.end, fallback: "10:00") }

    // MARK: 日程提醒（闹钟）

    private struct AlarmOption: Identifiable {
        let minutes: Int
        let title: String
        var id: Int { minutes }
    }

    private var eventAlarmOptions: [AlarmOption] {
        if item.start.isEmpty {
            return [
                AlarmOption(minutes: -1, title: "不提醒"),
                AlarmOption(minutes: -2, title: "当天 09:00"),
                AlarmOption(minutes: -3, title: "前一天 20:00"),
            ]
        }
        return [
            AlarmOption(minutes: -1, title: "不提醒"),
            AlarmOption(minutes: 0, title: "开始时"),
            AlarmOption(minutes: 5, title: "提前 5 分钟"),
            AlarmOption(minutes: 15, title: "提前 15 分钟"),
            AlarmOption(minutes: 30, title: "提前 30 分钟"),
            AlarmOption(minutes: 60, title: "提前 1 小时"),
            AlarmOption(minutes: 1440, title: "提前 1 天"),
        ]
    }

    private var eventAlarmBinding: Binding<Int> {
        Binding(
            get: {
                let fallback = item.start.isEmpty ? -2 : 15
                let v = item.eventAlarmMinutes ?? fallback
                return eventAlarmOptions.contains(where: { $0.minutes == v }) ? v : fallback
            },
            set: { item.eventAlarmMinutes = $0 }
        )
    }

    // MARK: 原生同步区

    @ViewBuilder
    private var syncSection: some View {
        if isNew {
            Text(store.settings.autoWriteNative
                 ? "保存后会自动写入「\(item.type == .todo ? "提醒事项" : "日历")」"
                 : "自动写入已关闭：只存在 App 里")
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
        } else {
            let saved = store.items.first(where: { $0.id == item.id })
            if let saved {
                let app = saved.type == .todo ? "提醒事项" : "日历"
                HStack {
                    if saved.isSynced {
                        Text(saved.syncDirty ? "● 上次写入后又改过，原生里是旧内容" : "✓ 已写入「\(app)」")
                            .font(.system(size: 12.5))
                            .foregroundStyle(saved.syncDirty ? Color.warn : Color(hex: 0x8fe3a3))
                    } else {
                        Text("○ 还没写入「\(app)」")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.appText2)
                    }
                    Spacer()
                    Button(saved.isSynced ? "重新写入" : "写入\(app)") {
                        Task { await store.syncItem(id: saved.id) }
                    }
                    .font(.system(size: 13, weight: .semibold))
                }
            }
        }
    }

    // MARK: 保存

    private func save() {
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            store.showToast("写一下要做什么")
            return
        }
        item.title = title
        if !item.date.isEmpty && !DateUtil.isValidDate(item.date) { item.date = DateUtil.todayStr() }
        if !item.start.isEmpty && DateUtil.minutesOf(item.start) == nil { item.start = "" }
        if !item.end.isEmpty && DateUtil.minutesOf(item.end) == nil { item.end = "" }

        if item.type == .event {
            if item.date.isEmpty { item.date = DateUtil.todayStr() }
            if !item.start.isEmpty {
                let dur = store.settings.defaultDuration
                if item.end.isEmpty {
                    item.end = DateUtil.addMinutes(item.start, dur)
                } else if let s = DateUtil.minutesOf(item.start), let e = DateUtil.minutesOf(item.end), e <= s {
                    item.end = DateUtil.addMinutes(item.start, dur)
                }
            } else {
                item.end = ""
            }
        } else {
            item.end = ""
            item.location = ""
            if item.repeatRule != .none && item.date.isEmpty { item.date = DateUtil.todayStr() }
        }
        item.allDay = item.start.isEmpty
        store.saveItem(item, isNew: isNew)
        dismiss()
    }
}
