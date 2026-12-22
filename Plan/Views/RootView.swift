import SwiftUI
import UIKit

enum AppTab: String, CaseIterable {
    case today, todos, schedule, control, ai, settings

    var title: String {
        switch self {
        case .today: return "今天"
        case .todos: return "待办"
        case .schedule: return "日程"
        case .control: return "控制"
        case .ai: return "AI"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .today: return "calendar.badge.checkmark"
        case .todos: return "checkmark.circle"
        case .schedule: return "calendar"
        case .control: return "chart.bar.xaxis"
        case .ai: return "sparkles"
        case .settings: return "gearshape"
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: PlanStore
    @State private var tab: AppTab = .today
    @State private var keyboardVisible = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.appBg.ignoresSafeArea()

            // 可以左右滑动切换页面，也可以点底部标签切换（底部标签栏上按住左右滑也能切）
            TabView(selection: $tab) {
                TodayView(onOpenSettings: { tab = .settings }, onOpenAI: { prompt in
                    store.pendingAIPrompt = prompt
                    tab = .ai
                })
                .tag(AppTab.today)
                TodosView()
                    .tag(AppTab.todos)
                ScheduleView()
                    .tag(AppTab.schedule)
                ControlView()
                    .tag(AppTab.control)
                AIChatView()
                    .tag(AppTab.ai)
                SettingsView()
                    .tag(AppTab.settings)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 0) {
                Spacer()
                TabBar(selection: $tab)
                    // 键盘弹出时把底部标签栏收起来，免得挡住输入栏和 AI 页的建议
                    .opacity(keyboardVisible ? 0 : 1)
                    .allowsHitTesting(!keyboardVisible)
            }

            if let msg = store.toastMessage {
                ToastView(message: msg)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 86)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
        .animation(.easeOut(duration: 0.2), value: keyboardVisible)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        // 快捷指令可以「打开 URL」直接跳到某一页，例如 plan://control、plan://ai
        .onOpenURL { url in
            guard url.scheme == "plan" else { return }
            let target = ((url.host ?? "") + url.path).lowercased()
            if target.contains("control") { withAnimation { tab = .control } }
            else if target.contains("ai") { withAnimation { tab = .ai } }
            else if target.contains("today") { withAnimation { tab = .today } }
            else if target.contains("todos") { withAnimation { tab = .todos } }
            else if target.contains("schedule") { withAnimation { tab = .schedule } }
            else if target.contains("settings") { withAnimation { tab = .settings } }
        }
        .task {
            await store.bootstrap()
        }
    }
}

struct TabBar: View {
    @Binding var selection: AppTab
    @State private var barWidth: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { t in
                Button {
                    selection = t
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon)
                            .font(.system(size: 21, weight: .medium))
                            .frame(height: 24)
                        Text(t.title)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 7)
                    .padding(.bottom, 3)
                    .foregroundStyle(selection == t ? Color.accent : Color.appText3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(
            GeometryReader { g in
                Color.clear
                    .onAppear { barWidth = g.size.width }
                    .onChange(of: g.size.width) { _, w in barWidth = w }
            }
        )
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(
            Rectangle().fill(Color.line).frame(height: 1),
            alignment: .top
        )
        // 像网页版右侧分类栏一样「 scrub 」：按住底部标签栏后左右滑，
        // 滑到哪个标签就立刻切到哪一页（不用等松手），滑过中间标签也会经过它。
        .simultaneousGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    let all = AppTab.allCases
                    guard barWidth > 0, !all.isEmpty else { return }
                    let x = min(max(0, value.location.x), barWidth - 0.5)
                    let idx = min(all.count - 1, max(0, Int(x / (barWidth / CGFloat(all.count)))))
                    let t = all[idx]
                    if t != selection { selection = t }
                }
        )
        .sensoryFeedback(.selection, trigger: selection)
    }
}

struct ToastView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(Color.appText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(hex: 0x26283a).opacity(0.97))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.line2, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
    }
}
