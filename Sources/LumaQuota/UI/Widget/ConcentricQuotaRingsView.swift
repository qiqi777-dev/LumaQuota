import SwiftUI

struct RingTrackMetric {
    let radius: CGFloat
    let lineWidth: CGFloat
    let gap: CGFloat
}

struct ConcentricQuotaRingsView: View {
    @ObservedObject var store: QuotaStore
    let snapshots: [ProviderQuotaSnapshot]
    let diameter: CGFloat
    var isActiveOrb: Bool = true
    let onHoverTargetChanged: (OrbHoverTarget) -> Void

    private var metrics: [RingTrackMetric] {
        let count = max(1, snapshots.count)
        let scale = store.effectiveUIScale
        let lineWidth: CGFloat
        let gap: CGFloat
        let outerInset: CGFloat

        // Tight Apple Watch jewel proportions scaled cleanly with resolution: small clean center hole for 2..4 rings!
        switch count {
        case 1:
            lineWidth = 6.2 * scale
            gap = 0
            outerInset = 8.0 * scale
        case 2:
            lineWidth = 6.4 * scale
            gap = 3.2 * scale
            outerInset = 7.5 * scale
        case 3:
            lineWidth = 6.2 * scale
            gap = 2.8 * scale
            outerInset = 7.5 * scale
        case 4:
            lineWidth = 6.0 * scale
            gap = 2.6 * scale
            outerInset = 7.5 * scale
        default:
            lineWidth = 5.4 * scale
            gap = 2.4 * scale
            outerInset = 7.0 * scale
        }

        let outermostRadius = (diameter / 2.0) - outerInset - (lineWidth / 2.0)
        return (0..<count).map { idx in
            let r = max(12.0 * scale, outermostRadius - CGFloat(idx) * (lineWidth + gap))
            return RingTrackMetric(radius: r, lineWidth: lineWidth, gap: gap)
        }
    }

    private var innerHoleRadius: CGFloat {
        guard let last = metrics.last else { return diameter * 0.25 }
        return max(10.0, last.radius - last.lineWidth / 2.0)
    }

