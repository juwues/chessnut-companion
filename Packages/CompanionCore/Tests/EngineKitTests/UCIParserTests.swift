import ChessDomain
@testable import EngineKit
import Testing

@Suite struct UCIParserTests {
    @Test func infoLine() {
        let line = "info depth 12 seldepth 20 multipv 2 score cp -35 nodes 100 nps 5 pv e7e5 g1f3"
        #expect(UCIParser.parse(line) == .info(UCIInfo(depth: 12, multiPV: 2, score: .centipawns(-35), pv: ["e7e5", "g1f3"])))
    }

    @Test func mateAndDefaultMultiPV() {
        #expect(UCIParser.parse("info depth 3 score mate -2 pv a1a2") ==
            .info(UCIInfo(depth: 3, multiPV: 1, score: .mate(-2), pv: ["a1a2"])))
    }

    @Test func boundsAndNoiseIgnored() {
        #expect(UCIParser.parse("info depth 9 score cp 10 lowerbound pv e2e4") == nil)
        #expect(UCIParser.parse("info depth 9 score cp 10 upperbound pv e2e4") == nil)
        #expect(UCIParser.parse("info depth 9 currmove e2e4 currmovenumber 1") == nil)
        #expect(UCIParser.parse("info string NNUE evaluation using x") == nil)
        #expect(UCIParser.parse("") == nil)
    }

    @Test func control() {
        #expect(UCIParser.parse("uciok") == .uciOK)
        #expect(UCIParser.parse("readyok") == .readyOK)
        #expect(UCIParser.parse("bestmove e7e8q ponder a2a3") == .bestMove(ChessMove(uci: "e7e8q")))
        #expect(UCIParser.parse("bestmove (none)") == .bestMove(nil))
        #expect(UCIParser.parse("info string StockfishEmbedded error: no net") == .engineError("no net"))
    }
}
