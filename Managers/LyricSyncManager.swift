import Foundation
import Combine
import ActivityKit
import MediaPlayer
import WidgetKit
import AuthenticationServices
import UIKit
import CoreLocation
import CoreHaptics
import MusicKit
import SwiftUI

// A type alias for a lyric line, making the code cleaner.
typealias LyricEntry = (time: TimeInterval, line: String)

// MARK: - Xcode Build Workaround
// These constants are being defined locally to work around a persistent
// Xcode project corruption issue where the MediaPlayer framework is not linking correctly.
private let MPNowPlayingInfoPropertyElapsedPlaybackTime = "elapsedPlaybackTime"
private let MPNowPlayingInfoPropertyPlaybackDuration = "playbackDuration"
private let MPNowPlayingInfoPropertyTitle = "title"
private let MPNowPlayingInfoPropertyArtist = "artist"
private let MPNowPlayingInfoPropertyAlbumTitle = "albumTitle"

@MainActor
class LyricSyncManager: ObservableObject {
    // MARK: - Published Properties for UI
    @Published var nowPlayingTitle: String = ""
    @Published var nowPlayingArtist: String = ""
    @Published var statusMessage: String = "Waiting..."
    @Published var manualSearchEnabled: Bool = false
    
    // MARK: - Privacy-Safe Background Execution
    @Published var showPrivacyEducation: Bool = false
    private let locationManager = PrivacyLocationManager()
    
    // MARK: - User Preferences
    @AppStorage("musicService") private var musicServicePreference = "auto"
    
    // Computed property to determine which music service to use
    private var shouldUseSpotify: Bool {
        switch musicServicePreference {
        case "spotify":
            return true
        case "applemusic":
            return false
        case "auto":
            fallthrough
        default:
            return SpotifyManager.shared.isLoggedIn
        }
    }
    
    // MARK: - Enhanced Performance Services
    private let lyricsService = LyricsService.shared
    private let cacheManager = LyricsCacheManager.shared
    private let universalMusicService = UniversalMusicService.shared
    private let appleMusicManager = AppleMusicManager.shared
    private var lyricsCancellable: AnyCancellable?
    
    // The full list of lyrics for the current song.
    @Published var loadedLyrics: [LyricEntry] = []
    // A fallback for plain text when auto-syncing isn't possible.
    @Published var staticLyrics: String? = nil
    // The currently active lyric line.
    @Published var currentLine: String = ""
    // The current line index, useful for UI highlighting.
    @Published var currentLineIndex: Int?

    // Our new properties for handling search results
    @Published var searchResults: [LrclibSearchResult] = []
    @Published var isShowingSearchResults = false
    
    // Tracks the user's manual time override.
    @Published var manualSyncOffset: TimeInterval? = nil
    
    // A new property to hold the raw LRC content before saving
    private var lastFetchedLrcContent: String? = nil

    // Tracks the start time for our internal, simulated playback.
    private var simulatedPlaybackStartTime: Date? = nil
    
    // Add a property to track if lyrics were auto-selected
    @Published var autoSelectedFirstResult: Bool = false
    
    // MARK: - Background Task Management
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var lastSuccessfulUpdate: Date = Date()
    private var needsLiveActivityRestart: Bool = false
    
    private func startBackgroundTask() {
        endBackgroundTask()
        
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "LyricSync") { [weak self] in
            print("[LyricSyncManager] Background task expired, ending gracefully")
            self?.endBackgroundTask()
        }
        
