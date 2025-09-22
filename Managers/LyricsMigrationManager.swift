import Foundation

/// Handles migration from old file-based caching to new SQLite system
class LyricsMigrationManager {
    static let shared = LyricsMigrationManager()
    
    private let migrationKey = "lyrics_sqlite_migration_completed"
    private let cacheManager = LyricsCacheManager.shared
    
    private init() {}
    
    /// Migrate existing .lrc files to SQLite database
    func migrateIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: migrationKey) else {
            print("[Migration] ✅ SQLite migration already completed")
            return
        }
        
        print("[Migration] 🔄 Starting migration from file cache to SQLite...")
        
        Task {
            await performMigration()
        }
    }
    
    private func performMigration() async {
        guard let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            print("[Migration] ❌ Could not access documents directory")
            return
        }
        
        let lyricsFolderURL = documentsURL.appendingPathComponent("Lyrics")
        
        guard FileManager.default.fileExists(atPath: lyricsFolderURL.path) else {
            print("[Migration] ℹ️ No existing lyrics folder found, skipping migration")
            UserDefaults.standard.set(true, forKey: migrationKey)
            return
        }
        
        do {
            let lrcFiles = try FileManager.default.contentsOfDirectory(
                at: lyricsFolderURL,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: []
            ).filter { $0.pathExtension == "lrc" }
            
            print("[Migration] 📁 Found \(lrcFiles.count) LRC files to migrate")
            
            var migratedCount = 0
            
            for fileURL in lrcFiles {
                do {
                    let lrcContent = try String(contentsOf: fileURL)
                    let (artist, title) = parseFilename(fileURL.deletingPathExtension().lastPathComponent)
                    
                    // Skip if already in new cache
                    if !cacheManager.hasCachedLyrics(artist: artist, title: title) {
                        let result = LyricResult(
                            lyrics: lrcContent,
                            source: .lrclib, // Assume LRCLib for legacy files
                            hasTimestamps: lrcContent.contains("["),
                            wordLevel: false
                        )
                        
                        // Get file attributes
                        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
                        let fileSize = attributes[.size] as? Int
                        
                        cacheManager.cacheLyrics(result, artist: artist, title: title)
                        migratedCount += 1
                        
                        print("[Migration] ✅ Migrated: '\(title)' by '\(artist)'")
                    }
                } catch {
                    print("[Migration] ⚠️ Failed to migrate \(fileURL.lastPathComponent): \(error)")
                }
            }
            
            print("[Migration] 🎉 Successfully migrated \(migratedCount) files to SQLite")
            
            // Mark migration as complete
            UserDefaults.standard.set(true, forKey: migrationKey)
            
            // Optionally clean up old files after successful migration
            if migratedCount > 0 {
                scheduleCleanupOldFiles()
            }
            
        } catch {
            print("[Migration] ❌ Error during migration: \(error)")
        }
    }
    
    private func parseFilename(_ filename: String) -> (artist: String, title: String) {
        let components = filename.components(separatedBy: " - ")
        if components.count >= 2 {
            let artist = components[0].trimmingCharacters(in: .whitespaces)
            let title = components.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespaces)
            return (artist, title)
        } else {
            // Fallback for files that don't follow the pattern
            return ("Unknown Artist", filename)
        }
    }
    
    private func scheduleCleanupOldFiles() {
        // Schedule cleanup of old files after a week (to be safe)
        let cleanupDate = Date().addingTimeInterval(7 * 24 * 60 * 60) // 7 days
        
        UserDefaults.standard.set(cleanupDate, forKey: "legacy_files_cleanup_date")
        
        print("[Migration] 📅 Scheduled cleanup of legacy files for \(cleanupDate)")
    }
    
    /// Clean up old .lrc files if enough time has passed since migration
    func cleanupLegacyFilesIfNeeded() {
        guard let cleanupDate = UserDefaults.standard.object(forKey: "legacy_files_cleanup_date") as? Date else {
            return
        }
        
        guard Date() >= cleanupDate else {
            return
        }
        
        print("[Migration] 🗑️ Cleaning up legacy .lrc files...")
        
        guard let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        
        let lyricsFolderURL = documentsURL.appendingPathComponent("Lyrics")
        
        do {
            try FileManager.default.removeItem(at: lyricsFolderURL)
            UserDefaults.standard.removeObject(forKey: "legacy_files_cleanup_date")
            print("[Migration] ✅ Legacy files cleaned up successfully")
        } catch {
            print("[Migration] ⚠️ Error cleaning up legacy files: \(error)")
        }
    }
}

/// Performance monitoring for the new system
class LyricsPerformanceMonitor {
    static let shared = LyricsPerformanceMonitor()
    
    private var loadTimes: [TimeInterval] = []
    private var cacheHits: Int = 0
    private var cacheMisses: Int = 0
    private var apiCalls: [String: Int] = [:]
    
    private init() {}
    
    func recordLoadTime(_ time: TimeInterval) {
        loadTimes.append(time)
        
        // Keep only last 100 measurements
        if loadTimes.count > 100 {
            loadTimes.removeFirst()
        }
    }
    
    func recordCacheHit() {
        cacheHits += 1
    }
    
    func recordCacheMiss() {
        cacheMisses += 1
    }
    
    func recordAPICall(source: String) {
        apiCalls[source, default: 0] += 1
    }
    
    func getPerformanceStats() -> PerformanceStats {
        let avgLoadTime = loadTimes.isEmpty ? 0 : loadTimes.reduce(0, +) / Double(loadTimes.count)
        let totalRequests = cacheHits + cacheMisses
        let hitRate = totalRequests > 0 ? Double(cacheHits) / Double(totalRequests) : 0
        
        return PerformanceStats(
            averageLoadTime: avgLoadTime,
            cacheHitRate: hitRate,
            totalRequests: totalRequests,
            apiCallDistribution: apiCalls
        )
    }
    
    func resetStats() {
        loadTimes.removeAll()
        cacheHits = 0
        cacheMisses = 0
        apiCalls.removeAll()
    }
}

struct PerformanceStats {
    let averageLoadTime: TimeInterval
    let cacheHitRate: Double
    let totalRequests: Int
    let apiCallDistribution: [String: Int]
    
    var description: String {
        """
        Performance Stats:
        - Average Load Time: \(String(format: "%.3f", averageLoadTime))s
        - Cache Hit Rate: \(String(format: "%.1f", cacheHitRate * 100))%
        - Total Requests: \(totalRequests)
        - API Calls: \(apiCallDistribution)
        """
    }
}