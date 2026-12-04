import Foundation

struct LyricLine: Identifiable, Hashable {
    let id = UUID()
    let time: Double
    let text: String
}

struct Track: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var artist: String
    var audioUrl: String?
    var coverUrl: String?
    var lyrics: String?
    var duration: Double?
    var localFileName: String?

    enum CodingKeys: String, CodingKey {
        case id, title, artist, lyrics, duration
        case audioUrl = "audio_url"
        case coverUrl = "cover_url"
    }

    var parsedLyrics: [LyricLine] {
        LyricsParser.parse(raw: lyrics ?? "", duration: duration ?? 180)
    }

    var hasLyrics: Bool {
        !(lyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum LyricsParser {
    static func parse(raw: String, duration: Double) -> [LyricLine] {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return [] }

        let pattern = #"^\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)$"#
        let regex = try? NSRegularExpression(pattern: pattern)
        var timed: [LyricLine] = []
        var untimed: [String] = []

        for line in lines {
            if let regex,
               let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let minRange = Range(match.range(at: 1), in: line),
               let secRange = Range(match.range(at: 2), in: line),
               let txtRange = Range(match.range(at: 4), in: line) {
                let min = Double(line[minRange]) ?? 0
                let sec = Double(line[secRange]) ?? 0
                var ms: Double = 0
                if let msRange = Range(match.range(at: 3), in: line) {
                    let msStr = String(line[msRange]).padding(toLength: 3, withPad: "0", startingAt: 0)
                    ms = (Double(msStr) ?? 0) / 1000.0
                }
                let text = String(line[txtRange])
                timed.append(LyricLine(time: min * 60 + sec + ms, text: text.isEmpty ? "♪" : text))
            } else {
                untimed.append(line)
            }
        }

        if !timed.isEmpty {
            return timed.sorted { $0.time < $1.time }
        }

        let total = max(duration, Double(untimed.count) * 3.0)
        let step = total / Double(max(1, untimed.count))
        return untimed.enumerated().map { idx, txt in
            LyricLine(time: Double(idx) * step, text: txt)
        }
    }
}
