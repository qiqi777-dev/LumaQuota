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
    let onHoverTargetChanged: (OrbHoverTarget) -> Void

    private var metrics: [RingTrackMetric] {
        let count = max(1, snapshots.count)
        let lineWidth: CGFloat
        let gap: CGFloat
        let outerInset: CGFloat

        // Tight Apple Watch jewel proportions: small clean center hole for 2..5 rings!
        switch count {
        case 1:
            lineWidth = 6.2
            gap = 0
            outerInset = 8.0
        case 2:
            lineWidth = 6.4
            gap = 3.2
            outerInset = 7.5
        case 3:
            lineWidth = 6.2
            gap = 2.8
            outerInset = 7.5
        case 4:
            lineWidth = 6.0
            gap = 2.6
            outerInset = 7.5
        default:
            lineWidth = 5.4
            gap = 2.4
            outerInset = 7.0
        }

        let outermostRadius = (diameter / 2.0) - outerInset - (lineWidth / 2.0)
        return (0..<count).map { idx in
            let r = max(12.0, outermostRadius - CGFloat(idx) * (lineWidth + gap))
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
            // Pure, Uninterrupted Concentric Dual-Layer Rings (Zero 12-o'clock symbols or clutter!)
            ForEach(Array(snapshots.enumerated()), id: \.element.id) { index, snap in
                if index < ringMetrics.count {
                    let metric = ringMetrics[index]
                    let isAnyRingFocused = activeRingID != nil
                    let isThisHovered = activeRingID == snap.id
                    let isAlertFlashing = store.isActivelyFlashing(providerID: snap.id)
                    let isBelowThreshold = store.isBelowUserThreshold(snap)
                    let baseOpacity: Double = isAnyRingFocused ? (isThisHovered ? 1.0 : 0.24) : 1.0
                    let ringOpacity: Double = isAlertFlashing ? (store.alertPulsePhase ? 1.0 : 0.42) : baseOpacity

                    SingleDualLayerRing(
                        snapshot: snap,
                        metric: metric,
                        center: center,
                        isHovered: isThisHovered,
                        isAlertGlowing: isBelowThreshold || isAlertFlashing,
                        alertPulsePhase: isAlertFlashing ? store.alertPulsePhase : false
                    )
                    .opacity(ringOpacity)
                    .scaleEffect(isThisHovered ? 1.022 : 1.0)
                    .animation(.spring(response: 0.24, dampingFraction: 0.78), value: activeRingID)
                    .animation(.easeInOut(duration: 0.68), value: store.alertPulsePhase)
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
        let alertFlags = store.alertState(for: only)
        let isFlashing = store.isActivelyFlashing(providerID: only.id)
        let alertRed = Color(red: 1.0, green: 0.36, blue: 0.42)

        VStack(spacing: 0.5) {
            Text(only.shortCode)
                .font(.system(size: 8.0, weight: .bold, design: .rounded))
                .tracking(0.4)
                .foregroundStyle(only.themeColor.primaryColor.opacity(0.95))
                .lineLimit(1)

            if only.status.isReady {
                Text("\(Int(only.headlinePercent.rounded()))%")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle((alertFlags.fiveHourLow || (isFlashing && !alertFlags.weeklyLow)) ? alertRed : .white)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if let wk = only.weekly, only.fiveHour != nil {
                    Text("周\(wk.percentText)")
                        .font(.system(size: 8.0, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(alertFlags.weeklyLow ? alertRed : only.themeColor.weeklyTintColor.opacity(0.92))
                        .lineLimit(1)
                } else if let fh = only.fiveHour {
                    Text(fh.label)
                        .font(.system(size: 8.0, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.62))
                }
            } else {
                Text(shortStatusLabel(only.status))
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.68))
            }
        }
    }

    @ViewBuilder
    private func multiRingJewelCenter(isCenterHovered: Bool) -> some View {
        let hasLowAlert = store.hasUnacknowledgedAlert || snapshots.contains { store.isBelowUserThreshold($0) }
        ZStack {
            if isCenterHovered {
                Circle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: min(22, innerHoleRadius * 1.45), height: min(22, innerHoleRadius * 1.45))
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .transition(.opacity.combined(with: .scale(scale: 0.78)))
            } else if hasLowAlert {
                Circle()
                    .fill(Color(red: 1.0, green: 0.30, blue: 0.38).opacity(store.hasUnacknowledgedAlert ? (store.alertPulsePhase ? 1.0 : 0.35) : 0.85))
                    .frame(width: store.hasUnacknowledgedAlert && store.alertPulsePhase ? 6.5 : 5.0, height: store.hasUnacknowledgedAlert && store.alertPulsePhase ? 6.5 : 5.0)
                    .shadow(color: Color(red: 1.0, green: 0.25, blue: 0.35).opacity(0.85), radius: store.alertPulsePhase ? 5 : 2.5)
                    .animation(.easeInOut(duration: 0.68), value: store.alertPulsePhase)
            } else {
                // Pure minimal dark-glass center glint
                Circle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 3.5, height: 3.5)
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.8), value: isCenterHovered)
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
    let metric: RingTrackMetric
    let center: CGPoint
    let isHovered: Bool
    let isAlertGlowing: Bool
    let alertPulsePhase: Bool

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
                            gradient: Gradient(colors: snapshot.themeColor.gradientColors.map { $0.opacity(isHovered ? 0.44 : 0.34) } + [snapshot.themeColor.primaryColor.opacity(isHovered ? 0.44 : 0.34)]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        style: StrokeStyle(lineWidth: metric.lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringDiameter, height: ringDiameter)
                    .animation(.easeOut(duration: 0.48), value: weeklyFraction)
            }

            // 3. 5-Hour Layer (100% solid luminous gradient with ethereal glow)
            if primaryArcFraction > 0.005 {
                Circle()
                    .trim(from: 0, to: primaryArcFraction)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: snapshot.themeColor.gradientColors + [snapshot.themeColor.gradientColors[0]]),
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
                            ? Color(red: 1.00, green: 0.26, blue: 0.36).opacity(alertPulsePhase ? 0.92 : 0.48)
                            : snapshot.themeColor.primaryColor.opacity(isHovered ? 0.64 : 0.44),
                        radius: isAlertGlowing ? (alertPulsePhase ? 7.5 : 3.5) : (isHovered ? 5.5 : 3.8)
                    )
                    .animation(.easeOut(duration: 0.48), value: primaryArcFraction)
            }

            // 4. Delicate Inner Pearl Pip ONLY when weekly <= 5h (strictly inside track)
            if weeklyIsTuckedUnderFiveHour {
                let angleRad = (weeklyFraction * 360.0 - 90.0) * .pi / 180.0
                let pipX = cos(angleRad) * metric.radius
                let pipY = sin(angleRad) * metric.radius
                let pipSize = max(2.4, metric.lineWidth * 0.45)

                Circle()
                    .fill(snapshot.themeColor == .pearlWhite ? Color(red: 0.14, green: 0.18, blue: 0.25) : Color.white.opacity(0.94))
                    .frame(width: pipSize, height: pipSize)
                    .shadow(color: Color.black.opacity(0.42), radius: 1.0)
                    .offset(x: pipX, y: pipY)
                    .animation(.easeOut(duration: 0.48), value: weeklyFraction)
            }
        }
        .position(center)
    }
}

