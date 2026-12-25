import SwiftUI

struct LumaQuotaWidgetView: View {
    @ObservedObject var store: QuotaStore

    let canvasSize: CGSize
    let shadowMargin: CGFloat
    let onHoverOrbChanged: (Bool) -> Void
    let onHoverDrawerChanged: (Bool) -> Void
    let onHoverTargetChanged: (OrbHoverTarget) -> Void
    let onToggleExpanded: () -> Void
    let onOpenSettings: () -> Void
    let onRefresh: () -> Void
    let onQuit: () -> Void

    private var isSliver: Bool { store.visualMode == .edgeSliver }
    private var isOrb: Bool { store.visualMode == .compactOrb }
    private var isExpanded: Bool { store.visualMode == .expandedCard }

    private var morphSpring: Animation {
        isExpanded
            ? .spring(response: 0.42, dampingFraction: 0.78, blendDuration: 0)
            : .spring(response: 0.34, dampingFraction: 0.84, blendDuration: 0)
    }

    private var drawerSpring: Animation {
        .spring(response: 0.34, dampingFraction: 0.79, blendDuration: 0)
    }

    private var sliverHeight: CGFloat {
        store.edgeSliverHeight
    }

    private var targetWidth: CGFloat {
        switch store.visualMode {
        case .edgeSliver: return 14
        case .compactOrb: return store.orbDiameter
        case .expandedCard: return 312
        }
    }

    private var targetHeight: CGFloat {
        switch store.visualMode {
        case .edgeSliver: return sliverHeight
        case .compactOrb: return store.orbDiameter
        case .expandedCard: return max(116, min(store.maxExpandedCardHeight, store.expandedCardSize.height))
        }
    }

    private var targetCornerRadius: CGFloat {
        switch store.visualMode {
        case .edgeSliver: return 7
        case .compactOrb: return store.orbDiameter / 2.0
        case .expandedCard: return 20
        }
    }

    private var renderedDrawerTarget: OrbHoverTarget {
        store.activeDrawerTarget != .none ? store.activeDrawerTarget : store.lastVisibleDrawerTarget
    }

    /// Drawer height stays slimmer than orbDiameter with crisp vertical comfort for Chinese 3-line text.
    private var drawerHeight: CGFloat {
        let maxAllowed = max(72, store.orbDiameter - 6)
        switch renderedDrawerTarget {
        case .centerOverview:
            let rows = max(2, store.visibleRingSnapshots.count)
            return min(maxAllowed, 34 + CGFloat(rows) * 17.5)
        case .ring, .none:
            return min(maxAllowed, 82)
        }
    }

    private var drawerVisibleWidth: CGFloat {
        switch renderedDrawerTarget {
        case .centerOverview: return 168
        case .ring, .none: return 160
        }
    }

    private let drawerTuckOverlap: CGFloat = 24

    var body: some View {
        let dockRight = store.settings.anchorRight
        let drawerOpen = store.isDrawerOpen

        ZStack(alignment: store.anchorAlignment) {
            Color.clear

            HStack(alignment: store.settings.anchorTop ? .top : .bottom, spacing: 0) {
                if store.settings.edgeAutoHideEnabled && store.settings.dockedEdge == .left && !isSliver {
                    // Fixed 48pt height (always <= sliver/orb height) so HStack NEVER changes height or bounces vertically on expand!
                    Color.white.opacity(0.001)
                        .frame(width: 6, height: 48)
                        .onHover { onHoverOrbChanged($0) }
                }

                ZStack(alignment: dockRight ? .trailing : .leading) {
                    if isOrb && store.visibleRingSnapshots.count >= 2 {
                        slidingDrawerCard(slidesLeft: dockRight, isOpen: drawerOpen)
                            .zIndex(0)
                    }

                    morphingShell
                        .onHover { onHoverOrbChanged($0) }
                        .zIndex(1)
                }

                if store.settings.edgeAutoHideEnabled && store.settings.dockedEdge == .right && !isSliver {
                    Color.white.opacity(0.001)
                        .frame(width: 6, height: 48)
                        .onHover { onHoverOrbChanged($0) }
                }
            }
            .padding(shadowMargin)
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: store.anchorAlignment)
        .preferredColorScheme(.dark)
    }

