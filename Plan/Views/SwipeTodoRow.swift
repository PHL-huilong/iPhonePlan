import SwiftUI
import UIKit

/// 可以往左滑的待办行（仿苹果原生「提醒事项 / 邮件」的左滑效果）：
/// - 往左滑：整行跟着手指走，右边露出红色「删除」按钮；松手吸到滑开或弹回，**不会自己删**；
/// - 点红色「删除」按钮才真正删除（点了才会删，避免滑过头误删）；
/// - 滑开后往右滑 / 点这一行的其他地方 = 收回去；
/// - 点左边圆圈 = 完成/取消完成；点其他位置 = 打开编辑（与原来一致）。
///
/// 手势用 UIKit 的 UIPanGestureRecognizer 盖在行上，因为 SwiftUI 的 DragGesture 没法
/// 既只拦截「横向」拖动、又不影响纵向滚动，也没法让外层分页 TabView 把横滑让给这一行。
struct SwipeTodoRow: View {
    let item: PlanItem
    var showTopLine: Bool = false
    @Binding var openID: String?
    let onToggle: () -> Void
    let onOpen: () -> Void
    let onDelete: () -> Void

    @State private var offset: CGFloat = 0
    @State private var dragging = false

    /// 滑开后露出的删除按钮宽度
    private let revealWidth: CGFloat = 88
    /// 滑过删除按钮后再多拖一点时的橡皮筋余量
    private let maxOverdrag: CGFloat = 14

    private var isOpen: Bool { openID == item.id }
    private var restingOffset: CGFloat { isOpen ? -revealWidth : 0 }

    private var snapAnimation: Animation { .spring(response: 0.34, dampingFraction: 0.86) }

    var body: some View {
        // 前景（待办内容 + 手势层）左右移动；底下固定一层整行红底 + 右侧「删除」按钮，
        // 前景往左滑开后露出。背景用 .background 挂在前景上，尺寸自动跟行高一致。
        VStack(spacing: 0) {
            if showTopLine {
                Rectangle()
                    .fill(Color.line)
                    .frame(height: 1)
                    .padding(.leading, 49)
            }
            TodoRow(item: item, onToggle: onToggle, onTap: onOpen)
        }
        .background(Color.card)
        .overlay(
            RowGestureOverlay(
                isOpen: isOpen,
                onTap: { location in
                    if isOpen {
                        withAnimation(snapAnimation) {
                            openID = nil
                            offset = 0
                        }
                        return
                    }
                    if openID != nil {
                        // 已经有别的行滑开了：这一下只用来把它收回去
                        withAnimation(snapAnimation) { openID = nil }
                        return
                    }
                    // 左边 46pt 是完成圆圈（TodoRow: 左内边距 8 + 圆圈 30 + 间距 11）
                    if location.x <= 46 { onToggle() } else { onOpen() }
                },
                onPanBegan: {
                    dragging = true
                },
                onPanChanged: { dx in
                    dragging = true
                    offset = rubberBanded(restingOffset + dx)
                },
                onPanEnded: { dx, velocityX in
                    dragging = false
                    // 松手后的落点：当前位置 + 按速度往前带一点（0.14 秒）
                    let projected = restingOffset + dx + velocityX * 0.14
                    let shouldOpen = projected < -revealWidth / 2
                    // 注意：这里只决定「滑开还是收回」，永远不在滑动里直接删除
                    withAnimation(snapAnimation) {
                        openID = shouldOpen ? item.id : nil
                        offset = shouldOpen ? -revealWidth : 0
                    }
                },
                onPanCancelled: {
                    dragging = false
                    withAnimation(snapAnimation) {
                        offset = restingOffset
                    }
                }
            )
        )
        .offset(x: offset)
        .background(alignment: .trailing) { deleteBackground }
        .onChange(of: isOpen) { _, open in
            // 别的行被滑开 / 自己被关掉时，跟着收拢或展开
            guard !dragging else { return }
            withAnimation(snapAnimation) {
                offset = open ? -revealWidth : 0
            }
        }
        .sensoryFeedback(.selection, trigger: isOpen)
    }

    /// 往左：0 ~ -revealWidth 跟手；再往左只有很小的橡皮筋阻尼，不会无限拖走
    private func rubberBanded(_ raw: CGFloat) -> CGFloat {
        if raw >= 0 { return 0 }
        if raw >= -revealWidth { return raw }
        let over = -raw - revealWidth
        return -revealWidth - min(maxOverdrag, over * 0.22)
    }

    /// 滑开后露出的底层：整行红底 + 右侧「删除」按钮
    private var deleteBackground: some View {
        ZStack(alignment: .trailing) {
            Color(hex: 0xff453a)
            Button(role: .destructive) {
                deleteNow()
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 15, weight: .semibold))
                    Text("删除")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(width: revealWidth)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除 \(item.title)")
        }
    }

    private func deleteNow() {
        dragging = false
        openID = nil
        offset = 0
        withAnimation(.easeInOut(duration: 0.2)) {
            onDelete()
        }
    }
}

/// 盖在待办行上的透明 UIView：
/// - 点按 → 回调位置（左圈完成 / 其他编辑）
/// - 横向拖动 → 回调位移；纵向拖动直接放行给外层 ScrollView
/// - 外层分页 TabView 的横滑会等这里的手势先失败，所以左滑时页面不会跟着翻页，
///   而从空白处或往右滑（行没滑开时）仍然可以正常切换页面。
private struct RowGestureOverlay: UIViewRepresentable {
    let isOpen: Bool
    let onTap: (CGPoint) -> Void
    let onPanBegan: () -> Void
    let onPanChanged: (CGFloat) -> Void
    let onPanEnded: (_ dx: CGFloat, _ velocityX: CGFloat) -> Void
    let onPanCancelled: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isOpaque = false

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator

        v.addGestureRecognizer(tap)
        v.addGestureRecognizer(pan)
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: RowGestureOverlay

        init(_ parent: RowGestureOverlay) { self.parent = parent }

        @objc func handleTap(_ g: UITapGestureRecognizer) {
            guard let v = g.view else { return }
            parent.onTap(g.location(in: v))
        }

        @objc func handlePan(_ g: UIPanGestureRecognizer) {
            guard let v = g.view else { return }
            switch g.state {
            case .began:
                parent.onPanBegan()
            case .changed:
                parent.onPanChanged(g.translation(in: v).x)
            case .ended:
                let t = g.translation(in: v)
                let vel = g.velocity(in: v)
                parent.onPanEnded(t.x, vel.x)
            case .cancelled, .failed:
                parent.onPanCancelled()
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer, let v = pan.view else { return true }
            let vel = pan.velocity(in: v)
            // 只认横向拖动；纵向交给 ScrollView 滚动
            guard abs(vel.x) > abs(vel.y) * 1.2 else { return false }
            if parent.isOpen {
                // 已经滑开：左右都可以拖（往右收回、往左继续拖一点）
                return abs(vel.x) > 40
            }
            // 没滑开：只认往左滑（往右滑留给分页 TabView 切到上一页）
            return vel.x < -40
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            // 分页 TabView 内部的横向 UIScrollView：让它等我们的行手势先失败
            // （行手势在纵向拖动/往右滑时会立刻失败，所以不影响正常翻页和上下滚动）
            if let sv = other.view as? UIScrollView {
                if sv.isPagingEnabled { return true }
                // 兜底：有些系统版本的翻页容器没开 isPagingEnabled，但内容宽度是屏幕的几倍
                if sv.bounds.width > 0, sv.contentSize.width > sv.bounds.width * 1.5 { return true }
            }
            return false
        }
    }
}
