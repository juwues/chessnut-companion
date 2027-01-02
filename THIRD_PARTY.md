# Fremde Bestandteile

| Bestandteil | Lizenz | Verwendung |
| --- | --- | --- |
| [Stockfish](https://github.com/official-stockfish/Stockfish) über [StockfishEmbedded](https://github.com/Trickfest/StockfishEmbedded) | GPL-3.0 | Gegner und Analyse |
| [Maia-3](https://github.com/CSSLab/maia3), ONNX-Export [bqrio/maia3-onnx](https://huggingface.co/bqrio/maia3-onnx) | AGPL-3.0 | menschlicher Gegner |
| [MaiaEmbedded](https://github.com/Trickfest/MaiaEmbedded) | AGPL-3.0 | Vorlage für die Kodierung der Maia-Eingaben |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) | MIT | Inferenz; Bibliotheken über [ONNXRuntimeAppleArtifacts](https://github.com/Trickfest/ONNXRuntimeAppleArtifacts), Anbindung in `Packages/EngineAdapters/ThirdParty` |
| [ChessKit](https://github.com/chesskit-app/chesskit-swift) | MIT | Schachregeln |
| [swift-crypto](https://github.com/apple/swift-crypto) | Apache-2.0 | nur für Tests unter Linux |
| [EasyLinkSwiftSDK](https://github.com/NSStudent/EasyLinkSwiftSDK), [rustylink-chess](https://crates.io/crates/rustylink-chess) | MIT | Vorlage für das Brettprotokoll |
| [BoardKit](https://github.com/fianchettochess/BoardKit) (MIT), [MoveAPiece](https://github.com/egdels/moveapiece) (GPL-3.0) | siehe links | Pakete von Chessnut Move und Air zum Gegenprüfen der Tests, kein Code übernommen |
| [EasyLinkSDK](https://github.com/chessnutech/EasyLinkSDK) (MIT), [chessnut-rust](https://crates.io/crates/chessnut-rust) (GPL-3.0) | siehe links | Vorlage für das Auslesen des Partiespeichers |
| [Impeccable](https://github.com/pbakaus/impeccable) 4.13.20 | Apache-2.0 | Werkzeug für Agents in `.claude/`, nicht Teil der App; ohne die Teile, die nur für Webseiten gedacht sind |
| [Eröffnungsnamen von Lichess](https://github.com/lichess-org/chess-openings) | CC0-1.0 | Stellungen und Namen der Eröffnungen, deutsche Namen von uns |
| [FluidR3 GM](https://packages.debian.org/source/stable/fluid-soundfont) von Frank Wen | MIT | Instrumente der Melodien in `App/Sounds`, gespielt mit `scripts/sounds.py`; die Noten und die Figur auf Holz sind von uns |
| Bluetooth-Zeichen aus [Simple Icons](https://github.com/simple-icons/simple-icons) | CC0-1.0 | zeigt beim Verbinden des Bretts, worüber gesucht wird, siehe Marken |
| Schrift [Bodoni Moda](https://fonts.google.com/specimen/Bodoni+Moda) vom Bodoni Moda Project | OFL-1.1 | nur für den Namen der App, unverändert in `App/Fonts` |
| Figuren „cburnett“ von Colin M. L. Burnett | GPL-2.0+ | Darstellung |

## Marken

Die Logos von Lichess und Chess.com in `App/Assets.xcassets/Symbols` (`lichess`, `chess-com`, auch als Umriss in `scripts/platform-symbols.py`) sind Marken der Plattformen. Sie fallen **nicht** unter die GPL-3.0 dieser App: Wer den Code weiterverwendet, bekommt daran keine Rechte. Die App zeigt sie einfarbig und nur dort, wo die Plattform selbst gemeint ist, und sagt daneben, dass sie zu keiner von beiden gehört. Die Umrisse stammen aus [Simple Icons](https://github.com/simple-icons/simple-icons) (Dateien unter CC0-1.0, die Marken ausgenommen).

- Lichess erlaubt sein Logo, um auf lichess.org zu verweisen ([COPYING.md](https://github.com/lichess-org/lila/blob/master/COPYING.md): „Only use to refer to lichess.org“).
- Chess.com verlangt, dass nichts nach Partnerschaft oder Empfehlung aussieht ([Hinweise zur PubAPI](https://support.chess.com/en/articles/9650547-what-is-the-pubapi-and-how-do-i-use-it)).

## Lizenz der App

Der eigene Code steht unter GPL-3.0. In Verbindung mit Maia-3 gelten für die App als Ganzes zusätzlich die Bedingungen der AGPL-3.0 (Abschnitt 13 beider Lizenzen).

Das Bluetooth-Zeichen in `App/Assets.xcassets/BluetoothSign.imageset` ist eine Marke der Bluetooth SIG, Inc. und fällt ebenso wenig unter die GPL-3.0.
