import SwiftUI
import EventKit
import UIKit

struct SettingsView: View {
    @EnvironmentObject var store: PlanStore
    @State private var showClearAlert = false
    @State private var authTick = 0
    @State private var aiKeyInput = ""
    @State private var aiHasKey = KeychainStore.hasKey
    @State private var aiTesting = false

    private var sync: NativeSync { NativeSync.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(title: "设置", subtitle: "共 \(store.items.count) 条记录 · 数据只存在这台手机")
                nativeCard
                aiCard
                intentCard
                dataCard
                aboutCard
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 120)
        }
        .appBackground()
        .alert("清空全部数据？", isPresented: $showClearAlert) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { store.clearAll() }
        } message: {
            Text("会删除 App 里记录的全部待办、日程和完成记录（已经写进提醒事项 / 日历里的不会动）。")
        }
    }

    // MARK: 原生同步

    private var nativeCard: some View {
        let _ = authTick
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("同步到苹果原生")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.appText)
                statusPill(store.settings.autoWriteNative ? "已开启" : "已关闭", ok: store.settings.autoWriteNative)
            }
            Text("原生 App 直接调用系统的提醒事项 / 日历接口写入，不需要快捷指令，也不会跳出 App。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.appText2)
                .lineSpacing(3)

            VStack(spacing: 8) {
                permissionRow(title: "提醒事项", status: sync.reminderStatus(), isReminder: true)
                permissionRow(title: "日历", status: sync.eventStatus(), isReminder: false)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x090a12).opacity(0.45)))

            Toggle(isOn: Binding(
                get: { store.settings.autoWriteNative },
                set: { v in store.updateSettings { $0.autoWriteNative = v } }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("添加后自动写入原生").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                    Text("关闭后只存在 App 里，需要时在条目里点「写入原生」").font(.system(size: 11.5)).foregroundStyle(Color.appText3)
                }
            }
            .tint(Color.ok)

            if !store.pendingSyncItems.isEmpty {
                Button {
                    Task { await store.syncPending() }
                } label: {
                    Text("把 \(store.pendingSyncItems.count) 条未同步的写入原生")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 11)
                                .fill(LinearGradient(colors: [.accent, .accent2], startPoint: .leading, endPoint: .trailing))
                        )
                }
                .buttonStyle(.plain)
            }

            SettingDivider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("无具体时间的待办").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                    Text("原生提醒设在当天几点").font(.system(size: 11.5)).foregroundStyle(Color.appText3)
                }
                Spacer()
                DatePicker("", selection: reminderTimeBinding, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "zh_CN"))
            }

            HStack {
                Text("默认日程时长").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                Spacer()
                Picker("", selection: durationBinding) {
                    ForEach([30, 45, 60, 90, 120, 180], id: \.self) { n in
                        Text(durationName(n)).tag(n)
                    }
                }
                .labelsHidden()
                .tint(Color.appText2)
            }

            HStack {
                Text("提醒列表名称").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                Spacer()
                TextField("留空=默认", text: Binding(
                    get: { store.settings.defaultListName },
                    set: { v in store.updateSettings { $0.defaultListName = v } }
                ))
                .multilineTextAlignment(.trailing)
                .font(.system(size: 14))
                .foregroundStyle(Color.appText2)
                .frame(maxWidth: 150)
            }

            HStack {
                Text("日历名称").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                Spacer()
                TextField("留空=默认", text: Binding(
                    get: { store.settings.defaultCalendarName },
                    set: { v in store.updateSettings { $0.defaultCalendarName = v } }
                ))
                .multilineTextAlignment(.trailing)
                .font(.system(size: 14))
                .foregroundStyle(Color.appText2)
                .frame(maxWidth: 150)
            }

            SettingDivider()

            HStack(spacing: 8) {
                smallButton("打开提醒事项") { openURL("x-apple-reminderkit://") }
                smallButton("打开日历") { openURL("calshow://") }
            }
        }
        .padding(14)
        .cardStyle()
    }

    private func statusPill(_ text: String, ok: Bool) -> some View {
        HStack(spacing: 4) {
            Circle().fill(ok ? Color.ok : Color.appText3).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(ok ? Color(hex: 0x7fe096) : Color.appText2)
        .padding(.horizontal, 8).padding(.vertical, 2)
        .background(Capsule().fill(ok ? Color.ok.opacity(0.16) : Color.white.opacity(0.08)))
    }

    @ViewBuilder
    private func permissionRow(title: String, status: EKAuthorizationStatus, isReminder: Bool) -> some View {
        let ok = status == .fullAccess || status == .writeOnly
        HStack(spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(ok ? Color.ok : Color.warn)
            Text("\(title)权限").font(.system(size: 13.5, weight: .medium)).foregroundStyle(Color.appText)
            Spacer()
            if ok {
                Text("已允许").font(.system(size: 12.5)).foregroundStyle(Color(hex: 0x7fe096))
            } else if status == .denied || status == .restricted {
                Button("去系统设置") { openURL("app-settings:") }
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.accent).buttonStyle(.plain)
            } else {
                Button("授权") {
                    Task {
                        if isReminder { _ = await sync.requestReminders() } else { _ = await sync.requestEvents() }
                        authTick += 1
                    }
                }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.accent).buttonStyle(.plain)
            }
        }
    }

    private var reminderTimeBinding: Binding<Date> {
        Binding(
            get: { DateUtil.dateTime(date: "2000-01-01", time: store.settings.defaultReminderTime) ?? Date() },
            set: { d in
                let c = DateUtil.cal.dateComponents([.hour, .minute], from: d)
                let t = "\(DateUtil.pad2(c.hour ?? 9)):\(DateUtil.pad2(c.minute ?? 0))"
                store.updateSettings { $0.defaultReminderTime = t }
            }
        )
    }

    private var durationBinding: Binding<Int> {
        Binding(
            get: { store.settings.defaultDuration },
            set: { v in store.updateSettings { $0.defaultDuration = v } }
        )
    }

    private func durationName(_ n: Int) -> String {
        if n < 60 { return "\(n) 分钟" }
        if n % 60 == 0 { return "\(n / 60) 小时" }
        return "\(n) 分钟"
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.appText)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.card2))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func openURL(_ s: String) {
        guard let url = URL(string: s) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: AI 智能助手

    private var aiCard: some View {
        let _ = aiHasKey
        let ok = store.settings.aiEnabled && aiHasKey
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("AI 智能助手")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.appText)
                statusPill(store.settings.aiEnabled ? (aiHasKey ? "已启用" : "缺 Key") : "未启用", ok: ok)
            }
            Text("接入 DeepSeek（或任意 OpenAI 兼容接口）：在底部「AI」页一句话记计划（更聪明地识别长句），也可以聊天查改计划、拆解任务、生成每日简报 / 复盘。只在用 AI 时联网，Key 只存在本机钥匙串。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.appText2)
                .lineSpacing(3)

            Toggle(isOn: Binding(
                get: { store.settings.aiEnabled },
                set: { v in
                    store.updateSettings { $0.aiEnabled = v }
                    if v && !aiHasKey { store.showToast("记得在下面填好 API Key 并保存", 2600) }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("启用 AI").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                    Text("关闭后不联网；仍可用「＋ 新建」或 Siri 记计划").font(.system(size: 11.5)).foregroundStyle(Color.appText3)
                }
            }
            .tint(Color.ok)

            SettingDivider()

            HStack {
                Text("API 地址").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                Spacer()
                TextField("https://api.deepseek.com", text: Binding(
                    get: { store.settings.aiBaseURL },
                    set: { v in store.updateSettings { $0.aiBaseURL = v } }
                ))
                .multilineTextAlignment(.trailing)
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(maxWidth: 190)
            }

            HStack {
                Text("模型").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                Spacer()
                TextField("deepseek-chat", text: Binding(
                    get: { store.settings.aiModel },
                    set: { v in store.updateSettings { $0.aiModel = v } }
                ))
                .multilineTextAlignment(.trailing)
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(maxWidth: 160)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("视觉模型（识图）").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                    Text("发截图给 AI 用；留空 = 用上面的模型").font(.system(size: 11.5)).foregroundStyle(Color.appText3)
                }
                Spacer()
                TextField("留空=同上", text: Binding(
                    get: { store.settings.aiVisionModel },
                    set: { v in store.updateSettings { $0.aiVisionModel = v } }
                ))
                .multilineTextAlignment(.trailing)
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(maxWidth: 130)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("视觉 API 地址").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                    Text("留空 = 用上面的 API 地址（换了服务商才需要填）").font(.system(size: 11.5)).foregroundStyle(Color.appText3)
                }
                Spacer()
                TextField("留空=同上", text: Binding(
                    get: { store.settings.aiVisionBaseURL },
                    set: { v in store.updateSettings { $0.aiVisionBaseURL = v } }
                ))
                .multilineTextAlignment(.trailing)
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(maxWidth: 130)
            }

            SettingDivider()

            VStack(alignment: .leading, spacing: 6) {
                Text(aiHasKey ? "API Key：已保存（\(KeychainStore.masked())）" : "API Key：还没填")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(aiHasKey ? Color(hex: 0x8fe3a3) : Color.warn)
                HStack(spacing: 8) {
                    SecureField("sk-…（粘贴 DeepSeek API Key）", text: $aiKeyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 14))
                        .foregroundStyle(Color.appText)
                        .padding(.horizontal, 11)
                        .frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x090a12).opacity(0.6)))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line2, lineWidth: 1))
                    Button("保存") { saveAIKey() }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accent))
                        .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                smallButton(aiTesting ? "测试中…" : "测试连接") { testAI() }
                smallButton("申请 Key") { openURL("https://platform.deepseek.com/api_keys") }
                if aiHasKey {
                    smallButton("清除 Key") {
                        KeychainStore.delete()
                        aiHasKey = false
                        aiKeyInput = ""
                        store.showToast("已清除 API Key")
                    }
                }
            }

            Text("申请：platform.deepseek.com → API keys → 创建，复制 sk- 开头的字符串填到上面。按量计费，日常使用很省。\n发截图给 AI 时模型必须支持图片输入：DeepSeek 若提示不支持，可把「视觉模型」指向兼容 OpenAI 格式的识图模型（如阿里云百炼 qwen-vl-max、智谱 glm-4v、豆包视觉模型），地址可单独填。")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.appText3)
                .lineSpacing(3)
        }
        .padding(14)
        .cardStyle()
    }

    private func saveAIKey() {
        let k = aiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { store.showToast("先把 API Key 粘贴进来"); return }
        if KeychainStore.save(k) {
            aiHasKey = true
            aiKeyInput = ""
            if !store.settings.aiEnabled { store.updateSettings { $0.aiEnabled = true } }
            store.showToast("API Key 已保存到本机钥匙串，AI 已启用", 2600)
        } else {
            store.showToast("保存失败，再试一次")
        }
    }

    private func testAI() {
        guard !aiTesting else { return }
        let key = KeychainStore.read() ?? ""
        guard !key.isEmpty else { store.showToast("先在下面填好 API Key 并点「保存」"); return }
        aiTesting = true
        let settings = store.settings
        Task {
            do {
                _ = try await AIService.testConnection(settings: settings, key: key)
                aiTesting = false
                store.showToast("连接成功 ✓ 模型：\(settings.aiModel.isEmpty ? "deepseek-chat" : settings.aiModel)", 2600)
            } catch {
                aiTesting = false
                store.showToast("连接失败：\(error.localizedDescription)", 3400)
            }
        }
    }

    // MARK: Siri / 操作按钮

    private var intentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Siri / 操作按钮 / 轻点背面")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.appText)
            Text("App 内置「快速记计划」动作，不打开 App 也能记：")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.appText2)

            VStack(alignment: .leading, spacing: 7) {
                bullet("Siri：说「用计划记一下」，Siri 问要记什么时口述「明天 8 点高数课」。")
                bullet("快捷指令 App：搜索「快速记计划」，可以把它放进任何快捷指令。")
                bullet("操作按钮：设置 → 操作按钮 → 快捷指令，选一个只含「快速记计划」的快捷指令。")
                bullet("轻点背面：设置 → 辅助功能 → 触控 → 轻点背面，选同一个快捷指令。")
            }
        }
        .padding(14)
        .cardStyle()
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle().fill(Color.accent).frame(width: 5, height: 5).padding(.top, 6)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Color.appText2)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 数据

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("数据备份")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.appText)
            Text("记录存在这台手机 App 的沙盒里。删除 App 或过期重装前，可以先导出备份。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.appText2)
                .lineSpacing(3)

            HStack(spacing: 8) {
                ShareLink(item: store.exportJSON(), subject: Text("手机计划备份"), message: Text("手机计划导出的 JSON 备份")) {
                    Text("导出备份（JSON）")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.appText)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.card2))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line, lineWidth: 1))
                }

                Button {
                    showClearAlert = true
                } label: {
                    Text("清空全部数据")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.danger)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.card2))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .cardStyle()
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("关于")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.appText)
            Text("手机计划 原生版 v1.11.0 · 配合 iPhone 自带「提醒事项」「日历」使用。\n电脑上的工程在 D:\\AI工作站\\项目\\06_手机计划\\native-ios，和网页版是同一个产品。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.appText2)
                .lineSpacing(3)
        }
        .padding(14)
        .cardStyle()
    }
}