        if backgroundTask == .invalid {
            print("[LyricSyncManager] Failed to start background task")
        } else {
            print("[LyricSyncManager] Background task started successfully")
        }
    }
    
    private func endBackgroundTask() {
        if backgroundTask != .invalid {
            print("[LyricSyncManager] Ending background task")
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }
    
    private func checkForStaleData() {
        let timeSinceLastUpdate = Date().timeIntervalSince(lastSuccessfulUpdate)
        if timeSinceLastUpdate > 30 { // No updates for 30 seconds
            print("[LyricSyncManager] Detected stale data, refreshing...")
            // Try to refresh Spotify state
            if shouldUseSpotify {
                SpotifyManager.shared.fetchCurrentTrack { [weak self] track in
                    if let track = track {
                        self?.handleSpotifyState(track: track)
                    }
                }
            }
        }
    }
    
    // Lyric sync state machine
    enum LyricSyncState: String {
        case waiting = "waiting"
        case playing = "playing"
        case paused = "paused"
        case seeking = "seeking"
        case stopped = "stopped"
    }
    private var syncState: LyricSyncState = .waiting
    private var debounceWorkItem: DispatchWorkItem?
    private let debounceInterval: TimeInterval = 0.3
    
    // MARK: - Private Properties
    private var syncTimer: Timer?
    private var nowPlayingTimer: Timer?
    private var nowPlayingTimeoutTimer: Timer?
    private var lastNowPlayingTitle: String = ""
    private var lastNowPlayingArtist: String = ""
    private var activity: Activity<LyricAttributes>?
    private var spotifyTimer: Timer?
    private var nowPlayingTrackID: String? = nil
    private var lastProgressMs: Int? = nil
    @Published public var currentTrack: SpotifyTrack? = nil
    private var isStopped: Bool = false
    private var manualSyncStartTime: Date?

    init() {
        stopAll(showStopped: false)
        
        // Migrate existing file cache to SQLite
        LyricsMigrationManager.shared.migrateIfNeeded()
        
        // Clean up expired cache files
        cleanExpiredCache()
        
        // Clean up legacy files if needed
        LyricsMigrationManager.shared.cleanupLegacyFilesIfNeeded()
        
        // Check if this is first launch for privacy education
        let hasSeenPrivacyEducation = UserDefaults.standard.bool(forKey: "hasSeenPrivacyEducation")
        if !hasSeenPrivacyEducation {
            DispatchQueue.main.async {
                self.showPrivacyEducation = true
            }
        }
        
        // IMMEDIATE SYNC BOOST: Force sync on app startup
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            print("[Startup] 🚀 Performing startup sync boost")
            self.checkAppleMusicStatus()
            self.performStartupSyncBoost()
        }
        
        if shouldUseSpotify {
            print("[LyricSyncManager] Spotify is logged in on launch, starting observation.")
            startSpotifyObservation()
        }
        // Listen for Spotify login state changes
        NotificationCenter.default.addObserver(forName: .spotifyLoginStateChanged, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            if self.shouldUseSpotify {
                print("[LyricSyncManager] Spotify login detected, starting observation.")
                self.startSpotifyObservation()
            } else {
                self.stopAll()
                self.startNowPlayingObservation()
            }
        }
        
        // Listen for app state changes to adjust polling frequency
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.adjustPollingForBackground()
        }
        
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.adjustPollingForForeground()
        }
        
        // Listen for app termination to clean up widget data
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.handleAppTermination()
        }
    }
    
    /// Startup sync boost - immediately update all widgets/Live Activities on app launch
    private func performStartupSyncBoost() {
        print("[Startup] 🚀 App launched - checking for termination recovery")
        
        // ALWAYS clear termination flags on app startup
        if let sharedDefaults = UserDefaults(suiteName: "group.com.vishnu.lyracalise") {
            // Clear termination flags immediately
            sharedDefaults.removeObject(forKey: "appTerminationTime")
            sharedDefaults.removeObject(forKey: "terminationReason")
            
            // Check if this is a recovery from app termination
            if let lastUpdateTime = sharedDefaults.object(forKey: "lastUpdateTime") as? Date {
                let timeSinceLastUpdate = Date().timeIntervalSince(lastUpdateTime)
                if timeSinceLastUpdate > 60 {
                    print("[Startup] 📱 Detected app termination recovery - clearing stale widget data")
                    // Clear potentially stale data
                    sharedDefaults.removeObject(forKey: "currentLyric")
                    sharedDefaults.removeObject(forKey: "songTitle") 
                    sharedDefaults.removeObject(forKey: "artist")
                    sharedDefaults.set(false, forKey: "isActive")
                }
            }
        }
        
        if shouldUseSpotify {
            SpotifyManager.shared.fetchCurrentTrack { [weak self] track in
                guard let self = self else { return }
                
                if let track = track {
                    print("[Startup] 🎵 Startup track detected: \(track.name)")
                    
                    // Update our state immediately
                    self.nowPlayingTitle = track.name
                    self.nowPlayingArtist = track.artist
                    self.nowPlayingTrackID = track.id
                    self.syncState = (track.isPlaying ?? true) ? .playing : .paused
                    self.isStopped = false // Ensure we're not in stopped state
                    
                    // If we have lyrics loaded, sync to current position
                    if !self.loadedLyrics.isEmpty {
                        if let progressMs = track.progressMs {
                            self.setLyricSyncOffset(milliseconds: progressMs)
                            self.startSyncing()
                        }
                    } else {
                        // Load lyrics for this track
                        self.loadLyricsForCurrentSong()
                    }
                    
                    // Start Live Activity if needed
                    Task { await self.smartLiveActivityUpdate() }
                } else {
                    print("[Startup] ❌ No track found on startup")
                    // Clear stale data if no track is playing
                    self.nowPlayingTitle = ""
                    self.nowPlayingArtist = ""
                    self.statusMessage = "Waiting..."
                }
                
                // ALWAYS force widget update after startup, regardless of track status
                self.updateWidgetSharedData()
            }
        } else {
            // For Apple Music, update Now Playing info
            self.updateNowPlayingInfo()
            self.updateWidgetSharedData()
        }
    }
    
    private func adjustPollingForBackground() {
        guard shouldUseSpotify else { return }
        print("[LyricSyncManager] App entering background, starting background task")
        startBackgroundTask()
        startSpotifyObservation() // This will use background interval
    }
    
    private func adjustPollingForForeground() {
        guard shouldUseSpotify else { return }
        print("[LyricSyncManager] App entering foreground, ending background task")
        endBackgroundTask()
        
        // IMMEDIATE SYNC: Force refresh current state when app resumes
        print("[Resume] 🔄 App resumed - forcing immediate sync update")
        SpotifyManager.shared.fetchCurrentTrack { [weak self] track in
            guard let self = self, let track = track else { return }
            print("[Resume] 📱 Syncing resumed state: \(track.name)")
            self.handleSpotifyState(track: track)
            
            // Force immediate widget and Live Activity updates
            self.updateWidgetSharedData()
            if !self.currentLine.isEmpty {
                self.updateLiveActivity(lyric: self.currentLine)
            }
        }
        
        startSpotifyObservation() // This will use foreground interval
        
        // Check if we need to create a Live Activity now that we're in foreground
        if activity == nil && !nowPlayingTitle.isEmpty && !nowPlayingArtist.isEmpty && !isStopped {
            print("[LyricSyncManager] 🆕 Creating missing Live Activity now that app is in foreground")
            Task { await startLiveActivity() }
        }
        
        // Check if we need to restart Live Activity due to background failure
        if needsLiveActivityRestart && !nowPlayingTitle.isEmpty && !nowPlayingArtist.isEmpty && !isStopped {
            print("[LyricSyncManager] 🔄 Restarting Live Activity after background failure")
            needsLiveActivityRestart = false
            Task { await startLiveActivity() }
        }
    }

    // MARK: - Core Syncing Logic
    
    /// Starts the main timer that syncs lyrics with the music player's elapsed time.
    func startSyncing() {
        stopSyncing() // Ensure no previous timer is running
        
        // Standard line-level sync only
        syncTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.updateLyricForCurrentTime()
        }
        print("[LyricSync] 🎵 Started standard line-level sync (100ms precision)")
        
        updateWidgetSharedData()
    }

    func stopSyncing() {
        syncTimer?.invalidate()
        syncTimer = nil
    }

    private func updateLyricForCurrentTime() {
        guard !isStopped else { return }
        guard !loadedLyrics.isEmpty else { return }
        
        // Don't update lyrics when paused
        guard syncState != .paused else { 
            print("[LyricSync] ⏸️ Skipping lyric update - music is paused")
            return 
        }

        let currentPlaybackTime = getCurrentPlaybackTime()
        let newIndex = loadedLyrics.lastIndex(where: { $0.time <= currentPlaybackTime })

        if newIndex != self.currentLineIndex {
            self.currentLineIndex = newIndex
            if let newIndex = newIndex {
                let newLine = self.loadedLyrics[newIndex].line
                if self.currentLine != newLine {
                    self.currentLine = newLine
                    
                    // Premium haptic feedback for lyric changes
                    HapticManager.shared.lyricChanged()
                    
                    self.updateLiveActivity(lyric: newLine)
                    // IMPORTANT: Update widget when lyrics change!
                    self.updateWidgetSharedData()
                }
            }
        }
    }
    
    private func getCurrentPlaybackTime() -> TimeInterval {
        if let manualOffset = manualSyncOffset, let startTime = manualSyncStartTime {
            return manualOffset + Date().timeIntervalSince(startTime)
        }
        
        if let info = MPNowPlayingInfoCenter.default().nowPlayingInfo,
           let elapsed = info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? TimeInterval,
           elapsed > 0 {
            if self.simulatedPlaybackStartTime != nil {
                self.simulatedPlaybackStartTime = nil
            }
            return elapsed
        }
        
        if let simulatedStart = simulatedPlaybackStartTime {
            return Date().timeIntervalSince(simulatedStart)
        }
        
        return 0
    }
    
    func resync(to time: TimeInterval, at index: Int) {
        // Premium haptic feedback for manual sync correction
        HapticManager.shared.userCorrectedSync()
        
        self.manualSyncOffset = time
        self.manualSyncStartTime = Date() // Record the moment of the tap
        self.currentLineIndex = index
        self.currentLine = self.loadedLyrics[index].line
        self.updateLiveActivity(lyric: self.currentLine)
    }

    func resumeOrStartLyricSync() {
        print("[Resume] 🔄 Checking if we should auto-resume or start fresh")
        
        // Clear any termination flags
        if let sharedDefaults = UserDefaults(suiteName: "group.com.vishnu.lyracalise") {
            sharedDefaults.removeObject(forKey: "appTerminationTime")
            sharedDefaults.removeObject(forKey: "terminationReason")
            sharedDefaults.set(true, forKey: "appIsActive")
        }
        
        self.isStopped = false
        
        if shouldUseSpotify {
            SpotifyManager.shared.fetchCurrentTrack { [weak self] track in
                guard let self = self else { return }
                if let track = track {
                    print("[Resume] 🎵 Current track: \(track.name)")
                    
                    // Update track info immediately
                    self.nowPlayingTitle = track.name
                    self.nowPlayingArtist = track.artist
                    self.nowPlayingTrackID = track.id
                    self.lastProgressMs = track.progressMs
                    self.syncState = (track.isPlaying ?? true) ? .playing : .paused
                    
                    // Check if we have lyrics loaded for this track
                    if !self.loadedLyrics.isEmpty {
                        print("[Resume] ✅ Found existing lyrics - auto-syncing to current position")
                        // Auto-sync to current position without resetting everything
                        if let progressMs = track.progressMs {
                            self.setLyricSyncOffset(milliseconds: progressMs)
                        }
                        self.startSyncing() // Start timer immediately
                        self.statusMessage = "🎯 Perfect sync"
                    } else {
                        print("[Resume] 🔍 No lyrics loaded - starting fresh sync")
                        // No lyrics yet, load them
                        self.loadLyricsForCurrentSong()
                        self.statusMessage = "🔍 Searching lyrics..."
                    }
                    
                    // Start or update Live Activity
                    Task { await self.smartLiveActivityUpdate() }
                } else {
                    print("[Resume] ❌ No current track found")
                    self.statusMessage = "🎵 Ready to sync"
                }
                // Always update widgets
                self.updateWidgetSharedData()
            }
            startSpotifyObservation()
        } else {
            // For Apple Music
            startNowPlayingObservation()
            
            if !nowPlayingTitle.isEmpty && !nowPlayingArtist.isEmpty {
                if !loadedLyrics.isEmpty {
                    print("[Resume] ✅ Found existing lyrics for Apple Music - starting sync")
                    startSyncing()
                    statusMessage = "🎯 Perfect sync"
                } else {
                    loadLyricsForCurrentSong()
                    statusMessage = "🔍 Searching lyrics..."
                }
                Task { await self.smartLiveActivityUpdate() }
            } else {
                statusMessage = "Waiting..."
            }
            updateWidgetSharedData()
        }
    }

    func startLyricSync() {
        print("[Start] 🚀 Starting lyric sync")
        
        // Premium haptic feedback for session start
        HapticManager.shared.sessionStarted()
        
        self.isStopped = false
        
        // Clear any termination flags when starting manually
        if let sharedDefaults = UserDefaults(suiteName: "group.com.vishnu.lyracalise") {
            sharedDefaults.removeObject(forKey: "appTerminationTime")
            sharedDefaults.removeObject(forKey: "terminationReason")
            sharedDefaults.set(true, forKey: "isActive")
            sharedDefaults.set(true, forKey: "appIsActive")
            print("[Start] ✅ Cleared termination flags")
        }
        
        // Reset state completely before starting
        self.syncState = .waiting
        self.currentLine = ""
        self.currentLineIndex = nil
        self.manualSyncOffset = nil
        self.manualSyncStartTime = nil
        self.simulatedPlaybackStartTime = nil
        
        if shouldUseSpotify {
             SpotifyManager.shared.fetchCurrentTrack { [weak self] track in
                guard let self = self else { return }
                if let track = track {
                    print("[Start] 🎵 Current track: \(track.name)")
                    
                    // Update track info immediately
                    self.nowPlayingTitle = track.name
                    self.nowPlayingArtist = track.artist
                    self.nowPlayingTrackID = track.id
                    self.lastProgressMs = track.progressMs
                    self.syncState = (track.isPlaying ?? true) ? .playing : .paused
                    
                    // Load lyrics if we don't have them
                    if self.loadedLyrics.isEmpty {
                        self.loadLyricsForCurrentSong()
                    } else {
                        // If we have lyrics, start syncing immediately
                        if let progressMs = track.progressMs {
                            self.setLyricSyncOffset(milliseconds: progressMs)
                        }
                        self.startSyncing()
                    }
                    
                    // Start or update Live Activity
                    Task { await self.smartLiveActivityUpdate() }
                    
                    self.statusMessage = "🎼 Syncing..."
                } else {
                    print("[Start] ❌ No current track found")
                    self.statusMessage = "No music. Start a song and try again."
                }
                // Always update widgets after start attempt
                self.updateWidgetSharedData()
             }
            startSpotifyObservation()
        } else {
            // For Apple Music
            startNowPlayingObservation()
            
            // If we already have track info, start syncing
            if !nowPlayingTitle.isEmpty && !nowPlayingArtist.isEmpty {
                if loadedLyrics.isEmpty {
                    loadLyricsForCurrentSong()
                } else {
                    startSyncing()
                }
                Task { await self.smartLiveActivityUpdate() }
                statusMessage = "🎼 Syncing..."
            } else {
                statusMessage = "Waiting..."
            }
            updateWidgetSharedData()
        }
    }

    // MARK: - Now Playing Observation
    
    func startNowPlayingObservation(timeout: TimeInterval = 8.0) {
        guard !shouldUseSpotify else { return }
        nowPlayingTimer?.invalidate()
        nowPlayingTimeoutTimer?.invalidate()
        nowPlayingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateNowPlayingInfo()
        }
        nowPlayingTimeoutTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.nowPlayingTitle.isEmpty {
                self.statusMessage = "🔧 Manual sync needed"
                self.manualSearchEnabled = true
            }
        }
    }

    private func updateNowPlayingInfo() {
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        print("[AppleMusic] 🔍 Now Playing Info: \(info?.description ?? "nil")")
        
        let title = info?[MPNowPlayingInfoPropertyTitle] as? String ?? ""
        let artist = info?[MPNowPlayingInfoPropertyArtist] as? String ?? ""
        let album = info?[MPNowPlayingInfoPropertyAlbumTitle] as? String ?? ""
        let elapsedTime = info?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? TimeInterval ?? 0
        
        print("[AppleMusic] 📊 Extracted - Title: '\(title)', Artist: '\(artist)', Album: '\(album)', Elapsed: \(elapsedTime)")
        
        if title != lastNowPlayingTitle || artist != lastNowPlayingArtist {
            print("[AppleMusic] 🎵 Song changed detected")
            self.nowPlayingTimeoutTimer?.invalidate()
            lastNowPlayingTitle = title
            lastNowPlayingArtist = artist
            self.resetStateForNewSong()
            self.nowPlayingTitle = title
            self.nowPlayingArtist = artist
            self.loadLyricsForCurrentSong()
        } else {
            print("[AppleMusic] ✅ Same song still playing")
        }
    }

    private func resetStateForNewSong() {
        // Cancel any ongoing lyrics fetch to prevent caching under wrong song
        lyricsCancellable?.cancel()
        
        self.loadedLyrics = []
        self.staticLyrics = nil
        // Don't clear currentLine if we have an active Live Activity - preserve it during transition
        if self.activity == nil {
            self.currentLine = ""
        } else {
            print("[ResetState] 📱 Preserving currentLine for Live Activity transition: '\(self.currentLine)'")
        }
        self.currentLineIndex = nil
        self.manualSyncOffset = nil
        self.manualSyncStartTime = nil
        self.simulatedPlaybackStartTime = nil
        self.isShowingSearchResults = false
        self.searchResults = []
        stopSyncing()
        // NOTE: We DON'T stop Live Activity here anymore - we update it instead!
    }

    func manualSearch(for query: String) {
        let cleanedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleanedQuery.components(separatedBy: "-").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        
        let artist = parts.count > 1 ? parts[0] : ""
        let title = parts.count > 1 ? parts.dropFirst().joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines) : cleanedQuery
        
        guard !title.isEmpty else {
            self.statusMessage = "✏️ Enter a song title"
            return
        }
        
        self.resetStateForNewSong()
        self.nowPlayingArtist = artist
        self.nowPlayingTitle = title
        self.loadLyricsForCurrentSong()
    }

    // MARK: - Local & Web Lyric Fetching with Enhanced Performance
    
    func loadLyricsForCurrentSong() {
        print("[LyricSync] 🚀 Loading lyrics with enhanced performance for: '\(nowPlayingTitle)' by '\(nowPlayingArtist)'")
        
        // Use cleaned search terms for consistent cache behavior
        let cleanedArtist = cleanSearchQuery(nowPlayingArtist)
        let cleanedTitle = cleanSearchQuery(nowPlayingTitle)
        
        print("[LyricSync] 🔍 Cache lookup with cleaned terms: '\(cleanedTitle)' by '\(cleanedArtist)'")
        
        // STEP 1: Check high-performance SQLite cache first
        if let cached = cacheManager.getCachedLyrics(artist: cleanedArtist, title: cleanedTitle) {
            print("[LyricSync] ⚡ SQLite cache hit! Loading instantly...")
            DispatchQueue.main.async {
                self.processCachedLyrics(cached)
            }
            return
        }
        
        // STEP 2: Check legacy file cache (for migration)
        if let legacyLyrics = checkLegacyFileCache() {
            print("[LyricSync] 📁 Legacy file cache hit, migrating to SQLite...")
            DispatchQueue.main.async {
                self.processLegacyLyrics(legacyLyrics)
            }
            return
        }
        
        // STEP 3: Parallel API fetching for fastest results
        fetchLyricsFromMultipleSources()
    }
    
    private func processCachedLyrics(_ result: LyricResult) {
        // Parse lyrics with standard LRC parser
        let enhancedEntries = EnhancedLRCParser.parse(result.lyrics)
        self.loadedLyrics = enhancedEntries.map { (time: $0.time, line: $0.text) }
        
        self.statusMessage = "⚡ Instant cache hit"
        self.startSyncing()
        
        // Update Live Activity with instant lyrics
        if let activity = self.activity {
            let currentLyric = self.currentLine.isEmpty ? "♪ \(self.nowPlayingTitle) - Cached lyrics loaded!" : self.currentLine
            self.updateLiveActivity(lyric: currentLyric)
        } else {
            Task { await self.smartLiveActivityUpdate() }
        }
    }
    
    private func processLegacyLyrics(_ lrcContent: String) {
        // Parse with standard LRC parser
        let enhancedEntries = EnhancedLRCParser.parse(lrcContent)
        self.loadedLyrics = enhancedEntries.map { (time: $0.time, line: $0.text) }
        
        // Migrate to SQLite cache
        let result = LyricResult(
            lyrics: lrcContent,
            source: .lrclib, // Assume LRCLib for legacy files
            hasTimestamps: lrcContent.contains("["),
            wordLevel: false
        )
        cacheManager.cacheLyrics(result, artist: cleanSearchQuery(nowPlayingArtist), title: cleanSearchQuery(nowPlayingTitle))
        
        self.statusMessage = "📁 Migrated to fast cache"
        self.startSyncing()
        
        // Update Live Activity
        if let activity = self.activity {
            let currentLyric = self.currentLine.isEmpty ? "♪ \(self.nowPlayingTitle) - Lyrics loaded!" : self.currentLine
            self.updateLiveActivity(lyric: currentLyric)
        } else {
            Task { await self.smartLiveActivityUpdate() }
        }
    }
    
    private func fetchLyricsFromMultipleSources() {
        print("[LyricSync] 🌐 Fetching from multiple sources in parallel...")
        self.statusMessage = "Searching multiple sources..."
        
        // Cancel any existing request
        lyricsCancellable?.cancel()
        
        // First, try Apple Music official lyrics if available
        Task {
            if let appleMusicLyrics = await tryAppleMusicLyrics() {
                await MainActor.run {
                    self.processAppleMusicLyrics(appleMusicLyrics)
                }
                return
            }
            
            // Fallback to third-party sources
            await MainActor.run {
                self.fetchFromThirdPartySources()
            }
        }
    }
    
    private func tryAppleMusicLyrics() async -> String? {
        print("[AppleMusic] 🎵 Attempting to get official Apple Music lyrics")
        print("[AppleMusic] 🔐 Apple Music authorized: \(appleMusicManager.isAuthorized)")
        
        // Get current Apple Music track
        guard let currentTrack = await universalMusicService.getCurrentTrack(),
              currentTrack.source == .appleMusic,
              let appleMusicSong = currentTrack.appleMusicSong else {
            print("[AppleMusic] ❌ No Apple Music track found or not Apple Music source")
            return nil
        }
        
        print("[AppleMusic] 📀 Found Apple Music track: '\(appleMusicSong.title)' by '\(appleMusicSong.artistName)'")
        
        // Check if this matches our current playing track with fuzzy matching
        let songTitle = appleMusicSong.title.lowercased().trimmingCharacters(in: .whitespaces)
        let songArtist = appleMusicSong.artistName.lowercased().trimmingCharacters(in: .whitespaces)
        let currentTitle = nowPlayingTitle.lowercased().trimmingCharacters(in: .whitespaces)
        let currentArtist = nowPlayingArtist.lowercased().trimmingCharacters(in: .whitespaces)
        
        print("[AppleMusic] 🔍 Comparing:")
        print("[AppleMusic]    Apple Music: '\(songTitle)' by '\(songArtist)'")
        print("[AppleMusic]    Now Playing: '\(currentTitle)' by '\(currentArtist)'")
        
        // More forgiving matching - check if significant parts match
        let titleMatch = songTitle.contains(currentTitle) || currentTitle.contains(songTitle) ||
                        self.calculateSimilarity(songTitle, currentTitle) > 0.8
        let artistMatch = songArtist.contains(currentArtist) || currentArtist.contains(songArtist) ||
                         self.calculateSimilarity(songArtist, currentArtist) > 0.8
        
        print("[AppleMusic] 🎯 Match results - Title: \(titleMatch), Artist: \(artistMatch)")
        
        if titleMatch && artistMatch {
            print("[AppleMusic] ✅ Track matches, attempting to get official lyrics")
            let lyrics = await appleMusicManager.getOfficialLyrics(for: appleMusicSong)
            print("[AppleMusic] 📝 Official lyrics result: \(lyrics != nil ? "Found" : "Not available (expected - MusicKit limitation)")")
            return lyrics
        }
        
        print("[AppleMusic] ❌ Track match failed")
        return nil
    }
    
    private func processAppleMusicLyrics(_ lyrics: String) {
        print("[LyricSync] 🎵 Got official Apple Music lyrics")
        
        // Cache the Apple Music result
        let result = LyricResult(
            lyrics: lyrics,
            source: .lrclib, // Use LRCLib as default source identifier
            hasTimestamps: lyrics.contains("["),
            wordLevel: false
        )
        
        cacheManager.cacheLyrics(
            result,
            artist: cleanSearchQuery(nowPlayingArtist),
            title: cleanSearchQuery(nowPlayingTitle),
            duration: nil
        )
        
        // Parse with standard LRC parser
        let enhancedEntries = EnhancedLRCParser.parse(lyrics)
        self.loadedLyrics = enhancedEntries.map { (time: $0.time, line: $0.text) }
        
        self.statusMessage = "🎵 Official Apple Music lyrics"
        
        // Haptic feedback for successful loading
        HapticManager.shared.lyricsLoaded()
        
        self.startSyncing()
        
        // Update Live Activity with official lyrics
        if let activity = self.activity {
            let currentLyric = self.currentLine.isEmpty ? "♪ \(self.nowPlayingTitle) - Official lyrics loaded!" : self.currentLine
            self.updateLiveActivity(lyric: currentLyric)
        } else {
            Task { await self.smartLiveActivityUpdate() }
        }
    }
    
    private func fetchFromThirdPartySources() {
        print("[LyricSync] 🌐 Fetching from multiple sources in parallel...")
        self.statusMessage = "Searching multiple sources..."
        
        // Cancel any existing request
        lyricsCancellable?.cancel()
        
        // Capture the current song info to prevent caching under wrong key if song changes
        let fetchArtist = self.nowPlayingArtist
        let fetchTitle = self.nowPlayingTitle
        
        lyricsCancellable = lyricsService.fetchLyrics(
            artist: fetchArtist,
            title: fetchTitle,
            duration: nil // Duration not available in SpotifyTrack
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] result in
            guard let self = self else { return }
            
            if !result.lyrics.isEmpty {
                print("[LyricSync] ✅ Got lyrics from \(result.source.rawValue)")
                
                // Cache the result for future instant loading - use captured song info
                self.cacheManager.cacheLyrics(
                    result,
                    artist: self.cleanSearchQuery(fetchArtist),
                    title: self.cleanSearchQuery(fetchTitle),
                    duration: nil // Duration not available in SpotifyTrack
                )
                
                // Parse with standard LRC parser
                let enhancedEntries = EnhancedLRCParser.parse(result.lyrics)
                self.loadedLyrics = enhancedEntries.map { (time: $0.time, line: $0.text) }
                
                self.statusMessage = "🌐 Live from \(result.source.rawValue)"
                
                // Haptic feedback for successful loading
                HapticManager.shared.lyricsLoaded()
                
                // Auto-start if we have playback info
                let nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo
                let elapsedTime = nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? TimeInterval ?? 0
                
                // For Apple Music, also check if we have track info and playback state
                let hasAppleMusicInfo = !self.nowPlayingTitle.isEmpty && !self.nowPlayingArtist.isEmpty
                let appleMusicPlaybackTime = self.shouldUseSpotify ? 0 : (self.universalMusicService.playbackTime > 0 ? self.universalMusicService.playbackTime : 0)
                
                // Auto-sync if we have valid playback time from either source
                if elapsedTime > 0 || appleMusicPlaybackTime > 0 {
                    // We have real playback time, start syncing immediately
                    if elapsedTime > 0 {
                        self.setLyricSyncOffset(milliseconds: Int(elapsedTime * 1000))
                    } else if appleMusicPlaybackTime > 0 {
                        self.setLyricSyncOffset(milliseconds: Int(appleMusicPlaybackTime * 1000))
                    }
                    self.startSyncing()
                    self.statusMessage = "🎯 Perfect sync"
                } else if hasAppleMusicInfo && self.universalMusicService.playbackState == .playing {
                    // Apple Music is playing but we don't have precise time yet - start from beginning
                    self.simulatedPlaybackStartTime = Date()
                    self.startSyncing()
                    self.statusMessage = "🎼 Syncing from start"
                } else {
                    // No reliable playback time available - manual sync needed
                    self.simulatedPlaybackStartTime = Date()
                    self.statusMessage = "Tap a line to sync."
                }
                
                self.startSyncing()
                
                // Update Live Activity with new lyrics
                if let activity = self.activity {
                    let currentLyric = self.currentLine.isEmpty ? "♪ \(self.nowPlayingTitle) - Lyrics loaded!" : self.currentLine
                    self.updateLiveActivity(lyric: currentLyric)
                } else {
                    Task { await self.smartLiveActivityUpdate() }
                }
                
                // Save to legacy file system for compatibility (can be removed later)
                self.saveLyricsToFile(lrcContent: result.lyrics, for: fetchTitle, artist: fetchArtist)
                
            } else {
                print("[LyricSync] ❌ No lyrics found from any source")
                
                // Try retry mechanism for failed fetches
                self.retryLyricsFetch(retryCount: 0)
            }
        }
    }
    
    /// Retry lyrics fetching with exponential backoff
    private func retryLyricsFetch(retryCount: Int, maxRetries: Int = 2) {
        guard retryCount < maxRetries else {
            print("[Retry] ❌ Max retries (\(maxRetries)) exceeded, giving up")
            
            // Provide more helpful error messages after all retries fail
            if shouldUseSpotify && !SpotifyManager.shared.isLoggedIn {
                self.statusMessage = "⚠️ Connect Spotify for better lyrics"
            } else if !shouldUseSpotify && !appleMusicManager.isAuthorized {
                self.statusMessage = "⚠️ Authorize Apple Music for official lyrics"
            } else {
                self.statusMessage = "🤷‍♂️ No lyrics available - try manual search"
                self.manualSearchEnabled = true
            }
            
            self.autoSelectedFirstResult = false
            
            // Clear any stale lyrics data
            self.loadedLyrics = []
            self.currentLine = ""
            self.currentLineIndex = nil
            
            return
        }
        
        let delaySeconds = pow(2.0, Double(retryCount)) // Exponential backoff: 1s, 2s, 4s...
        print("[Retry] 🔄 Retrying lyrics fetch (attempt \(retryCount + 1)/\(maxRetries + 1)) after \(delaySeconds)s delay")
        
        self.statusMessage = "🔄 Retrying... (\(retryCount + 1)/\(maxRetries + 1))"
        
        DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds) { [weak self] in
            guard let self = self else { return }
            
            // Check if song changed during retry delay
            if self.nowPlayingTitle != self.nowPlayingTitle || self.nowPlayingArtist != self.nowPlayingArtist {
                print("[Retry] ❌ Song changed during retry delay, aborting")
                return
            }
            
            // Try fetching again
            self.fetchFromThirdPartySources()
        }
    }
    
    private func checkLegacyFileCache() -> String? {
        let filename = filenameFor(title: nowPlayingTitle, artist: nowPlayingArtist)
        guard let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        
        let lyricsFolderURL = documentsURL.appendingPathComponent("Lyrics")
        let fileURL = lyricsFolderURL.appendingPathComponent("\(filename).lrc")
        
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let fileAttributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
                if let modificationDate = fileAttributes[FileAttributeKey.modificationDate] as? Date {
                    let daysSinceLastAccess = Calendar.current.dateComponents([.day], from: modificationDate, to: Date()).day ?? 0
                    
                    if daysSinceLastAccess <= 30 {
                        // File is fresh, load from cache
                        if let lrcContent = try? String(contentsOf: fileURL) {
                            // Update access time
                            try? FileManager.default.setAttributes([FileAttributeKey.modificationDate: Date()], ofItemAtPath: fileURL.path)
                            return lrcContent
                        }
                    } else {
                        // File is expired, remove it
                        try? FileManager.default.removeItem(at: fileURL)
                    }
                }
            } catch {
                print("[LyricSync] Error checking legacy file: \(error)")
            }
        }
        
        return nil
    }
    
    func selectSearchResult(_ result: LrclibSearchResult) {
        self.isShowingSearchResults = false
        self.statusMessage = "Fetching..."
        
        Task {
            if let lrcContent = await WebLyricsFetcher.fetchLrcContent(for: result.id) {
                let parsedLyrics = WebLyricsFetcher.parseLRC(lrcContent)
                
                await MainActor.run {
                    self.nowPlayingTitle = result.name
                    self.nowPlayingArtist = result.artistName
                    self.loadedLyrics = parsedLyrics
                    self.statusMessage = "Loaded!"
                    
                    // Premium haptic feedback for successful lyrics loading
                    HapticManager.shared.lyricsLoaded()
                    
                    if MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? TimeInterval ?? 0 <= 0 {
                        // For Apple Music, also check if we have track info and playback state
                        let hasAppleMusicInfo = !self.nowPlayingTitle.isEmpty && !self.nowPlayingArtist.isEmpty
                        
                        if hasAppleMusicInfo && self.universalMusicService.playbackState == .playing {
                            // Apple Music is playing but we don't have precise time yet - start from beginning
                            self.simulatedPlaybackStartTime = Date()
                            self.startSyncing()
                            self.statusMessage = "🎼 Syncing from start"
                        } else {
                            // No reliable playback time available - manual sync needed
                            self.simulatedPlaybackStartTime = Date()
                            self.statusMessage = "Tap a line to sync."
                        }
                    }
                    
                    self.startSyncing()
                }
                
                // GENTLE UPDATE: Just update current lyric instead of aggressive smart update
                if let activity = self.activity {
                    let currentLyric = self.currentLine.isEmpty ? "♪ \(self.nowPlayingTitle) - Lyrics loaded!" : self.currentLine
                    self.updateLiveActivity(lyric: currentLyric)
                    print("[LyricsLoaded] ✅ Updated Live Activity with loaded lyrics")
                } else {
                    // Only use smart update if no existing activity
                    await self.smartLiveActivityUpdate()
                }
                self.saveLyricsToFile(lrcContent: lrcContent, for: result.name, artist: result.artistName)
            } else {
                await MainActor.run {
                    self.statusMessage = "Failed to fetch lyrics. Please try another selection."
                    self.isShowingSearchResults = true  // Show search results again
                }
            }
        }
    }

    private func tryAutoSelectFirstResult(results: [LrclibSearchResult]) {
        guard let firstResult = results.first else { return }
        self.isShowingSearchResults = false
        self.statusMessage = "Fetching lyrics..."
        Task {
            if let lrcContent = await WebLyricsFetcher.fetchLrcContent(for: firstResult.id) {
                let parsedLyrics = WebLyricsFetcher.parseLRC(lrcContent)
                self.nowPlayingTitle = firstResult.name
                self.nowPlayingArtist = firstResult.artistName
                self.loadedLyrics = parsedLyrics
                self.statusMessage = "Lyrics loaded!"
                if MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? TimeInterval ?? 0 <= 0 {
                    self.simulatedPlaybackStartTime = Date()
                    self.statusMessage = "Starting from beginning. Tap a line to sync."
                }
                self.startSyncing()
                // GENTLE UPDATE: Just update current lyric instead of aggressive smart update
                if let activity = self.activity {
                    let currentLyric = self.currentLine.isEmpty ? "♪ \(self.nowPlayingTitle) - Lyrics loaded!" : self.currentLine
                    self.updateLiveActivity(lyric: currentLyric)
                    print("[AutoLyricsLoaded] ✅ Updated Live Activity with auto-loaded lyrics")
                } else {
                    // Only use smart update if no existing activity
                    await self.smartLiveActivityUpdate()
                }
                self.saveLyricsToFile(lrcContent: lrcContent, for: firstResult.name, artist: firstResult.artistName)
            } else {
                self.searchResults = results
                self.isShowingSearchResults = true
                self.statusMessage = "Auto-selection failed. Please select the correct version."
                self.autoSelectedFirstResult = false
            }
        }
    }

    private func saveLyricsToFile(lrcContent: String, for title: String, artist: String) {
        let fileName = filenameFor(title: title, artist: artist)
        guard let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            print("Could not access the documents directory.")
            return
        }
        
        let lyricsDirectory = documentsDirectory.appendingPathComponent("Lyrics", isDirectory: true)
        
        if !FileManager.default.fileExists(atPath: lyricsDirectory.path) {
            do {
                try FileManager.default.createDirectory(at: lyricsDirectory, withIntermediateDirectories: true, attributes: nil)
            } catch {
                print("Failed to create Lyrics directory: \(error)")
                return
            }
        }
        
        let fileURL = lyricsDirectory.appendingPathComponent("\(fileName).lrc")
        
        if FileManager.default.fileExists(atPath: fileURL.path) {
            print("Lyric file already exists for '\(fileName)'. Skipping save.")
            return
        }

        do {
            try lrcContent.write(to: fileURL, atomically: true, encoding: .utf8)
            print("Successfully saved lyrics to: \(fileURL.path)")
        } catch {
            print("Failed to write lyrics file: \(error)")
        }
    }

    // MARK: - NEW Live Activity System (Prevents Stacking)
    private func startFreshLiveActivityForSongChange() async {
        let appState = UIApplication.shared.applicationState
        print("[NewLiveActivity] 🚀 Starting fresh Live Activity for song change [App: \(appState == .active ? "foreground" : "background")]")
        
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { 
            print("[NewLiveActivity] ❌ Live Activities not enabled")
            return 
        }
        
        guard !nowPlayingTitle.isEmpty && !nowPlayingArtist.isEmpty else {
            print("[NewLiveActivity] ❌ Missing song info: title='\(nowPlayingTitle)', artist='\(nowPlayingArtist)'")
            return
        }

        // Create NEW Live Activity with unique ID (prevents stacking)
        let uniqueID = UUID().uuidString
        print("[NewLiveActivity] 🔑 Generated unique ID: \(uniqueID)")
        let newAttributes = LyricAttributes(
            appName: "Lyracalise",
            uniqueID: uniqueID
        )
        let initialState = LyricAttributes.ContentState(
            currentLyric: currentLine.isEmpty ? "♪ \(nowPlayingTitle)" : currentLine,
            songTitle: nowPlayingTitle,
            artist: nowPlayingArtist,
            timestamp: Date()
        )

        do {
            print("[NewLiveActivity] 🔄 Creating NEW Live Activity with ID: \(uniqueID)")
            
            // FIRST: Stop ALL existing Live Activities immediately to prevent stacking
            if let oldActivity = self.activity {
                print("[NewLiveActivity] 🛑 IMMEDIATELY stopping old Live Activity to prevent stacking")
                await oldActivity.end(nil, dismissalPolicy: .immediate)
                self.activity = nil
            }
            
            // Also end any other potential activities that might be running
            for activity in Activity<LyricAttributes>.activities {
                print("[NewLiveActivity] 🧹 Cleaning up existing activity")
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            
            // Small delay to ensure cleanup
            try? await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds
            
            // THEN: Create new activity
            let newActivity = try Activity<LyricAttributes>.request(
                attributes: newAttributes,
                content: .init(state: initialState, staleDate: nil)
            )
            
            self.activity = newActivity
            print("[NewLiveActivity] ✅ NEW Live Activity created successfully with ID: \(uniqueID)")
            
        } catch {
            print("[NewLiveActivity] ❌ Error creating new Live Activity: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Smart Live Activity Updates (No Recreation Needed!)
    private func updateLiveActivityForNewSong() async {
        print("[SmartUpdate] 🎵 Updating Live Activity with new song: '\(nowPlayingTitle)' by '\(nowPlayingArtist)'")
        
        guard let activity = self.activity else {
            print("[SmartUpdate] ❌ No existing Live Activity to update")
            // Mark that we need to restart Live Activity when app becomes active
            self.needsLiveActivityRestart = true
            return
        }
        
        // Create transitional state showing new song info while lyrics load
        let transitionLyric: String
        if currentLine.isEmpty {
            transitionLyric = "♪ \(nowPlayingTitle) - Loading lyrics..."
        } else {
            // Keep current lyric if we have one during transition
            transitionLyric = currentLine
        }
        
        let newState = LyricAttributes.ContentState(
            currentLyric: transitionLyric,
            songTitle: nowPlayingTitle,
            artist: nowPlayingArtist,
            timestamp: Date()
        )
        
        do {
            // Update the existing Live Activity - this works even in background!
            await activity.update(.init(state: newState, staleDate: nil))
            print("[SmartUpdate] ✅ Live Activity updated successfully with new song!")
            // Clear restart flag since update was successful
            needsLiveActivityRestart = false
        } catch {
            print("[SmartUpdate] ❌ Error updating Live Activity: \(error.localizedDescription)")
            // Live Activity may have become invalid - clear our reference and mark for restart
            self.activity = nil
            self.needsLiveActivityRestart = true
            print("[SmartUpdate] 🔄 Will restart Live Activity when app becomes active")
        }
    }
    
    // MARK: - Live Activity & Widget
    private func forceStartLiveActivityForNewSong() async {
        print("[LiveActivity] Force starting Live Activity for new song")
        
        // Always stop any existing activity first
        await stopLiveActivity()
        
        // Wait a moment to ensure cleanup
        try? await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds
        
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { 
            print("[LiveActivity] Live Activities not enabled")
            return 
        }
        
        guard !nowPlayingTitle.isEmpty && !nowPlayingArtist.isEmpty else {
            print("[LiveActivity] Missing song info: title='\(nowPlayingTitle)', artist='\(nowPlayingArtist)'")
            return
        }

        let attributes = LyricAttributes(
            appName: "Lyracalise",
            uniqueID: UUID().uuidString
        )
        let initialState = LyricAttributes.ContentState(
            currentLyric: currentLine.isEmpty ? "♪ \(nowPlayingTitle)" : currentLine,
            songTitle: nowPlayingTitle,
            artist: nowPlayingArtist,
            timestamp: Date()
        )

        do {
            activity = try Activity<LyricAttributes>.request(
                attributes: attributes,
                content: .init(state: initialState, staleDate: nil)
            )
            print("[LiveActivity] ✅ Successfully started Live Activity for: '\(nowPlayingTitle)' by '\(nowPlayingArtist)'")
        } catch {
            print("[LiveActivity] ❌ Error starting Live Activity: \(error.localizedDescription)")
            // Try again after a short delay
            try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds
            do {
                activity = try Activity<LyricAttributes>.request(
                    attributes: attributes,
                    content: .init(state: initialState, staleDate: nil)
                )
                print("[LiveActivity] ✅ Retry successful for: '\(nowPlayingTitle)'")
            } catch {
                print("[LiveActivity] ❌ Retry failed: \(error.localizedDescription)")
            }
        }
    }
    
    /// Smart Live Activity management - either updates existing or creates new one
    private func smartLiveActivityUpdate() async {
        print("[SmartLiveActivity] 🧠 Smart update called - existing activity: \(activity != nil)")
        
        if let existingActivity = activity {
            // Check if the activity is still valid
            if existingActivity.activityState == .active {
                print("[SmartLiveActivity] ✅ Updating existing valid Live Activity")
                await updateLiveActivityForNewSong()
            } else {
                print("[SmartLiveActivity] 🔄 Existing activity is stale, creating new one")
                self.activity = nil
                // Clean up only when we know we need to recreate
                await cleanupAllLiveActivities()
                await startLiveActivity()
            }
        } else {
            print("[SmartLiveActivity] 🆕 No existing activity, creating new one")
            // Clean up any orphaned activities before creating new one
            await cleanupAllLiveActivities()
            await startLiveActivity()
        }
    }
    
    /// Cleanup all Live Activities to prevent stacking
    private func cleanupAllLiveActivities() async {
        print("[Cleanup] 🧹 Cleaning up all Live Activities to prevent stacking")
        
        // End our tracked activity first
        if let currentActivity = self.activity {
            await currentActivity.end(nil, dismissalPolicy: .immediate)
            self.activity = nil
        }
        
        // End any other activities that might be running
        let allActivities = Activity<LyricAttributes>.activities
        for activity in allActivities {
            print("[Cleanup] 🗑️ Ending orphaned activity: \(activity.id)")
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        
        print("[Cleanup] ✅ All Live Activities cleaned up")
    }
    
    /// Handle app termination - clean up widget data
    private func handleAppTermination() {
        print("[Termination] 💀 App terminating - cleaning up widget data")
        
        if let sharedDefaults = UserDefaults(suiteName: "group.com.vishnu.lyracalise") {
            // Set termination flag so widgets know app was closed
            sharedDefaults.set(Date(), forKey: "appTerminationTime")
            sharedDefaults.set(false, forKey: "isActive")
            sharedDefaults.set(false, forKey: "appIsActive")
            
            // Don't clear lyric data completely, but mark as stale
            sharedDefaults.set("App terminated", forKey: "terminationReason")
        }
        
        // End Live Activities gracefully 
        Task {
            await stopLiveActivity()
        }
    }
    
    private func startLiveActivity() async {
        print("[LiveActivity] startLiveActivity called - isStopped: \(isStopped), title: '\(nowPlayingTitle)', artist: '\(nowPlayingArtist)'")
        
        // SMART: If we have an existing activity, just update it instead of recreating
        if let existingActivity = activity {
            print("[LiveActivity] 🔄 Existing activity found, updating instead of recreating")
            await updateLiveActivityForNewSong()
            return
        }
        
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { 
            print("[LiveActivity] ❌ Live Activities not enabled")
            return 
        }
        
        guard !nowPlayingTitle.isEmpty && !nowPlayingArtist.isEmpty else {
            print("[LiveActivity] ❌ Missing song info for Live Activity: title='\(nowPlayingTitle)', artist='\(nowPlayingArtist)'")
            return
        }

        let attributes = LyricAttributes(
            appName: "Lyracalise",
            uniqueID: UUID().uuidString
        )
        let initialState = LyricAttributes.ContentState(
            currentLyric: currentLine.isEmpty ? "♪ Loading lyrics..." : currentLine,
            songTitle: nowPlayingTitle,
            artist: nowPlayingArtist,
            timestamp: Date()
        )

        do {
            print("[LiveActivity] 🔄 Requesting Live Activity for: '\(nowPlayingTitle)' by '\(nowPlayingArtist)'")
            activity = try Activity<LyricAttributes>.request(
                attributes: attributes,
                content: .init(state: initialState, staleDate: nil)
            )
            print("[LiveActivity] ✅ Live Activity started successfully!")
            // Clear restart flag since we successfully created a Live Activity
            needsLiveActivityRestart = false
        } catch {
            print("[LiveActivity] ❌ Error requesting Live Activity: \(error.localizedDescription)")
        }
    }

    private func updateLiveActivity(lyric: String) {
        let displayLyric: String
        if syncState == .paused && !lyric.hasPrefix("⏸️") {
            displayLyric = "⏸️ \(lyric)"
        } else {
            displayLyric = lyric
        }
        
        let state = LyricAttributes.ContentState(
            currentLyric: displayLyric,
            songTitle: nowPlayingTitle,
            artist: nowPlayingArtist,
            timestamp: Date()
        )
        Task {
            await activity?.update(.init(state: state, staleDate: nil))
        }
        updateWidgetSharedData()
    }

    private func stopLiveActivity() async {
        await activity?.end(nil, dismissalPolicy: .immediate)
        activity = nil
    }

    private func updateWidgetSharedData() {
        if let sharedDefaults = UserDefaults(suiteName: "group.com.vishnu.lyracalise") {
            let timestamp = Date()
            
            // Include pause state in the lyric display
            let displayLyric: String
            if syncState == .paused {
                displayLyric = currentLine.isEmpty ? "⏸️ Paused" : "⏸️ \(currentLine)"
            } else {
                displayLyric = currentLine.isEmpty ? "" : currentLine
            }
            
            // Ensure we always have valid data
            let finalLyric = displayLyric.isEmpty ? (isStopped ? "" : "♪ Loading lyrics...") : displayLyric
            let finalTitle = nowPlayingTitle.isEmpty ? "" : nowPlayingTitle
            let finalArtist = nowPlayingArtist.isEmpty ? "" : nowPlayingArtist
            
            sharedDefaults.set(finalLyric, forKey: "currentLyric")
            sharedDefaults.set(finalTitle, forKey: "songTitle")
            sharedDefaults.set(finalArtist, forKey: "artist")
            sharedDefaults.set(timestamp, forKey: "lastUpdateTime")
            sharedDefaults.set(syncState.rawValue, forKey: "syncState") // Track sync state
            sharedDefaults.set(!isStopped, forKey: "isActive") // Track if app is active
            sharedDefaults.set(syncState == .paused, forKey: "isPaused") // Explicit pause state
            
            // AGGRESSIVE: Set flags to help widgets detect fresh data
            sharedDefaults.set(true, forKey: "hasNewData") // Signal fresh update
            sharedDefaults.set(UIApplication.shared.applicationState == .active, forKey: "appIsActive") // App state
            
            // Track successful update
            lastSuccessfulUpdate = timestamp
            
            // TRIPLE force widget updates for maximum compatibility
            WidgetCenter.shared.reloadAllTimelines()
            
            // Force reload specific widget kinds if needed
            WidgetCenter.shared.reloadTimelines(ofKind: "lyric_widget")
            
            print("[LyricSyncManager] 🔄 Widget update - Active: \(!isStopped), Lyric: '\(finalLyric)', Title: '\(finalTitle)', Artist: '\(finalArtist)', State: \(syncState.rawValue)")
        }
    }

    func stopAll(showStopped: Bool = true) {
        print("[Stop] 🛑 Stopping all lyric sync")
        
        // Premium haptic feedback for session end
        HapticManager.shared.sessionEnded()
        
        isStopped = true
        
        // Stop all timers
        spotifyTimer?.invalidate()
        spotifyTimer = nil
        nowPlayingTimer?.invalidate()
        nowPlayingTimer = nil
        nowPlayingTimeoutTimer?.invalidate()
        nowPlayingTimeoutTimer = nil
        stopSyncing()
        
        // Stop Live Activity
        Task { await stopLiveActivity() }

        // Clear widget data
        if let sharedDefaults = UserDefaults(suiteName: "group.com.vishnu.lyracalise") {
            sharedDefaults.removeObject(forKey: "currentLyric")
            sharedDefaults.removeObject(forKey: "songTitle")
            sharedDefaults.removeObject(forKey: "artist")
            sharedDefaults.set(false, forKey: "isActive")
            sharedDefaults.set(false, forKey: "appIsActive")
            sharedDefaults.removeObject(forKey: "appTerminationTime")
            sharedDefaults.removeObject(forKey: "terminationReason")
            WidgetCenter.shared.reloadAllTimelines()
        }

        // Reset sync state
        self.syncState = .stopped
        self.currentLine = ""
        self.currentLineIndex = nil
        self.manualSyncOffset = nil
        self.manualSyncStartTime = nil
        self.simulatedPlaybackStartTime = nil
        self.nowPlayingTrackID = nil
        self.lastProgressMs = nil
        
        if showStopped {
            self.statusMessage = "Stopped. Press Start to resume."
        }
    }
    
    func stopAllLyricSync() {
        stopAll()
    }

    // MARK: - Spotify Observation
    private func startSpotifyObservation() {
        spotifyTimer?.invalidate()
        
        // More aggressive intervals - faster background detection
        let interval: TimeInterval = UIApplication.shared.applicationState == .active ? 0.5 : 2.0 // Changed from 1.0 to 2.0 for background
        
        print("[SpotifyObservation] 🔄 Starting observation with \(interval)s interval [App: \(UIApplication.shared.applicationState == .active ? "foreground" : "background")]")
        
        spotifyTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self = self, !self.isStopped else { return }
            
            // Check for stale data periodically
            self.checkForStaleData()
            
            // Always renew background task to stay alive longer
            if UIApplication.shared.applicationState != .active {
                self.startBackgroundTask()
            }
            
            // Use background session when app is not active
            if UIApplication.shared.applicationState != .active {
                print("[Background] 🌙 App in background, using background session")
                BackgroundSessionManager.shared.fetchCurrentTrackInBackground { track in
                    if let track = track {
                        print("[Background] 🎵 Background track detected: \(track.name)")
                        self.debounceWorkItem?.cancel()
                        let workItem = DispatchWorkItem { 
                            print("[Background] 🔄 Processing background track change")
                            self.handleSpotifyState(track: track) 
                        }
                        self.debounceWorkItem = workItem
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: workItem) // Faster debounce
                    } else {
                        print("[Background] ❌ No background track detected")
                        self.syncState = .waiting
                        self.statusMessage = "Waiting for Spotify..."
                    }
                }
            } else {
                // Use regular session when app is active
                SpotifyManager.shared.fetchCurrentTrack { track in
                    if let track = track {
                        self.debounceWorkItem?.cancel()
                        let workItem = DispatchWorkItem { self.handleSpotifyState(track: track) }
                        self.debounceWorkItem = workItem
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: workItem) // Faster debounce
                    } else {
                        self.syncState = .waiting
                        self.statusMessage = "Waiting for Spotify..."
                    }
                }
            }
        }
    }

    private func handleSpotifyState(track: SpotifyTrack) {
        let appState = UIApplication.shared.applicationState
        print("[HandleState] 📱 App state: \(appState == .active ? "active" : appState == .background ? "background" : "inactive")")
        
        self.currentTrack = track
        let trackIDChanged = self.nowPlayingTrackID != track.id
        let isPlaying = track.isPlaying ?? true
        let currentProgress = track.progressMs ?? 0
        
        if trackIDChanged {
            print("[LyricSyncManager] Song changed: \(track.name) by \(track.artist) [App: \(appState == .active ? "foreground" : "background")]")
            
            // Auto-restart on song change (same as pressing Start button)
            self.isStopped = false
            
            // First update the song info
            self.nowPlayingTitle = track.name
            self.nowPlayingArtist = track.artist
            self.nowPlayingTrackID = track.id
            self.lastProgressMs = currentProgress
            self.syncState = isPlaying ? .playing : .paused
            
            // Reset state and stop old Live Activity
            self.resetStateForNewSong()
            
            // Load lyrics and start syncing
            self.loadLyricsForCurrentSong()
            self.setLyricSyncOffset(milliseconds: currentProgress)
            self.statusMessage = ""
            
            // SMART APPROACH: Update existing Live Activity instead of creating new ones
            Task { 
                let appState = UIApplication.shared.applicationState
                print("[LyricSyncManager] Song changed - App state: \(appState == .active ? "foreground" : "background")")
                
                if self.activity != nil {
                    // We have an existing Live Activity - just update it with new song info!
                    print("[LyricSyncManager] 🔄 Updating existing Live Activity with new song")
                    await self.updateLiveActivityForNewSong()
                } else {
                    // No Live Activity exists - create one (but only if in foreground)
                    if appState == .active {
                        print("[LyricSyncManager] 🆕 Creating new Live Activity (foreground)")
                        await self.startLiveActivity()
                    } else {
                        print("[LyricSyncManager] ⏳ Cannot create Live Activity in background - will create when app returns to foreground")
                    }
                }
            }
            return
        }
        
        if let last = self.lastProgressMs, abs(currentProgress - last) > 2000 {
            self.syncState = .seeking
            self.setLyricSyncOffset(milliseconds: currentProgress)
        }
        self.lastProgressMs = currentProgress
        
        switch (self.syncState, isPlaying) {
        case (.playing, false):
            print("[LyricSync] 🎵➡️⏸️ Music paused - pausing lyrics")
            HapticManager.shared.musicPaused()
            self.syncState = .paused
            self.pauseLyricTimer(at: currentProgress)
        case (.paused, true), (.seeking, true), (.waiting, true), (.stopped, true):
            print("[LyricSync] ⏸️➡️🎵 Music resumed - resuming lyrics")
            HapticManager.shared.musicResumed()
            self.syncState = .playing
            self.setLyricSyncOffset(milliseconds: currentProgress)
            self.startSyncing()
        case (.paused, false):
            print("[LyricSync] ⏸️ Music still paused - keeping lyrics paused")
            // Keep paused, no action needed
        case (.playing, true):
            // Already playing, just update offset if needed
            if abs(currentProgress - (lastProgressMs ?? 0)) > 1000 {
                print("[LyricSync] 🎵 Music playing - updating sync offset")
                self.setLyricSyncOffset(milliseconds: currentProgress)
            }
        default:
            break
        }
        
        if currentProgress == 0 && !isPlaying {
            stopAll()
        }
    }

    private func pauseLyricTimer(at progressMs: Int) {
        print("[LyricSync] ⏸️ Pausing lyrics at \(progressMs)ms")
        stopSyncing()
        self.manualSyncOffset = Double(progressMs) / 1000.0
        self.manualSyncStartTime = nil
        
        // Update widgets and Live Activity to show paused state
        updateWidgetSharedData()
        let pausedLyric = currentLine.isEmpty ? "⏸️ Paused" : "⏸️ \(currentLine)"
        updateLiveActivity(lyric: pausedLyric)
    }

    private func setLyricSyncOffset(milliseconds: Int) {
        self.manualSyncOffset = Double(milliseconds) / 1000.0
        self.manualSyncStartTime = Date()
    }
    
    private func filenameFor(title: String?, artist: String?) -> String {
        let cleanTitle = title?.replacingOccurrences(of: "[^a-zA-Z0-9 ]", with: "", options: .regularExpression) ?? ""
        let cleanArtist = artist?.replacingOccurrences(of: "[^a-zA-Z0-9 ]", with: "", options: .regularExpression) ?? ""
        return "\(cleanArtist) - \(cleanTitle)"
    }
    
    // MARK: - Privacy Education & Background Location
    
    func dismissPrivacyEducation() {
        UserDefaults.standard.set(true, forKey: "hasSeenPrivacyEducation")
        showPrivacyEducation = false
        
        // Check if location permission was granted for background execution
        if locationManager.hasBackgroundLocationPermission {
            print("[Privacy] ✅ Background location enabled - app can sync lyrics for hours")
        } else {
            print("[Privacy] ⚠️ Background location not enabled - lyrics sync limited to ~30 seconds")
        }
    }
    
    var hasBackgroundLocationPermission: Bool {
        return locationManager.hasBackgroundLocationPermission
    }
    
    var locationPermissionStatus: String {
        return locationManager.permissionStatus
    }
    
    // MARK: - Cache Management
    
    /// Cleans up expired lyrics cache files (not accessed in 30 days)
    func cleanExpiredCache() {
        guard let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        
        let lyricsFolderURL = documentsURL.appendingPathComponent("Lyrics")
        
        guard FileManager.default.fileExists(atPath: lyricsFolderURL.path) else {
            return
        }
        
        do {
            let files = try FileManager.default.contentsOfDirectory(at: lyricsFolderURL, includingPropertiesForKeys: [.contentModificationDateKey], options: [])
            let cutoffDate = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
            
            for fileURL in files {
                if let resourceValues = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]),
                   let modificationDate = resourceValues.contentModificationDate,
                   modificationDate < cutoffDate {
                    try FileManager.default.removeItem(at: fileURL)
                    print("[Cache] 🗑️ Removed unused cache file (last accessed \(Calendar.current.dateComponents([.day], from: modificationDate, to: Date()).day ?? 0) days ago): \(fileURL.lastPathComponent)")
                }
            }
        } catch {
            print("[Cache] ⚠️ Error cleaning cache: \(error)")
        }
    }
    
    // MARK: - Search Query Cleaning (Match LyricsService behavior)
    
    private func cleanSearchQuery(_ query: String) -> String {
        return query
            .replacingOccurrences(of: " - ", with: " ")
            .replacingOccurrences(of: " (feat.", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " (ft.", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " feat.", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " ft.", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " featuring", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: ")", with: "")
            .replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
            .trimmingCharacters(in: .whitespaces)
    }
    @Published var showingManualTiming: Bool = false
    private var originalLyrics: [LyricEntry] = []
    
    func showManualTimingEditor() {
        // Save original lyrics for potential reset
        originalLyrics = loadedLyrics
        showingManualTiming = true
    }
    
    func updateLyricTiming(at index: Int, to newTime: TimeInterval) {
        guard loadedLyrics.indices.contains(index) else { return }
        
        loadedLyrics[index].time = newTime
        
        // Sort lyrics by time to maintain proper order
        loadedLyrics.sort { $0.time < $1.time }
        
        // Update current line index if needed
        if let currentIndex = currentLineIndex,
           currentIndex < loadedLyrics.count {
            // Find the current line after sorting
            let currentLine = loadedLyrics[currentIndex].line
            if let newIndex = loadedLyrics.firstIndex(where: { $0.line == currentLine }) {
                currentLineIndex = newIndex
            }
        }
    }
    
    func applyGlobalTimingOffset(_ offset: TimeInterval) {
        for i in loadedLyrics.indices {
            loadedLyrics[i].time = max(0, loadedLyrics[i].time + offset)
        }
    }
    
    func saveManualTimingAdjustments() {
        // Convert back to LRC format and save
        let lrcContent = generateLRCContent(from: loadedLyrics)
        
        // Cache the updated lyrics
        let result = LyricResult(
            lyrics: lrcContent,
            source: .lrclib,
            hasTimestamps: true,
            wordLevel: false
        )
        
        cacheManager.cacheLyrics(
            result,
            artist: cleanSearchQuery(nowPlayingArtist),
            title: cleanSearchQuery(nowPlayingTitle),
            duration: nil
        )
        
        // Also save to legacy file for compatibility
        saveLyricsToFile(lrcContent: lrcContent, for: nowPlayingTitle, artist: nowPlayingArtist)
        
        statusMessage = "✏️ Manual timing saved"
        showingManualTiming = false
    }
    
    func cancelManualTimingAdjustments() {
        // Restore original lyrics
        loadedLyrics = originalLyrics
        showingManualTiming = false
    }
    
    private func generateLRCContent(from lyrics: [LyricEntry]) -> String {
        var lrcLines: [String] = []
        
        // Add metadata
        lrcLines.append("[ti:\\(nowPlayingTitle)]")
        lrcLines.append("[ar:\\(nowPlayingArtist)]")
        lrcLines.append("[by:Lyracalise - Manual Timing]")
        lrcLines.append("")
        
        // Add timed lyrics
        for lyric in lyrics {
            let minutes = Int(lyric.time) / 60
            let seconds = lyric.time.truncatingRemainder(dividingBy: 60)
            let timeTag = String(format: "[%02d:%05.2f]", minutes, seconds)
            lrcLines.append("\(timeTag)\(lyric.line)")
        }
        
        return lrcLines.joined(separator: "\\n")
    }
    
    /// Check Apple Music authorization status and request if needed
    private func checkAppleMusicStatus() {
        print("[AppleMusic] 🔍 Checking Apple Music status")
        print("[AppleMusic] 🔐 Current authorization: \(appleMusicManager.isAuthorized ? "Authorized" : "Not authorized")")
        
        if !appleMusicManager.isAuthorized {
            print("[AppleMusic] ⚠️ Apple Music not authorized, requesting authorization")
            Task {
                let authorized = await appleMusicManager.requestMusicAuthorization()
                print("[AppleMusic] 📋 Authorization result: \(authorized ? "Granted" : "Denied")")
                
                if authorized {
                    print("[AppleMusic] ✅ Apple Music authorized, can now access official lyrics")
                } else {
                    print("[AppleMusic] ❌ Apple Music authorization denied")
                }
            }
        } else {
            print("[AppleMusic] ✅ Apple Music already authorized")
        }
    }
    
    private func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
        let s1Array = Array(s1)
        let s2Array = Array(s2)
        
        var dp = Array(repeating: Array(repeating: 0, count: s2Array.count + 1), count: s1Array.count + 1)
        
        for i in 0...s1Array.count {
            dp[i][0] = i
        }
        
        for j in 0...s2Array.count {
            dp[0][j] = j
        }
        
        for i in 1...s1Array.count {
            for j in 1...s2Array.count {
                if s1Array[i-1] == s2Array[j-1] {
                    dp[i][j] = dp[i-1][j-1]
                } else {
                    dp[i][j] = min(dp[i-1][j], dp[i][j-1], dp[i-1][j-1]) + 1
                }
            }
        }
        
        return dp[s1Array.count][s2Array.count]
    }
    
    private func calculateSimilarity(_ s1: String, _ s2: String) -> Double {
        let distance = levenshteinDistance(s1, s2)
        let maxLength = max(s1.count, s2.count)
        return maxLength == 0 ? 1.0 : 1.0 - Double(distance) / Double(maxLength)
    }
}
