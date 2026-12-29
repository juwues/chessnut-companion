#if DEBUG
import os
import SwiftUI
import Synchronization
import UIKit

/// Vorübergehend für Issue #152: schreibt mit, was mit einem Tipp geschieht und wann der Haupt-Thread hängt.
@MainActor
enum TapProbe {
    nonisolated static let log = Logger(subsystem: "io.github.juwues.chessnutcompanion", category: "Probe")
    static let isOn = ProcessInfo.processInfo.arguments.contains("-sonde")
    static let hidesRing = ProcessInfo.processInfo.arguments.contains("-ohne-ring")
    static let isSilent = ProcessInfo.processInfo.arguments.contains("-ohne-vibration")

    private static var isInstalled = false
    private static var lastTurn = ContinuousClock.now
    private nonisolated static let isPinging = Mutex(false)
    private static var timer: DispatchSourceTimer?

    static func note(_ text: String) {
        guard isOn else { return }
        log.notice("PROBE \(text, privacy: .public)")
    }

    static func install() {
        guard isOn, !isInstalled else { return }
        isInstalled = true
        note("start \(ProcessInfo.processInfo.arguments.dropFirst().joined(separator: " "))")
        watchTouches()
        if ProcessInfo.processInfo.arguments.contains("-takt") { watchMainThread() }
    }

    private static func watchTouches() {
        let selector = #selector(UIApplication.sendEvent(_:))
        guard let method = class_getInstanceMethod(type(of: UIApplication.shared), selector) else { return note("kein sendEvent") }
        typealias Send = @convention(c) (AnyObject, Selector, UIEvent) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Send.self)
        let block: @convention(block) (AnyObject, UIEvent) -> Void = { application, event in
            MainActor.assumeIsolated { describe(event, "vor") }
            original(application, selector, event)
            MainActor.assumeIsolated {
                describe(event, "nach")
                guard event.allTouches?.contains(where: { $0.phase == .ended || $0.phase == .cancelled }) == true else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    note("300 ms danach")
                }
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func describe(_ event: UIEvent, _ moment: String) {
        guard event.type == .touches, let touches = event.allTouches else { return }
        for touch in touches where touch.phase != .stationary {
            let place = touch.location(in: nil)
            let recognizers = (touch.gestureRecognizers ?? []).map { "\(type(of: $0)):\($0.state.rawValue)" }.joined(separator: ",")
            let view = touch.view.map { "\(type(of: $0))" } ?? "nil"
            let late = ProcessInfo.processInfo.systemUptime - touch.timestamp
            note("touch \(moment) typ=\(touch.type.rawValue) phase=\(touch.phase.rawValue) x=\(Int(place.x)) y=\(Int(place.y)) verspaetet=\(Int(late * 1000))ms view=\(view) erkenner=[\(recognizers)]")
        }
    }

    private static func watchMainThread() {
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max) { _, _ in
            MainActor.assumeIsolated {
                let gap = lastTurn.duration(to: .now)
                if gap > .milliseconds(250) { note("runloop ohne Pause \(gap)") }
                lastTurn = .now
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.setEventHandler(handler: ping)
        timer.resume()
        self.timer = timer
    }

    private nonisolated static let ping: @Sendable () -> Void = {
        guard isPinging.withLock({ old in defer { old = true }; return !old }) else { return }
        let sent = ContinuousClock.now
        DispatchQueue.main.async {
            isPinging.withLock { $0 = false }
            let delay = sent.duration(to: .now)
            if delay > .milliseconds(150) { MainActor.assumeIsolated { note("haupt-thread hing \(delay)") } }
        }
    }
}
#endif