    var body: some View {
        let center = CGPoint(x: diameter / 2.0, y: diameter / 2.0)
        let ringMetrics = metrics
        let activeRingID = store.hoveredRingProviderID
        let isCenterHovered = (store.activeDrawerTarget == .centerOverview || store.orbHoverTarget == .centerOverview) && snapshots.count >= 2

        ZStack {
            // Pure, Uninterrupted Concentric Dual-Layer Rings (120Hz ProMotion springs on arc trim, radius contraction & isolated GPU breathing!)
            ForEach(Array(snapshots.enumerated()), id: \.element.id) { index, snap in
                if index < ringMetrics.count {
                    let metric = ringMetrics[index]
                    let palette = store.resolvedPalette(for: snap)
                    let isAnyRingFocused = activeRingID != nil
                    let isThisHovered = activeRingID == snap.id
                    let isAlertFlashing = store.isActivelyFlashing(providerID: snap.id)
                    let isBelowThreshold = store.isBelowUserThreshold(snap)
                    let baseOpacity: Double = isAnyRingFocused ? (isThisHovered ? 1.0 : 0.24) : 1.0

                    PureGPUBreathingView(isActive: isAlertFlashing, minOpacity: 0.42, maxOpacity: 1.0) {
                        SingleDualLayerRing(
                            snapshot: snap,
                            palette: palette,
                            metric: metric,
                            center: center,
                            isHovered: isThisHovered,
                            isAlertGlowing: isBelowThreshold || isAlertFlashing
                        )
                    }
                    .opacity(isAlertFlashing ? 1.0 : baseOpacity)
                    .scaleEffect(isThisHovered ? 1.028 : (isActiveOrb ? 1.0 : 0.78))
                    .animation(.spring(response: 0.24, dampingFraction: 0.70, blendDuration: 0.10), value: activeRingID)
                    .animation(.spring(response: 0.40, dampingFraction: 0.65, blendDuration: 0.12), value: isActiveOrb)
                    .animation(.spring(response: 0.34, dampingFraction: 0.76, blendDuration: 0.12), value: metric.radius)
                    .animation(.spring(response: 0.34, dampingFraction: 0.76, blendDuration: 0.12), value: diameter)
                }
            }

            // Smart Adaptive Center:
            // - 0 Rings (all disabled): Subtle configure icon
            // - 1 Ring: Crisp classic center readout (AGY / 65% / 周86%)
            // - 2..4 Rings: Ultra-clean minimal glass jewel center
            if snapshots.isEmpty {
                VStack(spacing: 3) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                    Text("配置平台")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .allowsHitTesting(false)
            } else if snapshots.count == 1, let only = snapshots.first {
                singleRingCenterReadout(only)
                    .frame(width: innerHoleRadius * 2.0 - 4, height: innerHoleRadius * 2.0 - 4)
                    .allowsHitTesting(false)
            } else {
                multiRingJewelCenter(isCenterHovered: isCenterHovered)
                    .frame(width: innerHoleRadius * 2.0, height: innerHoleRadius * 2.0)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            guard snapshots.count >= 2 else { return }
            switch phase {
            case .active(let location):
                let target = resolveHoverTarget(at: location, center: center, metrics: ringMetrics)
                onHoverTargetChanged(target)
            case .ended:
                onHoverTargetChanged(.none)
            }
        }
    }

    private func resolveHoverTarget(at point: CGPoint, center: CGPoint, metrics: [RingTrackMetric]) -> OrbHoverTarget {
        let dist = hypot(point.x - center.x, point.y - center.y)

        // Hovering inside the petite center glass hole -> opens All-Platforms Overview in the sliding drawer!
        if dist < max(11.0, innerHoleRadius - 0.5) {
            return .centerOverview
        }

        var bestID: String? = nil
        var bestDelta: CGFloat = .greatestFiniteMagnitude

        for (idx, m) in metrics.enumerated() where idx < snapshots.count {
            let halfBand = (m.lineWidth + max(m.gap, 2.4)) * 0.56
            let delta = abs(dist - m.radius)
            if delta <= halfBand && delta < bestDelta {
                bestDelta = delta
                bestID = snapshots[idx].id
            }
        }

        if let bestID {
            return .ring(bestID)
        }

        // Cursor on the very outer 7pt frosted bezel defaults gently to outermost ring so drawer doesn't drop unexpectedly
        if dist <= diameter * 0.505, let first = snapshots.first {
            return .ring(first.id)
        }
        return .none
    }

    @ViewBuilder
    private func singleRingCenterReadout(_ only: ProviderQuotaSnapshot) -> some View {
        let palette = store.resolvedPalette(for: only)
        let alertFlags = store.alertState(for: only)
        let isFlashing = store.isActivelyFlashing(providerID: only.id)
        let alertRed = Color(red: 1.0, green: 0.36, blue: 0.42)
        let brandTag = store.compactRingCode(for: only, in: snapshots)

        VStack(spacing: 0.5) {
            Text(brandTag)
                .font(.system(size: store.scaledFontSize(8.8, minLowDPI: 9.5), weight: .bold, design: .rounded))
                .tracking(0.35)
                .foregroundStyle(palette.primaryColor.opacity(0.98))
                .lineLimit(1)
                .minimumScaleFactor(0.76)

            if only.status.isReady {
                Text("\(Int(only.headlinePercent.rounded()))%")
                    .font(.system(size: store.scaledFontSize(15.0, minLowDPI: 15.5), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle((alertFlags.fiveHourLow || (isFlashing && !alertFlags.weeklyLow)) ? alertRed : .white)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if let wk = only.weekly, only.fiveHour != nil {
                    Text("周\(wk.percentText)")
                        .font(.system(size: store.scaledFontSize(8.8, minLowDPI: 9.5), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(alertFlags.weeklyLow ? alertRed : palette.weeklyTintColor.opacity(0.96))
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                } else if let fh = only.fiveHour {
                    Text(fh.label)
                        .font(.system(size: store.scaledFontSize(8.8, minLowDPI: 9.5), weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.74))
                }
            } else {
                Text(shortStatusLabel(only.status))
                    .font(.system(size: store.scaledFontSize(9.2, minLowDPI: 10.0), weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
            }
        }
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    @ViewBuilder
    private func multiRingJewelCenter(isCenterHovered: Bool) -> some View {
        let hole = innerHoleRadius * 2.0
        let mode = store.settings.orbCenterDisplayMode
        let hoveredSnap: ProviderQuotaSnapshot? = store.hoveredRingProviderID.flatMap { id in
            snapshots.first { $0.id == id }
        }

        ZStack {
            if isCenterHovered {
                Circle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: min(24, innerHoleRadius * 1.45), height: min(24, innerHoleRadius * 1.45))
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 9.0, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.90))
                    .transition(.opacity.combined(with: .scale(scale: 0.78)))
            } else {
                switch mode {
                case .lowestQuota:
                    centerQuotaComplication(hoveredSnap: hoveredSnap, hole: hole)
                case .soonestReset:
                    centerSoonestResetComplication(hoveredSnap: hoveredSnap, hole: hole)
                case .clock:
                    centerClockComplication(hoveredSnap: hoveredSnap, hole: hole)
                case .brandBadge:
                    centerBrandBadgeComplication(hoveredSnap: hoveredSnap, hole: hole)
                case .minimalDot:
                    centerMinimalDotComplication(hoveredSnap: hoveredSnap)
                }
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isCenterHovered)
        .animation(.spring(response: 0.26, dampingFraction: 0.76), value: mode)
    }

    private var lowestReadyRingSnapshot: ProviderQuotaSnapshot? {
        let ready = snapshots.filter { $0.status.isReady }
        return ready.min { $0.headlinePercent < $1.headlinePercent } ?? snapshots.first
    }

    private func soonestResetEntry(preferred: ProviderQuotaSnapshot?) -> (snap: ProviderQuotaSnapshot, text: String)? {
        let pool = preferred.map { [$0] } ?? snapshots.filter { $0.status.isReady }
        var bestDated: (ProviderQuotaSnapshot, Date, String)? = nil
        var fallbackRaw: (ProviderQuotaSnapshot, String)? = nil

        for snap in pool where snap.status.isReady {
            let windows = [snap.fiveHour, snap.weekly].compactMap { $0 }
            for w in windows {
                if let d = w.resetDate, d > store.now,
                   let text = ResetTimeFormatter.format(date: d, rawText: w.resetText, compact: true, now: store.now) {
                    if bestDated == nil || d < bestDated!.1 {
                        bestDated = (snap, d, text)
                    }
                } else if fallbackRaw == nil,
                          let text = ResetTimeFormatter.format(date: w.resetDate, rawText: w.resetText, compact: true, now: store.now) {
                    fallbackRaw = (snap, text)
                }
            }
        }
        if let bestDated { return (bestDated.0, bestDated.2) }
        return fallbackRaw
    }

    @ViewBuilder
    private func centerQuotaComplication(hoveredSnap: ProviderQuotaSnapshot?, hole: CGFloat) -> some View {
        if let target = hoveredSnap ?? lowestReadyRingSnapshot {
            let palette = store.resolvedPalette(for: target)
            let isFlashing = store.isActivelyFlashing(providerID: target.id)
            let isLow = store.isBelowUserThreshold(target)
            let alertRed = Color(red: 1.0, green: 0.36, blue: 0.42)
            let code = store.compactRingCode(for: target, in: snapshots)
            let spacious = hole >= 42
            let pctSize: CGFloat = spacious ? 13.5 : (hole >= 36 ? 11.5 : 10.2)
            let numColor: Color = (isFlashing || isLow) ? alertRed : .white
            let subReset: String? = target.fiveHour.flatMap {
                ResetTimeFormatter.format(date: $0.resetDate, rawText: $0.resetText, compact: true, now: store.now)
            } ?? target.weekly.flatMap {
                ResetTimeFormatter.format(date: $0.resetDate, rawText: $0.resetText, compact: true, now: store.now)
            }

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [(isFlashing ? alertRed : palette.primaryColor).opacity(hoveredSnap != nil ? 0.16 : 0.08), Color.clear],
                            center: .center,
                            startRadius: 2,
                            endRadius: innerHoleRadius
                        )
                    )

                VStack(spacing: spacious ? 0.5 : 0) {
                    if hole >= 35 {
                        Text(code)
                            .font(.system(size: spacious ? 7.6 : 6.8, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.primaryColor.opacity(0.95))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .contentTransition(.identity)
                            .transaction { $0.animation = nil }
                    }

                    if target.status.isReady {
                        PureGPUBreathingView(isActive: isFlashing, minOpacity: 0.45, maxOpacity: 1.0) {
                            Text("\(Int(target.headlinePercent.rounded()))%")
                                .font(.system(size: pctSize, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(numColor)
                                .contentTransition(.numericText())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    } else {
                        Text("--")
                            .font(.system(size: pctSize, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.60))
                    }

                    if spacious {
                        let subLabel = hoveredSnap != nil ? (subReset ?? "当前") : (subReset ?? "最低")
                        Text(subLabel)
                            .font(.system(size: 7.2, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.56))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .contentTransition(.identity)
                            .transaction { $0.animation = nil }
                    }
                }
                .padding(.horizontal, 2)
            }
        } else {
            centerMinimalDotComplication(hoveredSnap: nil)
        }
    }

    @ViewBuilder
    private func centerSoonestResetComplication(hoveredSnap: ProviderQuotaSnapshot?, hole: CGFloat) -> some View {
        if let entry = soonestResetEntry(preferred: hoveredSnap) {
            let palette = store.resolvedPalette(for: entry.snap)
            let isFlashing = store.isActivelyFlashing(providerID: entry.snap.id)
            let alertRed = Color(red: 1.0, green: 0.36, blue: 0.42)
            let code = store.compactRingCode(for: entry.snap, in: snapshots)
            let spacious = hole >= 42

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [(isFlashing ? alertRed : palette.primaryColor).opacity(0.11), Color.clear],
                            center: .center,
                            startRadius: 2,
                            endRadius: innerHoleRadius
                        )
                    )

                VStack(spacing: spacious ? 1.0 : 0.5) {
                    HStack(spacing: 2.5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: spacious ? 6.5 : 5.8, weight: .bold))
                            .foregroundStyle(palette.primaryColor)
                        if spacious {
                            Text(code)
                                .font(.system(size: 7.2, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.primaryColor.opacity(0.95))
                                .lineLimit(1)
                                .contentTransition(.identity)
                                .transaction { $0.animation = nil }
                        }
                    }

                    Text(entry.text)
                        .font(.system(size: spacious ? 10.6 : 9.2, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isFlashing ? alertRed : Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.70)
                        .contentTransition(.identity)
                        .transaction { $0.animation = nil }

                    if spacious && entry.snap.status.isReady {
                        Text("\(Int(entry.snap.headlinePercent.rounded()))%")
                            .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.62))
                            .contentTransition(.numericText())
                    }
                }
                .padding(.horizontal, 2)
            }
        } else {
            centerQuotaComplication(hoveredSnap: hoveredSnap, hole: hole)
        }
    }

    @ViewBuilder
    private func centerClockComplication(hoveredSnap: ProviderQuotaSnapshot?, hole: CGFloat) -> some View {
        // When hovering a ring or actively alerting, live-show that quota percentage seamlessly!
        if let hoveredSnap {
            centerQuotaComplication(hoveredSnap: hoveredSnap, hole: hole)
        } else if store.hasUnacknowledgedAlert, let alertSnap = snapshots.first(where: { store.isActivelyFlashing(providerID: $0.id) }) {
            centerQuotaComplication(hoveredSnap: alertSnap, hole: hole)
        } else {
            let spacious = hole >= 42
            let timeStr = Self.clockFormatter.string(from: store.now)
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.65)
                    .padding(2)

                VStack(spacing: spacious ? 2.5 : 1.0) {
                    Text(timeStr)
                        .font(.system(size: spacious ? 11.8 : (hole >= 36 ? 10.2 : 9.2), weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.92))
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if spacious {
                        HStack(spacing: 3.5) {
                            ForEach(snapshots.prefix(4)) { snap in
                                let pal = store.resolvedPalette(for: snap)
                                Circle()
                                    .fill(pal.primaryColor.opacity(snap.status.isReady ? 0.92 : 0.35))
                                    .frame(width: 3.2, height: 3.2)
                                    .shadow(color: pal.primaryColor.opacity(0.65), radius: 1.5)
                            }
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    @ViewBuilder
    private func centerBrandBadgeComplication(hoveredSnap: ProviderQuotaSnapshot?, hole: CGFloat) -> some View {
        let alertRed = Color(red: 1.0, green: 0.30, blue: 0.38)
        let spacious = hole >= 42

        if let hoveredSnap {
            let pal = store.resolvedPalette(for: hoveredSnap)
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [pal.primaryColor.opacity(0.26), Color.clear],
                            center: .center,
                            startRadius: 1,
                            endRadius: innerHoleRadius
                        )
                    )
                Text(hoveredSnap.glyph)
                    .font(.system(size: spacious ? 15.0 : 12.0, weight: .bold, design: .rounded))
                    .foregroundStyle(pal.primaryColor)
                    .shadow(color: pal.primaryColor.opacity(0.85), radius: 4.0)
                    .contentTransition(.identity)
                    .transaction { $0.animation = nil }
            }
        } else if store.hasUnacknowledgedAlert {
            PureGPUBreathingView(isActive: true, minOpacity: 0.36, maxOpacity: 1.0) {
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [alertRed.opacity(0.28), Color.clear], center: .center, startRadius: 1, endRadius: innerHoleRadius))
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: spacious ? 12.0 : 9.5, weight: .bold))
                        .foregroundStyle(alertRed)
                        .shadow(color: alertRed.opacity(0.85), radius: 4.0)
                }
            }
        } else {
            let primaryColor = snapshots.first.map { store.resolvedPalette(for: $0).primaryColor } ?? Color.cyan
            let gemSize: CGFloat = spacious ? 4.8 : 3.8
            let orbitR: CGFloat = spacious ? 7.2 : 5.2
            let items = Array(snapshots.prefix(4).enumerated())
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [primaryColor.opacity(0.14), Color.white.opacity(0.03), Color.clear],
                            center: .center,
                            startRadius: 1,
                            endRadius: innerHoleRadius
                        )
                    )
                Circle()
                    .stroke(Color.white.opacity(0.09), lineWidth: 0.6)
                    .frame(width: min(hole * 0.64, 28), height: min(hole * 0.64, 28))

                ForEach(items, id: \.element.id) { idx, snap in
                    let angle = (Double(idx) / Double(max(1, items.count))) * 2.0 * .pi - (.pi / 2.0)
                    let pal = store.resolvedPalette(for: snap)
                    Circle()
                        .fill(pal.primaryColor)
                        .frame(width: gemSize, height: gemSize)
                        .shadow(color: pal.primaryColor.opacity(0.85), radius: 2.5)
                        .offset(x: cos(angle) * orbitR, y: sin(angle) * orbitR)
                }

                Circle()
                    .fill(Color.white.opacity(0.65))
                    .frame(width: 2.2, height: 2.2)
            }
        }
    }

    @ViewBuilder
    private func centerMinimalDotComplication(hoveredSnap: ProviderQuotaSnapshot?) -> some View {
        let hasLowAlert = store.hasUnacknowledgedAlert || snapshots.contains { store.isBelowUserThreshold($0) }
        if hasLowAlert {
            PureGPUBreathingView(isActive: store.hasUnacknowledgedAlert, minOpacity: 0.32, maxOpacity: 1.0) {
                Circle()
                    .fill(Color(red: 1.0, green: 0.30, blue: 0.38))
                    .frame(width: store.hasUnacknowledgedAlert ? 6.2 : 5.0, height: store.hasUnacknowledgedAlert ? 6.2 : 5.0)
                    .shadow(color: Color(red: 1.0, green: 0.25, blue: 0.35).opacity(0.88), radius: store.hasUnacknowledgedAlert ? 4.8 : 2.5)
            }
        } else if let hoveredSnap {
            let pal = store.resolvedPalette(for: hoveredSnap)
            Circle()
                .fill(pal.primaryColor.opacity(0.85))
                .frame(width: 4.8, height: 4.8)
                .shadow(color: pal.primaryColor.opacity(0.8), radius: 3.0)
        } else {
            Circle()
                .fill(Color.white.opacity(0.14))
                .frame(width: 3.5, height: 3.5)
        }
    }

    private func shortStatusLabel(_ status: ProviderStatus) -> String {
        switch status {
        case .idle: return "待机"
        case .loading: return "同步中"
        case .ready: return "正常"
        case .notConfigured: return "未登录"
        case .error: return "异常"
        }
    }
}

