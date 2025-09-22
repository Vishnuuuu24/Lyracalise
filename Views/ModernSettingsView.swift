import SwiftUI

struct ModernSettingsView: View {
    @State private var searchText = ""
    @State private var selectedCategory: SettingsCategory? = nil
    
    // Settings state
    @AppStorage("syncEnabled") private var syncEnabled = true
    @AppStorage("backgroundSync") private var backgroundSync = true
    @AppStorage("hapticFeedback") private var hapticFeedback = true
    @AppStorage("cacheEnabled") private var cacheEnabled = true
    @AppStorage("debugMode") private var debugMode = false
    @AppStorage("showWordSync") private var showWordSync = false
    @AppStorage("autoRefresh") private var autoRefresh = true
    @AppStorage("preferredSource") private var preferredSource = "lrclib"
    @AppStorage("musicService") private var musicService = "auto"
    @AppStorage("maxCacheSize") private var maxCacheSize = 100.0
    
    @StateObject private var lyricSyncManager = LyricSyncManager()
    @Environment(\.dismiss) private var dismiss
    
    // Confirmation dialog states
    @State private var showClearCacheConfirmation = false
    @State private var showResetSettingsConfirmation = false
    @State private var confirmationCountdown = 3
    @State private var confirmationTimer: Timer? = nil
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Search bar
                searchBar
                
                // Category selection
                categorySelector
                
