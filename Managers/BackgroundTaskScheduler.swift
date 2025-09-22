//
//  BackgroundTaskScheduler.swift
//  Lyracalise
//
//  Created by Vishnu Vardhan on 12/9/25.
//

import Foundation
import BackgroundTasks
import UIKit
import WidgetKit
import Combine

/// Enhanced background task scheduler with predictive lyric loading and intelligent caching
class BackgroundTaskScheduler {
    static let shared = BackgroundTaskScheduler()
    
    private let backgroundTaskIdentifier = "com.vishnu.lyracalise.refresh"
    private let predictiveTaskIdentifier = "com.vishnu.lyracalise.predictive"
    
    private let lyricsService = LyricsService.shared
    private let cacheManager = LyricsCacheManager.shared
    private var cancellables = Set<AnyCancellable>()
    
    // Predictive loading queue
    private var pendingPredictiveLoads: Set<String> = []
    private let predictiveQueue = DispatchQueue(label: "lyrics.predictive", qos: .background)
    
    private init() {}
    
    func registerBackgroundTasks() {
        // Register standard background refresh
        BGTaskScheduler.shared.register(forTaskWithIdentifier: backgroundTaskIdentifier, using: nil) { task in
            self.handleBackgroundRefresh(task: task as! BGAppRefreshTask)
        }
        
        // Register predictive loading task
        BGTaskScheduler.shared.register(forTaskWithIdentifier: predictiveTaskIdentifier, using: nil) { task in
            self.handlePredictiveLoading(task: task as! BGProcessingTask)
        }
        
        print("[BackgroundScheduler] ✅ Background tasks registered")
    }
    
    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: backgroundTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15) // 15 seconds from now
        
        do {
            try BGTaskScheduler.shared.submit(request)
            print("[BackgroundScheduler] 📅 Background refresh scheduled for 15 seconds")
        } catch {
            print("[BackgroundScheduler] ❌ Could not schedule background refresh: \(error)")
        }
    }
    
    /// Schedule predictive lyric loading for upcoming tracks
    func schedulePredictiveLoading(for tracks: [SpotifyTrack]) {
        guard !tracks.isEmpty else { return }
        
        let request = BGProcessingTaskRequest(identifier: predictiveTaskIdentifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false // Allow on battery
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60) // 1 minute from now
        
        do {
            try BGTaskScheduler.shared.submit(request)
            
            // Store tracks for background processing
            storePendingTracks(tracks)
            
            print("[BackgroundScheduler] 🔮 Predictive loading scheduled for \(tracks.count) tracks")
        } catch {
            print("[BackgroundScheduler] ❌ Could not schedule predictive loading: \(error)")
        }
    }
    
    /// Immediate predictive loading for current playlist (when app is active)
    func prefetchPlaylistLyrics(_ tracks: [SpotifyTrack]) {
        print("[BackgroundScheduler] 🚀 Starting immediate playlist prefetch for \(tracks.count) tracks")
        
        predictiveQueue.async { [weak self] in
            guard let self = self else { return }
            
            for track in tracks.prefix(10) { // Limit to next 10 tracks
                let trackKey = "\(track.artist.lowercased())_\(track.name.lowercased())"
                
                // Skip if already cached or already loading
                if self.cacheManager.hasCachedLyrics(artist: track.artist, title: track.name) ||
                   self.pendingPredictiveLoads.contains(trackKey) {
                    continue
                }
                
                self.pendingPredictiveLoads.insert(trackKey)
                
                // Fetch lyrics in background
                let cancellable = self.lyricsService.fetchLyrics(
                    artist: track.artist,
                    title: track.name,
                    duration: nil // Duration not available in SpotifyTrack
                )
                .sink { [weak self] result in
                    guard let self = self else { return }
                    
                    if !result.lyrics.isEmpty {
                        // Cache for instant loading later
                        self.cacheManager.cacheLyrics(
                            result,
                            artist: track.artist,
                            title: track.name
                        )
                        print("[BackgroundScheduler] ✅ Prefetched lyrics for '\(track.name)' by '\(track.artist)'")
                    }
                    
                    self.pendingPredictiveLoads.remove(trackKey)
                }
                
                cancellable.store(in: &self.cancellables)
                
                // Add small delay to avoid overwhelming APIs
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
    }
    
    private func handleBackgroundRefresh(task: BGAppRefreshTask) {
        print("[BackgroundScheduler] 🔄 Handling background refresh")
        
        // Schedule the next background refresh
        scheduleBackgroundRefresh()
        
        // Set expiration handler
        task.expirationHandler = {
            print("[BackgroundScheduler] ⏰ Background refresh task expired")
            task.setTaskCompleted(success: false)
        }
        
        // Enhanced background processing
        Task {
            var success = false
            
            // 1. Fetch current track
            await withCheckedContinuation { continuation in
                BackgroundSessionManager.shared.fetchCurrentTrackInBackground { track in
                    if let track = track {
                        // Update shared data for widgets
                        if let sharedDefaults = UserDefaults(suiteName: "group.com.vishnu.lyracalise") {
                            sharedDefaults.set(track.name, forKey: "songTitle")
                            sharedDefaults.set(track.artist, forKey: "artist")
                            sharedDefaults.set(Date(), forKey: "lastUpdateTime")
                            
                            // Check if we have cached lyrics
                            if self.cacheManager.hasCachedLyrics(artist: track.artist, title: track.name) {
                                if let cachedLyrics = self.cacheManager.getCachedLyrics(artist: track.artist, title: track.name) {
                                    // Parse and get current lyric based on progress
                                    let lyrics = EnhancedLRCParser.parseToLegacyFormat(cachedLyrics.lyrics)
                                    if let progressMs = track.progressMs {
                                        let currentTime = Double(progressMs) / 1000.0
                                        if let currentIndex = lyrics.lastIndex(where: { $0.time <= currentTime }) {
                                            let currentLyric = lyrics[currentIndex].line
                                            sharedDefaults.set(currentLyric, forKey: "currentLyric")
                                        }
                                    }
                                }
                            }
                        }
                        
                        success = true
                    }
                    continuation.resume()
                }
            }
            
            // 2. Notify widgets to update
            WidgetCenter.shared.reloadAllTimelines()
            
            // 3. Perform cache cleanup if needed
            if arc4random_uniform(10) == 0 { // 10% chance
                self.cacheManager.cleanupCache()
            }
            
            task.setTaskCompleted(success: success)
        }
    }
    
    private func handlePredictiveLoading(task: BGProcessingTask) {
        print("[BackgroundScheduler] 🔮 Handling predictive loading")
        
        Task {
            let tracks = loadPendingTracks()
            var successCount = 0
            var taskExpired = false
            
            // Set up expiration tracking
            task.expirationHandler = {
                taskExpired = true
                print("[BackgroundScheduler] ⏰ Predictive loading task expired")
                task.setTaskCompleted(success: false)
            }
            
            for track in tracks.prefix(5) { // Limit to 5 tracks in background
                // Check if task expired
                if taskExpired {
                    break
                }
                
                // Check if already cached
                if cacheManager.hasCachedLyrics(artist: track.artist, title: track.name) {
                    continue
                }
                
                // Fetch lyrics
                let result = await withCheckedContinuation { continuation in
                    let cancellable = self.lyricsService.fetchLyrics(
                        artist: track.artist,
                        title: track.name,
                        duration: nil // Duration not available in SpotifyTrack
                    )
                    .sink { result in
                        continuation.resume(returning: result)
                    }
                    
                    cancellable.store(in: &self.cancellables)
                }
                
                if !result.lyrics.isEmpty {
                    cacheManager.cacheLyrics(
                        result,
                        artist: track.artist,
                        title: track.name
                    )
                    successCount += 1
                    print("[BackgroundScheduler] ✅ Background cached lyrics for '\(track.name)'")
                }
                
                // Respect background execution limits
                if taskExpired { break }
            }
            
            // Clear processed tracks
            clearPendingTracks()
            
            if !taskExpired {
                task.setTaskCompleted(success: successCount > 0)
            }
        }
    }
    
    // MARK: - Playlist Intelligence
    
    /// Analyze user's listening patterns and pre-cache frequently played songs
    func analyzeAndPrefetchFavorites() {
        predictiveQueue.async { [weak self] in
            guard let self = self else { return }
            
            // Get cache analytics to understand user preferences
            let analytics = self.cacheManager.getCacheAnalytics()
            
            // TODO: Implement ML-based pattern recognition
            // For now, we'll use simple heuristics based on access count
            print("[BackgroundScheduler] 🧠 Analyzing user preferences...")
            
            // This could be enhanced with CoreML for pattern recognition
        }
    }
    
    /// Smart prefetching based on current track and user history
    func smartPrefetch(currentTrack: SpotifyTrack, context: String = "playlist") {
        predictiveQueue.async { [weak self] in
            guard let self = self else { return }
            
            print("[BackgroundScheduler] 🎯 Smart prefetch for context: \(context)")
            
            // Strategy 1: Same artist
            // Strategy 2: Same album  
            // Strategy 3: User's recently played
            // Strategy 4: Popular tracks similar to current
            
            // For now, implement basic same-artist prefetching
            // In future, this could use Spotify's recommendations API
        }
    }
    
    // MARK: - Persistence Helpers
    
    private func storePendingTracks(_ tracks: [SpotifyTrack]) {
        let trackData = tracks.map { track in
            [
                "id": track.id,
                "name": track.name,
                "artist": track.artist,
                "album": track.album
            ]
        }
        
        UserDefaults.standard.set(trackData, forKey: "pendingPredictiveTracks")
    }
    
    private func loadPendingTracks() -> [SpotifyTrack] {
        guard let trackData = UserDefaults.standard.array(forKey: "pendingPredictiveTracks") as? [[String: Any]] else {
            return []
        }
        
        return trackData.compactMap { data in
            guard let id = data["id"] as? String,
                  let name = data["name"] as? String,
                  let artist = data["artist"] as? String,
                  let album = data["album"] as? String else {
                return nil
            }
            
            // Create a simple SpotifyTrack for prefetching purposes
            return SpotifyTrack(
                json: [
                    "id": id,
                    "name": name,
                    "artists": [["name": artist]],
                    "album": ["name": album]
                ],
                progressMs: nil,
                isPlaying: nil
            )
        }
    }
    
    private func clearPendingTracks() {
        UserDefaults.standard.removeObject(forKey: "pendingPredictiveTracks")
    }
    
    // MARK: - Public API for LyricSyncManager
    
    /// Call this when user starts playing a playlist
    func onPlaylistStarted(_ tracks: [SpotifyTrack]) {
        prefetchPlaylistLyrics(tracks)
        schedulePredictiveLoading(for: tracks)
    }
    
    /// Call this when track changes to trigger smart prefetching
    func onTrackChanged(_ track: SpotifyTrack) {
        smartPrefetch(currentTrack: track)
    }
    
    /// Call this periodically to analyze patterns and optimize caching
    func performIntelligentMaintenance() {
        analyzeAndPrefetchFavorites()
        cacheManager.cleanupCache()
    }
}