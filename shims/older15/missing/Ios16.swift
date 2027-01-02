// iOS 16 SwiftUI APIs needed by apps built for iOS 16 on iOS 15.6.
// Compiled only into EncoreSwiftUIMissing for iOS 15 (module ABI SwiftUI). Navigation, layout, text and sheets: shims/older15/swiftui.
import SwiftUI
import UIKit

// MARK: - Toolbar

@available(iOS 16.0, *)
public struct ToolbarPlacement {
    let kind: UInt8
    public static var automatic: Self { Self(kind: 0) }
    public static var navigationBar: Self { Self(kind: 1) }
    public static var tabBar: Self { Self(kind: 2) }
    public static var bottomBar: Self { Self(kind: 3) }
}

@available(iOS 16.0, *)
public struct UIHostingControllerSizingOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let preferredContentSize = Self(rawValue: 1 << 0)
    public static let intrinsicContentSize = Self(rawValue: 1 << 1)
}

private var encoreSizingOptionsKey: UInt8 = 0

@available(iOS 16.0, *)
extension UIHostingController {
    @MainActor public var sizingOptions: UIHostingControllerSizingOptions {
        get {
            let raw = objc_getAssociatedObject(self, &encoreSizingOptionsKey) as? UInt
            return UIHostingControllerSizingOptions(rawValue: Int(raw ?? 0))
        }
        set {
            objc_setAssociatedObject(self, &encoreSizingOptionsKey, UInt(newValue.rawValue),
                                     .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}

@available(iOS 16.0, *)
extension ToolbarContentBuilder {
    public static func buildEither<TrueContent: ToolbarContent, FalseContent: ToolbarContent>(first: TrueContent) -> _ConditionalContent<TrueContent, FalseContent> {
        _ConditionalContent(_storage: .trueContent(first))
    }
    public static func buildEither<TrueContent: ToolbarContent, FalseContent: ToolbarContent>(second: FalseContent) -> _ConditionalContent<TrueContent, FalseContent> {
        _ConditionalContent(_storage: .falseContent(second))
    }
    public static func buildEither<TrueContent: CustomizableToolbarContent, FalseContent: CustomizableToolbarContent>(first: TrueContent) -> _ConditionalContent<TrueContent, FalseContent> {
        _ConditionalContent(_storage: .trueContent(first))
    }
    public static func buildEither<TrueContent: CustomizableToolbarContent, FalseContent: CustomizableToolbarContent>(second: FalseContent) -> _ConditionalContent<TrueContent, FalseContent> {
        _ConditionalContent(_storage: .falseContent(second))
    }
}

// MARK: - View modifiers and environment

// `@State`, which the SDK declares as a macro that the command line tools cannot expand (as Kept in storeui/Tasks.swift).
@propertyWrapper struct EncoreKept<Value>: DynamicProperty {
    private var state: State<Value>
    init(wrappedValue: Value) { state = State(initialValue: wrappedValue) }
    var wrappedValue: Value { get { state.wrappedValue } nonmutating set { state.wrappedValue = newValue } }
    var projectedValue: Binding<Value> { state.projectedValue }
}
extension EncoreKept where Value: ExpressibleByNilLiteral { init() { self.init(wrappedValue: nil) } }

// Presenting a full-screen cover while a sheet is still dismissing fails or crashes on iOS 15.6. Keep the request
// pending until the sheet has left the hierarchy, then present through the system's isPresented overload.
@available(iOS 14.0, *)
private struct EncoreDeferredFullScreenCover<Item: Identifiable, Cover: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let cover: (Item) -> Cover
    @EncoreKept private var shown: Item?
    @EncoreKept private var isPresented = false
    @EncoreKept private var generation = 0

    init(item: Binding<Item?>, onDismiss: (() -> Void)?, cover: @escaping (Item) -> Cover) {
        _item = item; self.onDismiss = onDismiss; self.cover = cover
    }

    @MainActor public func body(content: Content) -> some View {
        content
            .onChange(of: item?.id) { _ in
                if item == nil && isPresented { isPresented = false }
                schedule()
            }
            .onAppear { if item != nil { schedule() } }
            .fullScreenCover(isPresented: $isPresented, onDismiss: {
                let dismissed = shown
                shown = nil
                if let dismissed = dismissed, item?.id == dismissed.id { item = nil }
                onDismiss?()
            }) {
                if let shown = shown { cover(shown) }
            }
    }

    @MainActor private func schedule() {
        guard item != nil else { return }
        generation &+= 1
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { attempt(token) }
    }

    @MainActor private func attempt(_ token: Int) {
        guard token == generation, let pending = item else { return }
        if EncorePresentation.busy {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { attempt(token) }
            return
        }
        shown = pending
        isPresented = true
    }
}

@MainActor private enum EncorePresentation {
    static var busy: Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var controller = (scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first)?.rootViewController else { return false }
        while let presented = controller.presentedViewController {
            if presented.isBeingPresented || presented.isBeingDismissed { return true }
            controller = presented
        }
        return false
    }
}

@available(iOS 14.0, *)
extension View {
    public func fullScreenCover<Item, Content>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                               @ViewBuilder content: @escaping (Item) -> Content) -> some View
        where Item: Identifiable, Content: View {
        modifier(EncoreDeferredFullScreenCover(item: item, onDismiss: onDismiss, cover: content))
    }
}

