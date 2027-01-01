// SwiftUI of iOS 26 that apps for it count on, in the looks iOS 17 has, except for glass, which is drawn as iOS 26 does (shims/mobile/GlassView.m).
// What only tunes how iOS 26 draws its bars changes nothing. Module SwiftUI (module-abi-name).
import SwiftUI
import UIKit

// MARK: - Several views in a row

// What a view builder of the newer SDK makes. Apps fill it in themselves, so the layout is Apple's; it is that of TupleView, which does the work.
@frozen public struct TupleContent<each Content> {
    public var content: (repeat each Content)
}
extension TupleContent: View where repeat each Content: View {
    public var body: Never { fatalError() }
    nonisolated public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        TupleView<(repeat each Content)>._makeView(view: unsafeBitCast(view, to: _GraphValue<TupleView<(repeat each Content)>>.self), inputs: inputs)
    }
    nonisolated public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
        TupleView<(repeat each Content)>._makeViewList(view: unsafeBitCast(view, to: _GraphValue<TupleView<(repeat each Content)>>.self), inputs: inputs)
    }
    nonisolated public static func _viewListCount(inputs: _ViewListCountInputs) -> Int? {
        TupleView<(repeat each Content)>._viewListCount(inputs: inputs)
    }
}

// MARK: - Glass

public struct Glass: Equatable, Sendable {
    enum Kind { case regular, clear, identity }
    var kind: Kind
    var color: Color?
    var isInteractive = false
    public static var regular: Glass { Glass(kind: .regular) }
    public static var clear: Glass { Glass(kind: .clear) }
    public static var identity: Glass { Glass(kind: .identity) }
    public func tint(_ color: Color?) -> Glass { var it = self; it.color = color; return it }
    public func interactive(_ isEnabled: Bool = true) -> Glass { var it = self; it.isInteractive = isEnabled; return it }
}

public struct DefaultGlassEffectShape: Shape {
    public init() {}
    nonisolated public func path(in rect: CGRect) -> Path { Capsule().path(in: rect) }
    nonisolated public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { Capsule().sizeThatFits(proposal) }
}

@_silgen_name("encoreGlassMake") private func glassMake() -> Unmanaged<UIView>
@_silgen_name("encoreGlassGroupMake") private func glassGroupMake() -> Unmanaged<AnyObject>
@_silgen_name("encoreGlassGroupSet") private func glassGroupSet(_ group: AnyObject, _ spacing: Double)
@_silgen_name("encoreGlassSet") private func glassSet(_ view: UIView, _ look: Int, _ tint: UIColor?, _ group: AnyObject?, _ unionID: AnyObject?,
                                                     _ outline: (@convention(block) (CGRect) -> Unmanaged<CGPath>?)?, _ motion: (@convention(block) (CGFloat, CGFloat, CGFloat, CGFloat) -> Void)?)

// The name of a union: two are the same if the app's ID and namespace are.
private final class GlassName: NSObject {
    let id: AnyHashable, namespace: Namespace.ID
    init(_ id: AnyHashable, _ namespace: Namespace.ID) { self.id = id; self.namespace = namespace }
    override func isEqual(_ other: Any?) -> Bool { (other as? GlassName).map { $0.id == id && $0.namespace == namespace } ?? false }
    override var hash: Int { id.hashValue }
}
private enum GlassGroupKey: EnvironmentKey { static var defaultValue: AnyObject? { nil } }
private enum GlassUnionKey: EnvironmentKey { static var defaultValue: GlassName? { nil } }
extension EnvironmentValues {
    fileprivate var encoreGlassGroup: AnyObject? { get { self[GlassGroupKey.self] } set { self[GlassGroupKey.self] = newValue } }
    fileprivate var encoreGlassUnion: GlassName? { get { self[GlassUnionKey.self] } set { self[GlassUnionKey.self] = newValue } }
}

