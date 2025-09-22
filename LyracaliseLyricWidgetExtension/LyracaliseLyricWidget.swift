//
//  LyricEntry.swif            LyricEntry(date: Date(), lyric: "Sample lyric line", previousLyric: "Previous line", nextLyric: "Next line", songTitle: "Sample Song", artist: "Sample Artist")
//  Lyracalise
//
//  Created by Vishnu Vardhan on 27/6/25.
//


import WidgetKit
import SwiftUI

struct LyricEntry: TimelineEntry {
    let date: Date
    let lyric: String
    let songTitle: String
    let artist: String
}

struct LyricProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricEntry {
        LyricEntry(date: Date(), lyric: "Sample lyric line", songTitle: "Sample Song", artist: "Sample Artist")
    }
    func getSnapshot(in context: Context, completion: @escaping (LyricEntry) -> ()) {
        completion(placeholder(in: context))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricEntry>) -> ()) {
        let sharedDefaults = UserDefaults(suiteName: "group.com.vishnu.lyracalise")
        let lyric = sharedDefaults?.string(forKey: "currentLyric") ?? ""
        let songTitle = sharedDefaults?.string(forKey: "songTitle") ?? ""
        let artist = sharedDefaults?.string(forKey: "artist") ?? ""
        let lastUpdateTime = sharedDefaults?.object(forKey: "lastUpdateTime") as? Date
        let isActive = sharedDefaults?.bool(forKey: "isActive") ?? false
        let isPaused = sharedDefaults?.bool(forKey: "isPaused") ?? false
        let hasNewData = sharedDefaults?.bool(forKey: "hasNewData") ?? false
        let appIsActive = sharedDefaults?.bool(forKey: "appIsActive") ?? false
        let appTerminationTime = sharedDefaults?.object(forKey: "appTerminationTime") as? Date
        let terminationReason = sharedDefaults?.string(forKey: "terminationReason")
        
        var displayLyric = lyric
        var displayTitle = songTitle
        var displayArtist = artist
        
        print("[Widget] 📱 Timeline update - Active: \(isActive), Lyric: '\(lyric)', Title: '\(songTitle)', Artist: '\(artist)'")
        
        // Clear the fresh data flag immediately after reading
        if hasNewData {
            sharedDefaults?.set(false, forKey: "hasNewData")
        }
        
        // Check for app termination first
        if let terminationTime = appTerminationTime {
            let timeSinceTermination = Date().timeIntervalSince(terminationTime)
            // Only show termination message for a limited time (5 minutes)
            if timeSinceTermination < 300 && timeSinceTermination > 5 { // After 5 seconds but before 5 minutes
                displayLyric = "App was closed"
                displayTitle = "Open Lyracalise"
                displayArtist = "To resume lyrics"
                print("[Widget] 💀 Showing termination message")
            } else if timeSinceTermination >= 300 {
                // Auto-clear old termination flags
                sharedDefaults?.removeObject(forKey: "appTerminationTime")
                sharedDefaults?.removeObject(forKey: "terminationReason")
            }
        }
        // Enhanced stale data detection for suspended apps
        else if let lastUpdate = lastUpdateTime {
            let timeSinceUpdate = Date().timeIntervalSince(lastUpdate)
            
            // More aggressive stale detection when app was backgrounded
            let staleThreshold: TimeInterval = appIsActive ? 60 : 30 // Shorter threshold for backgrounded apps
            
            if timeSinceUpdate > staleThreshold && isActive {
                displayLyric = "App terminated"
                displayTitle = "Open Lyracalise" 
                displayArtist = "To resume sync"
                print("[Widget] ⏰ Showing stale data message")
            }
        } else {
            // No update time means app was force closed or never started
            if isActive {
                displayLyric = "App not running"
                displayTitle = "Open Lyracalise"
                displayArtist = "To start sync"
                print("[Widget] ❌ No update time, showing app not running")
            }
        }
        
        // Show better status when no music is playing or app is inactive
        if !isActive || (songTitle.isEmpty && lyric.isEmpty) || 
           (songTitle == "No song" && lyric == "No lyric") {
            displayLyric = "Start Lyracalise"
            displayTitle = "No music playing"
            displayArtist = "Open app to begin"
            print("[Widget] 🎵 No active music, showing default message")
        }
        
        // If we have valid data, use it directly
        if isActive && !lyric.isEmpty && !songTitle.isEmpty && lyric != "No lyric" && songTitle != "No song" {
            displayLyric = lyric
            displayTitle = songTitle  
            displayArtist = artist.isEmpty ? "Unknown Artist" : artist
            print("[Widget] ✅ Using valid lyric data: '\(displayLyric)'")
        }
        
        let entry = LyricEntry(date: Date(), lyric: displayLyric, songTitle: displayTitle, artist: displayArtist)
        
        // SMART refresh strategy optimized for app termination detection
        // More frequent refreshes to quickly detect when app is force-closed
        let nextRefresh = Date().addingTimeInterval(15) // Check every 15 seconds
        let timeline = Timeline(entries: [entry], policy: .after(nextRefresh))
        completion(timeline)
    }
}

