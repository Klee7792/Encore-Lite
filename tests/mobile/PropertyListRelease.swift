// Link with shims/mobile/PropertyListRelease.m compiled with -DCHAIN_LAB.
// Run on a phone with iOS 15 or 16 and ElleKit. Pass "stress" for
// long chains, shared tails, nested destruction and concurrent release.
import SwiftUI
import Foundation

@_silgen_name("installReleaseGuard") private func install() -> Int
@_silgen_name("resetReleaseStats") private func reset()
@_silgen_name("destroyedElements") private func destroyed() -> Int
@_silgen_name("heldElements") private func held() -> Int
@_silgen_name("balancedElements") private func balanced() -> Int
@_silgen_name("nestedWalks") private func nested() -> Int
@_silgen_name("stackSpan") private func span() -> Int

private func check(_ passed: Bool, _ line: Int = #line) {
    if !passed {
        print("check failed", line, "freed", destroyed(), "cuts", held(), balanced(), "stack", span())
        exit(10)
    }
}

private final class List {
    var values = EnvironmentValues()

    @inline(never)
    func add(_ pairs: Int, from offset: Int = 0) {
        for n in 1...pairs {
            values.displayScale = CGFloat(n + offset + 10)
            values.lineSpacing = CGFloat((n + offset) * 2)
        }
        validate(offset + pairs)
    }

    func validate(_ end: Int) {
        check(values.displayScale == CGFloat(end + 10))
        check(values.lineSpacing == CGFloat(end * 2))
    }

    @inline(never)
    func clear() {
        values = EnvironmentValues()
    }
}

private func verify(_ label: String, _ count: Int) {
    print(label, "freed", destroyed(), "cuts", held(), "balanced", balanced(),
          "nested", nested(), "stack", span())
    check(destroyed() == count)
    check(held() == balanced())
    if count <= 128 { check(held() == 0) }
    if count >= 256 { check(held() > 0) }
    check(span() < 64 * 1024)
}

private func linear(_ pairs: Int) {
    let list = List()
    list.add(pairs)
    reset()
    list.clear()
    verify("linear", 2 * pairs)
}

private func shared() {
    let base = List()
    base.add(4096)
    let first = List()
    let second = List()
    first.values = base.values
    second.values = base.values
    first.add(1024, from: 4096)
    second.add(4097, from: 4096)
    reset()
    base.clear()
    verify("shared base", 0)
    reset()
    first.clear()
    verify("first branch", 2048)
    second.validate(8193)
    reset()
    second.clear()
    verify("last branch", 16386)
}

private final class Counter {
    var freed = 0
}

private final class Token {
    let id: Int
    let counter: Counter
    let other: List?

    init(_ id: Int, _ counter: Counter, _ other: List?) {
        self.id = id
        self.counter = counter
        self.other = other
    }

    deinit {
        counter.freed += 1
        other?.clear()
    }
}

@inline(never)
private func fill(_ list: List, _ counter: Counter, _ nested: List) {
    for n in 1...2048 {
        let token = Token(n, counter, n == 2033 ? nested : nil)
        list.values.openURL = OpenURLAction { _ in
            token.id == 0 ? .discarded : .handled
        }
        list.values.displayScale = CGFloat(n + 10)
    }
}

private func reentrant() {
    let list = List()
    let counter = Counter()
    let other = List()
    other.add(1024)
    fill(list, counter, other)
    check(counter.freed == 0)
    reset()
    list.clear()
    verify("nested payload", 4096 + 2048)
    check(counter.freed == 2048 && nested() > 0)
    print("payloads released", counter.freed)
}

@main
struct PropertyListRelease {
    static func main() {
        setbuf(stdout, nil)
        check(install() == 1)
        print("guard ready")
        // Require a balanced cut on a safe-sized list before attempting stress.
        linear(24)
        linear(64)
        linear(360)
        if CommandLine.arguments.contains("stress") {
            linear(7936)
            linear(32768)
            shared()
            reentrant()
            DispatchQueue.concurrentPerform(iterations: 4) { _ in
                linear(8192)
            }
            print("Stress checks passed")
        }
        // What it costs: the same lists with and without would need two processes, so only the sum is told.
        let start = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<2000 { let list = List(); list.add(20); list.clear() }
        print("80000 short-lived elements in", (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000, "ms")
        print("Property keys passed")
    }
}
