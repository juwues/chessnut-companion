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
| [EasyLinkSDK](https://github.com/chessnutech/EasyLinkSDK) (MIT), [chessnut-rust](https://crates.io/crates/chessnut-rust) (GPL-3.0) | siehe links | Vorlage für das Auslesen des Partiespeichers |
| [Impeccable](https://github.com/pbakaus/impeccable) 4.13.20 | Apache-2.0 | Werkzeug für Agents in `.claude/`, nicht Teil der App; ohne die Teile, die nur für Webseiten gedacht sind |
| [Eröffnungsnamen von Lichess](https://github.com/lichess-org/chess-openings) | CC0-1.0 | Stellungen und Namen der Eröffnungen, deutsche Namen von uns |
| [FluidR3 GM](https://packages.debian.org/source/stable/fluid-soundfont) von Frank Wen | MIT | Instrumente der Melodien in `App/Sounds`, gespielt mit `scripts/sounds.py`; die Noten und die Figur auf Holz sind von uns |
| Bluetooth-Zeichen aus [Simple Icons](https://github.com/simple-icons/simple-icons) | CC0-1.0 | zeigt beim Verbinden des Bretts, worüber gesucht wird; das Zeichen selbst ist eine Marke der Bluetooth SIG |
| Figuren „cburnett“ von Colin M. L. Burnett | GPL-2.0+ | Darstellung |

Der eigene Code steht unter GPL-3.0. In Verbindung mit Maia-3 gelten für die App als Ganzes zusätzlich die Bedingungen der AGPL-3.0 (Abschnitt 13 beider Lizenzen).
