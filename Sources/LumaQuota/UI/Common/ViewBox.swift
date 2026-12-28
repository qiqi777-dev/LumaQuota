import Combine
import SwiftUI

/// Macro-free ObservableObject state box compatible with SwiftUI under CommandLineTools & Xcode.
final class ViewBox<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) {
        self.value = value
    }
}

struct TactileSpringButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.90

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

@MainActor
final class BreathingPulseState: ObservableObject {
    @Published var isDimmed: Bool = false
    var isCurrentlyActive: Bool = false
    var generation: Int = 0
}

/// Pure-GPU CoreAnimation 120Hz continuous breathing wrapper.
/// Animates from `maxOpacity` -> `minOpacity` while active so stopping ALWAYS changes opacity
/// (`minOpacity` -> `1.0`), deterministically replacing & terminating CoreAnimation's `repeatForever`.
/// Uses macOS 14 scoped `.animation(_:body:)` so parent hover/morph springs never interfere.
struct PureGPUBreathingView<Content: View>: View {
    let isActive: Bool
    var minOpacity: Double = 0.36
    var maxOpacity: Double = 1.0
    var duration: Double = 0.72
    @ViewBuilder let content: () -> Content

    @StateObject private var state = BreathingPulseState()

    var body: some View {
        let lowOpacity = min(0.95, max(0.0, minOpacity))
        let targetOpacity = state.isDimmed ? lowOpacity : (isActive ? maxOpacity : 1.0)
        content()
            .animation(
                state.isDimmed
                    ? .easeInOut(duration: duration).repeatForever(autoreverses: true)
                    : .easeOut(duration: 0.18)
            ) { view in
                view.opacity(targetOpacity)
            }
            .onAppear { sync(isActive) }
            .onChange(of: isActive) { _, active in sync(active) }
            .onDisappear { sync(false) }
    }

    private func sync(_ active: Bool) {
        state.isCurrentlyActive = active
        state.generation += 1
        let gen = state.generation

        if active {
            var resetTx = Transaction()
            resetTx.disablesAnimations = true
            withTransaction(resetTx) {
                state.isDimmed = false
            }
            // Wait 1 display tick (~20ms) so SwiftUI commits the initial maxOpacity frame before starting `repeatForever`.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak state] in
                guard let state, state.isCurrentlyActive, state.generation == gen else { return }
                state.isDimmed = true
            }
        } else {
            state.isDimmed = false
        }
    }
}
