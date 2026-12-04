import Foundation
import AVFoundation
import MediaPlayer
import ActivityKit
import UIKit

@MainActor
final class AudioPlayerManager: ObservableObject {
    static let shared = AudioPlayerManager()

    @Published var tracks: [Track] = []
    @Published var currentTrack: Track?
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 1
    @Published var crossfadeSec: Double = 4.0
    @Published var activeLyricIndex: Int = -1
    @Published var searchQuery: String = ""

    private var player: AVPlayer?
    private var fadingPlayer: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var lyricsActivity: Activity<LyricsActivityAttributes>?
    private var lastActivityLine: String = ""
    private var cachedCoverArtwork: MPMediaItemArtwork?
    private var externalPlaybackActive = false

    // The redesigned interface plays inside WKWebView. These callbacks let
    // the native lock-screen controls continue controlling that player.
    var externalCommandHandler: ((String, Double?) -> Void)?

    init() {
        setupAudioSession()
        setupRemoteCommands()
        loadLocalTracks()
        Task { await refreshCloudTracks() }
    }

    func updateExternalNowPlaying(
        id: String,
        title: String,
        artist: String,
        lyrics: String,
        activeLine: String? = nil,
        coverUrl: String,
        position: Double,
        duration: Double,
        isPlaying: Bool
    ) {
        externalPlaybackActive = true
        let changedTrack = currentTrack?.id != id
        let safeDuration = duration > 0 ? duration : (currentTrack?.duration ?? 180)
        currentTrack = Track(
            id: id,
            title: title,
            artist: artist,
            audioUrl: nil,
            coverUrl: coverUrl.isEmpty ? nil : coverUrl,
            lyrics: lyrics.isEmpty ? nil : lyrics,
            duration: safeDuration,
            localFileName: nil
        )
        currentTime = max(0, position)
        self.duration = safeDuration
        self.isPlaying = isPlaying

        let items = currentTrack?.parsedLyrics ?? []
        activeLyricIndex = items.lastIndex(where: { $0.time <= currentTime }) ?? -1
        if changedTrack {
            cachedCoverArtwork = nil
            if let track = currentTrack { loadCoverArtwork(for: track) }
        }
        updateNowPlayingInfo()
        if let track = currentTrack {
            startOrUpdateLiveActivity(for: track, pos: currentTime, activeLineOverride: activeLine)
        }
    }

    func updateExternalPlayback(isPlaying: Bool) {
        externalPlaybackActive = true
        self.isPlaying = isPlaying
        updateNowPlayingInfo()
        if let track = currentTrack {
            startOrUpdateLiveActivity(for: track, pos: currentTime)
        }
    }