                // Settings content
                settingsContent
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search settings...")
        .confirmationDialog(
            "Clear Cache",
            isPresented: $showClearCacheConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear Cache", role: .destructive) {
                performClearCache()
            }
            Button("Cancel", role: .cancel) {
                cancelConfirmation()
            }
        } message: {
            if confirmationCountdown > 0 {
                Text("This will remove all cached lyrics. This action cannot be undone.\n\nConfirming in \(confirmationCountdown) seconds...")
            } else {
                Text("This will remove all cached lyrics. This action cannot be undone.")
            }
        }
        .confirmationDialog(
            "Reset Settings",
            isPresented: $showResetSettingsConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset All Settings", role: .destructive) {
                performResetSettings()
            }
            Button("Cancel", role: .cancel) {
                cancelConfirmation()
            }
        } message: {
            if confirmationCountdown > 0 {
                Text("This will reset all settings to their default values. This action cannot be undone.\n\nConfirming in \(confirmationCountdown) seconds...")
            } else {
                Text("This will reset all settings to their default values. This action cannot be undone.")
            }
        }
    }
    
    // MARK: - Search Bar
    
    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
            
            TextField("Search settings...", text: $searchText)
                .textFieldStyle(PlainTextFieldStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemGray6))
        .cornerRadius(12)
        .padding(.horizontal)
        .padding(.top, 8)
    }
    
    // MARK: - Category Selector
    
    private var categorySelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(SettingsCategory.allCases) { category in
                    CategoryChip(
                        category: category,
                        isSelected: selectedCategory == category,
                        action: {
                            withAnimation(.spring(response: 0.3)) {
                                selectedCategory = selectedCategory == category ? nil : category
                            }
                        }
                    )
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 12)
    }
    
    // MARK: - Settings Content
    
    private var settingsContent: some View {
        List {
            if searchText.isEmpty {
                if let category = selectedCategory {
                    categorySettings(for: category)
                } else {
                    allSettings
                }
            } else {
                searchResults
            }
        }
        .listStyle(InsetGroupedListStyle())
    }
    
    private var allSettings: some View {
        ForEach(SettingsCategory.allCases) { category in
            categorySection(category)
        }
    }
    
    private func categorySettings(for category: SettingsCategory) -> some View {
        Group {
            categorySection(category)
        }
    }
    
    private var searchResults: some View {
        ForEach(filteredSettings, id: \.title) { setting in
            SettingRow(setting: setting, onDestructiveAction: handleDestructiveAction)
        }
    }
    
    // MARK: - Category Sections
    
    private func categorySection(_ category: SettingsCategory) -> some View {
        Section {
            ForEach(settingsForCategory(category), id: \.title) { setting in
                SettingRow(setting: setting, onDestructiveAction: handleDestructiveAction)
            }
        } header: {
            HStack {
                Image(systemName: category.icon)
                    .foregroundColor(category.color)
                Text(category.title)
                    .fontWeight(.semibold)
            }
        } footer: {
            if !category.description.isEmpty {
                Text(category.description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
    
    // MARK: - Settings Data
    
    private func settingsForCategory(_ category: SettingsCategory) -> [SettingItem] {
        switch category {
        case .sync:
            return [
                SettingItem(
                    title: "Enable Lyrics Sync",
                    description: "Automatically sync lyrics with currently playing music",
                    type: .toggle(binding: $syncEnabled),
                    searchTerms: ["sync", "enable", "lyrics", "automatic"]
                ),
                SettingItem(
                    title: "Background Sync",
                    description: "Keep syncing lyrics when app is in background",
                    type: .toggle(binding: $backgroundSync),
                    searchTerms: ["background", "sync", "background sync"]
                ),
                SettingItem(
                    title: "Auto Refresh",
                    description: "Automatically refresh lyrics when song changes",
                    type: .toggle(binding: $autoRefresh),
                    searchTerms: ["auto", "refresh", "automatic", "song change"]
                ),
                SettingItem(
                    title: "Music Service",
                    description: "Choose which music service to sync with",
                    type: .picker(
                        selection: $musicService,
                        options: [
                            ("auto", "Auto-detect"),
                            ("spotify", "Spotify"),
                            ("applemusic", "Apple Music")
                        ]
                    ),
                    searchTerms: ["music", "service", "spotify", "apple music", "sync"]
                ),
                SettingItem(
                    title: "Preferred Source",
                    description: "Choose preferred lyrics source",
                    type: .picker(
                        selection: $preferredSource,
                        options: [
                            ("lrclib", "LRCLib"),
                            ("hisatri", "HisAtri"),
                            ("textalive", "TextAlive")
                        ]
                    ),
                    searchTerms: ["source", "preferred", "lyrics source", "api"]
                )
            ]
            
        case .display:
            return [
                SettingItem(
                    title: "Word-level Sync",
                    description: "Show word-by-word highlighting (when available)",
                    type: .toggle(binding: $showWordSync),
                    searchTerms: ["word", "sync", "highlighting", "word level"]
                ),
                SettingItem(
                    title: "Theme Customization",
                    description: "Customize app appearance and colors",
                    type: .navigation(destination: AnyView(ThemeCustomizationView())),
                    searchTerms: ["theme", "colors", "appearance", "customization"]
                )
            ]
            
        case .performance:
            return [
                SettingItem(
                    title: "Enable Cache",
                    description: "Cache lyrics locally for faster loading",
                    type: .toggle(binding: $cacheEnabled),
                    searchTerms: ["cache", "performance", "storage", "local"]
                ),
                SettingItem(
                    title: "Cache Size Limit",
                    description: "Maximum cache size (MB)",
                    type: .stepper(
                        value: $maxCacheSize,
                        range: 10...500,
                        step: 10,
                        formatter: { "\(Int($0)) MB" }
                    ),
                    searchTerms: ["cache size", "limit", "storage", "mb"]
                ),
                SettingItem(
                    title: "Clear Cache",
                    description: "Remove all cached lyrics",
                    type: .destructiveAction,
                    searchTerms: ["clear", "cache", "remove", "delete"]
                )
            ]
            
        case .accessibility:
            return [
                SettingItem(
                    title: "Haptic Feedback",
                    description: "Vibrate when lyrics change",
                    type: .toggle(binding: $hapticFeedback),
                    searchTerms: ["haptic", "vibration", "feedback", "accessibility"]
                )
            ]
            
        case .advanced:
            return [
                SettingItem(
                    title: "Debug Mode",
                    description: "Show detailed logs and debug information",
                    type: .toggle(binding: $debugMode),
                    searchTerms: ["debug", "logs", "developer", "advanced"]
                ),
                SettingItem(
                    title: "Manual Timing",
                    description: "Manually adjust lyric timing",
                    type: .navigation(destination: AnyView(ManualTimingView(lyricSyncManager: lyricSyncManager))),
                    searchTerms: ["manual", "timing", "adjust", "sync"]
                ),
                SettingItem(
                    title: "Export Settings",
                    description: "Export your settings configuration",
                    type: .action {
                        exportSettings()
                    },
                    searchTerms: ["export", "backup", "settings"]
                ),
                SettingItem(
                    title: "Reset Settings",
                    description: "Reset all settings to default values",
                    type: .destructiveAction,
                    searchTerms: ["reset", "default", "restore"]
                )
            ]
        }
    }
    
    private var filteredSettings: [SettingItem] {
        let allSettingsItems = SettingsCategory.allCases.flatMap { settingsForCategory($0) }
        
        if searchText.isEmpty {
            return allSettingsItems
        }
        
        return allSettingsItems.filter { setting in
            setting.title.localizedCaseInsensitiveContains(searchText) ||
            setting.description.localizedCaseInsensitiveContains(searchText) ||
            setting.searchTerms.contains { $0.localizedCaseInsensitiveContains(searchText) }
        }
    }
    
    // MARK: - Actions
    
    private func exportSettings() {
        // Implementation for exporting settings
        print("Exporting settings...")
    }
    
    private func resetSettings() {
        syncEnabled = true
        backgroundSync = true
        hapticFeedback = true
        cacheEnabled = true
        debugMode = false
        showWordSync = false
        autoRefresh = true
        preferredSource = "lrclib"
        maxCacheSize = 100.0
    }
    
    private func handleDestructiveAction(_ setting: SettingItem) {
        switch setting.title {
        case "Clear Cache":
            showClearCacheConfirmation = true
            startConfirmationCountdown()
        case "Reset Settings":
            showResetSettingsConfirmation = true
            startConfirmationCountdown()
        default:
            break
        }
    }
    
    private func startConfirmationCountdown() {
        confirmationCountdown = 3
        confirmationTimer?.invalidate()
        confirmationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
            confirmationCountdown -= 1
            if confirmationCountdown <= 0 {
                timer.invalidate()
                self.confirmationTimer = nil
            }
        }
    }
    
    private func cancelConfirmation() {
        confirmationTimer?.invalidate()
        confirmationTimer = nil
        confirmationCountdown = 3
    }
    
    private func performClearCache() {
        LyricsCacheManager.shared.clearAllCache()
        triggerHapticFeedback()
        cancelConfirmation()
    }
    
    private func performResetSettings() {
        resetSettings()
        triggerHapticFeedback()
        cancelConfirmation()
    }
    
    private func triggerHapticFeedback() {
        if hapticFeedback {
            HapticManager.shared.buttonTapped()
        }
    }
}

// MARK: - Supporting Types

enum SettingsCategory: String, CaseIterable, Identifiable {
    case sync = "sync"
    case display = "display" 
    case performance = "performance"
    case accessibility = "accessibility"
    case advanced = "advanced"
    
    var id: String { rawValue }
    
    var title: String {
        switch self {
        case .sync: return "Sync & Sources"
        case .display: return "Display & Theme"
        case .performance: return "Performance"
        case .accessibility: return "Accessibility"
        case .advanced: return "Advanced"
        }
    }
    
    var icon: String {
        switch self {
        case .sync: return "arrow.triangle.2.circlepath"
        case .display: return "paintbrush.fill"
        case .performance: return "speedometer"
        case .accessibility: return "accessibility"
        case .advanced: return "gearshape.2.fill"
        }
    }
    
    var color: Color {
        switch self {
        case .sync: return .blue
        case .display: return .purple
        case .performance: return .green
        case .accessibility: return .orange
        case .advanced: return .red
        }
    }
    
    var description: String {
        switch self {
        case .sync: return "Configure how lyrics are fetched and synchronized"
        case .display: return "Customize the visual appearance of lyrics"
        case .performance: return "Optimize app performance and storage"
        case .accessibility: return "Features to improve accessibility"
        case .advanced: return "Advanced settings and developer options"
        }
    }
}

struct SettingItem {
    let title: String
    let description: String
    let type: SettingType
    let searchTerms: [String]
}

enum SettingType {
    case toggle(binding: Binding<Bool>)
    case picker(selection: Binding<String>, options: [(String, String)])
    case stepper(value: Binding<Double>, range: ClosedRange<Double>, step: Double, formatter: (Double) -> String)
    case navigation(destination: AnyView)
    case action(() -> Void)
    case destructiveAction
}

// MARK: - Supporting Views

struct CategoryChip: View {
    let category: SettingsCategory
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: category.icon)
                    .font(.system(size: 14, weight: .medium))
                
                Text(category.title)
                    .font(.system(size: 14, weight: .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(isSelected ? category.color : Color(.systemGray5))
            )
            .foregroundColor(isSelected ? .white : .primary)
        }
        .buttonStyle(PlainButtonStyle())
    }
}