struct LyricWidgetView: View {
    let entry: LyricEntry
    
    var body: some View {
        mediumWidgetView
    }
    
    // MARK: - Accessory Views
    
    private var inlineView: some View {
        let displayText = isDefaultState ? "Lyracalise" : 
                         entry.lyric.isEmpty ? "\(entry.songTitle) - \(entry.artist)" : entry.lyric
        
        return Text(displayText)
            .font(.caption2)
            .lineLimit(1)
    }
    
    private var circularView: some View {
        ZStack {
            Circle()
                .fill(.thinMaterial)
            
            VStack(spacing: 2) {
                Text("♪")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                
                if !isDefaultState && !entry.lyric.isEmpty {
                    Text(String(entry.lyric.prefix(10)) + "...")
                        .font(.system(size: 8, weight: .medium))
                        .lineLimit(1)
                        .foregroundColor(.secondary)
                }
            }
        }
    }
    
    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            if isDefaultState {
                HStack {
                    Text("♪")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    Text("Lyracalise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)
                }
            } else {
                Text(entry.lyric.isEmpty ? "No lyrics" : entry.lyric)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(2)
                    .foregroundColor(.primary)
                
                if !entry.songTitle.isEmpty {
                    Text("\(entry.songTitle) - \(entry.artist)")
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .foregroundColor(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(4)
    }
    
    // MARK: - System Widget Views
    
    private var smallWidgetView: some View {
        ZStack {
            VStack(spacing: 8) {
                if isDefaultState {
                    Text("Lyracalise")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    // Main lyric display (centered, prominent)
                    Text(entry.lyric)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .minimumScaleFactor(0.3)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .containerBackground(for: .widget) { Color.clear }
    }
    
    private var mediumWidgetView: some View {
        ZStack {
            if isDefaultState {
                defaultStateView
            } else {
                // Lyrics take up the entire space
                Text(entry.lyric)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .minimumScaleFactor(0.3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 24) // Space for song info overlay
                
                // Song info overlay at bottom
                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        Text(entry.songTitle)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary.opacity(0.8))
                            .lineLimit(1)
                        
                        Text("•")
                            .font(.system(size: 8, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.5))
                        
                        Text(entry.artist)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.7))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }
    
    private var largeWidgetView: some View {
        ZStack {
            if isDefaultState {
                defaultStateView
            } else {
                // Lyrics take up the entire space
                Text(entry.lyric)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(8)
                    .minimumScaleFactor(0.3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 32) // Space for song info overlay
                
                // Song info overlay at bottom
                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Text(entry.songTitle)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.secondary.opacity(0.8))
                            .lineLimit(1)
                        
                        Text("•")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.5))
                        
                        Text(entry.artist)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.7))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }
    
    private var extraLargeWidgetView: some View {
        ZStack {
            if isDefaultState {
                VStack(spacing: 20) {
                    Text("Lyracalise")
                        .font(.system(size: 48, weight: .bold))
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, alignment: .center)
                    
                    Text("Open app to start lyrics")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                // Lyrics take up the entire space
                Text(entry.lyric)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(10)
                    .minimumScaleFactor(0.3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 40) // Space for song info overlay
                
                // Song info overlay at bottom
                VStack {
                    Spacer()
                    VStack(spacing: 4) {
                        HStack(spacing: 8) {
                            Text(entry.songTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.secondary.opacity(0.8))
                                .lineLimit(1)
                            
                            Text("•")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary.opacity(0.5))
                            
                            Text(entry.artist)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.secondary.opacity(0.7))
                                .lineLimit(1)
                        }
                        
                        Text("Now Playing")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.6))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }
    
    private var defaultWidgetView: some View {
        mediumWidgetView // Fallback to medium
    }
    
    // MARK: - Helper Views
    
    private var defaultStateView: some View {
        VStack(spacing: 16) {
            Text("Lyracalise")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
            
            if !entry.lyric.isEmpty && entry.lyric != "No lyric" {
                Text(entry.lyric)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
    
    // MARK: - Computed Properties
    
    private var isDefaultState: Bool {
        entry.lyric.isEmpty || 
        entry.lyric == "No lyric" || 
        entry.lyric == "Start Lyracalise" ||
        entry.songTitle.isEmpty || 
        entry.songTitle == "No song" ||
        entry.songTitle == "No music playing"
    }
}

@main
struct LyracaliseLyricWidget: Widget {
    let kind: String = "lyric_widget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LyricProvider()) { entry in
            LyricWidgetView(entry: entry)
        }
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .systemExtraLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
                        .configurationDisplayName("Current Lyric")
        .description("Shows the current lyric line for the playing song.")
    }
}