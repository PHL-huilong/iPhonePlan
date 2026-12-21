import SwiftUI
import UIKit

/// 「控制」页弹出的 AI 管家问答图层：从页面上方滑下来，像聊天一样问花销相关的问题。
struct ControlAIChatPanel: View {
    @EnvironmentObject var store: PlanStore
    let onClose: () -> Void

    @State private var messages: [Msg] = []
    @State private var input = ""
    @State private var sending = false
    @FocusState private var focused: Bool

    struct Msg: Identifiable {
        let id = UUID()
        let role: String   // "user" / "assistant"
        let text: String
        var isError = false
    }

    private let chips: [String] = [
        "这个月花了多少？",
        "哪类花得最多？",
        "这周比上周多花了多少？",
        "按现在的花法，月底大概会花多少？",
        "帮我看看哪些地方可以省",
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty {
                            emptyState
                        }
                        ForEach(messages) { m in
                            bubble(m).id(m.id)
                        }
                        if sending {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("AI 管家正在想…")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.appText3)
                            }
                            .padding(.leading, 4)
                            .id("thinking")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.immediately)
                .simultaneousGesture(TapGesture().onEnded { focused = false })
                .onChange(of: messages.count) { _, _ in scrollToBottom(proxy) }
                .onChange(of: sending) { _, v in
                    if v, let last = messages.last {
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            inputBar
        }
        .background(
            UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26, style: .continuous)
                .fill(Color(hex: 0x141522))
                .ignoresSafeArea(edges: .top)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
        )
        .overlay(
            UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26, style: .continuous)
                .strokeBorder(Color.line2, lineWidth: 1)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        )
    }

    // MARK: 顶部

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color.accent.opacity(0.18)).frame(width: 34, height: 34)
                Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.accent)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("AI 管家")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(Color.appText)
                Text("问花销、预算、习惯，AI 结合你的账单回答")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.appText2)
            }
            Spacer(minLength: 4)
            if !messages.isEmpty {
                Button("清空") {
                    messages.removeAll()
                    sending = false
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.appText2)
                .buttonStyle(.plain)
            }
            Button {
                focused = false
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Color.appText3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭 AI 管家")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(
            Rectangle().fill(Color(hex: 0x141522)).ignoresSafeArea(edges: .top)
        )
        .overlay(Rectangle().fill(Color.line).frame(height: 1), alignment: .bottom)
    }

    // MARK: 空状态 + 推荐问题

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("有什么想问我？")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(Color.appText)
            Text("我会看你现在所有的花销记录（今日/本周/本月、上周/上月对比、每天趋势、分类占比）来回答，比如能花多少、哪类超了、怎么省。")
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(chips, id: \.self) { c in
                    Button {
                        Task { await send(c) }
                    } label: {
                        Text(c)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(hex: 0xc5d6ff))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 11).fill(Color.accent.opacity(0.14)))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.accent.opacity(0.30), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .cardStyle(radius: 16)
    }

    // MARK: 气泡

    @ViewBuilder
    private func bubble(_ m: Msg) -> some View {
        if m.role == "user" {
            HStack {
                Spacer(minLength: 44)
                Text(m.text)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(colors: [.accent, .accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .textSelection(.enabled)
            }
        } else {
            HStack(alignment: .top, spacing: 8) {
                ZStack {
                    Circle().fill(Color.accent.opacity(0.18)).frame(width: 28, height: 28)
                    Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.accent)
                }
                Text(m.text)
                    .font(.system(size: 15))
                    .foregroundStyle(m.isError ? Color(hex: 0xffd28f) : Color.appText)
                    .lineSpacing(4)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(m.isError ? Color.warn.opacity(0.35) : Color.line, lineWidth: 1)
                    )
            }
            .padding(.trailing, 24)
        }
    }

    // MARK: 输入栏

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("问问你的花销，比如：这个月哪类花得最多？", text: $input, axis: .vertical)
                .focused($focused)
                .lineLimit(1...4)
                .font(.system(size: 15.5))
                .foregroundStyle(Color.appText)
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color(hex: 0x090a12).opacity(0.78)))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))

            Button {
                let t = input
                Task { await send(t) }
            } label: {
                ZStack {
                    Circle().fill(LinearGradient(colors: [.accent, .accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                    if sending {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.up").font(.system(size: 17, weight: .heavy)).foregroundStyle(.white)
                    }
                }
                .frame(width: 42, height: 42)
                .opacity(canSend ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Rectangle().fill(Color(hex: 0x141522)).ignoresSafeArea(edges: .bottom))
        .overlay(Rectangle().fill(Color.line).frame(height: 1), alignment: .top)
    }

    private var canSend: Bool {
        !sending && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        messages.append(Msg(role: "user", text: text))
        input = ""
        focused = false
        sending = true
        let reply = await store.askExpensesQuestion(text)
        sending = false
        if !reply.isEmpty {
            messages.append(Msg(role: "assistant", text: reply, isError: reply.hasPrefix("⚠️")))
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if sending {
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("thinking", anchor: .bottom) }
            } else if let last = messages.last {
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }
}