private struct SingleDualLayerRing: View {
    let snapshot: ProviderQuotaSnapshot
    let palette: RingColorPalette
    let metric: RingTrackMetric
    let center: CGPoint
    let isHovered: Bool
    let isAlertGlowing: Bool

    var body: some View {
        let ringDiameter = metric.radius * 2.0
        let primaryArcFraction: Double = {
            guard snapshot.status.isReady else { return 0 }
            if let fh = snapshot.fiveHour { return fh.clampedFraction }
            if let wk = snapshot.weekly { return wk.clampedFraction }
            return 0
        }()
        let hasSeparateWeekly = snapshot.status.isReady && snapshot.fiveHour != nil && snapshot.weekly != nil
        let weeklyFraction = snapshot.weekly?.clampedFraction ?? 0
        let weeklyIsTuckedUnderFiveHour = hasSeparateWeekly && weeklyFraction > 0.03 && weeklyFraction <= primaryArcFraction

        ZStack {
            // 1. Airy Frosted Track
            Circle()
                .stroke(
                    Color.white.opacity(isHovered ? 0.16 : 0.105),
                    style: StrokeStyle(
                        lineWidth: metric.lineWidth,
                        lineCap: .round,
                        dash: snapshot.status.isReady ? [] : [3, 4]
                    )
                )
                .frame(width: ringDiameter, height: ringDiameter)

            // 2. Weekly Layer (Silky luminous translucent tail underneath)
            if hasSeparateWeekly && weeklyFraction > 0.005 {
                Circle()
                    .trim(from: 0, to: weeklyFraction)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: palette.gradientColors.map { $0.opacity(isHovered ? 0.44 : 0.34) } + [palette.primaryColor.opacity(isHovered ? 0.44 : 0.34)]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        style: StrokeStyle(lineWidth: metric.lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringDiameter, height: ringDiameter)
                    .animation(.spring(response: 0.48, dampingFraction: 0.86), value: weeklyFraction)
            }

            // 3. 5-Hour Layer (100% solid luminous gradient with ethereal glow)
            if primaryArcFraction > 0.005 {
                Circle()
                    .trim(from: 0, to: primaryArcFraction)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: palette.gradientColors + [palette.gradientColors[0]]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        style: StrokeStyle(lineWidth: metric.lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringDiameter, height: ringDiameter)
                    .shadow(
                        color: isAlertGlowing
                            ? Color(red: 1.00, green: 0.26, blue: 0.36).opacity(0.85)
                            : palette.primaryColor.opacity(isHovered ? 0.64 : 0.44),
                        radius: isAlertGlowing ? 6.5 : (isHovered ? 5.5 : 3.8)
                    )
                    .animation(.spring(response: 0.48, dampingFraction: 0.86), value: primaryArcFraction)

                // 3b. Subtle Sibling Account Texture Sheen (ONLY for same-platform 2nd/3rd/4th accounts — preserves uninterrupted 6pt jewel arc!)
                if palette.styleVariant >= 1 {
                    let sheenOpacity: Double = {
                        switch palette.styleVariant {
                        case 1: return palette.isLightTrack ? 0.34 : 0.30
                        case 2: return palette.isLightTrack ? 0.24 : 0.22
                        default: return palette.isLightTrack ? 0.38 : 0.34
                        }
                    }()
                    let sheenColor: Color = palette.isLightTrack
                        ? Color(red: 0.16, green: 0.24, blue: 0.38).opacity(sheenOpacity)
                        : Color.white.opacity(sheenOpacity)

                    Circle()
                        .trim(from: 0, to: primaryArcFraction)
                        .stroke(
                            sheenColor,
                            style: StrokeStyle(
                                lineWidth: palette.styleVariant == 3 ? 1.15 : 0.95,
                                lineCap: .round
                            )
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: ringDiameter, height: ringDiameter)
                        .animation(.spring(response: 0.48, dampingFraction: 0.86), value: primaryArcFraction)
                }

                // 3c. Delicate leading-edge jewel glint for 3rd/4th sibling rings on same platform
                if palette.styleVariant >= 2 && primaryArcFraction > 0.04 && primaryArcFraction < 0.985 {
                    let tipAngleRad = (primaryArcFraction * 360.0 - 90.0) * .pi / 180.0
                    let tipX = cos(tipAngleRad) * metric.radius
                    let tipY = sin(tipAngleRad) * metric.radius
                    let tipSize = max(2.0, metric.lineWidth * 0.34)

                    Circle()
                        .fill(palette.isLightTrack ? Color(red: 0.15, green: 0.22, blue: 0.34).opacity(0.85) : Color.white.opacity(0.92))
                        .frame(width: tipSize, height: tipSize)
                        .shadow(color: palette.primaryColor.opacity(0.8), radius: 1.5)
                        .offset(x: tipX, y: tipY)
                        .animation(.spring(response: 0.48, dampingFraction: 0.86), value: primaryArcFraction)
                }
            }

            // 4. Delicate Inner Pearl Pip ONLY when weekly <= 5h (strictly inside track)
            if weeklyIsTuckedUnderFiveHour {
                let angleRad = (weeklyFraction * 360.0 - 90.0) * .pi / 180.0
                let pipX = cos(angleRad) * metric.radius
                let pipY = sin(angleRad) * metric.radius
                let pipSize = max(2.4, metric.lineWidth * 0.45)

                Circle()
                    .fill(palette.isLightTrack ? Color(red: 0.14, green: 0.18, blue: 0.25) : Color.white.opacity(0.94))
                    .frame(width: pipSize, height: pipSize)
                    .shadow(color: Color.black.opacity(0.42), radius: 1.0)
                    .offset(x: pipX, y: pipY)
                    .animation(.spring(response: 0.48, dampingFraction: 0.86), value: weeklyFraction)
            }
        }
        .position(center)
    }
}

