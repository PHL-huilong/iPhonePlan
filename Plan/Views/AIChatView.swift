import SwiftUI
import PhotosUI
import UIKit

struct AIChatView: View {
    @EnvironmentObject var store: PlanStore
    @State private var messages: [ChatMessage] = []
    @State private var input: String = ""
    @State private var sending = false
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var showPhotoPicker = false
    @State private var pickedVideo: PhotosPickerItem? = nil
    @State private var showVideoPicker = false
    @State private var cameraImage: UIImage? = nil
    @State private var showCamera = false
    @State private var busyText = "AI 正在想…"
    @FocusState private var inputFocused: Bool

    /// 一次最多发给 AI 的图片张数
    private let maxImagesPerSend = 9

    struct ChatMessage: Identifiable {
        let id = UUID()
        let role: String   // "user" / "assistant"
        let text: String
        var isError = false
        var images: [UIImage] = []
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
                                Text(busyText)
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
                .scrollDismissesKeyboard(.immediately)
                .simultaneousGesture(TapGesture().onEnded { inputFocused = false })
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
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("收起键盘") { inputFocused = false }
                    .font(.system(size: 15, weight: .semibold))
            }
        }
        .onAppear { consumePendingPrompt() }
        .onChange(of: store.pendingAIPrompt) { _, _ in consumePendingPrompt() }
        .onChange(of: pickedItems) { _, items in
            guard !items.isEmpty else { return }
            let queue = Array(items.prefix(maxImagesPerSend))
            if items.count > maxImagesPerSend {
                store.showToast("一次最多发 \(maxImagesPerSend) 张图，先发前 \(maxImagesPerSend) 张")
            }
            Task {
                defer { pickedItems = [] }
                var imgs: [UIImage] = []
                for item in queue {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        imgs.append(img)
                    }
                }
                if imgs.isEmpty {
                    store.showToast("图片读取失败，换几张试试")
                } else {
                    if imgs.count < queue.count { store.showToast("有 \(queue.count - imgs.count) 张图片没读出来，已跳过") }
                    await sendImages(imgs, note: "")
                }
            }
        }
        .onChange(of: cameraImage) { _, img in
            guard let img else { return }
            cameraImage = nil
            Task { await sendImages([img], note: "") }
        }
        .onChange(of: pickedVideo) { _, item in
            guard let item else { return }
            pickedVideo = nil
            Task { await handleVideo(item) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(image: $cameraImage)
                .ignoresSafeArea()
        }
        // 系统相册选择器挂在页面外层、用 isPresented 弹出：
        // 之前把 PhotosPicker 直接放进 Menu 里，点菜单项时菜单收起会把选择器吞掉，点不进去
        // 用数组绑定 = 可以一次选多张截图/照片一起发给 AI
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedItems, matching: .images)
        // 视频（只要 1 分钟以内的）：选好后本地截几帧画面，当成多张图发给 AI
        .photosPicker(isPresented: $showVideoPicker, selection: $pickedVideo, matching: .videos)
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

            // 发截图/照片/短视频给 AI：别人发消息让你做事 → 截图发过来 → 自动读内容、建任务、给建议
            Button {
                openPhotoPicker()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11).fill(Color.accent.opacity(0.22)).frame(width: 38, height: 38)
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("发截图 / 图片 / 短视频给 AI").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                        Text("别人发消息让你做事？截图发来（可一次选多张），AI 自动读内容、记任务、给建议").font(.system(size: 11.5)).foregroundStyle(Color.appText2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.appText3)
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.accent.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.accent.opacity(0.32), lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!store.aiConfigured || sending)
            .opacity((!store.aiConfigured || sending) ? 0.5 : 1)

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
            HStack(alignment: .bottom) {
                Spacer(minLength: 44)
                VStack(alignment: .trailing, spacing: 6) {
                    if m.images.count == 1, let img = m.images.first {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 190, maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
                    } else if m.images.count > 1 {
                        let cols = m.images.count <= 4 ? 2 : 3
                        let side: CGFloat = cols == 2 ? 108 : 72
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: 4), count: cols), spacing: 4) {
                            ForEach(Array(m.images.enumerated()), id: \.offset) { _, img in
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: side, height: side)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
                            }
                        }
                        .frame(width: CGFloat(cols) * side + CGFloat(cols - 1) * 4)
                    }
                    if !m.text.isEmpty {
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
                }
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
            Menu {
                Button {
                    // 等菜单收起后再弹系统相册选择器，否则会被菜单的收起动画吞掉
                    inputFocused = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openPhotoPicker()
                    }
                } label: {
                    Label("从相册选截图 / 图片", systemImage: "photo.on.rectangle")
                }
                Button {
                    showCamera = true
                } label: {
                    Label("拍照", systemImage: "camera")
                }
                Button {
                    // 视频选择器同样等菜单收起后再弹
                    inputFocused = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        pickedVideo = nil
                        showVideoPicker = true
                    }
                } label: {
                    Label("从相册选视频（1 分钟内）", systemImage: "video")
                }
            } label: {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x9db8ff))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color.card))
                    .overlay(Circle().strokeBorder(Color.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(sending)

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
        // 键盘收起时给底部标签栏让位；键盘弹出时标签栏已收起，输入栏直接贴着键盘
        .padding(.bottom, inputFocused ? 8 : 78)
        .animation(.easeOut(duration: 0.2), value: inputFocused)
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

    private func openPhotoPicker() {
        pickedItems = []
        if inputFocused {
            // 先把键盘收起来再弹相册，避免两个弹出动画打架
            inputFocused = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showPhotoPicker = true
            }
        } else {
            showPhotoPicker = true
        }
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
        inputFocused = false
        sending = true
        let reply = await store.runAIChat(text)
        sending = false
        if !reply.isEmpty {
            messages.append(ChatMessage(role: "assistant", text: reply, isError: reply.hasPrefix("⚠️")))
        }
    }

    /// 发一张或多张截图/照片给 AI：读图 → 建任务 → 建议
    private func sendImages(_ images: [UIImage], note: String) async {
        guard !sending, !images.isEmpty else { return }
        let imgs = Array(images.prefix(maxImagesPerSend))
        inputFocused = false
        messages.append(ChatMessage(role: "user", text: note, images: imgs))
        sending = true
        busyText = "AI 正在想…"
        let reply = await store.runAIChatWithImages(imgs, note: note)
        sending = false
        if !reply.isEmpty {
            messages.append(ChatMessage(role: "assistant", text: reply, isError: reply.hasPrefix("⚠️")))
        }
    }

    /// 收到视频：检查 ≤ 1 分钟 → 本地均匀截几帧画面 → 当多图消息发给 AI（只取画面，不含声音）
    private func handleVideo(_ item: PhotosPickerItem) async {
        guard !sending else { return }
        inputFocused = false
        sending = true
        busyText = "正在读取视频…"
        do {
            guard let video = try await item.loadTransferable(type: PickedVideoFile.self) else {
                sending = false
                store.showToast("视频读取失败，换一个试试", 3000)
                return
            }
            defer { try? FileManager.default.removeItem(at: video.url) }
            let dur = await VideoFrames.duration(of: video.url)
            guard VideoFrames.isWithinLimit(dur) else {
                sending = false
                if dur > VideoFrames.maxDuration + VideoFrames.durationTolerance {
                    store.showToast("这个视频有 \(Int(dur.rounded())) 秒，超过 1 分钟了\n先剪到 1 分钟以内再发", 3600)
                } else {
                    store.showToast("视频读取失败，换一个试试", 3000)
                }
                return
            }
            busyText = "正在从视频里截取画面…"
            let frames = await VideoFrames.extractFrames(from: video.url)
            guard !frames.isEmpty else {
                sending = false
                store.showToast("没能从这个视频里读取画面", 3000)
                return
            }
            sending = false
            await sendVideo(frames: frames, duration: dur)
        } catch {
            sending = false
            store.showToast("视频读取失败：\(error.localizedDescription)", 3400)
        }
        busyText = "AI 正在想…"
    }

    private func sendVideo(frames: [UIImage], duration: Double) async {
        guard !sending, !frames.isEmpty else { return }
        let secs = max(1, Int(duration.rounded()))
        let step = max(1, Int((duration / Double(frames.count)).rounded()))
        let note = "这是用户发来的一段视频（约 \(secs) 秒），按时间顺序均匀截取了 \(frames.count) 张画面（每张间隔约 \(step) 秒），只包含画面、没有声音。请把这些画面当成一段视频来看：理解视频里发生了什么、有没有别人交代的事情或屏幕上的文字，像看图片消息一样处理并按要求只输出 JSON。"
        inputFocused = false
        messages.append(ChatMessage(role: "user", text: "🎬 视频（\(secs) 秒 · 截取 \(frames.count) 帧画面）", images: frames))
        sending = true
        busyText = "AI 正在看视频画面…"
        let reply = await store.runAIChatWithImages(frames, note: note)
        sending = false
        busyText = "AI 正在想…"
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

/// 拍照（UIImagePickerController 的 SwiftUI 包装；模拟器没有相机时退回相册）
struct CameraPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.image = img
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
