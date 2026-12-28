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

    /// Signature Dynamic-Island elastic spring — buoyant, silky settle with gentle overshoot, identical forward & reverse for smooth interruption!
    private var morphSpring: Animation {
        .spring(response: 0.36, dampingFraction: 0.74, blendDuration: 0.14)
    }

    private var drawerSpring: Animation {
        .spring(response: 0.30, dampingFraction: 0.75, blendDuration: 0.12)
    }

    private var sliverHeight: CGFloat {
        store.edgeSliverHeight
    }

    private var targetWidth: CGFloat {
        switch store.visualMode {
        case .edgeSliver: return 14
        case .compactOrb: return store.orbDiameter
        case .expandedCard: return store.expandedCardWidth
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

    /// Drawer height stays slimmer than orbDiameter with crisp vertical comfort for Chinese 3-line text across resolutions.
    private var drawerHeight: CGFloat {
        let s = store.effectiveUIScale
        let maxAllowed = max(74 * s, store.orbDiameter - 4)
        switch renderedDrawerTarget {
        case .centerOverview:
            let rows = max(2, store.visibleRingSnapshots.count)
            return min(maxAllowed, (36 + CGFloat(rows) * 18.5) * s).rounded()
        case .ring, .none:
            return min(maxAllowed, 88 * s).rounded()
        }
    }

    private var drawerVisibleWidth: CGFloat {
        let s = min(1.18, store.effectiveUIScale)
        switch renderedDrawerTarget {
        case .centerOverview:
            let rings = store.visibleRingSnapshots
            let hasLongCode = rings.contains { store.compactRingCode(for: $0, in: rings).count > 3 }
            return ((hasLongCode ? 174 : 164) * s).rounded()
        case .ring, .none:
            return (158 * s).rounded()
        }
    }

    private let drawerTuckOverlap: CGFloat = 24

    var body: some View {
        let dockRight = store.settings.anchorRight
        let drawerOpen = store.isDrawerOpen
        let rightEdgeGap: CGFloat = (store.settings.edgeAutoHideEnabled && store.settings.dockedEdge == .right && !isSliver) ? 6 : 0
        let leftEdgeGap: CGFloat = (store.settings.edgeAutoHideEnabled && store.settings.dockedEdge == .left && !isSliver) ? 6 : 0

        ZStack(alignment: store.anchorAlignment) {
            Color.clear

            ZStack(alignment: dockRight ? .trailing : .leading) {
                if isOrb && store.visibleRingSnapshots.count >= 2 {
                    slidingDrawerCard(slidesLeft: dockRight, isOpen: drawerOpen, edgeGap: dockRight ? rightEdgeGap : leftEdgeGap)
                        .zIndex(0)
                }

                // Single unified hover container covering BOTH morphingShell AND the full-height 6pt docked-edge bridge
                // (eliminates dual-onHover fighting and bottom-half sliver ping-pong bounce!)
                HStack(alignment: store.settings.anchorTop ? .top : .bottom, spacing: 0) {
                    if leftEdgeGap > 0 {
                        Color.white.opacity(0.001)
                            .frame(width: leftEdgeGap, height: targetHeight)
                    }

                    morphingShell

                    if rightEdgeGap > 0 {
                        Color.white.opacity(0.001)
                            .frame(width: rightEdgeGap, height: targetHeight)
                    }
                }
                .onHover { onHoverOrbChanged($0) }
                .zIndex(1)
            }
            .padding(shadowMargin)
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: store.anchorAlignment)
        .preferredColorScheme(.dark)
    }

    // MARK: - Plan A: Behind-Orb Sliding Frosted Glass Drawer

    private func slidingDrawerCard(slidesLeft: Bool, isOpen: Bool, edgeGap: CGFloat) -> some View {
        let totalWidth = drawerVisibleWidth + drawerTuckOverlap
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let accentColor: Color = {
            if case .ring(let id) = renderedDrawerTarget,
               let snap = store.visibleRingSnapshots.first(where: { $0.id == id }) {
                return store.resolvedPalette(for: snap).primaryColor
            }
            return BrandThemeColor.auroraCyan.primaryColor
        }()

        let openPadding = max(0, store.orbDiameter - drawerTuckOverlap) + edgeGap
        let singleRingSnap: ProviderQuotaSnapshot? = {
            if case .ring(let id) = renderedDrawerTarget,
               let match = store.visibleRingSnapshots.first(where: { $0.id == id }) {
                return match
            }
            if let lastID = store.lastVisibleSingleRingID,
               let fallback = store.visibleRingSnapshots.first(where: { $0.id == lastID }) {
                return fallback
            }
            return store.visibleRingSnapshots.first
        }()
        let isOverviewMode: Bool = {
            if case .ring(let id) = renderedDrawerTarget,
               store.visibleRingSnapshots.contains(where: { $0.id == id }) {
                return false
            }
            return true
        }()
        let modePopSpring = Animation.spring(response: 0.26, dampingFraction: 0.74, blendDuration: 0.08)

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

            // Instrument-cluster zero-ghosting content stack:
            // - Ring <-> Ring: live numeric wheel roll + elastic bar glide + zero-smear instant text swap (.identity)
            // - Ring <-> Overview: clean 55ms clear-out + 120ms elastic pop-in (never double-exposes both layouts!)
            ZStack {
                if let snap = singleRingSnap {
                    singleRingDrawerBody(snap)
                        .scaleEffect(isOverviewMode ? 0.95 : 1.0, anchor: .center)
                        .animation(modePopSpring, value: isOverviewMode)
                        .animation(isOverviewMode ? .easeOut(duration: 0.055) : .easeOut(duration: 0.12).delay(0.03)) { view in
                            view.opacity(isOverviewMode ? 0 : 1)
                        }
                        .allowsHitTesting(!isOverviewMode)
                }

                overviewDrawerBody
                    .scaleEffect(isOverviewMode ? 1.0 : 0.95, anchor: .center)
                    .animation(modePopSpring, value: isOverviewMode)
                    .animation(isOverviewMode ? .easeOut(duration: 0.12).delay(0.03) : .easeOut(duration: 0.055)) { view in
                        view.opacity(isOverviewMode ? 1 : 0)
                    }
                    .allowsHitTesting(isOverviewMode)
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
        .onTapGesture {
            if store.hasUnacknowledgedAlert {
                store.acknowledgeAllAlerts()
            }
        }
        // Strictly attach `.onHover` BEFORE `.padding(...)` so hover area matches ONLY the visible drawer card (BUG-04)!
        .onHover { hovering in
            if hovering && !isOpen { return }
            onHoverDrawerChanged(hovering)
        }
        .onDisappear {
            onHoverDrawerChanged(false)
        }
        .padding(.trailing, slidesLeft ? (isOpen ? openPadding : (14 + edgeGap)) : 0)
        .padding(.leading, slidesLeft ? 0 : (isOpen ? openPadding : (14 + edgeGap)))
        .scaleEffect(x: isOpen ? 1.0 : 0.48, y: isOpen ? 1.0 : 0.86, anchor: slidesLeft ? .trailing : .leading)
        .opacity(isOpen ? 1.0 : 0.0)
        .allowsHitTesting(isOpen)
        .animation(drawerSpring, value: isOpen)
        .animation(.spring(response: 0.28, dampingFraction: 0.74, blendDuration: 0.10), value: renderedDrawerTarget)
    }

    private func singleRingDrawerBody(_ snap: ProviderQuotaSnapshot) -> some View {
        let palette = store.resolvedPalette(for: snap)

        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 5) {
                Circle()
                    .fill(palette.primaryColor)
                    .frame(width: 6, height: 6)
                    .shadow(color: palette.primaryColor.opacity(0.75), radius: 2.5)

                Text(snap.displayName)
                    .font(.system(size: store.scaledFontSize(11.5, minLowDPI: 12.0), weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .contentTransition(.identity)
                    .transaction { $0.animation = nil }

                Spacer(minLength: 2)

                Button {
                    onToggleExpanded()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(Color.white.opacity(0.11)))
                }
                .buttonStyle(TactileSpringButtonStyle())
                .help("展开全部详情")
            }

            if snap.status.isReady {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let fh = snap.fiveHour {
                        Text(fh.percentText)
                            .font(.system(size: store.scaledFontSize(17.0, minLowDPI: 17.5), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text(fh.label)
                            .font(.system(size: store.scaledFontSize(10.0, minLowDPI: 10.5), weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.primaryColor)
                            .contentTransition(.identity)
                            .transaction { $0.animation = nil }
                        Spacer(minLength: 2)
                        if let r = ResetTimeFormatter.format(date: fh.resetDate, rawText: fh.resetText, compact: true, now: store.now) {
                            Text(r)
                                .font(.system(size: store.scaledFontSize(9.5, minLowDPI: 10.5), weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.68))
                                .contentTransition(.identity)
                                .transaction { $0.animation = nil }
                        }
                    } else if let wk = snap.weekly {
                        Text(wk.percentText)
                            .font(.system(size: store.scaledFontSize(17.0, minLowDPI: 17.5), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text(wk.label)
                            .font(.system(size: store.scaledFontSize(10.0, minLowDPI: 10.5), weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.primaryColor)
                            .contentTransition(.identity)
                            .transaction { $0.animation = nil }
                        Spacer(minLength: 2)
                        if let r = ResetTimeFormatter.format(date: wk.resetDate, rawText: wk.resetText, compact: true, now: store.now) {
                            Text(r)
                                .font(.system(size: store.scaledFontSize(9.5, minLowDPI: 10.5), weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.68))
                                .contentTransition(.identity)
                                .transaction { $0.animation = nil }
                        }
                    }
                }

                if let fh = snap.fiveHour ?? snap.weekly {
                    drawerMiniDualBar(
                        fiveHourFraction: snap.fiveHour?.clampedFraction ?? fh.clampedFraction,
                        weeklyFraction: (snap.fiveHour != nil ? snap.weekly?.clampedFraction : nil),
                        palette: palette,
                        height: 3.5
                    )
                    .padding(.vertical, 1)
                }

                if let wk = snap.weekly, snap.fiveHour != nil {
                    HStack(spacing: 4) {
                        Text("周额度")
                            .font(.system(size: store.scaledFontSize(10.0, minLowDPI: 10.5), weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                        Text(wk.percentText)
                            .font(.system(size: store.scaledFontSize(10.8, minLowDPI: 11.5), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.weeklyTintColor.opacity(0.98))
                            .contentTransition(.numericText())
                        Spacer(minLength: 2)
                        if let r = ResetTimeFormatter.format(date: wk.resetDate, rawText: wk.resetText, compact: true, now: store.now) {
                            Text(r)
                                .font(.system(size: store.scaledFontSize(9.2, minLowDPI: 10.0), weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.62))
                                .contentTransition(.identity)
                                .transaction { $0.animation = nil }
                        }
                    }
                }
            } else {
                Text(drawerStatusMessage(snap.status))
                    .font(.system(size: store.scaledFontSize(10.5, minLowDPI: 11.0), weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
                    .contentTransition(.identity)
                    .transaction { $0.animation = nil }
            }
        }
    }

    private func drawerMiniDualBar(
        fiveHourFraction: Double,
        weeklyFraction: Double?,
        palette: RingColorPalette,
        height: CGFloat
    ) -> some View {
        let fhClamped = min(1.0, max(0.0, fiveHourFraction))
        let wkClamped = weeklyFraction.map { min(1.0, max(0.0, $0)) }
        let barSpring = Animation.spring(response: 0.34, dampingFraction: 0.72, blendDuration: 0.10)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                if let wk = wkClamped, wk > 0.01 {
                    Capsule()
                        .fill(palette.weeklyTintColor.opacity(0.42))
                        .frame(width: max(3, geo.size.width * CGFloat(wk)))
                        .animation(barSpring, value: wk)
                }
                if fhClamped > 0.01 {
                    Capsule()
                        .fill(palette.primaryColor)
                        .frame(width: max(3, geo.size.width * CGFloat(fhClamped)))
                        .animation(barSpring, value: fhClamped)
                }
            }
        }
        .frame(height: height)
    }

    private var overviewDrawerBody: some View {
        let rings = store.visibleRingSnapshots
        let hasLongCode = rings.contains { store.compactRingCode(for: $0, in: rings).count > 3 }
        let codeColWidth: CGFloat = ((hasLongCode ? 38 : 27) * min(1.18, store.effectiveUIScale)).rounded()

        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 4) {
                Text("全部概览")
                    .font(.system(size: store.scaledFontSize(10.0, minLowDPI: 10.5), weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.72))
                Spacer()
                Button { onRefresh() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.80))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.white.opacity(0.11)))
                }
                .buttonStyle(TactileSpringButtonStyle())
                .help("刷新全部")

                Button { onToggleExpanded() } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.80))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.white.opacity(0.11)))
                }
                .buttonStyle(TactileSpringButtonStyle())
                .help("展开详情卡片")
            }

            ForEach(rings) { snap in
                let palette = store.resolvedPalette(for: snap)
                let code = store.compactRingCode(for: snap, in: rings)
                HStack(spacing: 5) {
                    Circle()
                        .fill(palette.primaryColor)
                        .frame(width: 5, height: 5)
                    Text(code)
                        .font(.system(size: store.scaledFontSize(9.5, minLowDPI: 10.2), weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: codeColWidth, alignment: .leading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)
                        .contentTransition(.identity)
                        .transaction { $0.animation = nil }

                    if snap.status.isReady {
                        drawerMiniDualBar(
                            fiveHourFraction: snap.fiveHour?.clampedFraction ?? snap.weekly?.clampedFraction ?? 0,
                            weeklyFraction: snap.fiveHour != nil ? snap.weekly?.clampedFraction : nil,
                            palette: palette,
                            height: 3.5
                        )
                        Text(snap.fiveHour?.percentText ?? "\(Int(min(100, max(0, snap.headlinePercent)).rounded()))%")
                            .font(.system(size: store.scaledFontSize(10.4, minLowDPI: 11.0), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .contentTransition(.numericText())
                            .frame(width: (28 * min(1.18, store.effectiveUIScale)).rounded(), alignment: .trailing)
                        if let wk = snap.weekly {
                            Text("周\(wk.percentText)")
                                .font(.system(size: store.scaledFontSize(8.8, minLowDPI: 9.5), weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.68))
                                .contentTransition(.numericText())
                                .frame(width: (32 * min(1.18, store.effectiveUIScale)).rounded(), alignment: .trailing)
                                .lineLimit(1)
                        }
                    } else {
                        Spacer(minLength: 2)
                        Text("--")
                            .font(.system(size: store.scaledFontSize(10.0, minLowDPI: 10.5)))
                            .foregroundStyle(.white.opacity(0.58))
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
        let accentTint: Color = {
            if let first = store.visibleRingSnapshots.first {
                return store.resolvedPalette(for: first).primaryColor
            }
            return Color.cyan
        }()
        let isAlertFlashing = store.hasUnacknowledgedAlert && !isExpanded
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

            // Layer A: Edge Sliver — inner colored bars stretch & bounce with the glass pill
            edgeSliverContent
                .frame(width: 14, height: sliverHeight)
                .scaleEffect(x: isSliver ? 1.0 : 0.45, y: isSliver ? 1.0 : 0.85, anchor: store.anchorUnitPoint)
                .animation(isSliver ? .easeOut(duration: 0.17) : .easeInOut(duration: 0.11)) { view in
                    view.opacity(isSliver ? 1 : 0)
                }
                .allowsHitTesting(isSliver)

            // Layer B: Concentric Orb — stretches out of sliver (0.34x0.64 -> 1.0) & bounces into circle in lockstep with the glass backdrop!
            compactOrbContent
                .frame(width: store.orbDiameter, height: store.orbDiameter)
                .scaleEffect(
                    x: isOrb ? 1.0 : (isExpanded ? 1.14 : 0.34),
                    y: isOrb ? 1.0 : (isExpanded ? 1.14 : 0.64),
                    anchor: store.anchorUnitPoint
                )
                .animation(isOrb ? .easeOut(duration: 0.18) : .easeInOut(duration: 0.11)) { view in
                    view.opacity(isOrb ? 1 : 0)
                }
                .allowsHitTesting(isOrb)

            // Layer C: Expanded Multi-Platform Card — rides the glass shell's elastic bounce with subtle scale + directional lift
            expandedCardContent
                .frame(width: store.expandedCardWidth)
                .fixedSize(horizontal: false, vertical: true)
                .scaleEffect(isExpanded ? 1.0 : 0.88, anchor: store.anchorUnitPoint)
                .offset(y: isExpanded ? 0 : (store.settings.anchorTop ? -6 : 6))
                .animation(isExpanded ? .easeOut(duration: 0.18) : .easeInOut(duration: 0.11)) { view in
                    view.opacity(isExpanded ? 1 : 0)
                }
                .allowsHitTesting(isExpanded)
        }
        .frame(width: targetWidth, height: targetHeight, alignment: store.anchorAlignment)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(store.isHoveringOrb ? 0.42 : 0.34),
                        accentTint.opacity(isOrb ? 0.18 : 0.12),
                        Color.white.opacity(0.08)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isSliver ? 0.85 : 1.0
            )
        )
        .shadow(
            color: Color.black.opacity(isSliver ? 0.26 : (isExpanded ? 0.40 : 0.32)),
            radius: isSliver ? 8 : (isExpanded ? 20 : 14),
            x: 0,
            y: isSliver ? 2 : (isExpanded ? 10 : 6)
        )
        .overlay {
            // Isolated pure-GPU 120Hz crimson breathing overlay (animates CALayer opacity, never non-animatable gradient stops, never cancelled by hover/morph!)
            if isAlertFlashing {
                PureGPUBreathingView(isActive: true, minOpacity: 0.24, maxOpacity: 1.0) {
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    alertCrimson.opacity(0.96),
                                    Color(red: 1.0, green: 0.46, blue: 0.28).opacity(0.86),
                                    alertCrimson.opacity(0.84)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.75
                        )
                        .shadow(color: alertCrimson.opacity(0.66), radius: 14, x: 0, y: 2)
                }
                .allowsHitTesting(false)
            }
        }
        .scaleEffect(isOrb && store.isHoveringOrb && !store.isDragging && store.visibleRingSnapshots.count == 1 ? 1.045 : 1.0, anchor: store.anchorUnitPoint)
        .contentShape(shape)
        .animation(morphSpring, value: store.visualMode)
        .animation(.spring(response: 0.34, dampingFraction: 0.78, blendDuration: 0.12), value: store.orbDiameter)
        .animation(.spring(response: 0.30, dampingFraction: 0.82, blendDuration: 0.10), value: store.expandedCardSize.height)
        .animation(.spring(response: 0.28, dampingFraction: 0.62, blendDuration: 0.10), value: store.isHoveringOrb)
        .contextMenu {
            if store.hasUnacknowledgedAlert {
                Button("关闭低额度红光提醒") {
                    store.acknowledgeAllAlerts()
                }
                Divider()
            }
            Button(isExpanded ? "收起为同心圆" : "展开额度详情") {
                onToggleExpanded()
            }
            Button("立即刷新全部平台") { onRefresh() }
            Divider()
            Menu("多环圆心显示") {
                ForEach(OrbCenterDisplayMode.allCases) { mode in
                    Button {
                        store.updateSettings { $0.orbCenterDisplayMode = mode }
                    } label: {
                        if store.settings.orbCenterDisplayMode == mode {
                            Label(mode.rawValue, systemImage: "checkmark")
                        } else {
                            Text(mode.rawValue)
                        }
                    }
                }
            }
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
                    let palette = store.resolvedPalette(for: snap)
                    let isFlashing = store.isActivelyFlashing(providerID: snap.id)
                    let barColor = isFlashing ? alertCrimson : palette.primaryColor

                    PureGPUBreathingView(isActive: isFlashing, minOpacity: 0.38, maxOpacity: 1.0) {
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: 4.5, height: segmentHeight)

                            if weeklyFrac > 0.01 {
                                Capsule()
                                    .fill(barColor.opacity(0.36))
                                    .frame(width: 4.5, height: max(3.5, segmentHeight * weeklyFrac))
                                    .scaleEffect(y: isSliver ? 1.0 : 0.45, anchor: .bottom)
                                    .animation(.spring(response: 0.40, dampingFraction: 0.68), value: isSliver)
                                    .animation(.spring(response: 0.46, dampingFraction: 0.80), value: weeklyFrac)
                            }

                            Capsule()
                                .fill(barColor)
                                .frame(width: 4.5, height: max(3.5, segmentHeight * fiveHourFrac))
                                .shadow(color: barColor.opacity(isFlashing ? 0.95 : 0.72), radius: isFlashing ? 4.0 : 2.5)
                                .scaleEffect(y: isSliver ? 1.0 : 0.45, anchor: .bottom)
                                .animation(.spring(response: 0.40, dampingFraction: 0.68), value: isSliver)
                                .animation(.spring(response: 0.46, dampingFraction: 0.80), value: fiveHourFrac)
                        }
                    }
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
            isActiveOrb: isOrb,
            onHoverTargetChanged: onHoverTargetChanged
        )
        .onTapGesture {
            onToggleExpanded()
        }
    }

    // MARK: - Mode 3: Expanded Multi-Platform Detail Card

    private var expandedCardContent: some View {
        let cards = store.activeCardSnapshots
        let pinned = store.pinnedCardSnapshots
        let unpinned = store.unpinnedCardSnapshots
        let maxListHeight = max(120, store.maxExpandedCardHeight - (104 * store.effectiveUIScale).rounded())
        let extraHeadersHeight: CGFloat = unpinned.isEmpty ? 0 : (46.0 * store.effectiveUIScale)
        let estimatedRowsHeight = CGFloat(cards.count) * (96.0 * store.effectiveUIScale) + 24.0 + extraHeadersHeight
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
                            .font(.system(size: store.scaledFontSize(13.0, minLowDPI: 13.5), weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        Text("实色 = 5h · 半透明 = 周额度")
                            .font(.system(size: store.scaledFontSize(9.8, minLowDPI: 10.5), weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    onToggleExpanded()
                }

                HStack(spacing: 5) {
                    if cards.count >= 2 {
                        headerIconButton(
                            systemName: "arrow.up.arrow.down",
                            tint: store.isSortingExpanded ? BrandThemeColor.auroraCyan.primaryColor : .white.opacity(0.82),
                            isHighlighted: store.isSortingExpanded,
                            help: store.isSortingExpanded ? "完成排序" : "调整圆环与账号顺序"
                        ) {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                store.isSortingExpanded.toggle()
                            }
                        }
                    }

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
                    expandedCardRowsList(allCards: cards, pinned: pinned, unpinned: unpinned)
                }
                .frame(height: maxListHeight)
            } else {
                expandedCardRowsList(allCards: cards, pinned: pinned, unpinned: unpinned)
            }

            Divider().overlay(Color.white.opacity(0.11))

            HStack(spacing: 6) {
                if let hint = store.expandedSlotHint {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(BrandThemeColor.amberGold.primaryColor)
                    Text(hint)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(BrandThemeColor.amberGold.primaryColor)
                        .lineLimit(1)
                    Spacer()
                } else {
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
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .animation(.easeInOut(duration: 0.18), value: store.expandedSlotHint)
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { reportExpandedHeight(geo.size) }
                    .onChange(of: geo.size) { _, newSize in reportExpandedHeight(newSize) }
            }
        )
    }

    @ViewBuilder
    private func expandedCardRowsList(
        allCards: [ProviderQuotaSnapshot],
        pinned: [ProviderQuotaSnapshot],
        unpinned: [ProviderQuotaSnapshot]
    ) -> some View {
        let slotsFull = pinned.count >= store.ringCap
        let hasSplitSections = !unpinned.isEmpty

        VStack(spacing: 8) {
            if hasSplitSections && !pinned.isEmpty {
                HStack(spacing: 5) {
                    Text("圆环展示中 \(pinned.count)/\(store.ringCap)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.58))
                    Text("· 预警监控")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.white.opacity(0.38))
                    Spacer()
                }
                .padding(.horizontal, 2)
                .padding(.bottom, -2)
            }

            ForEach(Array(pinned.enumerated()), id: \.element.id) { idx, snap in
                ProviderDetailCardRow(
                    snapshot: snap,
                    palette: store.resolvedPalette(for: snap),
                    sameKindBadge: store.sameKindOrdinal(for: snap, in: allCards),
                    now: store.now,
                    fontScale: store.effectiveUIScale,
                    isLowDPI: store.isLowDPIDisplay,
                    ringIndex: idx,
                    isRingSlotFull: slotsFull,
                    isLowMonitoredAlert: store.isBelowUserThreshold(snap),
                    isLowUnmonitored: false,
                    isSorting: store.isSortingExpanded,
                    isExpandedVisible: isExpanded,
                    canMoveUp: idx > 0,
                    canMoveDown: idx < pinned.count - 1,
                    onTogglePin: { _ = store.toggleRingPin(id: snap.id) },
                    onMove: { dir in store.moveProviderInDisplayGroup(id: snap.id, direction: dir, pinnedGroup: true) },
                    onConfigure: onOpenSettings
                )
            }

            if hasSplitSections {
                HStack(spacing: 6) {
                    Text("更多账号 · 不触发预警")
                        .font(.system(size: store.scaledFontSize(9.8, minLowDPI: 10.5), weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.60))
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 0.7)
                }
                .padding(.horizontal, 2)
                .padding(.top, pinned.isEmpty ? 0 : 2)
                .padding(.bottom, -2)

                ForEach(Array(unpinned.enumerated()), id: \.element.id) { idx, snap in
                    ProviderDetailCardRow(
                        snapshot: snap,
                        palette: store.resolvedPalette(for: snap),
                        sameKindBadge: store.sameKindOrdinal(for: snap, in: allCards),
                        now: store.now,
                        fontScale: store.effectiveUIScale,
                        isLowDPI: store.isLowDPIDisplay,
                        ringIndex: nil,
                        isRingSlotFull: slotsFull,
                        isLowMonitoredAlert: false,
                        isLowUnmonitored: store.isBelowUserThreshold(snap),
                        isSorting: store.isSortingExpanded,
                        canMoveUp: idx > 0,
                        canMoveDown: idx < unpinned.count - 1,
                        onTogglePin: { _ = store.toggleRingPin(id: snap.id) },
                        onMove: { dir in store.moveProviderInDisplayGroup(id: snap.id, direction: dir, pinnedGroup: false) },
                        onConfigure: onOpenSettings
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .animation(
            .spring(response: 0.30, dampingFraction: 0.84),
            value: store.settings.providers.map { "\($0.id):\($0.showInRings):\($0.isEnabled)" }
        )
    }

    private func reportExpandedHeight(_ size: CGSize) {
        let cardW = store.expandedCardWidth
        let clamped = CGSize(width: cardW, height: max(116, min(store.maxExpandedCardHeight, ceil(size.height))))
        if abs(store.expandedCardSize.height - clamped.height) > 0.5 || abs(store.expandedCardSize.width - clamped.width) > 0.5 {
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
        isHighlighted: Bool = false,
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
                        .fill(isHighlighted ? BrandThemeColor.auroraCyan.primaryColor.opacity(0.20) : Color.white.opacity(0.10))
                        .overlay(
                            Circle().stroke(
                                isHighlighted ? BrandThemeColor.auroraCyan.primaryColor.opacity(0.55) : Color.white.opacity(0.14),
                                lineWidth: 0.7
                            )
                        )
                )
        }
        .buttonStyle(TactileSpringButtonStyle())
        .help(help)
    }
}

private struct ProviderDetailCardRow: View {
    let snapshot: ProviderQuotaSnapshot
    let palette: RingColorPalette
    let sameKindBadge: Int?
    let now: Date
    let fontScale: CGFloat
    let isLowDPI: Bool
    let ringIndex: Int?
    let isRingSlotFull: Bool
    let isLowMonitoredAlert: Bool
    let isLowUnmonitored: Bool
    let isSorting: Bool
    var isExpandedVisible: Bool = true
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onTogglePin: () -> Void
    let onMove: (Int) -> Void
    let onConfigure: () -> Void

    private var isPinnedToRing: Bool { ringIndex != nil }

    private func fs(_ base: CGFloat, minLowDPI: CGFloat) -> CGFloat {
        let scaled = base * fontScale
        let floorVal = isLowDPI ? max(minLowDPI, base + 0.6) : base
        return (max(scaled, floorVal) * 2.0).rounded() / 2.0
    }

    private var pinForegroundColor: Color {
        if isPinnedToRing { return palette.primaryColor }
        return isRingSlotFull ? Color.white.opacity(0.38) : Color.white.opacity(0.80)
    }

    private var pinBackgroundColor: Color {
        isPinnedToRing ? palette.primaryColor.opacity(0.16) : Color.white.opacity(0.09)
    }

    private var pinBorderColor: Color {
        isPinnedToRing ? palette.primaryColor.opacity(0.42) : Color.white.opacity(0.14)
    }

    private var cardFillColor: Color {
        Color.white.opacity(isPinnedToRing ? 0.065 : 0.045)
    }

    private var cardStrokeColor: Color {
        if isLowMonitoredAlert {
            return Color(red: 0.98, green: 0.25, blue: 0.36).opacity(0.55)
        }
        return Color.white.opacity(isPinnedToRing ? 0.11 : 0.075)
    }

    private var subLineText: String? {
        var parts: [String] = []
        if let email = snapshot.displayAccountHint { parts.append(email) }
        if let note = snapshot.extraNote, !note.isEmpty { parts.append(note) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            MiniDualQuotaRingView(
                snapshot: snapshot,
                palette: palette,
                badgeNumber: sameKindBadge,
                size: (36 * min(1.16, fontScale)).rounded(),
                lineWidth: 4.0
            )

            VStack(alignment: .leading, spacing: 4) {
                headerRow
                statusBody
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8.5)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(cardFillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(cardStrokeColor, lineWidth: isLowMonitoredAlert ? 1.0 : 0.75)
                )
        )
    }

    private var headerRow: some View {
        HStack(spacing: 5) {
            Text(snapshot.displayName)
                .font(.system(size: fs(12.0, minLowDPI: 12.5), weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white)
                .lineLimit(1)

            if let plan = snapshot.planName, !plan.isEmpty {
                Text(plan)
                    .font(.system(size: fs(8.8, minLowDPI: 9.5), weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.primaryColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(palette.primaryColor.opacity(0.18)))
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            alertBadgeView
            if isSorting { sortControlsView }
            pinToggleButton
        }
    }

    @ViewBuilder
    private var alertBadgeView: some View {
        if isLowMonitoredAlert {
            Text("低额度")
                .font(.system(size: fs(8.8, minLowDPI: 9.5), weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 1.0, green: 0.40, blue: 0.46))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color(red: 1.0, green: 0.28, blue: 0.36).opacity(0.20)))
        } else if isLowUnmonitored {
            Text("低余量")
                .font(.system(size: fs(8.5, minLowDPI: 9.5), weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.68))
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.white.opacity(0.10)))
        }
    }

    private var sortControlsView: some View {
        let upColor = canMoveUp ? Color.white.opacity(0.88) : Color.white.opacity(0.24)
        let downColor = canMoveDown ? Color.white.opacity(0.88) : Color.white.opacity(0.24)
        return HStack(spacing: 2) {
            Button { onMove(-1) } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(upColor)
                    .frame(width: 17, height: 17)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .disabled(!canMoveUp)

            Button { onMove(1) } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(downColor)
                    .frame(width: 17, height: 17)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .disabled(!canMoveDown)
        }
    }

    private var pinToggleButton: some View {
        let helpText = isPinnedToRing
            ? "点击取消此环展示（其余圆环自动收缩）"
            : (isRingSlotFull ? "圆环已满，请先取消上方一个环再补充" : "点击添加到同心圆展示并开启预警")
        return Button {
            onTogglePin()
        } label: {
            HStack(spacing: 2.5) {
                Image(systemName: isPinnedToRing ? "circle.inset.filled" : "circle.dashed")
                    .font(.system(size: 8.5, weight: .semibold))
                if let ringIndex {
                    Text("\(ringIndex + 1)")
                        .font(.system(size: fs(8.8, minLowDPI: 9.5), weight: .bold, design: .rounded))
                        .monospacedDigit()
                } else {
                    Text("上环")
                        .font(.system(size: fs(8.5, minLowDPI: 9.5), weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(pinForegroundColor)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(pinBackgroundColor)
                    .overlay(Capsule().stroke(pinBorderColor, lineWidth: 0.6))
            )
        }
        .buttonStyle(TactileSpringButtonStyle())
        .help(helpText)
    }

    @ViewBuilder
    private var statusBody: some View {
        switch snapshot.status {
        case .ready:
            VStack(spacing: 3.5) {
                if let fh = snapshot.fiveHour {
                    QuotaLinearBarRow(
                        label: fh.label,
                        percent: fh.remainingPercent,
                        resetText: ResetTimeFormatter.format(date: fh.resetDate, rawText: fh.resetText, compact: true, now: now),
                        color: palette.primaryColor,
                        opacity: 1.0,
                        fontScale: fontScale,
                        isLowDPI: isLowDPI,
                        isExpandedVisible: isExpandedVisible
                    )
                }
                if let wk = snapshot.weekly {
                    QuotaLinearBarRow(
                        label: wk.label,
                        percent: wk.remainingPercent,
                        resetText: ResetTimeFormatter.format(date: wk.resetDate, rawText: wk.resetText, compact: true, now: now),
                        color: palette.weeklyTintColor,
                        opacity: 0.48,
                        fontScale: fontScale,
                        isLowDPI: isLowDPI,
                        isExpandedVisible: isExpandedVisible
                    )
                }
                if let subLine = subLineText {
                    let noteColor: Color = snapshot.isStale
                        ? Color(red: 1.0, green: 0.80, blue: 0.40)
                        : Color.white.opacity(0.68)
                    HStack {
                        Text(subLine)
                            .font(.system(size: fs(9.5, minLowDPI: 10.0), weight: .medium))
                            .foregroundStyle(noteColor)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }

        case .loading, .idle:
            Text("正在读取本地额度…")
                .font(.system(size: fs(10.5, minLowDPI: 11.0)))
                .foregroundStyle(Color.white.opacity(0.68))

        case .notConfigured(let hint):
            HStack(spacing: 6) {
                Text(hint)
                    .font(.system(size: fs(9.8, minLowDPI: 10.5)))
                    .foregroundStyle(Color.white.opacity(0.68))
                    .lineLimit(1)
                Spacer()
                Button("配置") { onConfigure() }
                    .font(.system(size: fs(9.8, minLowDPI: 10.5), weight: .semibold))
                    .foregroundStyle(palette.primaryColor)
                    .buttonStyle(.plain)
            }

        case .error(let msg):
            Text(msg)
                .font(.system(size: fs(9.8, minLowDPI: 10.5)))
                .foregroundStyle(Color(red: 1.0, green: 0.54, blue: 0.58))
                .lineLimit(1)
        }
    }
}

private struct QuotaLinearBarRow: View {
    let label: String
    let percent: Double
    let resetText: String?
    let color: Color
    let opacity: Double
    var fontScale: CGFloat = 1.0
    var isLowDPI: Bool = false
    var isExpandedVisible: Bool = true

    private func fs(_ base: CGFloat, minLowDPI: CGFloat) -> CGFloat {
        let scaled = base * fontScale
        let floorVal = isLowDPI ? max(minLowDPI, base + 0.6) : base
        return (max(scaled, floorVal) * 2.0).rounded() / 2.0
    }

    var body: some View {
        let clamped = min(100, max(0, percent))
        let wScale = min(1.18, fontScale)
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: fs(9.5, minLowDPI: 10.5), weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.76))
                .frame(width: (19 * wScale).rounded(), alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(color.opacity(opacity))
                        .frame(width: max(3, geo.size.width * CGFloat(clamped / 100.0)))
                        .scaleEffect(x: isExpandedVisible ? 1.0 : 0.55, y: 1.0, anchor: .leading)
                        .animation(.spring(response: 0.42, dampingFraction: 0.68), value: isExpandedVisible)
                        .animation(.spring(response: 0.44, dampingFraction: 0.80), value: clamped)
                }
            }
            .frame(height: 5.8)

            Text("\(Int(clamped.rounded()))%")
                .font(.system(size: fs(10.5, minLowDPI: 11.0), weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(opacity > 0.7 ? 0.98 : 0.86))
                .contentTransition(.numericText())
                .frame(width: (30 * wScale).rounded(), alignment: .trailing)

            if let resetText {
                Text(resetText)
                    .font(.system(size: fs(9.0, minLowDPI: 9.8), weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.64))
                    .frame(width: (34 * wScale).rounded(), alignment: .trailing)
                    .lineLimit(1)
            }
        }
    }
}
