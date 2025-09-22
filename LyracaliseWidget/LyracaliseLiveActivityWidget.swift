import WidgetKit
import SwiftUI
import ActivityKit

// MARK: - Lock Screen Live Activity View
struct LiveActivityLockScreenView: View {
    let context: ActivityViewContext<LyricAttributes>
    
    var body: some View {
        VStack(spacing: 8) {
                        // Main lyric display - give it most priority
                        VStack {
                            let lyricText = currentLyricText(context.state.currentLyric)
                            
                            if lyricText == "No lyrics available" {
                                // Simple text for no lyric state
                                Text("No lyrics available")
                                    .font(.system(size: 24, weight: .medium, design: .rounded))
                                    .foregroundColor(.primary.opacity(0.6))
                                    .multilineTextAlignment(.center)
                                    .frame(maxHeight: .infinity)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            } else {
                                Text(lyricText)
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                                    .foregroundColor(.primary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                                    .minimumScaleFactor(0.4)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                            }
                        }
                        .frame(minHeight: 80) // Give lyrics more space            // Compact song info below - minimal space
            HStack(spacing: 8) {
                if !context.state.songTitle.isEmpty && context.state.songTitle != "No song" {
                    Text(context.state.songTitle)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                } else {
                    Text("Lyracalise")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }
                
                if !context.state.artist.isEmpty && context.state.artist != "No artist" {
                    Text("•")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.6))
                    
                    Text(context.state.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.8))
                        .lineLimit(1)
                } else {
                    Text("• No music playing")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.6))
                }
            }
            .frame(height: 20) // Minimal height for song info
        }
        .padding(16)
        .frame(height: 120)
        .containerBackground(for: .widget) { Color.clear }
        .activityBackgroundTint(Color.clear)
        .activitySystemActionForegroundColor(.primary)
    }
    
    // Helper function to format lyric text
    private func currentLyricText(_ lyric: String) -> String {
        if lyric.isEmpty || lyric == "No lyric" {
            return "No lyrics available"
        }
        return lyric
    }
}



// MARK: - Main Widget
@main
struct LyracaliseLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        // Live Activity
        ActivityConfiguration(for: LyricAttributes.self) { context in
            LiveActivityLockScreenView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded view
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Now Playing")
                            .font(.caption2)
                            .foregroundColor(.secondary.opacity(0.7))
                        
                        Text("Lyracalise")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                    }
                    .padding(.leading, 8)
                }
                
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        if !context.state.songTitle.isEmpty && context.state.songTitle != "No song" {
                            Text(context.state.songTitle)
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                        }
                        
                        if !context.state.artist.isEmpty && context.state.artist != "No artist" {
                            Text(context.state.artist)
                                .font(.caption2)
                                .foregroundColor(.secondary.opacity(0.8))
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, 8)
                }
                
                DynamicIslandExpandedRegion(.center) {
                    // Main lyric - centered and prioritized
                    Text(currentLyricText(context.state.currentLyric))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 12)
                }
                
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 16) {
                        // Progress indicator (visual only)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(.secondary.opacity(0.3))
                            .frame(height: 4)
                            .overlay(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(.secondary)
                                    .frame(width: 60) // Static visual indicator
                            }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
            } compactLeading: {
                Text("LY")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.primary)
            } compactTrailing: {
                Text("LY")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)
            } minimal: {
                Text("LY")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.primary)
            }
            .widgetURL(nil)
            .keylineTint(.primary)
        }
    }
    
    // Helper function to format lyric text
    private func currentLyricText(_ lyric: String) -> String {
        if lyric.isEmpty || lyric == "No lyric" {
            return "No lyrics available"
        }
        return lyric
    }
} 