/// Compact mini dual-layer ring used inside Expanded Card rows & Menu Bar popover.
struct MiniDualQuotaRingView: View {
    let snapshot: ProviderQuotaSnapshot
    var size: CGFloat = 34
    var lineWidth: CGFloat = 4.0

    var body: some View {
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
                        snapshot.themeColor.primaryColor.opacity(0.36),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }

            if primaryFraction > 0.01 {
                Circle()
                    .trim(from: 0, to: primaryFraction)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: snapshot.themeColor.gradientColors + [snapshot.themeColor.gradientColors[0]]),
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: snapshot.themeColor.primaryColor.opacity(0.45), radius: 3.0)
            }

            if hasSeparateWeekly && weeklyFraction > 0.03 && weeklyFraction <= primaryFraction {
                let r = (size - lineWidth) / 2.0
                let rad = (weeklyFraction * 360.0 - 90.0) * .pi / 180.0
                Circle()
                    .fill(snapshot.themeColor == .pearlWhite ? Color(red: 0.14, green: 0.18, blue: 0.25) : Color.white)
                    .frame(width: 2.2, height: 2.2)
                    .offset(x: cos(rad) * r, y: sin(rad) * r)
            }

            Text(snapshot.glyph)
                .font(.system(size: size * 0.35, weight: .bold, design: .rounded))
                .foregroundStyle(snapshot.themeColor.primaryColor)
        }
        .frame(width: size, height: size)
    }
}
