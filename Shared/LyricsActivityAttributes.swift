import Foundation
import ActivityKit

struct LyricsActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var prevLine: String
        var activeLine: String
        var nextLine: String
        var progress: Double
        var isPlaying: Bool
    }

    var trackTitle: String
    var artistName: String
}
