import SwiftUI

// MARK: - 日程卡片

struct EventCard: View {
    let item: PlanItem

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.card)
            HStack(alignment: .center, spacing: 12) {
                timeColumn
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        if item.important {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(hex: 0xffcf5c))
                        }
                        Text(item.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.appText)
                            .multilineTextAlignment(.leading)
                    }
                    HStack(spacing: 8) {
                        CategoryPill(category: item.category)
                        if !item.location.isEmpty {
                            Label(item.location, systemImage: "mappin.and.ellipse")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.appText2)
                                .lineLimit(1)
                        }
                        if item.repeatRule != .none {
                            Text("↻ \(item.repeatRule.shortName)")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.appText3)
                        }
                        SyncBadge(item: item)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 11)

            Rectangle()
                .fill(item.category.color)
                .frame(width: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.line, lineWidth: 1)
        )
    }

    private var timeColumn: some View {
        Group {
            if item.allDay || item.start.isEmpty {
                Text("全天")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.appText2)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.start)
                        .font(.system(size: 16.5, weight: .heavy))
                        .foregroundStyle(Color.appText)
                    Text(item.end.isEmpty ? DateUtil.addMinutes(item.start, 60) : item.end)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appText3)
                }
            }
        }
        .frame(width: 54, alignment: .leading)
    }
}

// MARK: - 待办行

struct TodoRow: View {
    let item: PlanItem
    let onToggle: () -> Void
    let onTap: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Button(action: onToggle) {
                ZStack {
                    if item.done {
                        Circle().fill(Color.ok).frame(width: 26, height: 26)
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(Color(hex: 0x06210c))
                    } else {
                        Circle()
                            .strokeBorder(item.category.color.opacity(0.9), lineWidth: 2)
                            .frame(width: 26, height: 26)
                    }
                }
                .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 16, weight: item.done ? .regular : .semibold))
                    .foregroundStyle(item.done ? Color.appText3 : Color.appText)
                    .strikethrough(item.done, color: Color.appText3)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 8) {
                    if !item.date.isEmpty {
                        let overdue = item.date < DateUtil.todayStr() && !item.done
                        Text("\(overdue ? "已逾期 · " : "")\(DateUtil.dateMeta(item.date)) \(item.start.isEmpty ? "全天" : item.start)")
                            .font(.system(size: 12, weight: overdue ? .semibold : .regular))
                            .foregroundStyle(overdue ? Color(hex: 0xff7b72) : Color.appText2)
                    }
                    if item.repeatRule != .none {
                        Text("↻ \(item.repeatRule.shortName)")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.appText3)
                    }
                    CategoryPill(category: item.category)
                    if item.important {
                        Text("★ 重要")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xffcf5c))
                    }
                    SyncBadge(item: item)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(Color.card)
    }
}

struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            ZStack {
                Circle().fill(Color.ok).frame(width: 26, height: 26)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color(hex: 0x06210c))
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.appText3)
                    .strikethrough(true, color: Color.appText3)
                HStack(spacing: 8) {
                    Text("\(DateUtil.fmtStamp(entry.completedAt)) 完成")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.appText2)
                    Text("↻ 重复任务")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.appText3)
                    CategoryPill(category: entry.category)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(Color.card)
    }
}

/// 一整个卡片里的待办列表（自动加分隔线；每一行都可以往左滑删除）
struct TodoList: View {
    let items: [PlanItem]
    let onToggle: (String) -> Void
    let onOpen: (String) -> Void
    let onDelete: (String) -> Void
    @State private var openID: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, it in
                SwipeTodoRow(
                    item: it,
                    showTopLine: idx > 0,
                    openID: $openID,
                    onToggle: { onToggle(it.id) },
                    onOpen: { onOpen(it.id) },
                    onDelete: { onDelete(it.id) }
                )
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

// MARK: - 小标签

struct CategoryPill: View {
    let category: PlanCategory

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(category.color).frame(width: 6, height: 6)
            Text(category.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(category.color)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }
}

struct SyncBadge: View {
    let item: PlanItem

    var body: some View {
        Group {
            if item.isSynced && item.syncDirty {
                Text("● 待重写")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.warn)
            } else if item.isSynced {
                Text(item.type == .todo ? "✓ 提醒" : "✓ 日历")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: 0x6fd68b))
            }
        }
    }
}

struct FilterChip: View {
    let title: String
    let color: Color?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let color {
                    Circle().fill(color).frame(width: 7, height: 7)
                }
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(selected ? Color(hex: 0xc5d6ff) : Color.appText2)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(Capsule().fill(selected ? Color.accent.opacity(0.2) : Color.card))
            .overlay(Capsule().strokeBorder(selected ? Color.accent.opacity(0.55) : Color.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 分区标题 / 占位

struct SectionHeader: View {
    let title: String
    var count: Int? = nil
    var tint: Color = .appText2
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tint)
                if let count {
                    Text("\(count)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color.appText3)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
            }
            Spacer(minLength: 4)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }
}

struct EmptyLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Color.appText3)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.line2, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            )
    }
}

// MARK: - 快速添加预览

struct DraftPreview: View {
    let draft: ParsedDraft

    var body: some View {
        Group {
            if draft.raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("例：明天 8:00 高数课 · 周三 14:00 社团活动 @图书馆 · 周五 18:00 取快递 #生活 · 每天 7:30 背单词")
                    .foregroundStyle(Color.appText3)
            } else if draft.title.isEmpty {
                Text("还差要做什么 —— 在日期时间后面写上内容，例如「明天 8:00 高数课」")
                    .foregroundStyle(Color.warn)
            } else {
                previewText
            }
        }
        .font(.system(size: 13))
        .lineLimit(2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var previewText: Text {
        var t = Text("→ ")
        t = t + Text(draft.type == .todo ? "待办 " : "日程 ").foregroundStyle(draft.type == .todo ? Color.accent : Color.accent2)
        t = t + Text("\(whenText(draft))  ").foregroundStyle(Color.appText2)
        t = t + Text("● \(draft.category.name) ").foregroundStyle(draft.category.color)
        if draft.repeatRule != .none {
            t = t + Text("↻ \(draft.repeatRule.shortName) ").foregroundStyle(Color.appText2)
        }
        if draft.important {
            t = t + Text("★ 重要 ").foregroundStyle(Color(hex: 0xffcf5c))
        }
        if !draft.location.isEmpty {
            t = t + Text("📍 \(draft.location) ").foregroundStyle(Color.appText2)
        }
        t = t + Text(draft.title).foregroundStyle(Color.appText).fontWeight(.semibold)
        return t
    }
}

struct SettingDivider: View {
    var body: some View {
        Rectangle().fill(Color.line).frame(height: 1)
    }
}
