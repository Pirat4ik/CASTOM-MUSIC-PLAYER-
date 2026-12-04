import Foundation

final class SupabaseService {
    static let shared = SupabaseService()

    private let baseURL = "https://jatejgmtrvefipkgurxw.supabase.co"
    private let apiKey = "sb_publishable_aE2WpvGdw7lkFEzT5a3RFw_MCZaOP4D"

    func fetchTracks() async throws -> [Track] {
        guard let url = URL(string: "\(baseURL)/rest/v1/zhmusic_tracks?select=*&order=created_at.desc") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let (data, _) = try await URLSession.shared.data(for: req)
        let decoder = JSONDecoder()
        return (try? decoder.decode([Track].self, from: data)) ?? []
    }

    func resolveAudioURL(for track: Track) -> URL? {
        if let local = track.localFileName {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let fileURL = docs.appendingPathComponent(local)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                return fileURL
            }
        }
        guard let raw = track.audioUrl, !raw.isEmpty else { return nil }
        if raw.hasPrefix("http") { return URL(string: raw) }
        return URL(string: "\(baseURL)/storage/v1/object/public/zhmusic/\(raw)")
    }

    func resolveCoverURL(for track: Track) -> URL? {
        guard let raw = track.coverUrl, !raw.isEmpty else { return nil }
        if raw.hasPrefix("http") { return URL(string: raw) }
        return URL(string: "\(baseURL)/storage/v1/object/public/zhmusic/\(raw)")
    }
}
