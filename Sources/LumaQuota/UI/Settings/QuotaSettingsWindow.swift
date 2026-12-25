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

        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let initW = min(640, max(560, floor(screenFrame.width - 60)))
        let initH = min(590, max(440, floor(screenFrame.height - 60)))

        let view = QuotaSettingsRootView(
            store: store,
            onSnapPreset: onSnapPreset
        )
        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: initW, height: initH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.minSize = NSSize(width: 560, height: 420)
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
    @StateObject private var showAddAccountBox = ViewBox<Bool>(false)
    @StateObject private var addKindBox = ViewBox<BuiltInProviderKind>(.claude)
    @StateObject private var addAliasBox = ViewBox<String>("")
    @StateObject private var addConfigDirBox = ViewBox<String>("")
    @StateObject private var customNameBox = ViewBox<String>("")
    @StateObject private var customCodeBox = ViewBox<String>("")
    @StateObject private var customGlyphBox = ViewBox<String>("D")
    @StateObject private var customColorBox = ViewBox<BrandThemeColor>(.emeraldGreen)
    @StateObject private var customCmdBox = ViewBox<String>(#"echo '{"5h": 85, "weekly": 70, "plan": "Custom"}'"#)
    @StateObject private var memoryMBBox = ViewBox<Double>(QuotaStore.currentMemoryFootprintMB())
    // Local draft buffers so typing custom commands / tokens / configDirs NEVER executes partial shell commands or triggers 429 request storms (BUG-01)!
    @StateObject private var draftTokensBox = ViewBox<[String: String]>([:])
    @StateObject private var draftCommandsBox = ViewBox<[String: String]>([:])
    @StateObject private var draftConfigDirsBox = ViewBox<[String: String]>([:])
    @StateObject private var draftAccountIDsBox = ViewBox<[String: String]>([:])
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
        .frame(minWidth: 560, idealWidth: 640, minHeight: 420, idealHeight: 590)
    }

    // MARK: - Tab 1: Providers & Order

    private var providersTabView: some View {
        let rings = store.visibleRingSnapshots
        let cap = store.ringCap

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("订阅账号列表（由外环 → 内环排序）")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("支持单平台登录多账号，最多任选 \(cap) 个上环展示与预警；其余已启用账号在展开完整态中随时查看。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showAddAccountBox.value.toggle()
                    if showAddAccountBox.value {
                        prepareAddAccountDefaults(for: addKindBox.value)
                    }
                } label: {
                    Label("添加账号 / 平台", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            // Live Ring Slots Overview Bar (strict "unpin first, then pin" workflow)
            HStack(spacing: 8) {
                Text("圆环槽位 \(rings.count)/\(cap)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(rings.count >= cap ? BrandThemeColor.amberGold.primaryColor : .secondary)

                if rings.isEmpty {
                    Text("暂无上环账号，点击下方账号的「上环」即可添加")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(rings.enumerated()), id: \.element.id) { idx, snap in
                                let palette = store.resolvedPalette(for: snap)
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(palette.primaryColor)
                                        .frame(width: 6.5, height: 6.5)
                                    Text("#\(idx + 1) \(snap.displayName)")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                    Button {
                                        _ = store.toggleRingPin(id: snap.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("取消此环展示（其余圆环自动收缩）")
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(
                                    Capsule()
                                        .fill(palette.primaryColor.opacity(0.14))
                                        .overlay(Capsule().stroke(palette.primaryColor.opacity(0.35), lineWidth: 0.75))
                                )
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.75))
            )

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

            if showAddAccountBox.value {
                addAccountCard
            }

            ForEach(Array(store.settings.providers.enumerated()), id: \.element.id) { idx, cfg in
                providerEditorCard(cfg: cfg, index: idx, total: store.settings.providers.count)
            }
        }
    }

    private func providerEditorCard(cfg: ProviderConfig, index: Int, total: Int) -> some View {
        let isExpanded = expandedProviderIDBox.value == cfg.id
        let snap = store.snapshotsByID[cfg.id]
        let ringIdx = store.activeRingIndex(for: cfg.id)
        let isOnRing = ringIdx != nil
        let ringBadge = ringPositionLabel(for: cfg)
        let palette = snap.map { store.resolvedPalette(for: $0) } ?? cfg.themeColor.variantPalette(variantIndex: 0)
        let sameKindCount = store.settings.providers.filter { $0.kind == cfg.kind }.count
        let currentDraftToken = draftTokensBox.value[cfg.id] ?? cfg.manualToken
        let currentDraftCmd = draftCommandsBox.value[cfg.id] ?? cfg.customCommand
        let currentDraftDir = draftConfigDirsBox.value[cfg.id] ?? cfg.configDir
        let currentDraftAccID = draftAccountIDsBox.value[cfg.id] ?? cfg.accountID
        let hasUnsavedDraft =
            (currentDraftToken != cfg.manualToken) ||
            (currentDraftCmd != cfg.customCommand) ||
            (ProviderConfig.normalizeDirectoryPath(currentDraftDir) != cfg.normalizedConfigDir) ||
            (currentDraftAccID.trimmingCharacters(in: .whitespacesAndNewlines) != cfg.accountID)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(palette.primaryColor.opacity(0.18))
                        .frame(width: 30, height: 30)
                        .overlay(Circle().stroke(palette.primaryColor, lineWidth: 1.5))
                    Text(cfg.glyph)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.primaryColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(cfg.displayTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(ringBadge)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isOnRing ? palette.primaryColor : .secondary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule().fill(isOnRing ? palette.primaryColor.opacity(0.14) : Color.primary.opacity(0.07))
                            )
                    }
                    Text(statusSummary(snap, cfg: cfg))
                        .font(.system(size: 10.5))
                        .foregroundStyle(statusColor(snap))
                        .lineLimit(1)
                }

                Spacer()

                if cfg.isEnabled {
                    Button {
                        switch store.toggleRingPin(id: cfg.id) {
                        case .limitReached(let cap):
                            loginNoticeBox.value = "当前已展示 \(cap) 个圆环，请先取消上方某个已展示的环，再点击「上环」补充。"
                        case .hiddenUnconfigured:
                            loginNoticeBox.value = "该账号尚未登录（已受「自动隐藏未登录空环」隐藏），请先完成登录或在外观设置中关闭自动隐藏。"
                        case .pinned, .unpinned:
                            break
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: isOnRing ? "circle.inset.filled" : "circle.dashed")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(isOnRing ? "取消环" : "上环")
                                .font(.system(size: 10, weight: .semibold))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(isOnRing ? palette.primaryColor : .secondary)
                }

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
                    // Account Alias & Short Code
                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            Text("账号别名")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)
                            TextField("如 主力 / 团队 / 小号（可选）", text: Binding(
                                get: { cfg.accountAlias },
                                set: { val in updateProvider(id: cfg.id) { $0.accountAlias = String(val.prefix(16)) } }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }

                        HStack(spacing: 6) {
                            Text("卡片徽章")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("✦", text: Binding(
                                get: { cfg.glyph },
                                set: { val in updateProvider(id: cfg.id) { $0.glyph = String(val.prefix(2)) } }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 44)
                        }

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
                        .frame(width: 108)
                    }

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
                        if sameKindCount >= 2 {
                            Text("同色多账号自动启用同色系微变奏")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Isolated Config Directory (Claude: CLAUDE_CONFIG_DIR, Codex: CODEX_HOME, OpenCode: XDG_DATA_HOME)
                    if cfg.kind.supportsIsolatedConfigDir {
                        HStack(spacing: 6) {
                            Text("配置目录")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)

                            TextField(configDirPlaceholder(for: cfg.kind), text: Binding(
                                get: { draftConfigDirsBox.value[cfg.id] ?? cfg.configDir },
                                set: { val in draftConfigDirsBox.value[cfg.id] = val }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                            .onSubmit { commitAndTest(cfg: cfg) }

                            if !currentDraftDir.isEmpty {
                                Button("用默认") {
                                    draftConfigDirsBox.value[cfg.id] = ""
                                    commitAndTest(cfg: cfg)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            } else if sameKindCount >= 2 {
                                Button("生成隔离目录") {
                                    draftConfigDirsBox.value[cfg.id] = ProviderConfig.suggestedProfileDir(kind: cfg.kind, accountSlug: String(cfg.id.suffix(6)))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    // Manual Token / Account ID / Antigravity Bound Email / Custom Command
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
                    } else if cfg.kind == .antigravity {
                        HStack(spacing: 6) {
                            Text("绑定邮箱")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)

                            TextField("自动识别 agy 登录邮箱；多账号切号后自动保留上次缓存", text: Binding(
                                get: { draftAccountIDsBox.value[cfg.id] ?? cfg.accountID },
                                set: { val in draftAccountIDsBox.value[cfg.id] = val }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                            .onSubmit { commitAndTest(cfg: cfg) }
                        }
                    } else {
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

                        if cfg.kind == .codex {
                            HStack(spacing: 6) {
                                Text("Account ID")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 78, alignment: .leading)
                                TextField("可选 ChatGPT-Account-Id（直接粘贴整段 auth.json 时自动解析）", text: Binding(
                                    get: { draftAccountIDsBox.value[cfg.id] ?? cfg.accountID },
                                    set: { val in draftAccountIDsBox.value[cfg.id] = val }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .onSubmit { commitAndTest(cfg: cfg) }
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        if cfg.kind != .custom {
                            Button(loginActionTitle(for: cfg)) {
                                triggerProviderLogin(for: cfg)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        if store.canDeleteProvider(id: cfg.id) {
                            Button(cfg.kind == .custom ? "删除自定义平台" : "删除此账号", role: .destructive) {
                                draftCommandsBox.value.removeValue(forKey: cfg.id)
                                draftTokensBox.value.removeValue(forKey: cfg.id)
                                draftConfigDirsBox.value.removeValue(forKey: cfg.id)
                                draftAccountIDsBox.value.removeValue(forKey: cfg.id)
                                store.removeProvider(id: cfg.id)
                            }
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
        let dirDraft = draftConfigDirsBox.value[cfg.id]
        let accDraft = draftAccountIDsBox.value[cfg.id]
        draftTokensBox.value.removeValue(forKey: cfg.id)
        draftCommandsBox.value.removeValue(forKey: cfg.id)
        draftConfigDirsBox.value.removeValue(forKey: cfg.id)
        draftAccountIDsBox.value.removeValue(forKey: cfg.id)
        store.saveCredentialsAndTest(
            providerID: cfg.id,
            manualToken: tokenDraft,
            customCommand: cmdDraft,
            configDir: dirDraft,
            accountID: accDraft
        )
    }

    private func prepareAddAccountDefaults(for kind: BuiltInProviderKind) {
        let existingDirs = Set(store.settings.providers.map(\.normalizedConfigDir).filter { !$0.isEmpty })
        var nextNum = max(2, store.settings.providers.filter { $0.kind == kind }.count + 1)
        if kind.supportsIsolatedConfigDir {
            while existingDirs.contains(ProviderConfig.suggestedProfileDir(kind: kind, accountSlug: "\(nextNum)")) {
                nextNum += 1
            }
            addConfigDirBox.value = ProviderConfig.suggestedProfileDir(kind: kind, accountSlug: "\(nextNum)")
        } else {
            addConfigDirBox.value = ""
        }
        addAliasBox.value = kind == .custom ? "" : "账号 \(nextNum)"
        customColorBox.value = kind.defaultThemeColor
    }

    private var addAccountCard: some View {
        let kind = addKindBox.value
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("新增平台账号或自定义脚本")
                    .font(.system(size: 12.5, weight: .bold))
                Spacer()
                Text(store.visibleRingSnapshots.count >= store.ringCap ? "当前已满 \(store.ringCap) 环，新增后默认放入展开完整态" : "新增后自动补入空余环位")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Picker("平台类型", selection: Binding(
                    get: { addKindBox.value },
                    set: { newKind in
                        addKindBox.value = newKind
                        prepareAddAccountDefaults(for: newKind)
                    }
                )) {
                    ForEach(BuiltInProviderKind.allCases) { k in
                        Text(k.displayBaseName).tag(k)
                    }
                }
                .frame(width: 175)

                if kind == .custom {
                    TextField("名称 (如 DeepSeek)", text: $customNameBox.value)
                        .textFieldStyle(.roundedBorder)
                    TextField("缩写", text: $customCodeBox.value)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 68)
                    TextField("徽章", text: $customGlyphBox.value)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 52)
                } else {
                    TextField("账号别名（如 主力 / 团队 / 小号）", text: $addAliasBox.value)
                        .textFieldStyle(.roundedBorder)
                }

                Picker("配色", selection: $customColorBox.value) {
                    ForEach(BrandThemeColor.allCases) { c in
                        Text(c.rawValue).tag(c)
                    }
                }
                .frame(width: 112)
            }

            if kind == .custom {
                TextField("Shell 命令（输出 JSON 包含 5h / weekly 剩余百分比）", text: $customCmdBox.value)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
            } else if kind.supportsIsolatedConfigDir {
                HStack(spacing: 6) {
                    Text("独立目录")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(configDirPlaceholder(for: kind), text: $addConfigDirBox.value)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }
            } else if kind == .antigravity {
                Text("说明：agy CLI 使用系统全局单登录态；添加多账号后，每次通过“终端登录 agy”切换账号，LumaQuota 会按邮箱自动归档并保留其他账号上次缓存。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(kind == .custom ? "支持字段：5h, weekly, 5hReset, weeklyReset, plan, note" : "添加后可展开卡片一键终端登录或粘贴独立 Token")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { showAddAccountBox.value = false }
                    .controlSize(.small)
                Button("添加") {
                    let created = store.addAccount(
                        kind: kind,
                        alias: addAliasBox.value,
                        themeColor: customColorBox.value,
                        configDir: kind.supportsIsolatedConfigDir ? addConfigDirBox.value : nil,
                        customName: customNameBox.value,
                        customShortCode: customCodeBox.value,
                        customGlyph: customGlyphBox.value,
                        customCommand: customCmdBox.value
                    )
                    expandedProviderIDBox.value = created.id
                    customNameBox.value = ""
                    customCodeBox.value = ""
                    showAddAccountBox.value = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(kind == .custom && customNameBox.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("界面字号与分辨率适配")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("自动适配 1080p/1440p 普分屏、Retina 屏与 4K/5K 大屏，像素对齐保证所有分辨率下字体清晰可读。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Picker("", selection: Binding(
                        get: { store.settings.uiScaleMode },
                        set: { val in store.updateSettings { $0.uiScaleMode = val } }
                    )) {
                        ForEach(UIScaleMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 120)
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
                        Text("仅针对当前圆环展示中的账号（最多 4 个）触发闪烁提醒；其余未上环账号不打扰。点击详情或移入查看对应圆环后自动关闭。")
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
                    Text("LumaQuota v1.1.0 · MIT Open Source")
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

    private func configDirPlaceholder(for kind: BuiltInProviderKind) -> String {
        switch kind {
        case .claude: return "留空用默认 ~/.claude；多账号填独立 CLAUDE_CONFIG_DIR"
        case .codex: return "留空用默认 ~/.codex；多账号填独立 CODEX_HOME"
        case .opencodeGo: return "留空用默认路径；多账号填独立 XDG_DATA_HOME"
        default: return "可选配置目录"
        }
    }

    private func tokenPlaceholder(for kind: BuiltInProviderKind) -> String {
        switch kind {
        case .claude: return "留空自动读取目录/钥匙串凭证，或粘贴 OAuth Token / .credentials.json"
        case .codex: return "留空自动读取目录 auth.json，或粘贴 Token / 整段 auth.json"
        case .opencodeGo: return "留空自动读取目录 auth.json，或直接填独立 API Key (oc_sk_...)"
        default: return "可选 Token"
        }
    }

    private func loginActionTitle(for cfg: ProviderConfig) -> String {
        switch cfg.kind {
        case .antigravity: return cfg.accountAlias.isEmpty ? "终端登录 agy" : "终端切号登录 agy"
        case .claude: return cfg.usesIsolatedConfigDir ? "终端登录此隔离账号" : "终端登录 Claude"
        case .codex: return cfg.usesIsolatedConfigDir ? "终端登录此隔离账号" : "终端登录 Codex / GPT"
        case .opencodeGo: return "打开 OpenCode 获取 Key"
        case .custom: return "打开帮助"
        }
    }

    private func triggerProviderLogin(for cfg: ProviderConfig) {
        // Commit any unsaved configDir draft first so terminal login targets the exact directory the user typed!
        let effectiveDir: String = {
            if let draft = draftConfigDirsBox.value[cfg.id] {
                let norm = ProviderConfig.normalizeDirectoryPath(draft)
                draftConfigDirsBox.value.removeValue(forKey: cfg.id)
                updateProvider(id: cfg.id) { $0.configDir = norm }
                return norm
            }
            return cfg.normalizedConfigDir
        }()

        switch cfg.kind {
        case .antigravity:
            openTerminalLogin(binaryName: "agy", subcommand: "login", envPrefix: nil)
        case .claude:
            if !effectiveDir.isEmpty {
                ensureProfileDirectory(effectiveDir, writeCodexFileStoreConfig: false)
                openTerminalLogin(binaryName: "claude", subcommand: "login", envPrefix: ("CLAUDE_CONFIG_DIR", effectiveDir))
            } else {
                openTerminalLogin(binaryName: "claude", subcommand: "login", envPrefix: nil)
            }
        case .codex:
            if !effectiveDir.isEmpty {
                ensureProfileDirectory(effectiveDir, writeCodexFileStoreConfig: true)
                openTerminalLogin(binaryName: "codex", subcommand: "login", envPrefix: ("CODEX_HOME", effectiveDir))
            } else {
                openTerminalLogin(binaryName: "codex", subcommand: "login", envPrefix: nil)
            }
        case .opencodeGo:
            if let url = URL(string: "https://opencode.ai/zen") {
                NSWorkspace.shared.open(url)
            }
        case .custom:
            break
        }
    }

    private func ensureProfileDirectory(_ path: String, writeCodexFileStoreConfig: Bool) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: path) {
            try? fm.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        if writeCodexFileStoreConfig {
            let configToml = "\(path)/config.toml"
            if !fm.fileExists(atPath: configToml) {
                try? "cli_auth_credentials_store = \"file\"\n".write(toFile: configToml, atomically: true, encoding: .utf8)
            }
        }
    }

    private func openTerminalLogin(binaryName: String, subcommand: String, envPrefix: (String, String)?) {
        let bin = ProviderUtilities.findBinary(binaryName) ?? binaryName
        // Strict POSIX single-quote escaping + strip any control/newline chars (BUG-11)
        func posixQuote(_ raw: String) -> String {
            let sanitized = raw.filter { !$0.isNewline && ($0.asciiValue.map { $0 >= 32 } ?? true) }
            return "'" + sanitized.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }

        let quotedBin = posixQuote(bin)
        let shellCmd: String
        if let (envKey, envVal) = envPrefix {
            shellCmd = "\(envKey)=\(posixQuote(envVal)) \(quotedBin) \(subcommand)"
        } else {
            shellCmd = "\(quotedBin) \(subcommand)"
        }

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

    private func statusSummary(_ snap: ProviderQuotaSnapshot?, cfg: ProviderConfig) -> String {
        guard let snap else { return "等待首次同步" }
        switch snap.status {
        case .ready:
            let p5 = snap.fiveHour.map { "5h \($0.percentText)" }
            let pw = snap.weekly.map { "周 \($0.percentText)" }
            let parts = [p5, pw].compactMap { $0 }.joined(separator: " · ")
            let prefix = snap.isStale ? "上次缓存 · " : "已连接 · "
            let emailPart = snap.displayAccountHint.map { " (\($0))" } ?? ""
            return "\(prefix)\(parts.isEmpty ? "\(Int(min(100, max(0, snap.headlinePercent)).rounded()))%" : parts)\(emailPart)"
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