// How far a finger has stretched the glass: what lies on it goes along.
private final class GlassMotion: ObservableObject {
    @Published var scale = CGSize(width: 1, height: 1)
    @Published var offset = CGSize.zero
}
// Only this is made again while the glass moves, not the glass.
private struct GlassStretch: ViewModifier {
    @ObservedObject var motion: GlassMotion
    func body(content: Content) -> some View { content.scaleEffect(motion.scale).offset(motion.offset) }
}
private struct GlassPlate<S: Shape>: UIViewRepresentable {
    let look: Int, color: Color?, shape: S, group: AnyObject?, union: GlassName?
    let motion: GlassMotion
    func makeUIView(context: Context) -> UIView { glassMake().takeUnretainedValue() }
    func updateUIView(_ view: UIView, context: Context) {
        let shape = shape, motion = motion
        glassSet(view, look, color.map { UIColor($0) }, group, union, { Unmanaged.passRetained(shape.path(in: $0).cgPath) }, { [weak motion] x, y, dx, dy in
            motion?.scale = CGSize(width: x, height: y)
            motion?.offset = CGSize(width: dx, height: dy)
        })
    }
}

// A widget is a picture that iOS makes of SwiftUI's views. It has no place for a view of UIKit's, and shows a sign in its stead.
private let isWidget = (Bundle.main.object(forInfoDictionaryKey: "NSExtension") as? [String: Any])?["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
// iOS 15 does not tell UIKit's views of .tint(_:), and has no way to ask for the color.
private let tintStaysInside = ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 16

private struct GlassLook<S: Shape>: ViewModifier {
    let glass: Glass
    let shape: S
    let isProminent: Bool
    init(glass: Glass, shape: S, isProminent: Bool = false) { self.glass = glass; self.shape = shape; self.isProminent = isProminent }
    @Environment(\.encoreGlassGroup) private var group
    @Environment(\.encoreGlassUnion) private var union
    @Environment(\.isEnabled) private var isEnabled
    private var kept = SwiftUI.State(wrappedValue: GlassMotion())           // the attribute is a macro in the SDK, whose plug-in only Xcode has
    private var motion: GlassMotion { kept.wrappedValue }
    func body(content: Content) -> some View {
        content
            .environment(\.encoreGlassUnion, nil)           // it is this glass that was meant
            .modifier(GlassStretch(motion: motion))
            .background {
                if glass.kind != .identity && isWidget {
                    shape.fill(glass.kind == .clear ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial))
                        .overlay { if isProminent { shape.fill(.tint) } else if let color = glass.color { shape.fill(color.opacity(0.7)) } }
                } else if glass.kind != .identity {
                    GlassPlate(look: (glass.kind == .clear ? 1 : 0) | (isProminent && !tintStaysInside ? 2 : 0) | (glass.isInteractive && isEnabled ? 4 : 0), color: glass.color, shape: shape,
                               group: group, union: union, motion: motion).accessibilityHidden(true)
                    if isProminent && tintStaysInside && glass.color == nil { shape.fill(.tint).opacity(0.85).modifier(GlassStretch(motion: motion)) }
                }
            }
    }
}

extension View {
    nonisolated public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View {
        modifier(GlassLook(glass: glass, shape: shape))
    }
    @MainActor @preconcurrency public func glassEffectTransition(_ transition: GlassEffectTransition) -> some View { self }
    nonisolated public func glassEffectID(_ id: (some Hashable & Sendable)?, in namespace: Namespace.ID) -> some View { self }
    @MainActor @preconcurrency public func glassEffectUnion(id: (some Hashable & Sendable)?, namespace: Namespace.ID) -> some View {
        environment(\.encoreGlassUnion, id.map { GlassName(AnyHashable($0), namespace) })
    }
}

public struct GlassEffectTransition: Sendable {
    public static var matchedGeometry: GlassEffectTransition { GlassEffectTransition() }
    public static var materialize: GlassEffectTransition { GlassEffectTransition() }
    public static var identity: GlassEffectTransition { GlassEffectTransition() }
}

private final class GlassGroup: ObservableObject { let it = glassGroupMake().takeUnretainedValue() }
// The pieces inside flow together when they are closer than the spacing. Apple's distance for that is the spacing itself.
private struct GlassGrouping: ViewModifier {
    let spacing: CGFloat
    @StateObject private var group = GlassGroup()
    func body(content: Content) -> some View {
        glassGroupSet(group.it, Double(spacing))
        return content.environment(\.encoreGlassGroup, group.it)
    }
}
@MainActor @preconcurrency public struct GlassEffectContainer<Content: View>: View {
    let spacing: CGFloat
    let content: Content
    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) { self.spacing = spacing ?? 8; self.content = content() }
    public var body: some View { content.modifier(GlassGrouping(spacing: spacing)) }
}

