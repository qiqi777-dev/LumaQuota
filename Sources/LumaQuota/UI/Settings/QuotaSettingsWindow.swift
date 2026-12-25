import AppKit
import SwiftUI

@MainActor
final class QuotaSettingsWindowController: NSObject, NSWindowDelegate {
    private let store: QuotaStore
    private let onSnapPreset: (ScreenPositionPreset) -> Void
    private var window: NSWindow?

    init(store: QuotaStore, onSnapPreset: @escaping (ScreenPositionPreset) -> Void) {
        self.store = store
        self.onSnapPreset = onSnapPreset
        super.init()
    }

    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = QuotaSettingsRootView(
            store: store,
            onSnapPreset: onSnapPreset
        )
        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 610, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "LumaQuota 偏好设置"
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.contentViewController = hosting
        win.delegate = self
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }

    func windowWillClose(_ notification: Notification) {
        // Synchronous identity-checked teardown prevents async Task from blanking a rapidly reopened settings window (BUG-11)!
        guard let closing = notification.object as? NSWindow, closing === self.window else { return }
        closing.contentViewController = nil
        self.window = nil
    }
}

private enum SettingsTab: String, CaseIterable, Identifiable {
    case providers = "平台与顺序"
    case appearance = "外观与报警"
    case general = "通用与开源"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .providers: return "circle.grid.cross"
        case .appearance: return "sparkles"
        case .general: return "gearshape"
        }
    }
}

private struct QuotaSettingsRootView: View {
    @ObservedObject var store: QuotaStore
    let onSnapPreset: (ScreenPositionPreset) -> Void

