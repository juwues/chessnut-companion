import EngineKit
import Foundation
import OnnxRuntimeBindings

/// Ein geladenes Maia-3-Modell. Der Actor hält die Inferenz vom Main Actor fern.
public actor OnnxMaiaInference: MaiaInference {
    private let environment: ORTEnv
    private let session: ORTSession

    public init(modelURL: URL) throws {
        do {
            environment = try ORTEnv(loggingLevel: .warning)
            let options = try ORTSessionOptions()
            try options.setIntraOpNumThreads(2)
            try options.setGraphOptimizationLevel(.basic)
            session = try ORTSession(env: environment, modelPath: modelURL.path, sessionOptions: options)
        } catch {
            throw EngineError.notAvailable(error.localizedDescription)
        }
    }

    public func run(tokens: [Float], eloSelf: Float, eloOpponent: Float) async throws -> MaiaOutput {
        try Task.checkCancellation()
        guard tokens.count == 64 * MaiaEncoding.channels else { throw EngineError.failed("Falsche Eingabegröße") }
        do {
            return try autoreleasepool {
                let outputs = try session.run(
                    withInputs: [
                        "tokens": tensor(tokens, shape: [1, 64, 12]),
                        "elo_self": tensor([eloSelf], shape: [1]),
                        "elo_oppo": tensor([eloOpponent], shape: [1]),
                    ],
                    outputNames: ["logits_move", "logits_value"],
                    runOptions: nil
                )
                return MaiaOutput(
                    policy: try floats(outputs["logits_move"], count: MaiaEncoding.moveCount),
                    value: try floats(outputs["logits_value"], count: 3)
                )
            }
        } catch let error as EngineError {
            throw error
        } catch {
            throw EngineError.failed(error.localizedDescription)
        }
    }

    private func tensor(_ values: [Float], shape: [NSNumber]) throws -> ORTValue {
        let data = values.withUnsafeBytes { NSMutableData(data: Data($0)) }
        return try ORTValue(tensorData: data, elementType: .float, shape: shape)
    }

    private func floats(_ value: ORTValue?, count: Int) throws -> [Float] {
        guard let value else { throw EngineError.failed("Ausgabe fehlt") }
        let data = try value.tensorData() as Data
        guard data.count == count * MemoryLayout<Float>.size else { throw EngineError.failed("Unerwartete Ausgabegröße") }
        // Der Puffer gehört ORT, Ausrichtung ist nicht zugesichert.
        return data.withUnsafeBytes { bytes in
            (0..<count).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) }
        }
    }
}