    // MARK: - Plan A: Behind-Orb Sliding Frosted Glass Drawer

    private func slidingDrawerCard(slidesLeft: Bool, isOpen: Bool) -> some View {
        let totalWidth = drawerVisibleWidth + drawerTuckOverlap
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let accentColor: Color = {
            if case .ring(let id) = renderedDrawerTarget,
               let snap = store.visibleRingSnapshots.first(where: { $0.id == id }) {
                return snap.themeColor.primaryColor
            }
            return BrandThemeColor.auroraCyan.primaryColor
        }()

        let openPadding = max(0, store.orbDiameter - drawerTuckOverlap)

        return ZStack {
            shape.fill(.regularMaterial)

            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.08),
                        Color.black.opacity(0.32)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

            shape.fill(
                RadialGradient(
                    colors: [accentColor.opacity(0.16), Color.clear],
                    center: slidesLeft ? .leading : .trailing,
                    startRadius: 4,
                    endRadius: 120
                )
            )

            Group {
                switch renderedDrawerTarget {
                case .ring(let id):
                    if let snap = store.visibleRingSnapshots.first(where: { $0.id == id }) {
                        singleRingDrawerBody(snap)
                    } else {
                        overviewDrawerBody
                    }
                case .centerOverview, .none:
                    overviewDrawerBody
                }
            }
            .padding(.leading, slidesLeft ? 12 : (drawerTuckOverlap + 10))
            .padding(.trailing, slidesLeft ? (drawerTuckOverlap + 10) : 12)
            .padding(.vertical, 8)
        }
        .frame(width: totalWidth, height: drawerHeight)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.32),
                        accentColor.opacity(0.24),
                        Color.white.opacity(0.08)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
        )
        .shadow(color: Color.black.opacity(0.28), radius: 12, x: 0, y: 5)
        .contentShape(shape)
        // Strictly attach `.onHover` BEFORE `.padding(...)` so hover area matches ONLY the visible drawer card (BUG-04)!
        .onHover { hovering in
            if hovering && !isOpen { return }
            onHoverDrawerChanged(hovering)
        }
        .onDisappear {
            onHoverDrawerChanged(false)
        }
        .padding(.trailing, slidesLeft ? (isOpen ? openPadding : 14) : 0)
        .padding(.leading, slidesLeft ? 0 : (isOpen ? openPadding : 14))
        .scaleEffect(x: isOpen ? 1.0 : 0.48, y: isOpen ? 1.0 : 0.86, anchor: slidesLeft ? .trailing : .leading)
        .opacity(isOpen ? 1.0 : 0.0)
        .allowsHitTesting(isOpen)
        .animation(drawerSpring, value: isOpen)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: renderedDrawerTarget)
    }

    private func singleRingDrawerBody(_ snap: ProviderQuotaSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 5) {
                Circle()
                    .fill(snap.themeColor.primaryColor)
                    .frame(width: 6, height: 6)
                    .shadow(color: snap.themeColor.primaryColor.opacity(0.75), radius: 2.5)

                Text(snap.name)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer(minLength: 2)

                Button {
                    onToggleExpanded()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(TactileSpringButtonStyle())
                .help("展开全部详情")
            }

            if snap.status.isReady {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let fh = snap.fiveHour {
                        Text(fh.percentText)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text(fh.label)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(snap.themeColor.primaryColor)
                        Spacer(minLength: 2)
                        if let r = ResetTimeFormatter.format(date: fh.resetDate, rawText: fh.resetText, compact: true, now: store.now) {
                            Text(r)
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.52))
                        }
                    } else if let wk = snap.weekly {
                        Text(wk.percentText)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text(wk.label)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(snap.themeColor.primaryColor)
                        Spacer(minLength: 2)
                        if let r = ResetTimeFormatter.format(date: wk.resetDate, rawText: wk.resetText, compact: true, now: store.now) {
                            Text(r)
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.52))
                        }
                    }
                }

                if let wk = snap.weekly, snap.fiveHour != nil {
                    HStack(spacing: 4) {
                        Text("周额度")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.54))
                        Text(wk.percentText)
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(snap.themeColor.weeklyTintColor.opacity(0.95))
                            .contentTransition(.numericText())
                        Spacer(minLength: 2)
                        if let r = ResetTimeFormatter.format(date: wk.resetDate, rawText: wk.resetText, compact: true, now: store.now) {
                            Text(r)
                                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                }
            } else {
                Text(drawerStatusMessage(snap.status))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(2)
            }
        }
    }

    private var overviewDrawerBody: some View {
        let rings = store.visibleRingSnapshots
        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 4) {
                Text("全部概览")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.62))
                Spacer()
                Button { onRefresh() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(TactileSpringButtonStyle())
                .help("刷新全部")

                Button { onToggleExpanded() } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(TactileSpringButtonStyle())
                .help("展开详情卡片")
            }

            ForEach(rings) { snap in
                HStack(spacing: 5) {
                    Circle()
                        .fill(snap.themeColor.primaryColor)
                        .frame(width: 5, height: 5)
                    Text(snap.shortCode)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.84))
                        .frame(width: 28, alignment: .leading)
                    Spacer(minLength: 2)
                    if snap.status.isReady {
                        Text(snap.fiveHour?.percentText ?? "\(Int(min(100, max(0, snap.headlinePercent)).rounded()))%")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        if let wk = snap.weekly {
                            Text("周\(wk.percentText)")
                                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.52))
                                .frame(width: 34, alignment: .trailing)
                        }
                    } else {
                        Text("--")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
        }
    }

    private func drawerStatusMessage(_ status: ProviderStatus) -> String {
        switch status {
        case .idle: return "等待同步"
        case .loading: return "正在同步额度…"
        case .ready: return "已连接"
        case .notConfigured(let msg): return msg
        case .error(let msg): return msg
        }
    }

    // MARK: - Main Morphing Shell (Edge Sliver ⇄ Concentric Orb ⇄ Expanded Card)

    private var morphingShell: some View {
        let shape = RoundedRectangle(cornerRadius: targetCornerRadius, style: .continuous)
        let accentTint = store.visibleRingSnapshots.first?.themeColor.primaryColor ?? Color.cyan
        let isAlertFlashing = store.hasUnacknowledgedAlert && !isExpanded
        let pulseOn = isAlertFlashing && store.alertPulsePhase
        let alertCrimson = Color(red: 1.0, green: 0.26, blue: 0.34)

        return ZStack(alignment: store.anchorAlignment) {
            shape.fill(.regularMaterial)

            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.085),
                        Color.black.opacity(isExpanded ? 0.34 : 0.28)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

            shape.fill(
                RadialGradient(
                    colors: [
                        accentTint.opacity(isOrb ? 0.14 : (isSliver ? 0.18 : 0.09)),
                        Color.clear
                    ],
                    center: .topLeading,
                    startRadius: 2,
                    endRadius: isOrb ? (store.orbDiameter * 0.85) : 180
                )
            )

            // Layer A: Edge Sliver (unified lockstep morph with shell — zero conflicting inner animation curves!)
            edgeSliverContent
                .frame(width: 14, height: sliverHeight)
                .opacity(isSliver ? 1 : 0)
                .scaleEffect(isSliver ? 1.0 : 0.76, anchor: store.anchorUnitPoint)
                .allowsHitTesting(isSliver)

            // Layer B: Concentric Orb (silky Apple liquid glass melt in exact lockstep with morphSpring!)
            compactOrbContent
                .frame(width: store.orbDiameter, height: store.orbDiameter)
                .opacity(isOrb ? 1 : 0)
                .scaleEffect(isOrb ? 1.0 : (isExpanded ? 0.94 : 0.72), anchor: store.anchorUnitPoint)
                .blur(radius: isOrb ? 0 : 3.5)
                .allowsHitTesting(isOrb)

            // Layer C: Expanded Multi-Platform Card (silky liquid glass bloom in exact lockstep with morphSpring!)
            expandedCardContent
                .frame(width: 312)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(isExpanded ? 1 : 0)
                .scaleEffect(isExpanded ? 1.0 : 0.88, anchor: store.anchorUnitPoint)
                .blur(radius: isExpanded ? 0 : 3.5)
                .allowsHitTesting(isExpanded)
        }
        .frame(width: targetWidth, height: targetHeight, alignment: store.anchorAlignment)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isAlertFlashing
                        ? [
                            alertCrimson.opacity(pulseOn ? 0.96 : 0.38),
                            Color(red: 1.0, green: 0.46, blue: 0.28).opacity(pulseOn ? 0.85 : 0.25),
                            alertCrimson.opacity(pulseOn ? 0.82 : 0.28)
                        ]
                        : [
                            Color.white.opacity(store.isHoveringOrb ? 0.42 : 0.34),
                            accentTint.opacity(isOrb ? 0.18 : 0.12),
                            Color.white.opacity(0.08)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isAlertFlashing ? (pulseOn ? 1.85 : 1.1) : (isSliver ? 0.85 : 1.0)
            )
        )
        .shadow(
            color: isAlertFlashing
                ? alertCrimson.opacity(pulseOn ? 0.62 : 0.16)
                : Color.black.opacity(isSliver ? 0.26 : (isExpanded ? 0.40 : 0.32)),
            radius: isAlertFlashing ? (pulseOn ? 18 : 10) : (isSliver ? 8 : (isExpanded ? 20 : 14)),
            x: 0,
            y: isAlertFlashing ? 2 : (isSliver ? 2 : (isExpanded ? 10 : 6))
        )
        .scaleEffect(isOrb && store.isHoveringOrb && !store.isDragging && store.visibleRingSnapshots.count == 1 ? 1.032 : 1.0, anchor: store.anchorUnitPoint)
        .contentShape(shape)
        .animation(morphSpring, value: store.visualMode)
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: targetWidth)
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: targetHeight)
        .animation(.spring(response: 0.26, dampingFraction: 0.74), value: store.isHoveringOrb)
        .animation(.easeInOut(duration: 0.68), value: pulseOn)
        .contextMenu {
            Button(isExpanded ? "收起为同心圆" : "展开额度详情") {
                onToggleExpanded()
            }
            Button("立即刷新全部平台") { onRefresh() }
            Divider()
            Button(store.settings.edgeAutoHideEnabled ? "关闭贴边自动隐藏" : "开启贴边自动隐藏") {
                store.updateSettings { $0.edgeAutoHideEnabled.toggle() }
            }
            Divider()
            Button("偏好设置…") { onOpenSettings() }
            Button("退出 LumaQuota") { onQuit() }
        }
    }

    // MARK: - Mode 1: Edge Auto-Peek Sliver

    private var edgeSliverContent: some View {
        let rings = store.visibleRingSnapshots
        let count = max(1, rings.count)
        let verticalPad: CGFloat = 7.0
        let barSpacing: CGFloat = 4.0
        let usableHeight = max(16.0, sliverHeight - verticalPad * 2.0 - barSpacing * CGFloat(count - 1))
        let segmentHeight = usableHeight / CGFloat(count)
        let alertCrimson = Color(red: 1.0, green: 0.28, blue: 0.36)

        return VStack(spacing: barSpacing) {
            if rings.isEmpty {
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 4.0, height: usableHeight)
            } else {
                ForEach(rings) { snap in
                    let fiveHourFrac = snap.status.isReady
                        ? max(0.08, snap.fiveHour?.clampedFraction ?? snap.weekly?.clampedFraction ?? 0.16)
                        : 0.16
                    let weeklyFrac = (snap.status.isReady && snap.fiveHour != nil && snap.weekly != nil)
                        ? max(0.08, snap.weekly?.clampedFraction ?? 0)
                        : 0.0
                    let isFlashing = store.isActivelyFlashing(providerID: snap.id)
                    let barColor = (isFlashing && store.alertPulsePhase) ? alertCrimson : snap.themeColor.primaryColor

                    ZStack(alignment: .bottom) {
                        Capsule()
                            .fill(Color.white.opacity(0.14))
                            .frame(width: 4.5, height: segmentHeight)

                        if weeklyFrac > 0.01 {
                            Capsule()
                                .fill(barColor.opacity(0.36))
                                .frame(width: 4.5, height: max(3.5, segmentHeight * weeklyFrac))
                        }

                        Capsule()
                            .fill(barColor)
                            .frame(width: 4.5, height: max(3.5, segmentHeight * fiveHourFrac))
                            .shadow(color: barColor.opacity(isFlashing ? 0.95 : 0.72), radius: isFlashing ? 4.0 : 2.5)
                    }
                    .opacity(isFlashing ? (store.alertPulsePhase ? 1.0 : 0.40) : 1.0)
                    .animation(.easeInOut(duration: 0.68), value: store.alertPulsePhase)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, verticalPad)
        .onTapGesture {
            onToggleExpanded()
        }
    }

    // MARK: - Mode 2: Concentric Dual-Layer Orb

    private var compactOrbContent: some View {
        let rings = store.visibleRingSnapshots
        return ConcentricQuotaRingsView(
            store: store,
            snapshots: rings,
            diameter: store.orbDiameter,
            onHoverTargetChanged: onHoverTargetChanged
        )
        .onTapGesture {
            onToggleExpanded()
        }
    }

    // MARK: - Mode 3: Expanded Multi-Platform Detail Card

    private var expandedCardContent: some View {
        let cards = store.activeCardSnapshots
        let ringIDs = Set(store.visibleRingSnapshots.map(\.id))
        let maxListHeight = max(120, store.maxExpandedCardHeight - 102)
        let estimatedRowsHeight = CGFloat(cards.count) * 78.0 + 24.0
        let needsScroll = cards.count > 4 || estimatedRowsHeight > maxListHeight

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [BrandThemeColor.auroraCyan.primaryColor, BrandThemeColor.terracottaOrange.primaryColor],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 2
                            )
                            .frame(width: 16, height: 16)
                        Circle()
                            .stroke(BrandThemeColor.electricIndigo.primaryColor, lineWidth: 1.5)
                            .frame(width: 9, height: 9)
                    }

                    VStack(alignment: .leading, spacing: 0.5) {
                        Text("LumaQuota")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        Text("实色 = 5h · 半透明 = 周额度")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.56))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    onToggleExpanded()
                }

                HStack(spacing: 5) {
                    headerIconButton(
                        systemName: "arrow.clockwise",
                        tint: .white.opacity(store.isRefreshingAny ? 0.45 : 0.84),
                        help: "刷新所有平台"
                    ) {
                        onRefresh()
                    }

                    headerIconButton(
                        systemName: "gearshape",
                        tint: .white.opacity(0.84),
                        help: "设置与平台配置"
                    ) {
                        onOpenSettings()
                    }

                    headerIconButton(
                        systemName: "circle.circle",
                        tint: .white.opacity(0.92),
                        help: "收起为同心圆 (点击标题栏或按 Esc 亦可)"
                    ) {
                        onToggleExpanded()
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 10)

            Divider().overlay(Color.white.opacity(0.11))

            if cards.isEmpty {
                VStack(spacing: 8) {
                    Text("尚未启用任何订阅平台")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                    Button("打开偏好设置启用平台") {
                        onOpenSettings()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(BrandThemeColor.auroraCyan.primaryColor)
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else if needsScroll {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(cards) { snap in
                            ProviderDetailCardRow(
                                snapshot: snap,
                                now: store.now,
                                isPinnedToRing: ringIDs.contains(snap.id),
                                isLowAlert: store.isBelowUserThreshold(snap),
                                onConfigure: onOpenSettings
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .frame(height: maxListHeight)
            } else {
                VStack(spacing: 8) {
                    ForEach(cards) { snap in
                        ProviderDetailCardRow(
                            snapshot: snap,
                            now: store.now,
                            isPinnedToRing: ringIDs.contains(snap.id),
                            isLowAlert: store.isBelowUserThreshold(snap),
                            onConfigure: onOpenSettings
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            Divider().overlay(Color.white.opacity(0.11))

            HStack(spacing: 6) {
                if store.settings.edgeAutoHideEnabled && store.settings.dockedEdge != .none {
                    Image(systemName: store.settings.dockedEdge == .right ? "sidebar.right" : "sidebar.left")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(BrandThemeColor.auroraCyan.primaryColor.opacity(0.9))
                    Text("已贴边 · 收起自动隐身")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                } else {
                    Text("拖到屏幕左/右边缘可自动隐身")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.52))
                }

                Spacer()

                Text(updatedAgoLabel)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.52))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { reportExpandedHeight(geo.size) }
                    .onChange(of: geo.size) { _, newSize in reportExpandedHeight(newSize) }
            }
        )
    }

    private func reportExpandedHeight(_ size: CGSize) {
        let clamped = CGSize(width: 312, height: max(116, min(store.maxExpandedCardHeight, ceil(size.height))))
        if abs(store.expandedCardSize.height - clamped.height) > 0.5 {
            DispatchQueue.main.async {
                store.expandedCardSize = clamped
            }
        }
    }

    private var updatedAgoLabel: String {
        guard let latest = store.activeCardSnapshots.map(\.fetchedAt).max() else { return "等待同步" }
        let secs = max(0, Int(store.now.timeIntervalSince(latest)))
        if secs < 10 { return "刚刚更新" }
        if secs < 60 { return "\(secs)秒前" }
        return "\(secs / 60)分钟前"
    }

    private func headerIconButton(
        systemName: String,
        tint: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.10))
                        .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 0.6))
                )
        }
        .buttonStyle(TactileSpringButtonStyle())
        .help(help)
    }
}

