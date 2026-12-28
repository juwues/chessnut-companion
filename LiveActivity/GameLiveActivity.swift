import ActivityKit
import ChessDomain
import SwiftUI
import WidgetKit

@main
struct CompanionWidgets: WidgetBundle {
    var body: some Widget { GameLiveActivity() }
}

struct GameLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GameActivity.self) { context in
            LiveGameView(game: context.state, isTimeUp: context.isTimeUp)
                .activityBackgroundTint(Color.ground)
                .activitySystemActionForegroundColor(Color.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            if let piece = context.state.piece, !context.isTimeUp { PieceTile(piece: piece, size: 40) }
                            LiveGameText(game: context.state, isTimeUp: context.isTimeUp)
                        }
                        HStack(spacing: 8) {
                            ForEach(context.state.players, id: \.side) { LiveClock(player: $0, isTimeUp: context.isTimeUp) }
                        }
                    }
                    // Die Insel ist immer schwarz, auch wenn das Gerät hell eingestellt ist.
                    .foregroundStyle(Color.ink)
                    .environment(\.colorScheme, .dark)
                }
            } compactLeading: {
                PieceTile(piece: context.state.piece ?? Piece(context.state.running?.side ?? .white, .king), size: 24)
            } compactTrailing: {
                if let player = context.state.running ?? context.state.players.first {
                    HStack(spacing: 4) {
                        SideDot(side: player.side)
                        LiveTime(time: player.time).font(.subheadline.weight(.semibold))
                    }
                }
            } minimal: {
                PieceTile(piece: context.state.piece ?? Piece(context.state.running?.side ?? .white, .king), size: 22)
            }
        }
    }
}

private extension ActivityViewContext<GameActivity> {
    var isTimeUp: Bool { isStale && state.timeIsUp != nil }
}
