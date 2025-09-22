//
//  ThemeCustomizationView.swift
//  Lyracalise
//
//  Created by Lyracalise on 12/26/24.
//

import SwiftUI

struct ThemeCustomizationView: View {
    @StateObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss
    
    @State private var showingColorPicker = false
    @State private var customPrimaryColor = Color.blue
    @State private var customSecondaryColor = Color.cyan
    @State private var customBackgroundColor = Color.black
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 32) {
                    // Theme Mode Selection
                    themeModeSection
                    
                    // Accent Color Selection
                    accentColorSection
                    
                    // Custom Colors
                    customColorsSection
                    
                    // Preview Section
                    previewSection
                    
                    Spacer(minLength: 100)
                }
                .padding(24)
            }
            .navigationTitle("Customize Theme")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            if let customColors = themeManager.customColors {
                customPrimaryColor = customColors.primary.color
                customSecondaryColor = customColors.secondary.color
                customBackgroundColor = customColors.background.color
            }
        }
    }
    
    // MARK: - Theme Mode Section
    
    private var themeModeSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                icon: "paintbrush.fill",
                title: "Appearance",
                color: .blue
            )
            
            VStack(spacing: 12) {
                ForEach(AppTheme.allCases, id: \.rawValue) { theme in
                    themeCard(for: theme)
                }
            }
        }
    }
    
    private func themeCard(for theme: AppTheme) -> some View {
        Button(action: {
            withAnimation(.bouncy) {
                themeManager.setTheme(theme)
            }
            HapticManager.shared.impact(.touch)
        }) {
            HStack(spacing: 16) {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 50, height: 50)
                    .overlay(
                        Image(systemName: theme.icon)
                            .font(.system(size: 24, weight: .medium))
                            .foregroundColor(themeManager.currentTheme == theme ? themeManager.primaryAccentColor : .primary)
                    )
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(theme.displayName)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                    
                    Text(theme.description)
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                if themeManager.currentTheme == theme {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(themeManager.primaryAccentColor)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .stroke(themeManager.currentTheme == theme ? themeManager.primaryAccentColor.opacity(0.5) : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Accent Color Section
    
    private var accentColorSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                icon: "paintpalette.fill",
                title: "Accent Color",
                color: .purple
            )
            
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(AccentColor.allCases, id: \.rawValue) { color in
                    accentColorCircle(for: color)
                }
            }
        }
    }
    
    private func accentColorCircle(for accentColor: AccentColor) -> some View {
        Button(action: {
            withAnimation(.bouncy) {
                themeManager.setAccentColor(accentColor)
                themeManager.setCustomColors(nil) // Clear custom colors when selecting preset
            }
            HapticManager.shared.impact(.touch)
        }) {
            ZStack {
                Circle()
                    .fill(accentColor.color)
                    .frame(width: 60, height: 60)
                
                if themeManager.accentColor == accentColor && themeManager.customColors == nil {
                    Circle()
                        .stroke(Color.primary, lineWidth: 3)
                        .frame(width: 60, height: 60)
                    
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                        .shadow(radius: 2)
                }
            }
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Custom Colors Section
    
    private var customColorsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                icon: "slider.horizontal.3",
                title: "Custom Colors",
                color: .orange
            )
            
            VStack(spacing: 16) {
                customColorRow(
                    title: "Primary",
                    color: $customPrimaryColor,
                    description: "Main accent color for buttons and highlights"
                )
                
                customColorRow(
                    title: "Secondary",
                    color: $customSecondaryColor,
                    description: "Complementary color for gradients"
                )
                
                customColorRow(
                    title: "Background",
                    color: $customBackgroundColor,
                    description: "Background tint color"
                )
                
                applyCustomColorsButton
            }
        }
    }
    
    private func customColorRow(title: String, color: Binding<Color>, description: String) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                Text(description)
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            ColorPicker("", selection: color)
                .labelsHidden()
                .frame(width: 40, height: 40)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
        )
    }
    
    private var applyCustomColorsButton: some View {
        Button(action: {
            let customColors = CustomColorScheme(
                primary: customPrimaryColor,
                secondary: customSecondaryColor,
                background: customBackgroundColor
            )
            
            withAnimation(.bouncy) {
                themeManager.setCustomColors(customColors)
            }
            
            HapticManager.shared.impact(.press)
        }) {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                
                Text("Apply Custom Colors")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                
                Spacer()
            }
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                LinearGradient(
                    colors: [customPrimaryColor, customSecondaryColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Preview Section
    
    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                icon: "eye.fill",
                title: "Preview",
                color: .green
            )
            
            VStack(spacing: 16) {
                // Mini lyric display preview
                lyricPreview
                
                // Control buttons preview
                controlButtonsPreview
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        themeManager.backgroundGradient
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .opacity(0.3)
                    )
            )
        }
    }
    
    private var lyricPreview: some View {
        VStack(spacing: 8) {
            Text("🎵 Lyracalise Preview")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundColor(themeManager.primaryAccentColor)
            
            Text("This is how your lyrics will look")
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundColor(.primary)
            
            Text("with your selected theme")
                .font(.system(size: 14, weight: .regular, design: .rounded))
                .foregroundColor(.secondary)
        }
        .multilineTextAlignment(.center)
    }
    
    private var controlButtonsPreview: some View {
        HStack(spacing: 16) {
            previewButton(icon: "play.fill", title: "Play")
            previewButton(icon: "pause.fill", title: "Pause")
            previewButton(icon: "forward.fill", title: "Next")
        }
    }
    
    private func previewButton(icon: String, title: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(themeManager.primaryAccentColor)
                )
            
            Text(title)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(.secondary)
        }
    }
    
    // MARK: - Helper Views
    
    private func sectionHeader(icon: String, title: String, color: Color) -> some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(color)
                .font(.system(size: 20, weight: .medium))
            
            Text(title)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundColor(.primary)
            
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}