private struct GlassButton: ButtonStyle {
    let glass: Glass, isProminent: Bool
    @Environment(\.controlSize) private var size
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        // The sizes of iOS's own bordered buttons, which glass ones share.
        let (across, along): (CGFloat, CGFloat) = size == .mini || size == .small ? (10, 5) : size == .large || size.isLargest ? (20, 15) : (12, 7)
        let red = configuration.role == .destructive
        configuration.label
            .font(size == .mini || size == .small ? .subheadline : .body)
            .padding(.horizontal, across).padding(.vertical, along)
            .foregroundStyle(isProminent ? AnyShapeStyle(Color.white) : red ? AnyShapeStyle(Color.red) : AnyShapeStyle(Color.primary))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
            .modifier(GlassLook(glass: isProminent && red && glass.color == nil ? glass.tint(.red) : glass, shape: Capsule(), isProminent: isProminent))
    }
}
private extension ControlSize {
    var isLargest: Bool { String(describing: self) == "extraLarge" }        // a case of iOS 17
}
public struct GlassButtonStyle: PrimitiveButtonStyle {
    let glass: Glass
    public init() { glass = .regular }
    public init(_ glass: Glass) { self.glass = glass }
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(GlassButton(glass: glass.interactive(), isProminent: false))
    }
}
extension PrimitiveButtonStyle where Self == GlassButtonStyle {
    @MainActor @preconcurrency public static func glass(_ glass: Glass) -> Self { GlassButtonStyle(glass) }
}
public struct GlassProminentButtonStyle: PrimitiveButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(GlassButton(glass: .regular.interactive(), isProminent: true))
    }
}

// MARK: - Buttons that are named by their role

extension ButtonRole {
    // Neither "cancel" nor "destructive" to iOS 17: an alert may have only one of the first.
    fileprivate static func other(_ number: UInt8) -> ButtonRole {
        MemoryLayout<ButtonRole>.size == 1 ? unsafeBitCast(number, to: ButtonRole.self) : .cancel
    }
    public static var confirm: ButtonRole { other(101) }
    public static var close: ButtonRole { other(102) }
}

public struct DefaultButtonLabel: View {
    let role: ButtonRole
    public var body: some View {
        // UIKit has these words in every language.
        let words: (String, String) = role == .close ? ("Close", "xmark") : role == .confirm ? ("Done", "checkmark")
            : role == .destructive ? ("Delete", "trash") : ("Cancel", "xmark")
        Label(Bundle(for: UIView.self).localizedString(forKey: words.0, value: words.0, table: nil), systemImage: words.1)
    }
}
extension Button where Label == DefaultButtonLabel {
    @preconcurrency public init(role: ButtonRole, action: @escaping @MainActor () -> Void) {
        self.init(role: role, action: action) { DefaultButtonLabel(role: role) }
    }
}

// MARK: - Toolbars

public struct SpacerSizing: Sendable {
    let isFlexible: Bool
    public static var flexible: SpacerSizing { SpacerSizing(isFlexible: true) }
    public static var fixed: SpacerSizing { SpacerSizing(isFlexible: false) }
}

// iOS 17 places the items of a navigation bar itself; in the bottom bar a spacer is an item.
public struct ToolbarSpacer: ToolbarContent, CustomizableToolbarContent {
    let isFlexible: Bool
    let placement: ToolbarItemPlacement
    public init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) {
        isFlexible = sizing.isFlexible; self.placement = placement
    }
    @ToolbarContentBuilder public var body: some CustomizableToolbarContent {
        ToolbarItem(id: "encore.spacer", placement: placement) {
            if isFlexible && String(describing: placement) == String(describing: ToolbarItemPlacement.bottomBar) { Spacer() }
        }
    }
}

extension ToolbarDefaultItemKind {
    public static var search: ToolbarDefaultItemKind { .sidebarToggle }
}
// The search field is where searchable(_:) puts it.
public struct DefaultToolbarItem: ToolbarContent {
    let placement: ToolbarItemPlacement
    public init(kind: ToolbarDefaultItemKind, placement: ToolbarItemPlacement = .automatic) { self.placement = placement }
    public var body: some ToolbarContent { ToolbarItemGroup(placement: placement) {} }
}