/// Compact mini dual-layer ring used inside Expanded Card rows & Menu Bar popover.
struct MiniDualQuotaRingView: View {
    let snapshot: ProviderQuotaSnapshot
    var palette: RingColorPalette? = nil
    var badgeNumber: Int? = nil
    var size: CGFloat = 34
    var lineWidth: CGFloat = 4.0

    var body: some View {
        let resolved = palette ?? snapshot.themeColor.variantPalette(variantIndex: 0)
        let primaryFraction: Double = {
            guard snapshot.status.isReady else { return 0 }
            return snapshot.fiveHour?.clampedFraction ?? snapshot.weekly?.clampedFraction ?? 0
        }()
        let hasSeparateWeekly = snapshot.status.isReady && snapshot.fiveHour != nil && snapshot.weekly != nil
        let weeklyFraction = snapshot.weekly?.clampedFraction ?? 0

        ZStack {
            Circle()
                .stroke(
                    Color.white.opacity(0.11),
                    style: StrokeStyle(
                        lineWidth: lineWidth,
                        lineCap: .round,
                        dash: snapshot.status.isReady ? [] : [2.5, 3]
                    )
                )

            if hasSeparateWeekly && weeklyFraction > 0.01 {
                Circle()
                    .trim(from: 0, to: weeklyFraction)
                    .stroke(
                        resolved.primaryColor.opacity(0.36),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.46, dampingFraction: 0.86), value: weeklyFraction)
            }

            if primaryFraction > 0.01 {
                Circle()
                    .trim(from: 0, to: primaryFraction)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: resolved.gradientColors + [resolved.gradientColors[0]]),
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: resolved.primaryColor.opacity(0.45), radius: 3.0)
                    .animation(.spring(response: 0.46, dampingFraction: 0.86), value: primaryFraction)

