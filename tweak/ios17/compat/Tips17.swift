// TipGroup (iOS 18) over iOS 17's TipKit, after shims/tipkit/Group.swift, which has a TipKit of its own to ask.
// Module TipKit (module-abi-name).
import TipKit
import SwiftUI
import Observation

/// Tips of which one is shown at a time (iOS 18).
public final class TipGroup: Observation.Observable, @unchecked Sendable {
    public enum Priority: Hashable, Sendable { case firstAvailable, ordered }
    private let priority: Priority, tips: [any Tip]
    private let registrar = Observation.ObservationRegistrar()
    private let lock = NSLock()
    private var current: (any Tip)?, isKnown = false
    private var watching: [Task<Void, Never>] = []
    private let listeners = Listeners()

    public init(_ priority: Priority = .firstAvailable, @Tips.EncoreTips::GroupBuilder _ builder: () -> [any Tip]) {
        self.priority = priority
        tips = builder()
        watching = tips.map { tip in Task { @MainActor [weak self] in await follow(tip) { self?.look() } } }
    }
    deinit { watching.forEach { $0.cancel() } }

    /// The tip on screen stays until it is invalidated: to have been shown counts against its own limits.
    private func next() -> (any Tip)? {
        if let current, !isOver(current) { return current }
        switch priority {
        case .firstAvailable: return tips.first { $0.shouldDisplay }
        case .ordered: return tips.first { if case .invalidated = $0.status { false } else { true } }.flatMap { $0.shouldDisplay ? $0 : nil }
        }
    }
    private func look() {
        let found = next(), old = lock.withLock { current }
        guard found?.id != old?.id || !lock.withLock({ isKnown }) else { return }
        // No key path: `any Tip` is not Hashable, and the registrar asks for the object's own property only.
        registrar.withMutation(of: self, keyPath: \.version) { lock.withLock { current = found; isKnown = true; changes += 1 } }
        listeners.tell()
    }
    private var changes = 0
    private var version: Int { lock.withLock { changes } }

    @MainActor public var currentTip: (any Tip)? {
        registrar.access(self, keyPath: \.version)
        if !lock.withLock({ isKnown }) {
            let found = next()
            lock.withLock { current = found; isKnown = true }
        }
        return lock.withLock { current }
    }
    public var currentTipUpdates: some AsyncSequence<any Tip, Never> {
        AsyncStream<any Tip> { continuation in
            var last: String?
            let report = { [weak self] in
                guard let self else { return continuation.finish() }
                self.look()
                let now = self.lock.withLock { self.current }
                guard let now, now.id != last else { last = now?.id; return }
                last = now.id
                continuation.yield(now)
            }
            let number = listeners.add(report)
            continuation.onTermination = { [listeners] _ in listeners.remove(number) }
            DispatchQueue.main.async(execute: report)
        }
    }
}
extension Tips {
    @resultBuilder public struct GroupBuilder: Sendable {
        public static func buildBlock() -> [any Tip] { [] }
        public static func buildBlock(_ components: any Tip...) -> [any Tip] { components }
        public static func buildPartialBlock(first: any Tip) -> [any Tip] { [first] }
        public static func buildPartialBlock(first: [any Tip]) -> [any Tip] { first }
        public static func buildPartialBlock(accumulated: [any Tip], next: any Tip) -> [any Tip] { accumulated + [next] }
        public static func buildPartialBlock(accumulated: [any Tip], next: [any Tip]) -> [any Tip] { accumulated + next }
        public static func buildPartialBlock(first: Void) -> [any Tip] { [] }
        public static func buildPartialBlock(first: Never) -> [any Tip] {}
        public static func buildIf(_ element: [any Tip]?) -> [any Tip] { element ?? [] }
        public static func buildEither(first: [any Tip]) -> [any Tip] { first }
        public static func buildEither(second: [any Tip]) -> [any Tip] { second }
        public static func buildArray(_ components: [[any Tip]]) -> [any Tip] { components.flatMap { $0 } }
    }
}