public struct ToolbarItemAxisBehavior: Hashable, Sendable {
    let number: UInt8
    public static var automatic: ToolbarItemAxisBehavior { ToolbarItemAxisBehavior(number: 0) }
    public static var horizontalOnly: ToolbarItemAxisBehavior { ToolbarItemAxisBehavior(number: 1) }
    public static var verticalPreferred: ToolbarItemAxisBehavior { ToolbarItemAxisBehavior(number: 2) }
}

public struct ToolbarItemVisibilityPriority: Hashable, Sendable {
    let number: UInt8
    public static var `default`: ToolbarItemVisibilityPriority { ToolbarItemVisibilityPriority(number: 0) }
    public static var high: ToolbarItemVisibilityPriority { ToolbarItemVisibilityPriority(number: 1) }
    public static var low: ToolbarItemVisibilityPriority { ToolbarItemVisibilityPriority(number: 2) }
}

// An item that wants no glass under it has this view behind it, and shims/controls27/G16Bars.m leaves it out. The content of an item is private: one that is made
// differently stays as it is, and has glass.
@objc(EncoreNoBarGlass) private final class NoBarGlass: UIView {}
private struct NoBarGlassMark: UIViewRepresentable {
    func makeUIView(context: Context) -> NoBarGlass { let view = NoBarGlass(); view.isUserInteractionEnabled = false; return view }
    func updateUIView(_ view: NoBarGlass, context: Context) {}
}
private protocol EncoreBarItem { @MainActor var bare: ToolbarItem<(), AnyView>? { get } }
extension ToolbarItem: EncoreBarItem where ID == () {
    @MainActor fileprivate var bare: ToolbarItem<(), AnyView>? {
        var placement: ToolbarItemPlacement?, content: Content?
        func look(_ value: Any, _ depth: Int) {
            for child in Mirror(reflecting: value).children {
                if placement == nil, let found = child.value as? ToolbarItemPlacement { placement = found }
                else if content == nil, let found = child.value as? Content { content = found }
                else if depth > 0 { look(child.value, depth - 1) }
            }
        }
        look(self, 2)
        guard let placement, let content else { return nil }
        return ToolbarItem<(), AnyView>(placement: placement) { AnyView(content.background(NoBarGlassMark())) }
    }
}
public struct EncoreBareToolbarContent<Base: ToolbarContent>: ToolbarContent {
    let base: Base, hidden: Bool
    @ToolbarContentBuilder public var body: some ToolbarContent {
        if hidden, let item = (base as? any EncoreBarItem)?.bare { item } else { base }
    }
}
extension ToolbarContent {
    nonisolated public func sharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent {
        EncoreBareToolbarContent(base: self, hidden: visibility == .hidden)
    }
    nonisolated public func axisBehavior(_ behavior: ToolbarItemAxisBehavior) -> some ToolbarContent { self }
    nonisolated public func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some ToolbarContent { self }
}
extension CustomizableToolbarContent {
    nonisolated public func sharedBackgroundVisibility(_ visibility: Visibility) -> some CustomizableToolbarContent { self }
    nonisolated public func axisBehavior(_ behavior: ToolbarItemAxisBehavior) -> some CustomizableToolbarContent { self }
    nonisolated public func visibilityPriority(_ priority: ToolbarItemVisibilityPriority) -> some CustomizableToolbarContent { self }
}

public struct SearchToolbarBehavior: Hashable, Sendable {
    let number: UInt8
    public static var automatic: SearchToolbarBehavior { SearchToolbarBehavior(number: 0) }
    public static var minimize: SearchToolbarBehavior { SearchToolbarBehavior(number: 1) }
}
extension View {
    nonisolated public func searchToolbarBehavior(_ behavior: SearchToolbarBehavior) -> some View { self }
}

// MARK: - Bars and the edges under them

