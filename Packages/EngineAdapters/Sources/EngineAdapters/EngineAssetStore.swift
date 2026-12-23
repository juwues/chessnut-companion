import CryptoKit
import EngineKit
import Foundation

/// Findet Netz- und Modelldateien im App-Bundle oder in Application Support und lädt fehlende nach.
public struct EngineAssetStore: Sendable {
    public let directory: URL
    private let bundle: Bundle

    public init(directory: URL = URL.applicationSupportDirectory.appending(path: "Engines"), bundle: Bundle = .main) {
        self.directory = directory
        self.bundle = bundle
    }

    public func url(for asset: EngineAsset) -> URL? {
        let candidates = [
            bundle.url(forResource: asset.fileName, withExtension: nil),
            bundle.url(forResource: asset.fileName, withExtension: nil, subdirectory: "Engines"),
            directory.appending(path: asset.fileName),
        ]
        return candidates.compactMap { $0 }.first { url in
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return false }
            return asset.byteSize.map { $0 == size } ?? (size > 0)
        }
    }

    /// Liefert den Fortschritt 0...1. Die Datei erscheint erst nach bestandener Prüfung am Ziel.
    /// Wird der Strom nicht mehr gelesen (Task abgebrochen), endet der Download.
    public func download(_ asset: EngineAsset) -> AsyncThrowingStream<Double, any Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let delegate = DownloadDelegate(asset: asset, directory: directory, continuation: continuation)
            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            let task = session.downloadTask(with: asset.url)
            continuation.onTermination = { _ in
                task.cancel()
                session.finishTasksAndInvalidate()
            }
            task.resume()
        }
    }

    /// Löscht nur nachgeladene Dateien, nie die mitgelieferten.
    public func delete(_ asset: EngineAsset) throws {
        let url = directory.appending(path: asset.fileName)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    static func verify(_ url: URL, against asset: EngineAsset) throws {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, asset.byteSize.map({ $0 == size }) ?? true else {
            throw EngineError.failed("Falsche Dateigröße: \(asset.fileName)")
        }
        guard let expected = asset.sha256 else { return }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        var more = true
        while more {
            more = try autoreleasepool {
                guard let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
                hash.update(data: chunk)
                return true
            }
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == expected else { throw EngineError.failed("Prüfsumme stimmt nicht: \(asset.fileName)") }
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, Sendable {
    private let asset: EngineAsset
    private let directory: URL
    private let continuation: AsyncThrowingStream<Double, any Error>.Continuation

    init(asset: EngineAsset, directory: URL, continuation: AsyncThrowingStream<Double, any Error>.Continuation) {
        self.asset = asset
        self.directory = directory
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        let total = asset.byteSize.map(Int64.init) ?? totalBytesExpectedToWrite
        if total > 0 { continuation.yield(min(Double(totalBytesWritten) / Double(total), 1)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // `location` verschwindet nach der Rückkehr, also hier alles erledigen.
        do {
            if let response = downloadTask.response as? HTTPURLResponse, response.statusCode != 200 {
                throw EngineError.failed("Download fehlgeschlagen (HTTP \(response.statusCode))")
            }
            try install(location)
            continuation.yield(1)
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error { continuation.finish(throwing: error) }
        session.finishTasksAndInvalidate()
    }

    private func install(_ location: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var partial = directory.appending(path: asset.fileName + ".partial")
        try? files.removeItem(at: partial)
        try files.moveItem(at: location, to: partial)
        do {
            try EngineAssetStore.verify(partial, against: asset)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try partial.setResourceValues(values)
            // Umbenennen innerhalb eines Verzeichnisses ist atomar.
            let target = directory.appending(path: asset.fileName)
            if files.fileExists(atPath: target.path) {
                _ = try files.replaceItemAt(target, withItemAt: partial)
            } else {
                try files.moveItem(at: partial, to: target)
            }
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
    }
}
