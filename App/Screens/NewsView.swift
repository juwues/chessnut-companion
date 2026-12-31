import ChessDomain
import PlaySession
import SwiftUI

/// Was jede Version Neues brachte, die neueste oben. Die Texte stehen in `Release.all`.
struct NewsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let releases = Release.all.filter { release in Bundle.main.version.map { release.version <= $0 } ?? false }
        SettingsPage(title: "Neuerungen", titleSize: .large) {
            ForEach(releases) { release in
                Section { rows(release, isLatest: release.id == releases.first?.id) } header: { SettingsHeader("Version \(release.version)") }
            }
        }
        .task { await model.openedNews() }
    }

    @ViewBuilder private func rows(_ release: Release, isLatest: Bool) -> some View {
        if isLatest, let main = release.highlights.first { MainNews(highlight: main) }
        ForEach(isLatest ? Array(release.highlights.dropFirst()) : release.highlights, id: \.self) { highlight in
            VStack(alignment: .leading, spacing: 8) {
                FeatureRow(highlight.title, highlight.text) { highlight.feature.mark }
                // Unter dem Text der Zeile.
                NewsAction(feature: highlight.feature).padding(.leading, typeSize.isAccessibilitySize ? 0 : 56)
            }
            .padding(.vertical, 4)
        }
        if !release.others.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if !release.highlights.isEmpty { Text("Außerdem").fontWeight(.semibold) }
                ForEach(release.others, id: \.self) { Text($0).foregroundStyle(Color.inkMuted) }
            }
            .font(.subheadline)
            .padding(.vertical, 4)
        }
    }
}

/// Die wichtigste Neuerung mit Bild.
private struct MainNews: View {
    var highlight: Release.Highlight
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if highlight.feature == .film, let game = model.latestFilm {
                // Das Dreieck lädt zum Antippen ein, dann muss es auch etwas tun. Für VoiceOver genügt der Knopf darunter.
                Button { model.path.append(.review(game.id)) } label: { picture.overlay { PlayMark() } }.buttonStyle(PressStyle()).accessibilityHidden(true)
            } else {
                picture.accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(highlight.title).font(.headline)
                Text(highlight.text).font(.subheadline).foregroundStyle(Color.inkMuted)
                NewsAction(feature: highlight.feature).padding(.top, 4)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
        }
        .listRowInsets(EdgeInsets())
    }

    private var picture: some View {
        highlight.feature.picture
            .frame(height: 208)
            .frame(maxWidth: .infinity)
            .background { PictureGround() }
            .clipped()
            .contentShape(Rectangle())
    }
}

/// Wie auf dem Film selbst, damit man das Brett dahinter nicht für ein gewöhnliches hält.
private struct PlayMark: View {
    var body: some View {
        Image(systemName: "play.fill").font(.title2).foregroundStyle(.white).padding(16).background(.black.opacity(0.45), in: .circle)
    }
}

extension AppModel {
    /// Neueste Partie, aus der es einen Film gibt.
    fileprivate var latestFilm: GameRecord? { games.first { $0.isFinished && !$0.moves.isEmpty } }
}

/// Führt direkt zur Neuerung, wo es einen Ort dafür gibt.
private struct NewsAction: View {
    var feature: Release.Feature
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch feature {
            case .film:
                if let game = model.latestFilm {
                    Button("Letzte Partie ansehen") { model.path.append(.review(game.id)) }
                }
            case .announcements:
                Button("Ansagen einstellen") {
                    // Von dort gekommen, geht es zurück statt noch einmal hinein.
                    if model.path.dropLast().last == .settings { model.path.removeLast() } else { model.path.append(.settings) }
                }
            case .boardIn3D: EmptyView()
            }
        }
        .buttonStyle(.compact)
    }
}

extension Release.Feature {
    /// Vorn in der Zeile auf der Seite und, wo es kein kleines Bild gibt, auch auf der Startseite.
    fileprivate var mark: FieldMark {
        switch self {
        case .film: FieldMark(Image(systemName: "film"))
        case .boardIn3D: FieldMark(Image(.physicalBoard), size: 27)
        case .announcements: FieldMark(Image(systemName: "speaker.wave.2.fill"))
        }
    }

    @ViewBuilder fileprivate var picture: some View {
        switch self {
        case .film: FilmPicture()
        // Bisher war keine davon die wichtigste.
        case .boardIn3D, .announcements: TableBoard(placement: .start).padding(8)
        }
    }
}

/// Das Schlussbild eines Films: ein Matt auf dem Brett in 3D.
private struct FilmPicture: View {
    private static let placement = Placement(fen: "1n1Rkb1r/p4ppp/4q3/4p1B1/4P3/8/PPP2PPP/2K5") ?? .start

    var body: some View { TableBoard(placement: Self.placement, lastMove: ChessMove(uci: "d1d8")).padding(8) }
}

/// Meldet auf der Startseite, was nach einem Update neu ist: Antippen führt zur Seite, das Kreuz räumt sie weg.
struct NewsRow: View {
    var release: Release
    @Binding var notice: Notice?

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isOnScreen = false

    var body: some View {
        HStack(spacing: 0) {
            Button { model.path.append(.news) } label: {
                HStack(spacing: 12) {
                    // Bei sehr großer Schrift zählt die Breite für die Wörter.
                    if !typeSize.isAccessibilitySize { release.highlights.first?.feature.mark }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Neu: \(release.teaser ?? "")").font(.headline)
                        if let further = release.furtherNews { Text(further).font(.subheadline).foregroundStyle(Color.inkMuted) }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, typeSize.isAccessibilitySize ? 16 : 12)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.inkMuted)
                    .frame(width: 48).frame(minHeight: 48, maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Neuerungen ausblenden")
        }
        .fixedSize(horizontal: false, vertical: true)
        .panel()
        .transition(.opacity)
        // Als gesehen zählt sie nur, wenn sie nicht unter dem Rand, hinter einer Partie oder im Hintergrund steht.
        .onScrollVisibilityChange(threshold: 0.8) { isOnScreen = $0 }
        .onChange(of: isOnScreen && model.path.isEmpty && model.isInForeground, initial: true) { _, isSeen in
            if isSeen { model.sawNews() }
        }
    }

    private func dismiss() {
        let isFirst = withAnimation(.page) { model.dismissNews() }
        if isFirst { notice = Notice(text: "Ausgeblendet", detail: "Du findest es unter Einstellungen, Neuerungen.", symbol: "newspaper") }
    }
}
