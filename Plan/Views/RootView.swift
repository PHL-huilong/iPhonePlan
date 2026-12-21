import SwiftUI

enum AppTab: String, CaseIterable {
    case today, todos, schedule, ai, settings

    var title: String {
        switch self {
        case .today: return "今天"
        case .todos: return "待办"
        case .schedule: return "日程"
        case .ai: return "AI"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .today: return "calendar.badge.checkmark"
        case .todos: return "checkmark.circle"
        case .schedule: return "calendar"
        case .ai: return "sparkles"
        case .settings: return "gearshape"
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: PlanStore
    @State private var tab: AppTab = .today

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.appBg.ignoresSafeArea()

            // 可以左右滑动切换页面，也可以点底部标签切换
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
        .task {
            await store.bootstrap()
        }
    }
}

struct TabBar: View {
    @Binding var selection: AppTab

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
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(
            Rectangle().fill(Color.line).frame(height: 1),
            alignment: .top
        )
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
