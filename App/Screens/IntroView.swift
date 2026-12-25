import ChessDomain
import EngineKit
import PlaySession
import SwiftUI

/// Kurze Einführung beim ersten Start. Alles darin steht später auch in den Einstellungen.
struct IntroView: View {
    private enum Step: Int, CaseIterable { case welcome, board, opponent, coach }

    @Environment(AppModel.self) private var model
    @State private var step = Step.welcome

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 16)
            TabView(selection: $step) {
                page(.welcome) { WelcomePage() }
                page(.board) { BoardPage() }
                page(.opponent) { OpponentPage() }
                page(.coach) { CoachPage() }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // Längere Seiten laufen über den Knöpfen aus, statt mitten in der Zeile abzureißen.
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.ground.opacity(0), .ground], startPoint: .top, endPoint: .bottom)
                    .frame(height: 24)
                    .allowsHitTesting(false)
            }
            footer.padding(16)
        }
        .background(Color.ground.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .interactiveDismissDisabled()
    }

    private func page(_ step: Step, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24, content: content)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(16)
                .padding(.bottom, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .tag(step)
    }

    private var header: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item == step ? Color.active : Color.inkMuted.opacity(0.4))
                        .frame(width: item == step ? 20 : 8, height: 8)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Schritt \(step.rawValue + 1) von \(Step.allCases.count)")
            Spacer()
            if step != .coach {
                Button("Überspringen") { model.finishIntro(startingGame: false) }.buttonStyle(.quiet)
            }
        }
        .frame(minHeight: 44)
        .animation(.snappy(duration: 0.25), value: step)
    }

    @ViewBuilder private var footer: some View {
        if let next = Step(rawValue: step.rawValue + 1) {
            MainBar(title: "Weiter", symbol: "arrow.right") { withAnimation { step = next } }
        } else {
            VStack(spacing: 4) {
                MainBar(piece: Piece(.white, .knight), title: "Erste Partie spielen", subtitle: "Gegen \(model.settings.opponent.displayName)") {
                    model.finishIntro(startingGame: true)
                }
                Button("Erst einmal umsehen") { model.finishIntro(startingGame: false) }.buttonStyle(.quiet)
            }
        }
    }
}

private struct IntroTitle: View {
    var title: String
    var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Color.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct IntroPoint: View {
    var symbol: String
    var title: String
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2.weight(.medium)).foregroundStyle(Color.action).frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(Color.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Seiten

private struct WelcomePage: View {
    /// Gegnerzug, der am Brett noch auszuführen ist: genau das, was die App ausmacht.
    private static let game = try? ChessGame(moves: ["e2e4", "e7e5"].compactMap { ChessMove(uci: $0) })

    var body: some View {
        BoardView(placement: Self.game?.placement ?? .start, lit: Set(["e7", "e5"].compactMap { Square($0) }))
            .boardFrame()
            .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.68, 340) }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
        IntroTitle(title: "Spiel am echten Brett", text: "Dein elektronisches Schachbrett bekommt einen Gegner, der zu dir passt, und einen Coach, der mitdenkt.")
        VStack(alignment: .leading, spacing: 16) {
            IntroPoint(symbol: "lightbulb.led", title: "Das Brett zeigt den Zug", text: "Zwei Felder leuchten, und du ziehst für deinen Gegner.")
            IntroPoint(symbol: "person", title: "Gegner in deiner Stärke", text: "Sie spielen wie Menschen und machen auch Fehler.")
            IntroPoint(symbol: "text.bubble", title: "Verstehen, was passiert ist", text: "Tipps während der Partie, Auswertung danach.")
        }
    }
}

private struct BoardPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        IntroTitle(title: "Verbinde dein Brett", text: "Schalte es ein und leg es neben dein iPhone. Beim ersten Mal fragt iOS nach Bluetooth.")
        if case .disconnected = model.hub.state {
            ConnectBoardButton().buttonStyle(.secondary)
        } else {
            BoardStatusRow().padding(16).panel()
        }
        if model.hub.state.isConnected {
            BoardView(placement: model.hub.livePlacement ?? .start, lit: model.hub.litSquares)
                .boardFrame()
                .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.68, 340) }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Stellung auf deinem Brett")
            BoardTestButton().buttonStyle(.secondary)
        } else {
            Text("Kein Brett zur Hand? Du kannst jede Partie auch auf dem Bildschirm spielen.")
                .font(.subheadline).foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct OpponentPage: View {
    private static let levels: [(title: String, elo: Int)] = [("Ich lerne noch", 800), ("Ab und zu", 1200), ("Regelmäßig", 1600), ("Im Verein", 2000)]

    @Environment(AppModel.self) private var model

    var body: some View {
        IntroTitle(title: "Wie oft spielst du?", text: "Danach richtet sich dein erster Gegner. Vor jeder Partie kannst du ihn stärker oder schwächer stellen.")
        LazyVGrid(columns: [GridItem(spacing: 8), GridItem()], spacing: 8) {
            ForEach(Self.levels, id: \.elo) { level in
                ChoiceTile(isSelected: elo == level.elo) { model.settings.opponent = .maia(maiaModel, elo: level.elo) } content: {
                    VStack(spacing: 2) {
                        Text(level.title).font(.headline)
                        Text(verbatim: "Stärke \(level.elo)").font(.subheadline).monospacedDigit().foregroundStyle(Color.inkMuted)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 76)
                    .padding(.horizontal, 8)
                }
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Noch menschlichere Gegner").font(.headline)
            Text("Freiwillig. Der mitgelieferte Gegner reicht zum Loslegen.").font(.subheadline).foregroundStyle(Color.inkMuted)
            VStack(spacing: 12) {
                ModelRow(item: .medium, showsSize: true)
                Divider().overlay(Color.hairline)
                ModelRow(item: .large, showsSize: true)
            }
            .padding(16)
            .panel()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var elo: Int? { if case .maia(_, let elo) = model.settings.opponent { elo } else { nil } }
    private var maiaModel: MaiaModel { if case .maia(let model, _) = model.settings.opponent { model } else { .small } }
}

private struct CoachPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        CoachBubble(style: .large, mood: .pleased, title: "Ich bin dein Coach") {
            Text("Ich erkläre dir in normalen Sätzen, worauf es in deiner Stellung ankommt.").fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 16) {
            IntroPoint(symbol: "lightbulb", title: "Tipps in Stufen", text: "Erst eine Frage, dann eine Idee, und nur wenn du willst der Zug.")
            IntroPoint(symbol: "chart.xyaxis.line", title: "Auswertung nach der Partie", text: "Die wichtigsten Momente, am Brett gezeigt und erklärt.")
        }
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Live-Coach", isOn: $settings.liveCoach).font(.headline)
            Text("Meldet sich kurz, wenn ein Zug schwach war. Du kannst ihn dann zurücknehmen oder einfach weiterspielen.")
                .font(.subheadline).foregroundStyle(Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .panel()
        if !model.hasClaudeKey {
            Text("Das alles geht ohne Anmeldung. Mit einem eigenen Claude-Schlüssel beantwortet der Coach später auch deine Fragen.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .panel()
        }
    }
}