private struct ProviderDetailCardRow: View {
    let snapshot: ProviderQuotaSnapshot
    let now: Date
    let isPinnedToRing: Bool
    let isLowAlert: Bool
    let onConfigure: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            MiniDualQuotaRingView(snapshot: snapshot, size: 36, lineWidth: 4.0)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(snapshot.name)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let plan = snapshot.planName, !plan.isEmpty {
                        Text(plan)
                            .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(snapshot.themeColor.primaryColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule().fill(snapshot.themeColor.primaryColor.opacity(0.16))
                            )
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    if isLowAlert {
                        Text("低额度")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.42))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule().fill(Color(red: 1.0, green: 0.28, blue: 0.36).opacity(0.18))
                            )
                    } else if isPinnedToRing {
                        Text(snapshot.shortCode)
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.50))
                    }
                }

                switch snapshot.status {
                case .ready:
                    VStack(spacing: 3.5) {
                        if let fh = snapshot.fiveHour {
                            QuotaLinearBarRow(
                                label: fh.label,
                                percent: fh.remainingPercent,
                                resetText: ResetTimeFormatter.format(date: fh.resetDate, rawText: fh.resetText, compact: true, now: now),
                                color: snapshot.themeColor.primaryColor,
                                opacity: 1.0
                            )
                        }
                        if let wk = snapshot.weekly {
                            QuotaLinearBarRow(
                                label: wk.label,
                                percent: wk.remainingPercent,
                                resetText: ResetTimeFormatter.format(date: wk.resetDate, rawText: wk.resetText, compact: true, now: now),
                                color: snapshot.themeColor.weeklyTintColor,
                                opacity: 0.48
                            )
                        }
                        if let note = snapshot.extraNote, !note.isEmpty {
                            HStack {
                                Text(note)
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(snapshot.isStale ? Color(red: 1.0, green: 0.78, blue: 0.36) : .white.opacity(0.56))
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                    }

                case .loading, .idle:
                    Text("正在读取本地额度…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.58))

                case .notConfigured(let hint):
                    HStack(spacing: 6) {
                        Text(hint)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.58))
                            .lineLimit(1)
                        Spacer()
                        Button("配置") { onConfigure() }
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(snapshot.themeColor.primaryColor)
                            .buttonStyle(.plain)
                    }

                case .error(let msg):
                    Text(msg)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color(red: 1.0, green: 0.48, blue: 0.52))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8.5)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.white.opacity(0.065))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(
                            isLowAlert
                                ? Color(red: 0.98, green: 0.25, blue: 0.36).opacity(0.55)
                                : Color.white.opacity(0.11),
                            lineWidth: isLowAlert ? 1.0 : 0.75
                        )
                )
        )
    }
}

private struct QuotaLinearBarRow: View {
    let label: String
    let percent: Double
    let resetText: String?
    let color: Color
    let opacity: Double

    var body: some View {
        let clamped = min(100, max(0, percent))
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.64))
                .frame(width: 18, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.11))
                    Capsule()
                        .fill(color.opacity(opacity))
                        .frame(width: max(3, geo.size.width * CGFloat(clamped / 100.0)))
                }
            }
            .frame(height: 5)

            Text("\(Int(clamped.rounded()))%")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(opacity > 0.7 ? 0.96 : 0.80))
                .frame(width: 30, alignment: .trailing)

            if let resetText {
                Text(resetText)
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.48))
                    .frame(width: 34, alignment: .trailing)
                    .lineLimit(1)
            }
        }
    }
}
