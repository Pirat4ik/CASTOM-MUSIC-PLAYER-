import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var player = AudioPlayerManager.shared
    @State private var showImporter = false
    @State private var showNowPlaying = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color(red: 0.07, green: 0.07, blue: 0.07).ignoresSafeArea()

                VStack(spacing: 0) {
                    // Search & Import Bar
                    HStack(spacing: 10) {
                        HStack {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.gray)
                            TextField("Поиск", text: $player.searchQuery)
                                .foregroundColor(.white)
                                .autocorrectionDisabled()
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(10)

                        Button {
                            showImporter = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundColor(Color(red: 0.11, green: 0.73, blue: 0.33))
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)

                    List {
                        ForEach(player.filteredTracks) { track in
                            Button {
                                player.play(track: track)
                                showNowPlaying = true
                            } label: {
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.white.opacity(0.1))
                                        .frame(width: 48, height: 48)
                                        .overlay(
                                            Image(systemName: player.currentTrack?.id == track.id && player.isPlaying ? "waveform" : "music.note")
                                                .foregroundColor(player.currentTrack?.id == track.id ? Color(red: 0.11, green: 0.73, blue: 0.33) : .white)
                                        )

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(track.title)
                                            .font(.headline)
                                            .foregroundColor(player.currentTrack?.id == track.id ? Color(red: 0.11, green: 0.73, blue: 0.33) : .white)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .font(.subheadline)
                                            .foregroundColor(.gray)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if track.hasLyrics {
                                        Text("ТЕКСТ")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(Color.white.opacity(0.12))
                                            .foregroundColor(.white.opacity(0.85))
                                            .cornerRadius(4)
                                    }
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .refreshable {
                        await player.refreshCloudTracks()
                    }
                }

                // Mini Player
                if let current = player.currentTrack {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(current.title)
                                .font(.subheadline.bold())
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(current.artist)
                                .font(.caption)
                                .foregroundColor(.gray)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            player.togglePlayPause()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .foregroundColor(.white)
                                .padding(8)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial)
                    .cornerRadius(14)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .onTapGesture {
                        showNowPlaying = true
                    }
                }
            }
            .navigationTitle("ZHMusic")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                for u in urls { player.importLocalAudio(url: u) }
            }
        }
        .sheet(isPresented: $showNowPlaying) {
            NowPlayingView()
        }
    }
}

struct NowPlayingView: View {
    @ObservedObject private var player = AudioPlayerManager.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 20) {
                Capsule()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 40, height: 5)
                    .padding(.top, 10)

                if let track = player.currentTrack {
                    VStack(spacing: 4) {
                        Text(track.title)
                            .font(.title2.bold())
                            .foregroundColor(.white)
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundColor(.gray)
                    }

                    // Smooth SwiftUI Animated Lyrics
                    if track.hasLyrics {
                        let lines = track.parsedLyrics
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                LazyVStack(alignment: .leading, spacing: 18) {
                                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                                        let isActive = idx == player.activeLyricIndex
                                        let isNear = abs(idx - player.activeLyricIndex) == 1
                                        Text(line.text)
                                            .font(.system(size: isActive ? 26 : 21, weight: .heavy))
                                            .foregroundColor(isActive ? .white : Color.white.opacity(isNear ? 0.5 : 0.25))
                                            .blur(radius: isActive || isNear ? 0 : 0.8)
                                            .scaleEffect(isActive ? 1.03 : 0.98, anchor: .leading)
                                            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: player.activeLyricIndex)
                                            .id(idx)
                                            .onTapGesture {
                                                player.seek(to: line.time)
                                            }
                                    }
                                }
                                .padding(.horizontal, 24)
                                .padding(.vertical, 36)
                            }
                            .onChange(of: player.activeLyricIndex) { newIdx in
                                guard newIdx >= 0 else { return }
                                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                                    proxy.scrollTo(newIdx, anchor: .center)
                                }
                            }
                        }
                    } else {
                        Spacer()
                        RoundedRectangle(cornerRadius: 18)
                            .fill(Color.white.opacity(0.08))
                            .frame(width: 240, height: 240)
                            .overlay(
                                Image(systemName: "music.note")
                                    .font(.system(size: 64))
                                    .foregroundColor(.white.opacity(0.6))
                            )
                        Spacer()
                    }

                    // Progress & Controls
                    VStack(spacing: 12) {
                        Slider(
                            value: Binding(
                                get: { player.currentTime },
                                set: { player.seek(to: $0) }
                            ),
                            in: 0...max(1, player.duration)
                        )
                        .tint(Color(red: 0.11, green: 0.73, blue: 0.33))

                        HStack(spacing: 38) {
                            Button { player.playPrevious() } label: {
                                Image(systemName: "backward.fill").font(.title)
                            }
                            Button { player.togglePlayPause() } label: {
                                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 60))
                            }
                            Button { player.playNext() } label: {
                                Image(systemName: "forward.fill").font(.title)
                            }
                        }
                        .foregroundColor(.white)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
        }
    }
}
