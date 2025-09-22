//
//  EnhancedSettingsView.swift
//  Lyracalise
//
//  Created by Lyracalise on 12/26/24.
//

import SwiftUI

struct EnhancedSettingsView: View {
    @ObservedObject var spotifyManager: SpotifyManager
    @StateObject private var universalMusicService = UniversalMusicService.shared
    @StateObject private var appleMusicManager = AppleMusicManager.shared
    @StateObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss
    
    @State private var scale: CGFloat = 0.9
    @State private var opacity: Double = 0
    @State private var selectedMusicSource: UniversalMusicService.MusicSource = .auto
    @State private var showingThemeCustomization = false
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 32) {
                    // Music Source Selection
                    musicSourceSection
                    
                    // Theme Customization
                    themeSection
                    
                    // Apple Music Section
                    appleMusicSection
                    
                    // Spotify Section
                    spotifySection
                    
                    // Advanced Options
                    advancedSection
                    
                    Spacer(minLength: 100)
                }
                .padding(24)
            }
            .background(Color.clear)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .scaleEffect(scale)
        .opacity(opacity)
        .onAppear {
            selectedMusicSource = universalMusicService.currentSource
            withAnimation(.bouncy) {
                scale = 1.0
                opacity = 1.0
            }
        }
        .sheet(isPresented: $showingThemeCustomization) {
            ThemeCustomizationView()
        }
    }
    
    // MARK: - Music Source Selection
    
    private var musicSourceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "music.note.house.fill")
                    .foregroundColor(.blue)
                    .font(.system(size: 20, weight: .medium))
                
                Text("Music Source")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                Spacer()
            }
            .padding(.horizontal, 4)
            
            VStack(spacing: 12) {
                ForEach(UniversalMusicService.MusicSource.allCases, id: \.rawValue) { source in
                    musicSourceCard(for: source)
                }
            }
        }
        .padding(.vertical, 8)
    }
    
    private func musicSourceCard(for source: UniversalMusicService.MusicSource) -> some View {
        Button(action: {
            withAnimation(.bouncy) {
                selectedMusicSource = source
                universalMusicService.currentSource = source
            }
            HapticManager.shared.impact(.touch)
        }) {
            HStack(spacing: 16) {
                // Source Icon
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 50, height: 50)
                    .overlay(
                        Image(systemName: source.icon)
                            .font(.system(size: 24, weight: .medium))
                            .foregroundColor(selectedMusicSource == source ? .blue : .primary)
                    )
                
                // Source Info
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.displayName)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                    
                    Text(sourceDescription(for: source))
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                }
                
                Spacer()
                
                // Selection Indicator
                if selectedMusicSource == source {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(.blue)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .stroke(selectedMusicSource == source ? Color.blue.opacity(0.5) : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
    
    
    // ...existing code...
    private func sourceDescription(for source: UniversalMusicService.MusicSource) -> String {
        switch source {
        case .auto:
            return "Automatically detect Apple Music or Spotify"
        case .appleMusic:
            return "Use Apple Music for official lyrics and playback"
        case .spotify:
            return "Use Spotify for music detection and control"
        }
    }
    
    // MARK: - Apple Music Section
    
    private var appleMusicSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "music.note")
                    .foregroundColor(.red)
                    .font(.system(size: 20, weight: .medium))
                
                Text("Apple Music")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                Spacer()
            }
            .padding(.horizontal, 4)
            
            VStack(spacing: 16) {
                // Connection Status
                appleMusicStatusCard
                
                // Authorization Button
                if !appleMusicManager.isAuthorized {
                    appleMusicAuthButton
                }
            }
        }
        .padding(.vertical, 8)
    }
    
    private var appleMusicStatusCard: some View {
        HStack(spacing: 16) {
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 50, height: 50)
                .overlay(
                    Image(systemName: appleMusicManager.isAuthorized ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(appleMusicManager.isAuthorized ? .green : .orange)
                )
            
            VStack(alignment: .leading, spacing: 4) {
                Text(appleMusicManager.isAuthorized ? "Connected" : "Not Connected")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                Text(appleMusicManager.isAuthorized ? 
                     "Access to official lyrics and playback control" : 
                     "Grant access for official lyrics")
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.leading)
            }
            
            Spacer()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
        )
    }
    
    private var appleMusicAuthButton: some View {
        Button(action: {
            Task {
                await appleMusicManager.requestMusicAuthorization()
            }
            HapticManager.shared.impact(.press)
        }) {
            HStack {
                Image(systemName: "music.note")
                    .font(.system(size: 16, weight: .semibold))
                
                Text("Connect Apple Music")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                
                Spacer()
                
                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .medium))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                LinearGradient(
                    colors: [.red, .pink],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Spotify Section
    
    private var spotifySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "music.note.house")
                    .foregroundColor(.green)
                    .font(.system(size: 20, weight: .medium))
                
                Text("Spotify")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                Spacer()
            }
            .padding(.horizontal, 4)
            
            // Use the existing Spotify connection UI
            SpotifyConnectionCard(spotifyManager: spotifyManager)
        }
        .padding(.vertical, 8)
    }
    
    // MARK: - Advanced Options
    
    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "gearshape.fill")
                    .foregroundColor(.purple)
                    .font(.system(size: 20, weight: .medium))
                
                Text("Advanced")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                Spacer()
            }
            .padding(.horizontal, 4)
            
            VStack(spacing: 12) {
                // Cache Management
                AdvancedOptionCard(
                    icon: "externaldrive.fill",
                    title: "Clear Cache",
                    description: "Remove all cached lyrics and force fresh downloads",
                    action: {
                        // TODO: Implement cache clearing
                        HapticManager.shared.impact(.emphasis)
                    }
                )
                
                // Privacy Settings
                AdvancedOptionCard(
                    icon: "hand.raised.fill",
                    title: "Privacy",
                    description: "Manage location and background sync preferences",
                    action: {
                        // TODO: Open privacy settings
                        HapticManager.shared.impact(.touch)
                    }
                )
            }
        }
        .padding(.vertical, 8)
    }
    
    // MARK: - Theme Section
    
    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "paintbrush.fill")
                    .foregroundColor(.purple)
                    .font(.system(size: 20, weight: .medium))
                
                Text("Theme & Colors")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                Spacer()
            }
            .padding(.horizontal, 4)
            
            VStack(spacing: 12) {
                // Current theme display
                currentThemeCard
                
                // Quick theme toggles
                quickThemeToggles
                
                // Customize button
                customizeThemeButton
            }
        }
        .padding(.vertical, 8)
    }
    
    private var currentThemeCard: some View {
        HStack(spacing: 16) {
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 50, height: 50)
                .overlay(
                    Image(systemName: themeManager.currentTheme.icon)
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(themeManager.primaryAccentColor)
                )
            
            VStack(alignment: .leading, spacing: 4) {
                Text("\(themeManager.currentTheme.displayName) Theme")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                Text("\(themeManager.accentColor.displayName) accent color")
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // Color preview
            Circle()
                .fill(themeManager.primaryAccentColor)
                .frame(width: 30, height: 30)
                .overlay(
                    Circle()
                        .fill(themeManager.secondaryAccentColor)
                        .frame(width: 15, height: 15)
                        .offset(x: 8, y: -8)
                )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    themeManager.backgroundGradient
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .opacity(0.3)
                )
        )
    }
    
    private var quickThemeToggles: some View {
        HStack(spacing: 12) {
            ForEach(AppTheme.allCases, id: \.rawValue) { theme in
                let isCurrentTheme = themeManager.currentTheme == theme
                let themeColor = isCurrentTheme ? themeManager.primaryAccentColor : .secondary
                let strokeColor = isCurrentTheme ? themeManager.primaryAccentColor.opacity(0.5) : Color.clear
                
                Button(action: {
                    withAnimation(.bouncy) {
                        themeManager.setTheme(theme)
                    }
                    HapticManager.shared.impact(.touch)
                }) {
                    VStack(spacing: 6) {
                        Image(systemName: theme.icon)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundColor(themeColor)
                        
                        Text(theme.displayName)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(themeColor)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .stroke(strokeColor, lineWidth: 2)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
    
    private var customizeThemeButton: some View {
        Button(action: {
            showingThemeCustomization = true
            HapticManager.shared.impact(.press)
        }) {
            HStack {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                
                Text("Customize Colors & Themes")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                
                Spacer()
                
                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .medium))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                LinearGradient(
                    colors: [themeManager.primaryAccentColor, themeManager.secondaryAccentColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Supporting Views

struct SpotifyConnectionCard: View {
    @ObservedObject var spotifyManager: SpotifyManager
    
    var body: some View {
        VStack(spacing: 16) {
            // Status Card
            HStack(spacing: 16) {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 50, height: 50)
                    .overlay(
                        Image(systemName: spotifyManager.isLoggedIn ? "checkmark.circle.fill" : "person.crop.circle")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundColor(spotifyManager.isLoggedIn ? .green : .gray)
                    )
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(spotifyManager.isLoggedIn ? "Connected" : "Not Connected")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                    
                    if spotifyManager.isLoggedIn, let track = spotifyManager.currentTrack {
                        Text("\(track.name) • \(track.artist)")
                            .font(.system(size: 14, weight: .regular, design: .rounded))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("Connect for automatic music detection")
                            .font(.system(size: 14, weight: .regular, design: .rounded))
                            .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            
            // Action Button
            if spotifyManager.isLoggedIn {
                Button(action: {
                    HapticManager.shared.impact(.press)
                    spotifyManager.logout()
                }) {
                    HStack {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 16, weight: .semibold))
                        
                        Text("Disconnect")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                        
                        Spacer()
                    }
                    .foregroundColor(.red)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .stroke(Color.red.opacity(0.5), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            } else {
                Button(action: {
                    HapticManager.shared.impact(.press)
                    spotifyManager.login()
                }) {
                    HStack {
                        Image(systemName: "music.note.house")
                            .font(.system(size: 16, weight: .semibold))
                        
                        Text("Connect Spotify")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                        
                        Spacer()
                        
                        Image(systemName: "arrow.right")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(
                        LinearGradient(
                            colors: [.green, .mint],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct AdvancedOptionCard: View {
    let icon: String
    let title: String
    let description: String
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 40, height: 40)
                    .overlay(
                        Image(systemName: icon)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(.primary)
                    )
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                    
                    Text(description)
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Color(UIColor.tertiaryLabel))
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
        }
        .buttonStyle(.plain)
    }
}