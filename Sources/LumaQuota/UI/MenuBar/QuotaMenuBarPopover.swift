import SwiftUI

struct QuotaMenuBarPopoverView: View {
    @ObservedObject var store: QuotaStore
    let isWidgetVisible: () -> Bool
    let onToggleWidget: () -> Void
    let onSnapPreset: (ScreenPositionPreset) -> Void
    let onRefresh: () -> Void
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    @StateObject private var widgetVisibleBox = ViewBox<Bool>(true)

    var body: some View {
        let cards = store.activeCardSnapshots

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [BrandThemeColor.auroraCyan.primaryColor, BrandThemeColor.terracottaOrange.primaryColor],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2.0
                        )
                        .frame(width: 17, height: 17)
                    Circle()
                        .stroke(BrandThemeColor.electricIndigo.primaryColor, lineWidth: 1.4)
                        .frame(width: 9.5, height: 9.5)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("LumaQuota")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    Text("多平台 AI 订阅额度监控")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    onRefresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.primary.opacity(0.07)))
                }
                .buttonStyle(TactileSpringButtonStyle())
                .help("立即刷新全部平台")
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 10)

            Divider()

            // Tight VStack for <= 4 cards so height hugs content cleanly; ScrollView only for > 4 cards!
            if cards.isEmpty {
                VStack(spacing: 6) {
                    Text("尚未启用任何订阅平台")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button("打开偏好设置添加平台") { onOpenSettings() }
                        .font(.system(size: 11, weight: .semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(BrandThemeColor.auroraCyan.primaryColor)
                }
                .padding(.vertical, 18)
            } else if cards.count > 4 {
                ScrollView(.vertical, showsIndicators: false) {
                    providerRows(cards)
                }
                .frame(height: 260)
            } else {
                providerRows(cards)
            }

            Divider()

            // Quick Controls
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    quickTogglePill(
                        title: widgetVisibleBox.value ? "悬浮球已显示" : "悬浮球已隐藏",
                        icon: widgetVisibleBox.value ? "circle.circle.fill" : "circle.dashed",
                        active: widgetVisibleBox.value
                    ) {
                        onToggleWidget()
                        widgetVisibleBox.value = isWidgetVisible()
                    }

                    quickTogglePill(
                        title: "低额度报警",
                        icon: store.settings.quotaAlertEnabled ? "bell.badge.fill" : "bell.slash",
                        active: store.settings.quotaAlertEnabled
                    ) {
                        store.updateSettings { $0.quotaAlertEnabled.toggle() }
                    }
                }

                HStack(spacing: 8) {
                    quickTogglePill(
                        title: "贴边隐身",
                        icon: "sidebar.right",
                        active: store.settings.edgeAutoHideEnabled
                    ) {
                        store.updateSettings { $0.edgeAutoHideEnabled.toggle() }
                    }

                    quickTogglePill(
                        title: "一键贴右边",
                        icon: "arrow.right.to.line",
                        active: store.settings.dockedEdge == .right
                    ) {
                        onSnapPreset(.dockRightEdge)
                        widgetVisibleBox.value = isWidgetVisible()
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            // Footer
            HStack {
                Button {
                    onOpenSettings()
                } label: {
                    Label("设置与平台", systemImage: "gearshape")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    onQuit()
                } label: {
                    Text("退出")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .frame(width: 318)
        .onAppear {
            widgetVisibleBox.value = isWidgetVisible()
        }
    }

    private func providerRows(_ cards: [ProviderQuotaSnapshot]) -> some View {
        VStack(spacing: 7) {
            ForEach(cards) { snap in
                let palette = store.resolvedPalette(for: snap)
                let ringIdx = store.activeRingIndex(for: snap.id)
                let isMonitoredAlert = ringIdx != nil && store.isBelowUserThreshold(snap)
                let ord = store.sameKindOrdinal(for: snap, in: cards)

                HStack(spacing: 10) {
                    MiniDualQuotaRingView(snapshot: snap, palette: palette, badgeNumber: ord, size: 32, lineWidth: 3.8)

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 5) {
                            Text(snap.displayName)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                            if let plan = snap.planName, !plan.isEmpty {
                                Text(plan)
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(palette.primaryColor)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(palette.primaryColor.opacity(0.14)))
                                    .lineLimit(1)
                            }
                            if isMonitoredAlert {
                                Text("低额度")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.42))
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color(red: 1.0, green: 0.28, blue: 0.36).opacity(0.15)))
                            } else if let ringIdx {
                                Text("环\(ringIdx + 1)")
                                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                            }
                        }

                        switch snap.status {
                        case .ready:
                            HStack(spacing: 10) {
                                if let fh = snap.fiveHour {
                                    HStack(spacing: 3) {
                                        Text(fh.label)
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                        Text(fh.percentText)
                                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                        if let r = ResetTimeFormatter.format(date: fh.resetDate, rawText: fh.resetText, compact: true, now: store.now) {
                                            Text("·\(r)")
                                                .font(.system(size: 9))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                if let wk = snap.weekly {
                                    HStack(spacing: 3) {
                                        Text(wk.label)
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                        Text(wk.percentText)
                                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        case .loading, .idle:
                            Text("同步中…")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        case .notConfigured(let msg):
                            Text(msg)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        case .error(let msg):
                            Text(msg)
                                .font(.system(size: 10))
                                .foregroundStyle(.red.opacity(0.85))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7.5)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func quickTogglePill(
        title: String,
        icon: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? BrandThemeColor.auroraCyan.primaryColor : .primary.opacity(0.82))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(active ? BrandThemeColor.auroraCyan.primaryColor.opacity(0.14) : Color.primary.opacity(0.055))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .stroke(active ? BrandThemeColor.auroraCyan.primaryColor.opacity(0.35) : Color.clear, lineWidth: 0.75)
                    )
            )
        }
        .buttonStyle(TactileSpringButtonStyle())
    }
}