    var filteredTracks: [Track] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q)
        }
    }

    private func setupAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {}
    }

    private func setupRemoteCommands() {
        let cmd = MPRemoteCommandCenter.shared()
        cmd.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.externalPlaybackActive {
                    self.externalCommandHandler?("play", nil)
                } else {
                    self.resume()
                }
            }
            return .success
        }
        cmd.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.externalPlaybackActive {
                    self.externalCommandHandler?("pause", nil)
                } else {
                    self.pause()
                }
            }
            return .success
        }
        cmd.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.externalPlaybackActive {
                    self.externalCommandHandler?("next", nil)
                } else {
                    self.playNext()
                }
            }
            return .success
        }
        cmd.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.externalPlaybackActive {
                    self.externalCommandHandler?("previous", nil)
                } else {
                    self.playPrevious()
                }
            }
            return .success
        }
        cmd.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let e = event as? MPChangePlaybackPositionCommandEvent {
                Task { @MainActor in
                    guard let self else { return }
                    if self.externalPlaybackActive {
                        self.externalCommandHandler?("seek", e.positionTime)
                    } else {
                        self.seek(to: e.positionTime)
                    }
                }
                return .success
            }
            return .commandFailed
        }
    }

    func refreshCloudTracks() async {
        do {
            let cloud = try await SupabaseService.shared.fetchTracks()
            let locals = tracks.filter { $0.localFileName != nil }
            let merged = locals + cloud.filter { c in !locals.contains(where: { $0.id == c.id }) }
            self.tracks = merged
        } catch {}
    }

    func importLocalAudio(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let fileName = "\(UUID().uuidString)_\(url.lastPathComponent)"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dest = docs.appendingPathComponent(fileName)
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: url, to: dest)
            let rawName = url.deletingPathExtension().lastPathComponent
            let parts = rawName.components(separatedBy: " - ")
            let artist = parts.count > 1 ? parts[0].trimmingCharacters(in: .whitespaces) : "Локальный файл"
            let title = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : rawName
            let newTrack = Track(
                id: UUID().uuidString,
                title: title,
                artist: artist,
                audioUrl: nil,
                coverUrl: nil,
                lyrics: nil,
                duration: 180,
                localFileName: fileName
            )
            tracks.insert(newTrack, at: 0)
            saveLocalTracks()
        } catch {}
    }

    private var localStoreURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("zhmusic_local_tracks.json")
    }

    private func saveLocalTracks() {
        let locals = tracks.filter { $0.localFileName != nil }
        if let data = try? JSONEncoder().encode(locals) {
            try? data.write(to: localStoreURL)
        }
    }

    private func loadLocalTracks() {
        guard let data = try? Data(contentsOf: localStoreURL),
              let locals = try? JSONDecoder().decode([Track].self, from: data) else { return }
        self.tracks = locals
    }

    func play(track: Track) {
        guard let url = SupabaseService.shared.resolveAudioURL(for: track) else { return }

        if let prev = player {
            if crossfadeSec > 0.3 && isPlaying {
                fadingPlayer?.pause()
                fadingPlayer = prev
                fadeOutAndStop(prev, duration: crossfadeSec)
            } else {
                prev.pause()
            }
        }
        cleanupObservers()

        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer
        self.currentTrack = track
        self.currentTime = 0
        self.activeLyricIndex = -1
        self.lastActivityLine = ""
        self.cachedCoverArtwork = nil

        if crossfadeSec > 0.3 && fadingPlayer != nil {
            newPlayer.volume = 0
            fadeIn(newPlayer, duration: crossfadeSec)
        } else {
            newPlayer.volume = 1
        }

        newPlayer.play()
        self.isPlaying = true

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.playNext() }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor in
                self?.onTimeTick(cmTime.seconds)
            }
        }

        loadCoverArtwork(for: track)
        updateNowPlayingInfo()
        startOrUpdateLiveActivity(for: track, pos: 0)
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlayingInfo()
        if let track = currentTrack {
            startOrUpdateLiveActivity(for: track, pos: currentTime)
        }
    }

    func resume() {
        if player == nil, let first = tracks.first {
            play(track: first)
            return
        }
        player?.play()
        isPlaying = true
        updateNowPlayingInfo()
        if let track = currentTrack {
            startOrUpdateLiveActivity(for: track, pos: currentTime)
        }
    }

    func seek(to seconds: Double) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player?.seek(to: target)
        currentTime = seconds
        updateNowPlayingInfo()
        if let track = currentTrack {
            startOrUpdateLiveActivity(for: track, pos: seconds)
        }
    }

    func playNext() {
        guard !tracks.isEmpty else { return }
        guard let cur = currentTrack, let idx = tracks.firstIndex(where: { $0.id == cur.id }) else {
            play(track: tracks[0])
            return
        }
        play(track: tracks[(idx + 1) % tracks.count])
    }

    func playPrevious() {
        guard !tracks.isEmpty else { return }
        guard let cur = currentTrack, let idx = tracks.firstIndex(where: { $0.id == cur.id }) else {
            play(track: tracks[0])
            return
        }
        let prevIdx = (idx - 1 + tracks.count) % tracks.count
        play(track: tracks[prevIdx])
    }

    private func onTimeTick(_ sec: Double) {
        guard sec.isFinite else { return }
        currentTime = sec
        if let dur = player?.currentItem?.duration.seconds, dur.isFinite, dur > 0 {
            duration = dur
        } else if let d = currentTrack?.duration, d > 0 {
            duration = d
        }

        if let track = currentTrack {
            let items = track.parsedLyrics
            if !items.isEmpty {
                var idx = 0
                for (i, item) in items.enumerated() {
                    if sec >= item.time { idx = i } else { break }
                }
                if idx != activeLyricIndex {
                    activeLyricIndex = idx
                    updateNowPlayingInfo()
                    startOrUpdateLiveActivity(for: track, pos: sec)
                }
            }
        }
    }

    private func cleanupObservers() {
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        timeObserver = nil
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        endObserver = nil
    }

    private func fadeOutAndStop(_ targetPlayer: AVPlayer, duration: Double) {
        let steps = 16
        let dt = duration / Double(steps)
        for i in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + dt * Double(i)) {
                targetPlayer.volume = max(0, Float(1.0 - Double(i) / Double(steps)))
                if i == steps {
                    targetPlayer.pause()
                }
            }
        }
    }

    private func fadeIn(_ targetPlayer: AVPlayer, duration: Double) {
        let steps = 16
        let dt = duration / Double(steps)
        for i in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + dt * Double(i)) {
                targetPlayer.volume = min(1, Float(Double(i) / Double(steps)))
            }
        }
    }

    private func loadCoverArtwork(for track: Track) {
        guard let url = SupabaseService.shared.resolveCoverURL(for: track) else { return }
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = UIImage(data: data) {
                self.cachedCoverArtwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                self.updateNowPlayingInfo()
            }
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let art = cachedCoverArtwork {
            info[MPMediaItemPropertyArtwork] = art
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func startOrUpdateLiveActivity(
        for track: Track,
        pos: Double,
        activeLineOverride: String? = nil
    ) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let items = track.parsedLyrics
        guard !items.isEmpty else {
            lastActivityLine = ""
            Task { await endLiveActivity() }
            return
        }

        let idx = items.lastIndex(where: { $0.time <= pos }) ?? 0
        let prev = idx > 0 ? items[idx - 1].text : ""
        let suppliedLine = activeLineOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let active = suppliedLine.isEmpty ? items[idx].text : suppliedLine
        let next = idx < items.count - 1 ? items[idx + 1].text : ""
        let pct = duration > 0 ? min(1, max(0, pos / duration)) : 0

        let state = LyricsActivityAttributes.ContentState(
            prevLine: prev,
            activeLine: active,
            nextLine: next,
            progress: pct,
            isPlaying: isPlaying
        )

        let updateKey = "\(track.id)|\(prev)|\(active)|\(next)|\(isPlaying)"
        guard updateKey != lastActivityLine else { return }
        lastActivityLine = updateKey

        if let activity = lyricsActivity {
            Task {
                await activity.update(using: state)
            }
        } else {
            let attrs = LyricsActivityAttributes(trackTitle: track.title, artistName: track.artist)
            do {
                lyricsActivity = try Activity.request(attributes: attrs, contentState: state, pushType: nil)
            } catch {}
        }
    }

    private func endLiveActivity() async {
        if let activity = lyricsActivity {
            await activity.end(dismissalPolicy: .immediate)
            lyricsActivity = nil
        }
        lastActivityLine = ""
    }
}