public struct ScrollEdgeEffectStyle: Hashable, Sendable {
    let number: UInt8
    public static var automatic: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(number: 0) }
    public static var hard: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(number: 1) }
    public static var soft: ScrollEdgeEffectStyle { ScrollEdgeEffectStyle(number: 2) }
}
extension View {
    nonisolated public func scrollEdgeEffectStyle(_ style: ScrollEdgeEffectStyle?, for edges: Edge.Set) -> some View { self }
    nonisolated public func scrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View { self }
    @MainActor @preconcurrency public func backgroundExtensionEffect() -> some View { self }
    @MainActor @preconcurrency public func backgroundExtensionEffect(isEnabled: Bool) -> some View { self }
    nonisolated public func safeAreaBar(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> some View) -> some View {
        safeAreaInset(edge: edge, alignment: alignment, spacing: spacing) { content().background(.bar) }
    }
    nonisolated public func safeAreaBar(edge: HorizontalEdge, alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> some View) -> some View {
        safeAreaInset(edge: edge, alignment: alignment, spacing: spacing) { content().background(.bar) }
    }
}

// MARK: - Tabs

public struct TabBarMinimizeBehavior: Hashable, Sendable {
    let number: UInt8
    public static var automatic: TabBarMinimizeBehavior { TabBarMinimizeBehavior(number: 0) }
    public static var onScrollDown: TabBarMinimizeBehavior { TabBarMinimizeBehavior(number: 1) }
    public static var onScrollUp: TabBarMinimizeBehavior { TabBarMinimizeBehavior(number: 2) }
    public static var never: TabBarMinimizeBehavior { TabBarMinimizeBehavior(number: 3) }
}
public enum TabViewBottomAccessoryPlacement: Hashable, Sendable { case inline, expanded }
extension EnvironmentValues {
    public var tabViewBottomAccessoryPlacement: TabViewBottomAccessoryPlacement? { .expanded }
    public var toolbarVerticalEdge: HorizontalEdge? { nil }
}
extension View {
    nonisolated public func tabBarMinimizeBehavior(_ behavior: TabBarMinimizeBehavior) -> some View { self }
    nonisolated public func tabViewBottomAccessory<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { content().background(.bar) }
    }
    nonisolated public func tabViewBottomAccessory<Content: View>(isEnabled: Bool, @ViewBuilder content: () -> Content) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { if isEnabled { content().background(.bar) } }
    }
}

// MARK: - Small modifiers

public struct ButtonSizing: Hashable, Sendable {
    let number: UInt8
    public static var automatic: ButtonSizing { ButtonSizing(number: 0) }
    public static var flexible: ButtonSizing { ButtonSizing(number: 1) }
    public static var fitted: ButtonSizing { ButtonSizing(number: 2) }
}
extension EnvironmentValues {
    public var buttonSizing: ButtonSizing { .automatic }
    public var labelReservedIconWidth: CGFloat? { nil }
    public var labelIconToTitleSpacing: CGFloat? { nil }
}
extension View {
    nonisolated public func buttonSizing(_ sizing: ButtonSizing) -> some View { self }
    nonisolated public func labelReservedIconWidth(_ value: CGFloat) -> some View { self }
    nonisolated public func labelIconToTitleSpacing(_ value: CGFloat) -> some View { self }
    nonisolated public func listSectionIndexVisibility(_ visibility: Visibility) -> some View { self }
    nonisolated public func sliderThumbVisibility(_ visibility: Visibility) -> some View { self }
    nonisolated public func navigationSubtitle(_ subtitle: Text) -> some View { self }
    nonisolated public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View { self }
    @_disfavoredOverload nonisolated public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View { self }
}
extension Font {
    public func bold(_ isActive: Bool) -> Font { isActive ? bold() : self }
    public func italic(_ isActive: Bool) -> Font { isActive ? italic() : self }
    public func monospaced(_ isActive: Bool) -> Font { isActive ? monospaced() : self }
    public func smallCaps(_ isActive: Bool) -> Font { isActive ? smallCaps() : self }
    public func lowercaseSmallCaps(_ isActive: Bool) -> Font { isActive ? lowercaseSmallCaps() : self }
    public func uppercaseSmallCaps(_ isActive: Bool) -> Font { isActive ? uppercaseSmallCaps() : self }
}
extension ControlSize: Comparable {
    private var place: Int { ControlSize.allCases.firstIndex(of: self) ?? 0 }
    public static func < (a: ControlSize, b: ControlSize) -> Bool { a.place < b.place }
}
