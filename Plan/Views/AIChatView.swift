import SwiftUI

struct AIChatView: View {
    @EnvironmentObject var store: PlanStore
    @State private var messages: [ChatMessage] = []
    @State private var input: String = ""
    @State private var sending = false
    @FocusState private var inputFocused: Bool

    struct ChatMessage: Identifiable {
        let id = UUID()
        let role: String   // "user" / "assistant"
        let text: String
        var isError = false
    }

    private let chips: [String] = [
        "记一下：明天 8:00 高数课",
        "今天有什么？",
        "这周还有哪些没做完？",
        "给我今天的简报",
        "帮我复盘今天完成得怎么样",
        "把「期末复习」拆成 3 天的待办",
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
                                Text("AI 正在想…")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.appText3)
                            }
                            .padding(.leading, 4)
                            .id("thinking")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: sending) { _, v in
                    if v, let last = messages.last {
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            inputBar
        }
        .appBackground()
        .onAppear { consumePendingPrompt() }
        .onChange(of: store.pendingAIPrompt) { _, _ in consumePendingPrompt() }
    }

    // MARK: 顶部

    private var header: some View {
        let configured = store.aiConfigured
        let sub = configured ? "DeepSeek · \(store.settings.aiModel) · 可以问我或让我改计划" : "未配置：去「设置 → AI 智能助手」填 API Key"
        return ScreenHeader(
            title: "AI 助手",
            subtitle: sub,
            trailing: AnyView(
                Group {
                    if !messages.isEmpty {
                        Button("清空") {
                            messages.removeAll()
                            sending = false
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.appText2)
                        .buttonStyle(.plain)
                    }
                }
            )
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    // MARK: 空状态 + 推荐问题

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.accent)
                Text(store.aiConfigured ? "有什么可以帮你？" : "AI 助手还没开启")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.appText)
            }
            Text(store.aiConfigured
                 ? "直接说一句话就能记（比如「明天 8:00 高数课」「周三下午开会要带电脑」）；也可以问计划、让我改/完成/删条目、拆解任务、做每日简报和复盘。"
                 : "先用数据线把新版装好，然后到「设置 → AI 智能助手」填一个 DeepSeek API Key（platform.deepseek.com 申请）。")
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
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
                    .disabled(!store.aiConfigured || sending)
                    .opacity(store.aiConfigured ? 1 : 0.5)
                }
            }
        }
        .padding(14)
        .cardStyle(radius: 18)
        .padding(.top, 4)
    }

    // MARK: 气泡

    @ViewBuilder
    private func bubble(_ m: ChatMessage) -> some View {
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
                VStack(alignment: .leading, spacing: 0) {
                    Text(m.text)
                        .font(.system(size: 15))
                        .foregroundStyle(m.isError ? Color(hex: 0xffd28f) : Color.appText)
                        .lineSpacing(4)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.card)
                )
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
            TextField("说一句话记计划，或问我/让我改…", text: $input, axis: .vertical)
                .focused($inputFocused)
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
        .padding(.bottom, 78)
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(Rectangle().fill(Color.line).frame(height: 1), alignment: .top)
    }

    private var canSend: Bool {
        !sending && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: 逻辑

    private func consumePendingPrompt() {
        guard let p = store.pendingAIPrompt else { return }
        store.pendingAIPrompt = nil
        let t = p.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty {
            // 从「今天」页点「＋ 一句话记」进来：只聚焦输入框，等用户说
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { inputFocused = true }
            return
        }
        Task { await send(p) }
    }

    private func send(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        messages.append(ChatMessage(role: "user", text: text))
        input = ""
        sending = true
        let reply = await store.runAIChat(text)
        sending = false
        if !reply.isEmpty {
            messages.append(ChatMessage(role: "assistant", text: reply, isError: reply.hasPrefix("⚠️")))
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
