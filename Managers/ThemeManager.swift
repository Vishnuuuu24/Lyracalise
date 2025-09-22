//
//  ThemeManager.swift
//  Lyracalise
//
//  Created by Lyracalise on 12/26/24.
//

import SwiftUI
import Combine

/// Theme management system for Lyracalise
@MainActor
class ThemeManager: ObservableObject {
    static let shared = ThemeManager()
    
    @Published var currentTheme: AppTheme = .auto
    @Published var accentColor: AccentColor = .blue
    @Published var customColors: CustomColorScheme?
    
    private let userDefaults = UserDefaults.standard
    private let themeKey = "lyracalise_theme"
    private let accentColorKey = "lyracalise_accent_color"
    private let customColorsKey = "lyracalise_custom_colors"
    
    init() {
        loadSavedPreferences()
    }
    
    // MARK: - Theme Management
    
    func setTheme(_ theme: AppTheme) {
        currentTheme = theme
        saveTheme()
        applyTheme()
    }
    
    func setAccentColor(_ color: AccentColor) {
        accentColor = color
        saveAccentColor()
    }
    
    func setCustomColors(_ colors: CustomColorScheme?) {
        customColors = colors
        saveCustomColors()
    }
    
    private func applyTheme() {
        // Apply theme to the app's appearance
        switch currentTheme {
        case .light:
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .forEach { scene in
                    scene.windows.forEach { window in
                        window.overrideUserInterfaceStyle = .light
                    }
                }
        case .dark:
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .forEach { scene in
                    scene.windows.forEach { window in
                        window.overrideUserInterfaceStyle = .dark
                    }
                }
        case .auto:
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .forEach { scene in
                    scene.windows.forEach { window in
                        window.overrideUserInterfaceStyle = .unspecified
                    }
                }
        }
    }
    
    // MARK: - Color Utilities
    
    var primaryAccentColor: Color {
        if let customColors = customColors {
            return customColors.primary.color
        }
        return accentColor.color
    }
    
    var secondaryAccentColor: Color {
        if let customColors = customColors {
            return customColors.secondary.color
        }
        return accentColor.secondaryColor
    }
    
    var backgroundGradient: LinearGradient {
        if let customColors = customColors {
            return customColors.backgroundGradient
        }
        return accentColor.backgroundGradient
    }
    
    // MARK: - Persistence
    
    private func loadSavedPreferences() {
        if let themeRawValue = userDefaults.object(forKey: themeKey) as? String,
           let savedTheme = AppTheme(rawValue: themeRawValue) {
            currentTheme = savedTheme
        }
        
        if let accentColorRawValue = userDefaults.object(forKey: accentColorKey) as? String,
           let savedAccentColor = AccentColor(rawValue: accentColorRawValue) {
            accentColor = savedAccentColor
        }
        
        if let customColorsData = userDefaults.data(forKey: customColorsKey),
           let savedCustomColors = try? JSONDecoder().decode(CustomColorScheme.self, from: customColorsData) {
            customColors = savedCustomColors
        }
        
        applyTheme()
    }
    
    private func saveTheme() {
        userDefaults.set(currentTheme.rawValue, forKey: themeKey)
    }
    
    private func saveAccentColor() {
        userDefaults.set(accentColor.rawValue, forKey: accentColorKey)
    }
    
    private func saveCustomColors() {
        if let customColors = customColors,
           let data = try? JSONEncoder().encode(customColors) {
            userDefaults.set(data, forKey: customColorsKey)
        } else {
            userDefaults.removeObject(forKey: customColorsKey)
        }
    }
}

// MARK: - Theme Models

enum AppTheme: String, CaseIterable {
    case light = "light"
    case dark = "dark"
    case auto = "auto"
    
    var displayName: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .auto: return "Auto"
        }
    }
    
    var icon: String {
        switch self {
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        case .auto: return "circle.lefthalf.filled"
        }
    }
    
    var description: String {
        switch self {
        case .light: return "Always use light appearance"
        case .dark: return "Always use dark appearance"
        case .auto: return "Follow system appearance"
        }
    }
}

enum AccentColor: String, CaseIterable {
    case blue = "blue"
    case purple = "purple"
    case pink = "pink"
    case red = "red"
    case orange = "orange"
    case yellow = "yellow"
    case green = "green"
    case mint = "mint"
    case teal = "teal"
    case cyan = "cyan"
    case indigo = "indigo"
    
    var displayName: String {
        return rawValue.capitalized
    }
    
    var color: Color {
        switch self {
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .mint: return .mint
        case .teal: return .teal
        case .cyan: return .cyan
        case .indigo: return .indigo
        }
    }
    
    var secondaryColor: Color {
        switch self {
        case .blue: return .cyan
        case .purple: return .pink
        case .pink: return .purple
        case .red: return .orange
        case .orange: return .yellow
        case .yellow: return .orange
        case .green: return .mint
        case .mint: return .teal
        case .teal: return .cyan
        case .cyan: return .blue
        case .indigo: return .purple
        }
    }
    
    var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [color.opacity(0.1), secondaryColor.opacity(0.05)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

struct CustomColorScheme: Codable {
    let primary: CodableColor
    let secondary: CodableColor
    let background: CodableColor
    
    init(primary: Color, secondary: Color, background: Color) {
        self.primary = CodableColor(primary)
        self.secondary = CodableColor(secondary)
        self.background = CodableColor(background)
    }
    
    var backgroundGradient: LinearGradient {
        LinearGradient(
            colors: [primary.color.opacity(0.1), secondary.color.opacity(0.05)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Codable Color

struct CodableColor: Codable {
    let red: Double
    let green: Double
    let blue: Double
    let opacity: Double
    
    init(_ color: Color) {
        let uiColor = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        
        uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        
        self.red = Double(red)
        self.green = Double(green)
        self.blue = Double(blue)
        self.opacity = Double(alpha)
    }
    
    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

// MARK: - Theme Modifier

struct ThemedBackground: ViewModifier {
    @StateObject private var themeManager = ThemeManager.shared
    
    func body(content: Content) -> some View {
        content
            .background(
                themeManager.backgroundGradient
                    .ignoresSafeArea()
            )
    }
}

extension View {
    func themedBackground() -> some View {
        modifier(ThemedBackground())
    }
}