struct SettingRow: View {
    let setting: SettingItem
    let onDestructiveAction: (SettingItem) -> Void
    
    init(setting: SettingItem, onDestructiveAction: @escaping (SettingItem) -> Void = { _ in }) {
        self.setting = setting
        self.onDestructiveAction = onDestructiveAction
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(setting.title)
                        .font(.system(size: 16, weight: .medium))
                    
                    Text(setting.description)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                
                Spacer()
                
                settingControl
            }
        }
        .padding(.vertical, 4)
    }
    
    @ViewBuilder
    private var settingControl: some View {
        switch setting.type {
        case .toggle(let binding):
            Toggle("", isOn: binding)
                .labelsHidden()
            
        case .picker(let selection, let options):
            Picker("", selection: selection) {
                ForEach(options, id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            }
            .pickerStyle(MenuPickerStyle())
            
        case .stepper(let value, let range, let step, let formatter):
            HStack {
                Text(formatter(value.wrappedValue))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                
                Stepper("", value: value, in: range, step: step)
                    .labelsHidden()
            }
            
        case .navigation:
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
            
        case .action(let action):
            Button(action: action) {
                Text("Execute")
                    .foregroundColor(.blue)
            }
            
        case .destructiveAction:
            Button(action: { onDestructiveAction(setting) }) {
                Text("Execute")
                    .foregroundColor(.red)
            }
        }
    }
}