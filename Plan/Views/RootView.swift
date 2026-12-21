import SwiftUI
import UIKit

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
        // 按住底部标签栏往左/往右滑：切到下一个/上一个页面
        .simultaneousGesture(
            DragGesture(minimumDistance: 18, coordinateSpace: .local)
                .onEnded { value in
                    let dx = value.translation.width
                    let predicted = value.predictedEndTranslation.width
                    // 快速轻扫时以预测位移为准，慢慢拖以实际位移为准
                    let delta = abs(predicted) > abs(dx) ? predicted : dx
                    guard abs(delta) > 40 else { return }
                    let all = AppTab.allCases
                    guard let idx = all.firstIndex(of: selection) else { return }
                    let next = delta < 0 ? idx + 1 : idx - 1
                    guard all.indices.contains(next) else { return }
                    withAnimation(.easeInOut(duration: 0.22)) { selection = all[next] }
                }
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