private func isOver(_ tip: any Tip) -> Bool { if case .invalidated = tip.status { true } else { false } }
private func follow(_ tip: some Tip, _ changed: () -> Void) async { for await _ in tip.shouldDisplayUpdates { changed() } }

private struct EncoreNeverTip: Tip {
    var id: String { "dev.px86.encore.never-tip" }
    var title: Text { Text("") }
    var options: [any TipOption] { [Tips.MaxDisplayCount(0)] }
}

private func eraseTip<T: Tip>(_ tip: T) -> AnyTip { AnyTip(tip) }

@MainActor
private func makeIOS17TipView<T: Tip>(
    _ tip: T,
    arrowEdge: Edge?,
    action: @escaping @MainActor @Sendable (Tips.Action) -> Void
) -> TipView<T> {
    TipView(tip, arrowEdge: arrowEdge, action: action)
}

extension TipView where Content == AnyTip {
    // iOS 18 added TipView.init(_: (any Tip)?, arrowEdge:action:) where Content == AnyTip (issue 382).
    // iOS 17.0 only exports TipView.init<Content: Tip>(_: Content, arrowEdge:action:).
    @_silgen_name("$s6TipKit0A4ViewV_9arrowEdge6actionACyAA03AnyA0VGAA0A0_pSg_7SwiftUI0E0OSgyAA4TipsO6ActionVctcAGRszrlufC")
    @MainActor @preconcurrency public init(
        encoreOptional tip: (any Tip)?,
        arrowEdge: Edge? = nil,
        action: @escaping @MainActor @Sendable (Tips.Action) -> Void = { _ in }
    ) {
        let wrapped = tip.map { eraseTip($0) } ?? AnyTip(EncoreNeverTip())
        self = makeIOS17TipView(wrapped, arrowEdge: arrowEdge, action: action)
    }
}

extension View {
    // iOS 18 replaced popoverTip<Content: Tip>(_:arrowEdge:action:) with popoverTip(_: (any Tip)?, arrowEdge:action:).
    // Names avoid words Swift mangling compresses ("Tip", "Edge", "Action") so build_compat.py matches QOMQ cleanly.
    @_silgen_name("$s7SwiftUI4ViewP6TipKitE07popoverD0_9arrowEdge6actionQrAD0D0_pSg_AA0H0OyAD4TipsO6ActionVctF")
    @ViewBuilder public nonisolated func encorePopupCard(
        _ tip: (any Tip)?,
        arrowEdge: Edge = .top,
        action: @escaping @MainActor @Sendable (Tips.Action) -> Void = { _ in }
    ) -> some View {
        if let tip {
            self.popoverTip(eraseTip(tip), arrowEdge: arrowEdge, action: action)
        } else {
            self
        }
    }

    // iOS 18.4 made arrowEdge optional (Edge? = nil).
    @_silgen_name("$s7SwiftUI4ViewP6TipKitE07popoverD0_9arrowEdge6actionQrAD0D0_pSg_AA0H0OSgyAD4TipsO6ActionVctF")
    @ViewBuilder public nonisolated func encorePopupFlex(
        _ tip: (any Tip)?,
        arrowEdge: Edge? = nil,
        action: @escaping @MainActor @Sendable (Tips.Action) -> Void = { _ in }
    ) -> some View {
        if let tip {
            self.popoverTip(eraseTip(tip), arrowEdge: arrowEdge ?? .top, action: action)
        } else {
            self
        }
    }
}

private final class Listeners: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Int: () -> Void] = [:], last = 0
    func add(_ listener: @escaping () -> Void) -> Int { lock.withLock { last += 1; all[last] = listener; return last } }
    func remove(_ number: Int) { lock.withLock { all[number] = nil } }
    func tell() { for listener in lock.withLock({ Array(all.values) }) { DispatchQueue.main.async(execute: listener) } }
}