    @StateObject private var tabBox = ViewBox<SettingsTab>(.providers)
    @StateObject private var expandedProviderIDBox = ViewBox<String?>("antigravity")
    @StateObject private var showAddCustomBox = ViewBox<Bool>(false)
    @StateObject private var customNameBox = ViewBox<String>("")
    @StateObject private var customCodeBox = ViewBox<String>("")
    @StateObject private var customGlyphBox = ViewBox<String>("D")
    @StateObject private var customColorBox = ViewBox<BrandThemeColor>(.emeraldGreen)
    @StateObject private var customCmdBox = ViewBox<String>(#"echo '{"5h": 85, "weekly": 70, "plan": "Custom"}'"#)
    @StateObject private var memoryMBBox = ViewBox<Double>(QuotaStore.currentMemoryFootprintMB())
    // Local draft buffers so typing custom commands / tokens NEVER executes partial shell commands or triggers 429 request storms (BUG-01)!
    @StateObject private var draftTokensBox = ViewBox<[String: String]>([:])
    @StateObject private var draftCommandsBox = ViewBox<[String: String]>([:])
    @StateObject private var loginNoticeBox = ViewBox<String?>(nil)

    var body: some View {
        VStack(spacing: 0) {
            // Segmented Apple-style top tab strip
            HStack(spacing: 8) {
                ForEach(SettingsTab.allCases) { tab in
                    let selected = tabBox.value == tab
                    Button {
                        tabBox.value = tab
                        if tab == .general {
                            memoryMBBox.value = QuotaStore.currentMemoryFootprintMB()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(selected ? .white : .secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(selected ? BrandThemeColor.auroraCyan.primaryColor.opacity(0.85) : Color.primary.opacity(0.06))
                        )
                    }
                    .buttonStyle(TactileSpringButtonStyle())
                }
                Spacer()

                Button {
                    Task { await store.refreshAll(force: true) }
                } label: {
                    Label(store.isRefreshingAny ? "刷新中…" : "全部刷新", systemImage: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            ScrollView {
                Group {
                    switch tabBox.value {
                    case .providers:
                        providersTabView
                    case .appearance:
                        appearanceTabView
                    case .general:
                        generalTabView
                    }
                }
                .padding(18)
            }
        }
        .frame(width: 610, height: 560)
    }

    // MARK: - Tab 1: Providers & Order

    private var providersTabView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("订阅平台列表（由外环 → 内环排序）")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("自动检测本机 CLI 登录凭证；展开卡片可修改配色、卡片徽章或手动粘贴 Token（以 0600 独立加密权限保存）。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showAddCustomBox.value.toggle()
                } label: {
                    Label("添加自定义平台", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if let notice = loginNoticeBox.value {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(BrandThemeColor.auroraCyan.primaryColor)
                    Text(notice)
                        .font(.system(size: 11))
                        .foregroundStyle(.primary)
                    Spacer()
                    Button("关闭") { loginNoticeBox.value = nil }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(BrandThemeColor.auroraCyan.primaryColor.opacity(0.10))
                )
            }

            if showAddCustomBox.value {
                addCustomProviderCard
            }

            ForEach(Array(store.settings.providers.enumerated()), id: \.element.id) { idx, cfg in
                providerEditorCard(cfg: cfg, index: idx, total: store.settings.providers.count)
            }
        }
    }

    private func providerEditorCard(cfg: ProviderConfig, index: Int, total: Int) -> some View {
        let isExpanded = expandedProviderIDBox.value == cfg.id
        let snap = store.snapshotsByID[cfg.id]
        let ringBadge = ringPositionLabel(for: cfg)
        let currentDraftToken = draftTokensBox.value[cfg.id] ?? cfg.manualToken
        let currentDraftCmd = draftCommandsBox.value[cfg.id] ?? cfg.customCommand
        let hasUnsavedDraft = (currentDraftToken != cfg.manualToken) || (currentDraftCmd != cfg.customCommand)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(cfg.themeColor.primaryColor.opacity(0.18))
                        .frame(width: 30, height: 30)
                        .overlay(Circle().stroke(cfg.themeColor.primaryColor, lineWidth: 1.5))
                    Text(cfg.glyph)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(cfg.themeColor.primaryColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(cfg.name)
                            .font(.system(size: 13, weight: .semibold))
                        Text(ringBadge)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                    }
                    Text(statusSummary(snap))
                        .font(.system(size: 10.5))
                        .foregroundStyle(statusColor(snap))
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 3) {
                    Button { store.moveProvider(id: cfg.id, direction: -1) } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 22)
                    }
                    .disabled(index == 0)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button { store.moveProvider(id: cfg.id, direction: 1) } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 22)
                    }
                    .disabled(index == total - 1)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Toggle("", isOn: Binding(
                    get: { cfg.isEnabled },
                    set: { val in updateProvider(id: cfg.id) { $0.isEnabled = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)

                Button {
                    expandedProviderIDBox.value = isExpanded ? nil : cfg.id
                } label: {
                    Image(systemName: isExpanded ? "chevron.up.circle.fill" : "slider.horizontal.3")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    // Color Swatches
                    HStack(spacing: 8) {
                        Text("品牌识别色")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 78, alignment: .leading)

                        HStack(spacing: 7) {
                            ForEach(BrandThemeColor.allCases) { color in
                                Button {
                                    updateProvider(id: cfg.id) { $0.themeColor = color }
                                } label: {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: color.gradientColors,
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 20, height: 20)
                                        .overlay(
                                            Circle().stroke(
                                                cfg.themeColor == color ? Color.white : Color.black.opacity(0.25),
                                                lineWidth: cfg.themeColor == color ? 2.2 : 0.8
                                            )
                                        )
                                        .shadow(color: cfg.themeColor == color ? color.primaryColor.opacity(0.6) : .clear, radius: 3)
                                }
                                .buttonStyle(.plain)
                                .help(color.rawValue)
                            }
                        }
                        Spacer()
                    }

                    // Glyph, Ring Pin, Refresh Interval
                    HStack(spacing: 14) {
                        HStack(spacing: 6) {
                            Text("卡片徽章")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)
                            TextField("✦", text: Binding(
                                get: { cfg.glyph },
                                set: { val in updateProvider(id: cfg.id) { $0.glyph = String(val.prefix(2)) } }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 48)
                        }

                        Toggle("显示在同心圆环上", isOn: Binding(
                            get: { cfg.showInRings },
                            set: { val in updateProvider(id: cfg.id) { $0.showInRings = val } }
                        ))
                        .font(.system(size: 11.5))

                        Spacer()

                        Picker("刷新", selection: Binding(
                            get: { cfg.refreshSeconds },
                            set: { val in updateProvider(id: cfg.id) { $0.refreshSeconds = val } }
                        )) {
                            Text("30秒").tag(30)
                            Text("1分钟").tag(60)
                            Text("2分钟").tag(120)
                            Text("3分钟").tag(180)
                            Text("5分钟").tag(300)
                        }
                        .frame(width: 116)
                    }

                    // Manual Token or Custom Command (strictly draft-buffered to avoid keystroke execution/request storms!)
                    if cfg.kind == .custom {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Shell 脚本命令（编辑完成后点右侧“保存并测试”生效，绝不在打字时执行）")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            TextField("Command", text: Binding(
                                get: { draftCommandsBox.value[cfg.id] ?? cfg.customCommand },
                                set: { val in draftCommandsBox.value[cfg.id] = val }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                            .onSubmit {
                                commitAndTest(cfg: cfg)
                            }
                        }
                    } else if cfg.kind != .antigravity {
                        HStack(spacing: 6) {
                            Text("手动 Token")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)

                            SecureField(tokenPlaceholder(for: cfg.kind), text: Binding(
                                get: { draftTokensBox.value[cfg.id] ?? cfg.manualToken },
                                set: { val in draftTokensBox.value[cfg.id] = val }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                commitAndTest(cfg: cfg)
                            }

                            Button("粘贴") {
                                if let str = NSPasteboard.general.string(forType: .string) {
                                    let cleaned = str.trimmingCharacters(in: .whitespacesAndNewlines)
                                    draftTokensBox.value[cfg.id] = cleaned
                                    commitAndTest(cfg: cfg)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if !currentDraftToken.isEmpty {
                                Button("清空") {
                                    draftTokensBox.value[cfg.id] = ""
                                    commitAndTest(cfg: cfg)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        if cfg.kind == .custom {
                            Button("删除此自定义平台", role: .destructive) {
                                draftCommandsBox.value.removeValue(forKey: cfg.id)
                                draftTokensBox.value.removeValue(forKey: cfg.id)
                                store.removeCustomProvider(id: cfg.id)
                            }
                            .controlSize(.small)
                        } else {
                            Button(loginActionTitle(for: cfg.kind)) {
                                triggerProviderLogin(for: cfg.kind)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Spacer()
                        if hasUnsavedDraft {
                            Button("保存并测试") {
                                commitAndTest(cfg: cfg)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        } else {
                            Button("立即测试连接") {
                                Task { await store.refreshProvider(id: cfg.id, force: true) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }

    private func commitAndTest(cfg: ProviderConfig) {
        let tokenDraft = draftTokensBox.value[cfg.id]
        let cmdDraft = draftCommandsBox.value[cfg.id]
        draftTokensBox.value.removeValue(forKey: cfg.id)
        draftCommandsBox.value.removeValue(forKey: cfg.id)
        store.saveCredentialsAndTest(
            providerID: cfg.id,
            manualToken: tokenDraft,
            customCommand: cmdDraft
        )
    }

    private var addCustomProviderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("新增自定义 Shell/JSON 平台")
                .font(.system(size: 12.5, weight: .bold))

            HStack(spacing: 10) {
                TextField("名称 (如 DeepSeek)", text: $customNameBox.value)
                    .textFieldStyle(.roundedBorder)
                TextField("缩写 (DS)", text: $customCodeBox.value)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                TextField("徽章 (D)", text: $customGlyphBox.value)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 66)
                Picker("配色", selection: $customColorBox.value) {
                    ForEach(BrandThemeColor.allCases) { c in
                        Text(c.rawValue).tag(c)
                    }
                }
                .frame(width: 120)
            }

            TextField("Shell 命令（输出 JSON 包含 5h / weekly 剩余百分比）", text: $customCmdBox.value)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))

            HStack {
                Text("支持字段：5h, weekly, 5hReset, weeklyReset, plan, note")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { showAddCustomBox.value = false }
                    .controlSize(.small)
                Button("添加") {
                    store.addCustomProvider(
                        name: customNameBox.value,
                        shortCode: customCodeBox.value,
                        glyph: customGlyphBox.value,
                        color: customColorBox.value,
                        command: customCmdBox.value
                    )
                    customNameBox.value = ""
                    customCodeBox.value = ""
                    showAddCustomBox.value = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(customNameBox.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BrandThemeColor.auroraCyan.primaryColor.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(BrandThemeColor.auroraCyan.primaryColor.opacity(0.32), lineWidth: 1)
                )
        )
    }

    // MARK: - Tab 2: Appearance & Alerts

    private var appearanceTabView: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsSection("同心圆视觉参数") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("同心圆同时显示上限")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("最多 4 环以保持精致克制；超出上限的平台仍会在展开详情卡片中完整显示。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Picker("", selection: Binding(
                        get: { max(1, min(4, store.settings.maxConcentricRings)) },
                        set: { val in store.updateSettings { $0.maxConcentricRings = max(1, min(4, val)) } }
                    )) {
                        ForEach(1...4, id: \.self) { n in
                            Text("\(n) 环").tag(n)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                Divider()

                Toggle(isOn: Binding(
                    get: { store.settings.hideUnconfiguredRings },
                    set: { val in store.updateSettings { $0.hideUnconfiguredRings = val } }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("自动隐藏未登录平台的空环")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("仅隐藏未配置的平台，短暂网络错误保留上次环值不闪退；圆直径随活跃平台数动态缩放。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            settingsSection("额度低余量闪烁报警") {
                Toggle(isOn: Binding(
                    get: { store.settings.quotaAlertEnabled },
                    set: { val in store.updateSettings { $0.quotaAlertEnabled = val } }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("开启低额度红光呼吸闪烁提示")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("任一已启用平台低于设定阈值时闪烁提醒；点击查看详情或鼠标移入查看对应圆环后自动关闭，恢复前不再重复打扰。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                if store.settings.quotaAlertEnabled {
                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("周额度报警阈值")
                                .font(.system(size: 12, weight: .semibold))
                            Text("周剩余额度低于此百分比时闪烁提示（设为关闭则不监控周额度）")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.weeklyAlertThreshold },
                            set: { val in store.updateSettings { $0.weeklyAlertThreshold = val } }
                        )) {
                            Text("关闭").tag(0)
                            ForEach([5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80], id: \.self) { v in
                                Text("≤ \(v)%").tag(v)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 96)
                    }

                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("5h 短期额度报警阈值")
                                .font(.system(size: 12, weight: .semibold))
                            Text("5 小时短期剩余额度低于此百分比时闪烁提示")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.fiveHourAlertThreshold },
                            set: { val in store.updateSettings { $0.fiveHourAlertThreshold = val } }
                        )) {
                            Text("关闭").tag(0)
                            ForEach([5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80], id: \.self) { v in
                                Text("≤ \(v)%").tag(v)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 96)
                    }

                    Divider()

                    HStack {
                        Text(store.hasUnacknowledgedAlert ? "当前正在闪烁提醒（点击浮窗或移入查看即可关闭）" : "可点击右侧按钮预览桌面红光呼吸闪烁效果")
                            .font(.system(size: 10.5))
                            .foregroundStyle(store.hasUnacknowledgedAlert ? Color(red: 1.0, green: 0.36, blue: 0.42) : .secondary)
                        Spacer()
                        if store.hasUnacknowledgedAlert {
                            Button("立即消除") {
                                store.acknowledgeAllAlerts()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Button("测试闪烁效果") {
                            store.triggerTestAlert()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.94, green: 0.28, blue: 0.36))
                        .controlSize(.small)
                    }
                }
            }

            settingsSection("贴边自动隐身（Edge Auto-Peek）") {
                Toggle(isOn: Binding(
                    get: { store.settings.edgeAutoHideEnabled },
                    set: { val in store.updateSettings { $0.edgeAutoHideEnabled = val } }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("拖到屏幕左/右边缘自动隐藏为小耳片")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("缩进为 14pt 半透明状态条（按启用平台数全高均分），鼠标移入停留 85ms 后 120Hz 液态弹出完整同心圆。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                Toggle("悬浮窗始终置顶", isOn: Binding(
                    get: { store.settings.alwaysOnTop },
                    set: { val in store.updateSettings { $0.alwaysOnTop = val } }
                ))

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("快捷停靠位置")
                        .font(.system(size: 12, weight: .semibold))
                    HStack(spacing: 8) {
                        Button("贴靠右边缘") { onSnapPreset(.dockRightEdge) }
                        Button("贴靠左边缘") { onSnapPreset(.dockLeftEdge) }
                        Button("右上自由悬浮") { onSnapPreset(.topRightFloating) }
                        Button("右下自由悬浮") { onSnapPreset(.bottomRightFloating) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Tab 3: General & Open Source

    private var generalTabView: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsSection("系统集成") {
                Toggle("开机自动启动 LumaQuota", isOn: Binding(
                    get: { store.settings.launchAtLogin },
                    set: { val in store.updateSettings { $0.launchAtLogin = val } }
                ))

                Divider()

                Toggle("在顶部菜单栏显示精简百分比摘要", isOn: Binding(
                    get: { store.settings.showMenuBarSummary },
                    set: { val in store.updateSettings { $0.showMenuBarSummary = val } }
                ))
            }

            settingsSection("性能与开源信息") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前物理内存占用 (phys_footprint)")
                            .font(.system(size: 12, weight: .medium))
                        Text("关闭设置窗口后自动释放设置界面内存树，后台静态 CPU 恒为 0.0%。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(String(format: "%.1f MB", memoryMBBox.value))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(BrandThemeColor.auroraCyan.primaryColor)
                    Button("测算") {
                        memoryMBBox.value = QuotaStore.currentMemoryFootprintMB()
                    }
                    .controlSize(.small)
                }

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("LumaQuota v1.0.0 · MIT Open Source")
                        .font(.system(size: 12.5, weight: .bold))
                    Text("纯原生 SwiftUI + AppKit 构建，零 Electron、零 WebView。独创单轨双层透明度同心圆（实色 5h 短期 + 半透明周额度）、背后滑出毛玻璃抽屉、贴边自动隐身小耳片与自定义低额度红光呼吸报警。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Helpers

    private func ringPositionLabel(for cfg: ProviderConfig) -> String {
        guard cfg.isEnabled else { return "已停用" }
        guard cfg.showInRings else { return "仅卡片展示" }
        if let activeIdx = store.activeRingIndex(for: cfg.id) {
            return activeIdx == 0 ? "最外环 #1" : "第 \(activeIdx + 1) 环"
        }
        return "待接入"
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
            )
        }
    }

    private func updateProvider(id: String, mutate: (inout ProviderConfig) -> Void) {
        store.updateSettings { s in
            guard let idx = s.providers.firstIndex(where: { $0.id == id }) else { return }
            mutate(&s.providers[idx])
        }
    }

    private func tokenPlaceholder(for kind: BuiltInProviderKind) -> String {
        switch kind {
        case .claude: return "留空自动读取 ~/.claude / 钥匙串 OAuth Token"
        case .codex: return "留空自动读取 ~/.codex/auth.json 或本地会话日志"
        case .opencodeGo: return "留空自动读取 ~/.local/share/opencode/auth.json 或 OPENCODE_API_KEY"
        default: return "可选 Token"
        }
    }

    private func loginActionTitle(for kind: BuiltInProviderKind) -> String {
        switch kind {
        case .antigravity: return "终端登录 agy"
        case .claude: return "终端登录 Claude"
        case .codex: return "终端登录 Codex / GPT"
        case .opencodeGo: return "打开 OpenCode 获取 Key"
        case .custom: return "打开帮助"
        }
    }

    private func triggerProviderLogin(for kind: BuiltInProviderKind) {
        switch kind {
        case .antigravity:
            openTerminalLogin(binaryName: "agy", subcommand: "login")
        case .claude:
            openTerminalLogin(binaryName: "claude", subcommand: "login")
        case .codex:
            openTerminalLogin(binaryName: "codex", subcommand: "login")
        case .opencodeGo:
            if let url = URL(string: "https://opencode.ai/zen") {
                NSWorkspace.shared.open(url)
            }
        case .custom:
            break
        }
    }

    private func openTerminalLogin(binaryName: String, subcommand: String) {
        let bin = ProviderUtilities.findBinary(binaryName) ?? binaryName
        // Strict POSIX single-quote escaping + strip any control/newline chars (BUG-11)
        let sanitizedBin = bin.filter { !$0.isNewline && ($0.asciiValue.map { $0 >= 32 } ?? true) }
        let quotedBin = "'" + sanitizedBin.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let shellCmd = "\(quotedBin) \(subcommand)"

        let appleScriptEscaped = shellCmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Terminal"
            activate
            do script "\(appleScriptEscaped)"
        end tell
        """

        Task {
            let res = try? await ProviderUtilities.runProcess(executable: "/usr/bin/osascript", arguments: ["-e", script], timeout: 8)
            if res?.exitCode != 0 {
                // Graceful fallback if Terminal automation permission is denied: copy command to clipboard and inform user!
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(shellCmd, forType: .string)
                loginNoticeBox.value = "未能自动唤起“终端”（可能未授予自动化权限），已将登录命令复制到剪贴板，请在终端粘贴执行：\(shellCmd)"
            } else {
                loginNoticeBox.value = "已在“终端”中启动登录流程，完成授权后点击“立即测试连接”即可同步。"
            }
        }
    }

    private func statusSummary(_ snap: ProviderQuotaSnapshot?) -> String {
        guard let snap else { return "等待首次同步" }
        switch snap.status {
        case .ready:
            let p5 = snap.fiveHour.map { "5h \($0.percentText)" }
            let pw = snap.weekly.map { "周 \($0.percentText)" }
            let parts = [p5, pw].compactMap { $0 }.joined(separator: " · ")
            let prefix = snap.isStale ? "上次缓存 · " : "已连接 · "
            return "\(prefix)\(parts.isEmpty ? "\(Int(min(100, max(0, snap.headlinePercent)).rounded()))%" : parts)"
        case .loading: return "正在同步…"
        case .idle: return "待机"
        case .notConfigured(let msg): return msg
        case .error(let msg): return "异常：\(msg)"
        }
    }

    private func statusColor(_ snap: ProviderQuotaSnapshot?) -> Color {
        guard let snap else { return .secondary }
        switch snap.status {
        case .ready: return snap.isStale ? BrandThemeColor.amberGold.primaryColor : BrandThemeColor.emeraldGreen.primaryColor
        case .error: return Color(red: 0.96, green: 0.32, blue: 0.38)
        default: return .secondary
        }
    }
}
