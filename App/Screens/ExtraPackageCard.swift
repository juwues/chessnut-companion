import PlaySession
import SwiftUI

/// Was im Zusatzpaket steckt und wie man es freischaltet. Aufgebaut wie eine Karte der Einführung.
struct ExtraPackageCard: View {
    let package: ExtraPackage
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isRestoring = false

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        VStack(spacing: 0) {
            PicturePage(title: "Mehr Tipps, neue Brettdesigns", text: package.offer == .tester ? "Das Zusatzpaket für deine Partien." : "Einmal zahlen, kein Abo.",
                        pictureHeight: isLarge ? 140 : 208) {
                UnlockedPicture(isSmall: isLarge)
            } content: {
                FeatureRow("Frag Jess, so viel du magst", "Geh jedem Hinweis auf den Grund, bis dir der Zug klar ist.", symbol: "text.bubble")
                FeatureRow("Weitere Brettdesigns", "Nussbaum, Schiefer und Mooreiche für das Brett auf dem Bildschirm.") { FieldMark(Image(.screenBoard)) }
                FeatureRow("Danke an den Entwickler", "Du hilfst mit, dass die App weiter wächst.", symbol: "heart")
            }
            VStack(spacing: 4) {
                if package.isUnlocked { thanks } else { unlocking }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background { FooterGround() }
        }
        .overlay(alignment: .topTrailing) { PictureCloseButton(action: close) }
        .task { await package.open() }
        .task(id: package.isUnlocked) {
            guard package.isUnlocked else { return }
            AccessibilityNotification.Announcement(Self.thanks).post()
            // Lange genug, um es zu lesen. Danach geht es dort weiter, wo das Schloss stand.
            if (try? await Task.sleep(for: .seconds(1.6))) != nil { close() }
        }
        .onChange(of: note) { _, note in if let note { AccessibilityNotification.Announcement(note).post() } }
        .sensoryFeedback(.success, trigger: package.isUnlocked) { _, isUnlocked in isUnlocked }
    }

    private func close() { model.packageOccasion = nil }

    // MARK: - Freischalten

    private static let thanks = "Danke! Das Zusatzpaket ist freigeschaltet."

    private var thanks: some View {
        Label(Self.thanks, systemImage: "checkmark")
            .font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 56)
    }

    @ViewBuilder private var unlocking: some View {
        if let note { Text(note).font(.subheadline).foregroundStyle(Color.inkMuted).multilineTextAlignment(.center).padding(.bottom, 8) }
        Button(title) { Task { await isUnreachable ? package.loadPrice() : package.unlock() } }
            .buttonStyle(.primary)
            .waiting(package.isWorking && !isRestoring || package.offer == .purchase && package.price == .loading)
            .disabled(package.isWorking || package.isAwaitingApproval)
        if package.offer == .purchase {
            Button("Kauf wiederherstellen") {
                isRestoring = true
                Task {
                    await package.restore()
                    isRestoring = false
                }
            }
            .buttonStyle(.quiet)
            .waiting(isRestoring)
            .disabled(package.isWorking)
        }
    }

    private var isUnreachable: Bool { package.offer == .purchase && package.price == .unreachable }

    private var title: String {
        if package.offer == .tester { return "Als Tester kostenlos freischalten" }
        return switch package.price {
        case .loading: "Preis wird geladen"
        case .unreachable: "Noch einmal"
        case .known(let price): "Freischalten für \(price)"
        }
    }

    private var note: String? {
        if package.isAwaitingApproval { return "Wartet auf Freigabe. Danach schaltet sich das Paket von selbst frei." }
        return switch package.problem {
        case .purchaseFailed: "Der Kauf hat nicht geklappt. Versuch es noch einmal."
        case .restoreFailed: "Das Wiederherstellen hat nicht geklappt. Versuch es später noch einmal."
        case .nothingToRestore: "Mit deinem Apple Account wurde das Paket noch nicht gekauft."
        case nil: isUnreachable ? "Der App Store antwortet gerade nicht." : nil
        }
    }
}

/// So sieht es nach dem Freischalten aus: Alle Fragen sind offen, nirgends ein Schloss.
private struct UnlockedPicture: View {
    /// Bei sehr großer Schrift bleibt dem Bild weniger Höhe.
    var isSmall: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            CoachFigure(size: isSmall ? 72 : 104, mood: .pleased)
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(isSmall ? ["Was wäre besser?"] : ["Was wäre besser?", "Wenn er zurückschlägt?", "Und wie geht es weiter?"], id: \.self) { question in
                    Text(question)
                        .font(.subheadline)
                        .foregroundStyle(Color.action)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Color.action.opacity(0.14), in: .rect(cornerRadius: 18, style: .continuous))
                        .background(Color.ground, in: .rect(cornerRadius: 18, style: .continuous))
                }
            }
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 18)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .environment(\.colorScheme, .dark)
    }
}
