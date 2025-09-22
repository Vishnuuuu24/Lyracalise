//
//  UniversalMusicService.swift
//  Lyracalise
//
//  Created by Lyracalise on 12/26/24.
//

import Foundation
import Combine
import MusicKit
import MediaPlayer

/// Universal music service that handles both Spotify and Apple Music
@MainActor
class UniversalMusicService: ObservableObject {
    static let shared = UniversalMusicService()
    
    @Published var currentSource: MusicSource = .auto
    @Published var currentTrack: UniversalTrack?
    @Published var playbackState: PlaybackState = .stopped
    @Published var playbackTime: TimeInterval = 0
    
    private let spotifyManager = SpotifyManager.shared
    private let appleMusicManager = AppleMusicManager.shared
    
    private var cancellables = Set<AnyCancellable>()
    
    enum MusicSource: String, CaseIterable {
        case auto = "Auto Detect"
        case spotify = "Spotify"
        case appleMusic = "Apple Music"
        
        var displayName: String { rawValue }
        var icon: String {
            switch self {
            case .auto: return "music.note"
            case .spotify: return "music.note.house"
            case .appleMusic: return "music.note"
            }
        }
    }
    
    enum PlaybackState {
        case playing, paused, stopped
    }
    
    private init() {
        setupObservers()
    }
    
    // MARK: - Track Information
    
    func getCurrentTrack() async -> UniversalTrack? {
        switch currentSource {
        case .auto:
            return await autoDetectCurrentTrack()
        case .spotify:
            return await getSpotifyTrack()
        case .appleMusic:
            return await getAppleMusicTrack()
        }
    }
    
    private func autoDetectCurrentTrack() async -> UniversalTrack? {
        // Try Apple Music first if authorized
        if appleMusicManager.isAuthorized,
           let appleMusicTrack = await getAppleMusicTrack() {
            return appleMusicTrack
        }
        
        // Fallback to Spotify
        return await getSpotifyTrack()
    }
    
    private func getAppleMusicTrack() async -> UniversalTrack? {
        print("[UniversalMusic] 🎵 Getting Apple Music track")
        print("[UniversalMusic] 🔐 Apple Music authorized: \(appleMusicManager.isAuthorized)")
        
        guard let song = await appleMusicManager.getCurrentTrack() else {
            print("[UniversalMusic] ❌ No current track from Apple Music manager")
            return nil
        }
        
        print("[UniversalMusic] ✅ Found Apple Music song: '\(song.title)' by '\(song.artistName)'")
        
        return UniversalTrack(
            title: song.title,
            artist: song.artistName,
            album: song.albumTitle,
            duration: song.duration,
            artwork: nil, // TODO: Convert MusicKit artwork
            source: .appleMusic,
            appleMusicSong: song
        )
    }
    
    private func getSpotifyTrack() async -> UniversalTrack? {
        guard let spotifyTrack = spotifyManager.currentTrack else { return nil }
        
        return UniversalTrack(
            title: spotifyTrack.name,
            artist: spotifyTrack.artist,
            album: spotifyTrack.album,
            duration: 0, // Duration not available in current SpotifyTrack
            artwork: nil, // TODO: Convert Spotify artwork
            source: .spotify,
            spotifyTrack: spotifyTrack
        )
    }
    
    // MARK: - Lyrics
    
    func getOfficialLyrics() async -> String? {
        guard let track = currentTrack else { return nil }
        
        switch track.source {
        case .appleMusic:
            if let song = track.appleMusicSong {
                return await appleMusicManager.getOfficialLyrics(for: song)
            }
        case .spotify, .auto:
            // Spotify doesn't provide official lyrics API
            return nil
        }
        
        return nil
    }
    
    // MARK: - Playback Control
    
    func play() async {
        switch currentSource {
        case .appleMusic:
            await appleMusicManager.play()
        case .spotify, .auto:
            // Spotify playback control not available in current implementation
            break
        }
    }
    