                if resolved.styleVariant >= 1 {
                    Circle()
                        .trim(from: 0, to: primaryFraction)
                        .stroke(
                            resolved.isLightTrack ? Color(red: 0.16, green: 0.24, blue: 0.38).opacity(0.28) : Color.white.opacity(0.28),
                            style: StrokeStyle(lineWidth: 0.8, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.46, dampingFraction: 0.86), value: primaryFraction)
                }
            }

            if hasSeparateWeekly && weeklyFraction > 0.03 && weeklyFraction <= primaryFraction {
                let r = (size - lineWidth) / 2.0
                let rad = (weeklyFraction * 360.0 - 90.0) * .pi / 180.0
                Circle()
                    .fill(resolved.isLightTrack ? Color(red: 0.14, green: 0.18, blue: 0.25) : Color.white)
                    .frame(width: 2.2, height: 2.2)
                    .offset(x: cos(rad) * r, y: sin(rad) * r)
            }

            Text(snapshot.glyph)
                .font(.system(size: size * 0.35, weight: .bold, design: .rounded))
                .foregroundStyle(resolved.primaryColor)

            if let badgeNumber {
                Text("\(badgeNumber)")
                    .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(width: 12.5, height: 12.5)
                    .background(
                        Circle()
                            .fill(Color(red: 0.09, green: 0.11, blue: 0.16))
                            .overlay(Circle().stroke(resolved.primaryColor.opacity(0.85), lineWidth: 1.0))
                    )
                    .offset(x: size * 0.36, y: size * 0.36)
            }
        }
        .frame(width: size, height: size)
    }
}
