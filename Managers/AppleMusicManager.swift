//
//  AppleMusicManager.swift
//  Lyracalise
//
//  Created by Lyracalise on 12/26/24.
//
//  Apple Music Integration Manager
//
//  This manager provides:
//  ✅ Current track information (title, artist, album)
//  ✅ Playback state monitoring (playing, paused, stopped)
//  ✅ Playback time tracking
//  ✅ User authorization handling
//  ✅ Playback control (play, pause, stop)
//
//  Limitations:
//  ❌ Lyrics access (not available in MusicKit public API)
//  ❌ Album artwork (limited access)
//
//  Note: Lyrics are fetched from external sources (LRCLib, HisAtri, etc.)
//

import Foundation
import MusicKit
import Combine

@MainActor
class AppleMusicManager: ObservableObject {
    static let shared = AppleMusicManager()
    
    @Published var isAuthorized = false
    @Published var currentTrack: Song?
    @Published var playbackState: ApplicationMusicPlayer.PlaybackStatus = .stopped
    @Published var playbackTime: TimeInterval = 0
    
    private let player = ApplicationMusicPlayer.shared
    private var playbackObserver: AnyCancellable?
    private var timeObserver: AnyCancellable?
    
    private init() {
        setupObservers()
        checkAuthorizationStatus()
    }
    
    // MARK: - Authorization
    
    func requestMusicAuthorization() async -> Bool {
        let status = await MusicAuthorization.request()
        await MainActor.run {
            self.isAuthorized = (status == .authorized)
        }
        return status == .authorized
    }
    
    private func checkAuthorizationStatus() {
        isAuthorized = (MusicAuthorization.currentStatus == .authorized)
    }
    
    // MARK: - Track Information
    
    func getCurrentTrack() async -> Song? {
        print("[AppleMusicManager] 🎵 getCurrentTrack called")
        print("[AppleMusicManager] 🔐 isAuthorized: \(isAuthorized)")
        
        guard isAuthorized else { 
            print("[AppleMusicManager] ❌ Not authorized")
            return nil 
        }

        // Get current playing item from system music player
        print("[AppleMusicManager] 🔍 Checking ApplicationMusicPlayer queue")
        if let nowPlayingItem = player.queue.currentEntry?.item {
            print("[AppleMusicManager] 📀 Found item in queue: \(nowPlayingItem)")
            // Check if the item is a Song type
            if let song = nowPlayingItem as? Song {
                print("[AppleMusicManager] ✅ Item is a Song: '\(song.title)' by '\(song.artistName)'")
                return song
            } else {
                print("[AppleMusicManager] ❌ Item is not a Song type: \(type(of: nowPlayingItem))")
            }
        } else {
            print("[AppleMusicManager] ❌ No current entry in queue")
        }

        print("[AppleMusicManager] ❌ No valid song found")
        return nil
    }
    
    func getOfficialLyrics(for song: Song) async -> String? {
        guard isAuthorized else { return nil }
        
        // Note: Apple Music's MusicKit framework does not provide direct access to lyrics
        // This is a known limitation of the public MusicKit API
        // Apple Music lyrics are only available within Apple's own apps
        // The app will rely on external lyrics sources (LRCLib, HisAtri, etc.)
        print("[AppleMusic] 📝 Lyrics not available through MusicKit API - using external sources")
        return nil
    }
    
    // MARK: - Playback Control
    
    func play() async {
        guard isAuthorized else { return }
        try? await player.play()
    }
    
    func pause() async {
        guard isAuthorized else { return }
        try? await player.pause()
    }
    
    func skipToNext() async {
        guard isAuthorized else { return }
        try? await player.skipToNextEntry()
    }
    
    func skipToPrevious() async {
        guard isAuthorized else { return }
        try? await player.skipToPreviousEntry()
    }
    
    func seekTo(time: TimeInterval) async {
        guard isAuthorized else { return }
        try? await player.playbackTime = time
    }
    
    // MARK: - Search
    
    func searchSongs(for query: String) async -> [Song] {
        guard isAuthorized else { return [] }
        
        do {
            var searchRequest = MusicCatalogSearchRequest(
                term: query,
                types: [Song.self]
            )
            searchRequest.limit = 10
            
            let response = try await searchRequest.response()
            return Array(response.songs)
        } catch {
            print("[AppleMusic] Search failed: \(error)")
            return []
        }
    }
    
    // MARK: - Private Methods
    
    private func setupObservers() {
        // Observe playback state changes
        playbackObserver = player.state.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self = self else { return }
                self.playbackState = self.player.state.playbackStatus
                if let currentItem = self.player.queue.currentEntry?.item as? Song {
                    self.currentTrack = currentItem
                } else {
                    self.currentTrack = nil
                }
            }
        
        // Observe playback time changes
        timeObserver = Timer.publish(every: 0.1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                if self.player.state.playbackStatus == .playing {
                    self.playbackTime = self.player.playbackTime
                }
            }
    }
}

// MARK: - Track Info Extension

extension Song {
    var artistName: String {
        return artistName
    }
    
    var trackTitle: String {
        return title
    }
    
    var duration: TimeInterval? {
        return duration
    }
    
    var albumName: String? {
        return albumTitle
    }
    
    var artwork: Artwork? {
        return artwork
    }
}