@available(iOS 16.0, *)
extension View {
    nonisolated public func toolbar(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { modifier(EncoreBars(bars: bars.map(\.kind), shown: visibility)) }
    nonisolated public func toolbarBackground<S: ShapeStyle>(_ style: S, for bars: ToolbarPlacement...) -> some View {
        modifier(EncoreBars(bars: bars.map(\.kind), color: encoreColorOfStyle(AnyShapeStyle(style))))
    }
    nonisolated public func toolbarBackground(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { modifier(EncoreBars(bars: bars.map(\.kind), background: visibility)) }
    nonisolated public func toolbarColorScheme(_ colorScheme: ColorScheme?, for bars: ToolbarPlacement...) -> some View { modifier(EncoreBars(bars: bars.map(\.kind), scheme: .some(colorScheme))) }
    nonisolated public func persistentSystemOverlays(_ visibility: Visibility) -> some View { self }
}

@_silgen_name("encore_color_of_style") private func encoreColorOfStyle(_ style: AnyShapeStyle) -> Color?         // ../../subviews/Text.swift
extension EnvironmentValues {
    @_silgen_name("$s7SwiftUI17EnvironmentValuesV9tintColorAA0F0VSgvs") fileprivate mutating func encoreSetTintColor(_ color: __owned Color?)
    @_silgen_name("$s7SwiftUI17EnvironmentValuesV11accentColorAA0F0VSgvs") fileprivate mutating func encoreSetAccentColor(_ color: __owned Color?)
}

// MARK: - The bars of a page

// iOS 15 hides a navigation bar itself. For the rest a small controller behind the page finds the bars in UIKit, and puts back what it
// changed when the page goes away.
private struct EncoreBars: ViewModifier {
    let bars: [UInt8]                       // ToolbarPlacement.kind: automatic, navigation bar, tab bar, bottom bar
    var shown: Visibility?, background: Visibility?, color: Color?, scheme: ColorScheme??
    private var navigation: Bool { bars.isEmpty || bars.contains(0) || bars.contains(1) }
    @ViewBuilder func body(content: Content) -> some View {
        if navigation, let shown, shown != .automatic, bars.allSatisfy({ $0 < 2 }) { content.navigationBarHidden(shown == .hidden) }
        else if navigation, shown == .hidden { content.navigationBarHidden(true).background(bridge) }
        else { content.background(bridge) }
    }
    private var bridge: some View { EncoreBarsBridge(settings: self).frame(width: 0, height: 0).accessibilityHidden(true) }

    fileprivate final class Controller: UIViewController {
        var settings: EncoreBars? { didSet { if view.window != nil { apply() } } }
        private var undo: [() -> Void] = []
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); apply() }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); apply() }
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); undo.forEach { $0() }; undo = [] }

        private func appearance<A: UIBarAppearance>(_ made: A, _ s: EncoreBars) -> A {
            if s.background == .hidden { made.configureWithTransparentBackground() }
            else if let color = s.color { made.configureWithDefaultBackground(); made.backgroundEffect = nil; made.backgroundColor = UIColor(color) }
            else { made.configureWithDefaultBackground() }
            return made
        }
        private func apply() {
            guard let s = settings else { return }
            undo.forEach { $0() }; undo = []
            let style: UIUserInterfaceStyle? = s.scheme.map { $0 == .dark ? .dark : $0 == .light ? .light : .unspecified }
            let paints = s.background != nil && s.background != .automatic || s.color != nil
            if s.navigation, let navigation = navigationController {
                var page: UIViewController = self
                while let parent = page.parent, parent !== navigation { page = parent }
                if paints {
                    let item = page.navigationItem, before = (item.standardAppearance, item.scrollEdgeAppearance, item.compactAppearance)
                    let look = appearance(UINavigationBarAppearance(), s)
                    (item.standardAppearance, item.scrollEdgeAppearance, item.compactAppearance) = (look, look, look)
                    undo.append { (item.standardAppearance, item.scrollEdgeAppearance, item.compactAppearance) = before }
                }
                if let style { let bar = navigation.navigationBar; bar.overrideUserInterfaceStyle = style; undo.append { bar.overrideUserInterfaceStyle = .unspecified } }
            }
            if s.bars.contains(2), let bar = tabBarController?.tabBar {
                if let shown = s.shown, shown != .automatic {
                    let before = bar.isHidden, hidden = shown == .hidden
                    bar.isHidden = hidden
                    undo.append { bar.isHidden = before }
                    // iOS 15 keeps the place of a hidden tab bar free.
                    var page: UIViewController = self
                    while let parent = page.parent, !(parent is UINavigationController), !(parent is UITabBarController) { page = parent }
                    if hidden, !before {
                        let insets = page.additionalSafeAreaInsets
                        page.additionalSafeAreaInsets.bottom -= bar.frame.height - (bar.window?.safeAreaInsets.bottom ?? 0)
                        undo.append { page.additionalSafeAreaInsets = insets }
                    }
                }
                if paints {
                    let before = (bar.standardAppearance, bar.scrollEdgeAppearance), look = appearance(UITabBarAppearance(), s)
                    (bar.standardAppearance, bar.scrollEdgeAppearance) = (look, look)
                    undo.append { (bar.standardAppearance, bar.scrollEdgeAppearance) = before }
                }
                if let style { bar.overrideUserInterfaceStyle = style; undo.append { bar.overrideUserInterfaceStyle = .unspecified } }
            }
            if s.bars.contains(3), let shown = s.shown, shown != .automatic, let navigation = navigationController {
                let before = navigation.isToolbarHidden
                navigation.setToolbarHidden(shown == .hidden, animated: false)
                undo.append { navigation.setToolbarHidden(before, animated: false) }
            }
        }
    }
}
private struct EncoreBarsBridge: UIViewControllerRepresentable {
    let settings: EncoreBars
    func makeUIViewController(context: Context) -> EncoreBars.Controller { let made = EncoreBars.Controller(); made.view.isUserInteractionEnabled = false; made.settings = settings; return made }
    func updateUIViewController(_ controller: EncoreBars.Controller, context: Context) { controller.settings = settings }
}

