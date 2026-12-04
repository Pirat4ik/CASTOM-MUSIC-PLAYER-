import WidgetKit
import SwiftUI
import ActivityKit

@main
struct ZHMusicLiveWidgetBundle: WidgetBundle {
    var body: some Widget {
        ZHMusicLyricsLiveActivity()
    }
}

struct ZHMusicLyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            // Lock Screen Live Activity Banner
            VStack(alignment: .leading, spacing: 8) {
                if !context.state.prevLine.isEmpty {
                    Text(context.state.prevLine)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Color.white.opacity(0.42))
                        .lineLimit(2)
                }

                Text(context.state.activeLine)
                    .font(.system(size: 21, weight: .heavy))
                    .foregroundColor(.white)
                    .lineLimit(3)

                if !context.state.nextLine.isEmpty {
                    Text(context.state.nextLine)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Color.white.opacity(0.42))
                        .lineLimit(2)
                }

                HStack {
                    Text("\(context.attributes.trackTitle) · \(context.attributes.artistName)")
                        .font(.caption2)
                        .foregroundColor(Color.white.opacity(0.5))
                        .lineLimit(1)
                    Spacer()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .activityBackgroundTint(Color.black)
            .activitySystemActionForegroundColor(Color.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.activeLine)
                        .font(.headline.bold())
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                }
            } compactLeading: {
                Image(systemName: "music.note")
                    .foregroundColor(Color(red: 0.11, green: 0.73, blue: 0.33))
            } compactTrailing: {
                Text(context.state.activeLine)
                    .font(.caption2)
                    .lineLimit(1)
            } minimal: {
                Image(systemName: "waveform")
                    .foregroundColor(Color(red: 0.11, green: 0.73, blue: 0.33))
            }
        }
    }
}