    func pause() async {
        switch currentSource {
        case .appleMusic:
            await appleMusicManager.pause()
        case .spotify, .auto:
            // Spotify playback control not available in current implementation
            break
        }
    }
    
    func skipToNext() async {
        switch currentSource {
        case .appleMusic:
            await appleMusicManager.skipToNext()
        case .spotify, .auto:
            // Spotify playback control not available in current implementation
            break
        }
    }
    
    func skipToPrevious() async {
        switch currentSource {
        case .appleMusic:
            await appleMusicManager.skipToPrevious()
        case .spotify, .auto:
            // Spotify playback control not available in current implementation
            break
        }
    }
    
    func seekTo(time: TimeInterval) async {
        switch currentSource {
        case .appleMusic:
            await appleMusicManager.seekTo(time: time)
        case .spotify, .auto:
            // Spotify playback control not available in current implementation
            break
        }
    }
    
    // MARK: - Search
    
    func searchTracks(query: String) async -> [UniversalTrack] {
        var results: [UniversalTrack] = []
        
        // Search Apple Music if available
        if appleMusicManager.isAuthorized || currentSource == .appleMusic {
            let appleMusicResults = await appleMusicManager.searchSongs(for: query)
            results.append(contentsOf: appleMusicResults.map { song in
                UniversalTrack(
                    title: song.title,
                    artist: song.artistName,
                    album: song.albumTitle,
                    duration: song.duration,
                    artwork: nil,
                    source: .appleMusic,
                    appleMusicSong: song
                )
            })
        }
        
        // TODO: Add Spotify search when available
        
        return results
    }
    
    // MARK: - Private Methods
    
    private func setupObservers() {
        // Observe Apple Music state
        appleMusicManager.$currentTrack
            .sink { [weak self] song in
                Task { @MainActor in
                    if let song = song {
                        self?.currentTrack = UniversalTrack(
                            title: song.title,
                            artist: song.artistName,
                            album: song.albumTitle,
                            duration: song.duration,
                            artwork: nil,
                            source: .appleMusic,
                            appleMusicSong: song
                        )
                    }
                }
            }
            .store(in: &cancellables)
        
        appleMusicManager.$playbackState
            .sink { [weak self] state in
                self?.playbackState = self?.convertAppleMusicPlaybackState(state) ?? .stopped
            }
            .store(in: &cancellables)
        
        appleMusicManager.$playbackTime
            .sink { [weak self] time in
                self?.playbackTime = time
            }
            .store(in: &cancellables)
        
        // Observe Spotify state
        spotifyManager.$currentTrack
            .sink { [weak self] track in
                if let track = track, self?.currentSource != .appleMusic {
                    self?.currentTrack = UniversalTrack(
                        title: track.name,
                        artist: track.artist,
                        album: track.album,
                        duration: 0, // Duration not available in current SpotifyTrack
                        artwork: nil,
                        source: .spotify,
                        spotifyTrack: track
                    )
                }
            }
            .store(in: &cancellables)
    }
    
    private func convertAppleMusicPlaybackState(_ state: ApplicationMusicPlayer.PlaybackStatus) -> PlaybackState {
        switch state {
        case .playing:
            return .playing
        case .paused:
            return .paused
        case .stopped, .interrupted, .seekingForward, .seekingBackward:
            return .stopped
        @unknown default:
            return .stopped
        }
    }
}

// MARK: - Universal Track Model

struct UniversalTrack {
    let title: String
    let artist: String
    let album: String?
    let duration: TimeInterval?
    let artwork: Any? // Can be UIImage, Artwork, etc.
    let source: UniversalMusicService.MusicSource
    
    // Source-specific data
    let appleMusicSong: Song?
    let spotifyTrack: SpotifyTrack?
    
    init(title: String, artist: String, album: String?, duration: TimeInterval?, artwork: Any?, source: UniversalMusicService.MusicSource, appleMusicSong: Song? = nil, spotifyTrack: SpotifyTrack? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artwork = artwork
        self.source = source
        self.appleMusicSong = appleMusicSong
        self.spotifyTrack = spotifyTrack
    }
}