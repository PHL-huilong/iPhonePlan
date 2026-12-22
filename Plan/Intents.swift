import AppIntents
import Foundation

/// 给 Siri / 快捷指令 / 操作按钮 / 轻点背面 用的「快速记计划」动作
struct QuickAddIntent: AppIntent {
    static var title: LocalizedStringResource = "快速记计划"
    static var description = IntentDescription("一句话记待办或日程，自动识别日期时间和分类，并写进提醒事项或日历")

    @Parameter(title: "内容", requestValueDialog: "要记什么？例如：明天 8 点高数课")
    var text: String

    init() {}

    init(text: String) {
        self.text = text
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = PlanStore.shared
        let draft = QuickAddParser.parse(text)
        guard !draft.title.isEmpty else {
            return .result(dialog: "没听清要记什么，再说一次试试")
        }
        let item = store.add(draft: draft, autoSync: false)
        await store.syncItem(id: item.id)
        let app = item.type == .todo ? "提醒事项" : "日历"
        return .result(dialog: "已记到\(app)：\(summaryLabel(item))")
    }
}

/// 给 Siri / 快捷指令 / 操作按钮 / 轻点背面 / 快捷指令自动化 用的「记一笔花销」动作：
/// 说一句「午饭 15」「昨天打车 23.5」，自动解析并记到「控制」页（配了 AI 会走 AI 解析，没配用本地规则）
struct QuickExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "记一笔花销"
    static var description = IntentDescription("一句话记花销（如：午饭 15、昨天打车 23.5），自动解析并记到「控制」页")

    @Parameter(title: "内容", requestValueDialog: "花了什么钱？例如：午饭 15")
    var text: String

    init() {}

    init(text: String) {
        self.text = text
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .result(dialog: "没听清花销，再说一次试试，比如「午饭 15」") }
        let msg = await PlanStore.shared.addExpensesFromText(t)
        let reply = msg.isEmpty ? "没听清花销，再说一次试试" : msg
        return .result(dialog: "\(reply)")
    }
}

struct PlanShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QuickAddIntent(),
            phrases: [
                "用\(.applicationName)记一下",
                "记到\(.applicationName)",
                "\(.applicationName)快速记",
            ],
            shortTitle: "快速记计划",
            systemImageName: "plus.circle.fill"
        )
        AppShortcut(
            intent: QuickExpenseIntent(),
            phrases: [
                "用\(.applicationName)记一笔账",
                "用\(.applicationName)记花销",
                "\(.applicationName)记账",
            ],
            shortTitle: "记一笔花销",
            systemImageName: "yensign.circle.fill"
        )
    }
}
