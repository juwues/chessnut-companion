#if DEBUG
import UIKit

/// XCTest zählt in der App begonnene und beendete Animationen und tippt erst weiter, wenn keine mehr offen ist. iOS meldet beim Drehen
/// manche Animation zweimal als begonnen, aber nur einmal als beendet (belegt mit 27.3). Dann wartet XCTest bis zum Ende des Tests vor
/// jedem Schritt 60 Sekunden. Den zweiten Beginn lassen wir deshalb weg. Die Animation selbst ist davon unberührt.
@MainActor
enum AnimationCount {
    private static var running: Set<ObjectIdentifier> = []
    private static var isInstalled = false

    /// Tut nur etwas, wenn XCTest die App steuert. Erst nach dem Start aufrufen: XCTest hängt sich beim Verbinden an dieselben Methoden,
    /// wir müssen vor ihm an der Reihe sein.
    static func dropRepeatedStarts() {
        let start = NSSelectorFromString("animationDidStart:"), stop = NSSelectorFromString("animationDidStop:finished:")
        guard !isInstalled, NSClassFromString("XCTAnimationsIdleNotifier") != nil, let state = NSClassFromString("UIViewAnimationState"),
              let startMethod = class_getInstanceMethod(state, start), let stopMethod = class_getInstanceMethod(state, stop) else { return }
        isInstalled = true

        // iOS ruft die Methoden auch ohne Animation auf, der Parameter muss deshalb optional sein.
        typealias Start = @convention(c) (AnyObject, Selector, CAAnimation?) -> Void
        let originalStart = unsafeBitCast(method_getImplementation(startMethod), to: Start.self)
        let onStart: @convention(block) (AnyObject, CAAnimation?) -> Void = { state, animation in
            let isNew = MainActor.assumeIsolated { animation.map { running.insert(ObjectIdentifier($0)).inserted } ?? true }
            if isNew { originalStart(state, start, animation) }
        }
        method_setImplementation(startMethod, imp_implementationWithBlock(onStart))

        typealias Stop = @convention(c) (AnyObject, Selector, CAAnimation?, Bool) -> Void
        let originalStop = unsafeBitCast(method_getImplementation(stopMethod), to: Stop.self)
        let onStop: @convention(block) (AnyObject, CAAnimation?, Bool) -> Void = { state, animation, isFinished in
            MainActor.assumeIsolated { if let animation { running.remove(ObjectIdentifier(animation)) } }
            originalStop(state, stop, animation, isFinished)
        }
        method_setImplementation(stopMethod, imp_implementationWithBlock(onStop))
    }
}
#endif
