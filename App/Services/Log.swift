import os

/// Protokoll für Fehler, von denen auf dem Bildschirm nichts oder nur die Folge zu sehen ist.
/// Auf dem Mac in der Konsole zu lesen, mit dem Filter `io.github.juwues.chessnutcompanion`.
enum Log {
    private static let logger = Logger(subsystem: "io.github.juwues.chessnutcompanion", category: "App")

    static func failure(_ what: String, _ error: any Error) {
        logger.error("\(what, privacy: .public): \(String(describing: error), privacy: .public)")
    }

    /// Wie `try?`, aber der Fehler bleibt nachvollziehbar.
    @discardableResult
    static func attempt<T>(_ what: String, _ work: () throws -> T) -> T? {
        do { return try work() } catch {
            failure(what, error)
            return nil
        }
    }
}