private struct EncoreTintKey: EnvironmentKey {
    static var defaultValue: AnyShapeStyle? { nil }
}

@available(iOS 16.0, *)
extension EnvironmentValues {
    public var tint: AnyShapeStyle? {
        get { self[EncoreTintKey.self] }
        set {
            self[EncoreTintKey.self] = newValue
            // What iOS 15's controls and Color.accentColor go by.
            let color = newValue.flatMap { encoreColorOfStyle($0) }
            encoreSetTintColor(color)
            encoreSetAccentColor(color)
        }
    }
}

extension View {
    // View.tint(_:) with any style. Apps know what it returns: Apple's is inlinable, environment(\.tint, …).
    @_silgen_name("encore15_tint_style") nonisolated public func encoreTint<S: ShapeStyle>(_ tint: S?) -> ModifiedContent<Self, _EnvironmentKeyWritingModifier<AnyShapeStyle?>> {
        modifier(_EnvironmentKeyWritingModifier(keyPath: \.tint, value: tint.map { AnyShapeStyle($0) }))
    }
}

@available(iOS 16.0, *)
extension UIViewRepresentable {
    @MainActor @preconcurrency public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIViewType, context: Context) -> CGSize? { nil }
}

@available(iOS 16.0, *)
extension UIViewControllerRepresentable {
    @MainActor @preconcurrency public func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: UIViewControllerType, context: Context) -> CGSize? { nil }
}
