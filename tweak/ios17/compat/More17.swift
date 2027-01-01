// SwiftUI of iOS 18 that apps count on and iOS 17.0 lacks. Module SwiftUI (module-abi-name).
import SwiftUI

extension View {
    // New names of iOS 16's toolbar(_:for:) and toolbarBackground(_:for:). A list cannot be handed on to a variadic function; the
    // number of bars in a call never changes, so the view keeps its identity.
    @ViewBuilder nonisolated public func toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        switch bars.count {
        case 0: self
        case 1: toolbar(visibility, for: bars[0])
        case 2: toolbar(visibility, for: bars[0], bars[1])
        case 3: toolbar(visibility, for: bars[0], bars[1], bars[2])
        default: toolbar(visibility, for: bars[0], bars[1], bars[2], bars[3])
        }
    }
    @ViewBuilder nonisolated public func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        switch bars.count {
        case 0: self
        case 1: toolbarBackground(visibility, for: bars[0])
        case 2: toolbarBackground(visibility, for: bars[0], bars[1])
        case 3: toolbarBackground(visibility, for: bars[0], bars[1], bars[2])
        default: toolbarBackground(visibility, for: bars[0], bars[1], bars[2], bars[3])
        }
    }
    // iOS 17 cannot make a label out of the one a view has: the view keeps its own.
    nonisolated public func accessibilityLabel<V: View>(@ViewBuilder content: (_ label: PlaceholderContentView<Self>) -> V) -> some View { self }
}

extension ToolbarDefaultItemKind {
    // iOS 17 cannot take the title away. On an iPhone there is no sidebar button, so asking for that instead changes nothing.
    public static var title: ToolbarDefaultItemKind { .sidebarToggle }
}

extension ContainerBackgroundPlacement {
    // iOS 17 has no place behind all columns; that of the navigation is the nearest.
    public static var navigationSplitView: ContainerBackgroundPlacement { .navigation }
}

extension ViewAlignedScrollTargetBehavior.LimitBehavior {
    public static var alwaysByOne: ViewAlignedScrollTargetBehavior.LimitBehavior { .always }
    public static var alwaysByFew: ViewAlignedScrollTargetBehavior.LimitBehavior { .always }
}

extension Shader {
    // iOS 17 compiles a shader at its first use.
    public func compile(as type: Shader.UsageType) async throws {}
}

extension LocalizedStringKey.StringInterpolation {
    public mutating func appendInterpolation<V, F: DiscreteFormatStyle>(_ source: TimeDataSource<V>, format: F) where V == F.FormatInput, F.FormatOutput == AttributedString {
        appendInterpolation(Text(source, format: format))
    }
}

extension Spring {
    // iOS 17.0-17.3's SwiftUI.Spring.update overwrites `value` with the relative displacement instead of
    // adding it to the starting `value`, so any spring starting away from zero never settles to `target`.
    public func encoreUpdate<V: VectorArithmetic>(value: inout V, velocity: inout V, target: V, deltaTime: Double) {
        let delta = target - value
        let nextVelocity = self.velocity(target: delta, initialVelocity: velocity, time: deltaTime)
        value += self.value(target: delta, initialVelocity: velocity, time: deltaTime)
        velocity = nextVelocity
    }
}

extension PhaseAnimator {
    // On iOS 17.0, a continuous PhaseAnimator (without a trigger) can spin forever in SwiftUI's
    // Update.dispatchActions RunLoop observer (100% main-thread CPU watchdog hang, e.g. Notion's
    // ShimmerView returning .linear(duration: 0) for the reset phase). Forwarding to the triggered
    // initializer with a constant trigger renders the initial phase without entering the broken loop.
    nonisolated public init<S: Sequence>(encoreSteady phases: S, content: @escaping (Phase) -> Content, animation: @escaping (Phase) -> Animation?) where S.Element == Phase {
        self.init(phases, trigger: false, content: content, animation: animation)
    }
}
