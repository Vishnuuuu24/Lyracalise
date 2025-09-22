import Foundation
import SQLite3
import Combine

/// High-performance SQLite-based lyrics caching system with intelligent management
class LyricsCacheManager: ObservableObject {
    static let shared = LyricsCacheManager()
    
    private var db: OpaquePointer?
    private let dbPath: String
    private let cacheQueue = DispatchQueue(label: "lyrics.cache.queue", qos: .utility)
    
    // Performance metrics
    @Published var cacheStats = CacheStats(totalEntries: 0, totalAccesses: 0, hitRate: 0.0)
    private var sessionHits = 0
    private var sessionMisses = 0
    
    private init() {
        let fileManager = FileManager.default
        let documentsPath = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        dbPath = documentsPath.appendingPathComponent("lyrics_cache.sqlite").path
        
        openDatabase()
        createTables()
        createIndexes()
        updateCacheStats()
        
        // Schedule periodic cleanup
        schedulePeriodicCleanup()
    }
    
    deinit {
        sqlite3_close(db)
    }
    
    private func openDatabase() {
        if sqlite3_open(dbPath, &db) != SQLITE_OK {
            print("[Cache] ❌ Unable to open database at: \(dbPath)")
            if let errorMessage = sqlite3_errmsg(db) {
                print("[Cache] Error: \(String(cString: errorMessage))")
            }
        } else {
            print("[Cache] ✅ Database opened successfully")
            
            // Enable WAL mode for better performance
            sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
            sqlite3_exec(db, "PRAGMA synchronous=NORMAL;", nil, nil, nil)
            sqlite3_exec(db, "PRAGMA cache_size=10000;", nil, nil, nil)
            sqlite3_exec(db, "PRAGMA temp_store=MEMORY;", nil, nil, nil)
        }
    }
    
    private func createTables() {
        let createTableSQL = """
            CREATE TABLE IF NOT EXISTS lyrics_cache (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                artist TEXT NOT NULL,
                title TEXT NOT NULL,
                album TEXT,
                duration INTEGER,
                lyrics TEXT NOT NULL,
                source TEXT NOT NULL,
                has_timestamps BOOLEAN NOT NULL,
                word_level BOOLEAN NOT NULL,
                quality_score REAL DEFAULT 0.5,
                created_at REAL NOT NULL,
                last_accessed REAL NOT NULL,
                access_count INTEGER DEFAULT 1,
                file_size INTEGER DEFAULT 0,
                lyrics_hash TEXT,
                UNIQUE(artist, title)
            );
            
            CREATE TABLE IF NOT EXISTS cache_metadata (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at REAL NOT NULL
            );
            
            CREATE TABLE IF NOT EXISTS search_cache (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                query_hash TEXT UNIQUE NOT NULL,
                results TEXT NOT NULL,
                created_at REAL NOT NULL,
                hit_count INTEGER DEFAULT 1
            );
        """
        
        if sqlite3_exec(db, createTableSQL, nil, nil, nil) != SQLITE_OK {
            if let errorMessage = sqlite3_errmsg(db) {
                print("[Cache] ❌ Error creating tables: \(String(cString: errorMessage))")
            }
        } else {
            print("[Cache] ✅ Tables created successfully")
        }
    }
    
    private func createIndexes() {
        let indexSQL = """
            CREATE INDEX IF NOT EXISTS idx_artist_title ON lyrics_cache(artist, title);
            CREATE INDEX IF NOT EXISTS idx_last_accessed ON lyrics_cache(last_accessed);
            CREATE INDEX IF NOT EXISTS idx_access_count ON lyrics_cache(access_count);
            CREATE INDEX IF NOT EXISTS idx_quality_score ON lyrics_cache(quality_score);
            CREATE INDEX IF NOT EXISTS idx_created_at ON lyrics_cache(created_at);
            CREATE INDEX IF NOT EXISTS idx_source ON lyrics_cache(source);
            CREATE INDEX IF NOT EXISTS idx_search_query ON search_cache(query_hash);
            CREATE INDEX IF NOT EXISTS idx_search_created ON search_cache(created_at);
        """
        
        if sqlite3_exec(db, indexSQL, nil, nil, nil) != SQLITE_OK {
            if let errorMessage = sqlite3_errmsg(db) {
                print("[Cache] ⚠️ Warning creating indexes: \(String(cString: errorMessage))")
            }
        } else {
            print("[Cache] ✅ Indexes created successfully")
        }
    }
    
    // MARK: - Core Cache Operations
    
    /// Cache lyrics with intelligent scoring and metadata
    func cacheLyrics(
        _ result: LyricResult,
        artist: String,
        title: String,
        album: String? = nil,
        duration: Int? = nil
    ) {
        cacheQueue.async { [weak self] in
            self?.performCacheLyrics(result, artist: artist, title: title, album: album, duration: duration)
        }
    }
    
    private func performCacheLyrics(
        _ result: LyricResult,
        artist: String,
        title: String,
        album: String?,
        duration: Int?
    ) {
        let qualityScore = calculateQualityScore(result)
        let lyricsHash = result.lyrics.md5
        
        let insertSQL = """
            INSERT OR REPLACE INTO lyrics_cache 
            (artist, title, album, duration, lyrics, source, has_timestamps, word_level, 
             quality_score, created_at, last_accessed, access_count, file_size, lyrics_hash)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 
                COALESCE((SELECT access_count FROM lyrics_cache WHERE artist = ? AND title = ?), 0) + 1,
                ?, ?)
        """
        
        var statement: OpaquePointer?
        
        if sqlite3_prepare_v2(db, insertSQL, -1, &statement, nil) == SQLITE_OK {
            let now = Date().timeIntervalSince1970
            
            sqlite3_bind_text(statement, 1, artist.lowercased(), -1, nil)
            sqlite3_bind_text(statement, 2, title.lowercased(), -1, nil)
            sqlite3_bind_text(statement, 3, album, -1, nil)
            
            if let duration = duration {
                sqlite3_bind_int(statement, 4, Int32(duration))
            } else {
                sqlite3_bind_null(statement, 4)
            }
            
            sqlite3_bind_text(statement, 5, result.lyrics, -1, nil)
            sqlite3_bind_text(statement, 6, result.source.rawValue, -1, nil)
            sqlite3_bind_int(statement, 7, result.hasTimestamps ? 1 : 0)
            sqlite3_bind_int(statement, 8, result.wordLevel ? 1 : 0)
            sqlite3_bind_double(statement, 9, qualityScore)
            sqlite3_bind_double(statement, 10, now)
            sqlite3_bind_double(statement, 11, now)
            sqlite3_bind_text(statement, 12, artist.lowercased(), -1, nil)
            sqlite3_bind_text(statement, 13, title.lowercased(), -1, nil)
            sqlite3_bind_int(statement, 14, Int32(result.lyrics.utf8.count))
            sqlite3_bind_text(statement, 15, lyricsHash, -1, nil)
            
            if sqlite3_step(statement) == SQLITE_DONE {
                print("[Cache] ✅ Cached lyrics for '\(title)' by '\(artist)' (quality: \(String(format: "%.2f", qualityScore)))")
            } else {
                if let errorMessage = sqlite3_errmsg(db) {
                    print("[Cache] ❌ Error caching lyrics: \(String(cString: errorMessage))")
                }
            }
        }
        
        sqlite3_finalize(statement)
        
        DispatchQueue.main.async { [weak self] in
            self?.updateCacheStats()
        }
    }
    
    /// Retrieve cached lyrics with performance tracking
    func getCachedLyrics(artist: String, title: String) -> LyricResult? {
        var result: LyricResult?
        
        cacheQueue.sync { [weak self] in
            result = self?.performGetCachedLyrics(artist: artist, title: title)
        }
        
        // Update hit/miss statistics
        if result != nil {
            sessionHits += 1
        } else {
            sessionMisses += 1
        }
        
        DispatchQueue.main.async { [weak self] in
            self?.updateCacheStats()
        }
        
        return result
    }
    
    private func performGetCachedLyrics(artist: String, title: String) -> LyricResult? {
        let querySQL = """
            SELECT lyrics, source, has_timestamps, word_level, quality_score
            FROM lyrics_cache 
            WHERE artist = ? AND title = ?
            ORDER BY quality_score DESC, access_count DESC
            LIMIT 1
        """
        
        var statement: OpaquePointer?
        var result: LyricResult?
        
        if sqlite3_prepare_v2(db, querySQL, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_text(statement, 1, artist.lowercased(), -1, nil)
            sqlite3_bind_text(statement, 2, title.lowercased(), -1, nil)
            
            if sqlite3_step(statement) == SQLITE_ROW {
                let lyrics = String(cString: sqlite3_column_text(statement, 0))
                let source = String(cString: sqlite3_column_text(statement, 1))
                let hasTimestamps = sqlite3_column_int(statement, 2) == 1
                let wordLevel = sqlite3_column_int(statement, 3) == 1
                let qualityScore = sqlite3_column_double(statement, 4)
                
                result = LyricResult(
                    lyrics: lyrics,
                    source: LyricSource(rawValue: source) ?? .lrclib,
                    hasTimestamps: hasTimestamps,
                    wordLevel: wordLevel
                )
                
                print("[Cache] 🎯 Cache hit for '\(title)' by '\(artist)' (quality: \(String(format: "%.2f", qualityScore)))")
                
                // Update access statistics
                updateLastAccessed(artist: artist, title: title)
            } else {
                print("[Cache] ❌ Cache miss for '\(title)' by '\(artist)'")
            }
        }
        
        sqlite3_finalize(statement)
        return result
    }
    
    /// Check if lyrics exist in cache without retrieving them
    func hasCachedLyrics(artist: String, title: String) -> Bool {
        var exists = false
        
        cacheQueue.sync { [weak self] in
            exists = self?.performHasCachedLyrics(artist: artist, title: title) ?? false
        }
        
        return exists
    }
    
    private func performHasCachedLyrics(artist: String, title: String) -> Bool {
        let querySQL = "SELECT 1 FROM lyrics_cache WHERE artist = ? AND title = ? LIMIT 1"
        var statement: OpaquePointer?
        var exists = false
        
        if sqlite3_prepare_v2(db, querySQL, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_text(statement, 1, artist.lowercased(), -1, nil)
            sqlite3_bind_text(statement, 2, title.lowercased(), -1, nil)
            
            exists = sqlite3_step(statement) == SQLITE_ROW
        }
        
        sqlite3_finalize(statement)
        return exists
    }
    
    // MARK: - Search Result Caching
    
    /// Cache search results to avoid repeated API calls
    func cacheSearchResults(_ results: [LyricSearchResult], for query: String) {
        cacheQueue.async { [weak self] in
            self?.performCacheSearchResults(results, for: query)
        }
    }
    
    private func performCacheSearchResults(_ results: [LyricSearchResult], for query: String) {
        let queryHash = query.lowercased().md5
        
        do {
            let resultsData = try JSONEncoder().encode(results)
            let resultsString = String(data: resultsData, encoding: .utf8) ?? "[]"
            
            let insertSQL = """
                INSERT OR REPLACE INTO search_cache (query_hash, results, created_at, hit_count)
                VALUES (?, ?, ?, COALESCE((SELECT hit_count FROM search_cache WHERE query_hash = ?), 0) + 1)
            """
            
            var statement: OpaquePointer?
            
            if sqlite3_prepare_v2(db, insertSQL, -1, &statement, nil) == SQLITE_OK {
                let now = Date().timeIntervalSince1970
                
                sqlite3_bind_text(statement, 1, queryHash, -1, nil)
                sqlite3_bind_text(statement, 2, resultsString, -1, nil)
                sqlite3_bind_double(statement, 3, now)
                sqlite3_bind_text(statement, 4, queryHash, -1, nil)
                
                sqlite3_step(statement)
            }
            
            sqlite3_finalize(statement)
        } catch {
            print("[Cache] ❌ Error caching search results: \(error)")
        }
    }
    
    /// Get cached search results
    func getCachedSearchResults(for query: String) -> [LyricSearchResult]? {
        let queryHash = query.lowercased().md5
        var results: [LyricSearchResult]?
        
        cacheQueue.sync { [weak self] in
            results = self?.performGetCachedSearchResults(for: queryHash)
        }
        
        return results
    }
    
    private func performGetCachedSearchResults(for queryHash: String) -> [LyricSearchResult]? {
        let querySQL = """
            SELECT results FROM search_cache 
            WHERE query_hash = ? AND created_at > ?
            ORDER BY hit_count DESC
            LIMIT 1
        """
        
        var statement: OpaquePointer?
        var results: [LyricSearchResult]?
        
        // Only return results cached within last hour
        let oneHourAgo = Date().timeIntervalSince1970 - 3600
        
        if sqlite3_prepare_v2(db, querySQL, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_text(statement, 1, queryHash, -1, nil)
            sqlite3_bind_double(statement, 2, oneHourAgo)
            
            if sqlite3_step(statement) == SQLITE_ROW {
                let resultsString = String(cString: sqlite3_column_text(statement, 0))
                
                if let resultsData = resultsString.data(using: .utf8) {
                    do {
                        results = try JSONDecoder().decode([LyricSearchResult].self, from: resultsData)
                    } catch {
                        print("[Cache] ❌ Error decoding search results: \(error)")
                    }
                }
            }
        }
        
        sqlite3_finalize(statement)
        return results
    }
    
    // MARK: - Cache Management
    
    private func updateLastAccessed(artist: String, title: String) {
        let updateSQL = """
            UPDATE lyrics_cache 
            SET last_accessed = ?, access_count = access_count + 1
            WHERE artist = ? AND title = ?
        """
        
        var statement: OpaquePointer?
        
        if sqlite3_prepare_v2(db, updateSQL, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_double(statement, 1, Date().timeIntervalSince1970)
            sqlite3_bind_text(statement, 2, artist.lowercased(), -1, nil)
            sqlite3_bind_text(statement, 3, title.lowercased(), -1, nil)
            
            sqlite3_step(statement)
        }
        
        sqlite3_finalize(statement)
    }
    
    /// Intelligent cache cleanup based on usage patterns and quality
    func cleanupCache() {
        cacheQueue.async { [weak self] in
            self?.performCleanupCache()
        }
    }
    
    private func performCleanupCache() {
        let thirtyDaysAgo = Date().timeIntervalSince1970 - (30 * 24 * 60 * 60)
        let sevenDaysAgo = Date().timeIntervalSince1970 - (7 * 24 * 60 * 60)
        
        // Phase 1: Remove very old entries with low quality and low access count
        let deleteOldSQL = """
            DELETE FROM lyrics_cache 
            WHERE last_accessed < ? 
            AND access_count < 3 
            AND quality_score < 0.5
            ORDER BY last_accessed ASC
            LIMIT 500
        """
        
        var statement: OpaquePointer?
        
        if sqlite3_prepare_v2(db, deleteOldSQL, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_double(statement, 1, thirtyDaysAgo)
            
            if sqlite3_step(statement) == SQLITE_DONE {
                let deletedCount = sqlite3_changes(db)
                if deletedCount > 0 {
                    print("[Cache] 🗑️ Removed \(deletedCount) old, low-quality entries")
                }
            }
        }
        
        sqlite3_finalize(statement)
        
        // Phase 2: Remove recent entries with very low quality
        let deleteLowQualitySQL = """
            DELETE FROM lyrics_cache 
            WHERE last_accessed < ? 
            AND quality_score < 0.2
            ORDER BY quality_score ASC
            LIMIT 100
        """
        
        if sqlite3_prepare_v2(db, deleteLowQualitySQL, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_double(statement, 1, sevenDaysAgo)
            
            if sqlite3_step(statement) == SQLITE_DONE {
                let deletedCount = sqlite3_changes(db)
                if deletedCount > 0 {
                    print("[Cache] 🗑️ Removed \(deletedCount) low-quality entries")
                }
            }
        }
        
        sqlite3_finalize(statement)
        
        // Phase 3: Clean search cache
        let deleteSearchSQL = """
            DELETE FROM search_cache 
            WHERE created_at < ?
            ORDER BY hit_count ASC
            LIMIT 1000
        """
        
        let oneWeekAgo = Date().timeIntervalSince1970 - (7 * 24 * 60 * 60)
        
        if sqlite3_prepare_v2(db, deleteSearchSQL, -1, &statement, nil) == SQLITE_OK {
            sqlite3_bind_double(statement, 1, oneWeekAgo)
            sqlite3_step(statement)
        }
        
        sqlite3_finalize(statement)
        
        // Vacuum database for better performance
        sqlite3_exec(db, "VACUUM;", nil, nil, nil)
        
        DispatchQueue.main.async { [weak self] in
            self?.updateCacheStats()
        }
    }
    
    private func calculateQualityScore(_ result: LyricResult) -> Double {
        var score: Double = 0.5 // Base score
        
        // Bonus for synced lyrics
        if result.hasTimestamps {
            score += 0.3
        }
        
        // Bonus for word-level timing
        if result.wordLevel {
            score += 0.2
        }
        
        // Source quality bonus
        switch result.source {
        case .lrclib:
            score += 0.1
        case .lrcapi:
            score += 0.12 // High precision timing
        case .textalive:
            score += 0.25 // Word-level timing specialist
        case .netease:
            score += 0.15 // Often has word-level timing
        case .musixmatch:
            score += 0.2 // Premium service
        case .genius:
            score += 0.0 // Plain text only
        }
        
        // Length bonus (reasonable lyrics length)
        let lyricsLength = result.lyrics.count
        if lyricsLength > 100 && lyricsLength < 10000 {
            score += 0.1
        }
        
        // Penalty for very short or very long lyrics
        if lyricsLength < 50 || lyricsLength > 20000 {
            score -= 0.2
        }
        
        return max(0.0, min(1.0, score))
    }
    
    // MARK: - Statistics & Monitoring
    
    private func updateCacheStats() {
        cacheQueue.async { [weak self] in
            guard let self = self else { return }
            
            let stats = self.calculateCacheStats()
            
            DispatchQueue.main.async {
                self.cacheStats = stats
            }
        }
    }
    
    private func calculateCacheStats() -> CacheStats {
        let countSQL = """
            SELECT 
                COUNT(*) as total_entries,
                SUM(access_count) as total_accesses,
                AVG(quality_score) as avg_quality,
                SUM(file_size) as total_size
            FROM lyrics_cache
        """
        
        var statement: OpaquePointer?
        var stats = CacheStats(totalEntries: 0, totalAccesses: 0, hitRate: 0.0)
        
        if sqlite3_prepare_v2(db, countSQL, -1, &statement, nil) == SQLITE_OK {
            if sqlite3_step(statement) == SQLITE_ROW {
                stats.totalEntries = Int(sqlite3_column_int(statement, 0))
                stats.totalAccesses = Int(sqlite3_column_int(statement, 1))
                stats.averageQuality = sqlite3_column_double(statement, 2)
                stats.totalSizeBytes = Int(sqlite3_column_int(statement, 3))
            }
        }
        
        sqlite3_finalize(statement)
        
        // Calculate session hit rate
        let totalSessionRequests = sessionHits + sessionMisses
        stats.hitRate = totalSessionRequests > 0 ? Double(sessionHits) / Double(totalSessionRequests) : 0.0
        
        return stats
    }
    
    /// Get detailed cache analytics
    func getCacheAnalytics() -> CacheAnalytics {
        var analytics = CacheAnalytics()
        
        cacheQueue.sync { [weak self] in
            analytics = self?.performGetCacheAnalytics() ?? CacheAnalytics()
        }
        
        return analytics
    }
    
    private func performGetCacheAnalytics() -> CacheAnalytics {
        var analytics = CacheAnalytics()
        
        // Source distribution
        let sourceSQL = "SELECT source, COUNT(*) FROM lyrics_cache GROUP BY source"
        var statement: OpaquePointer?
        
        if sqlite3_prepare_v2(db, sourceSQL, -1, &statement, nil) == SQLITE_OK {
            while sqlite3_step(statement) == SQLITE_ROW {
                let source = String(cString: sqlite3_column_text(statement, 0))
                let count = Int(sqlite3_column_int(statement, 1))
                analytics.sourceDistribution[source] = count
            }
        }
        
        sqlite3_finalize(statement)
        
        // Quality distribution
        let qualitySQL = """
            SELECT 
                CASE 
                    WHEN quality_score >= 0.8 THEN 'high'
                    WHEN quality_score >= 0.5 THEN 'medium'
                    ELSE 'low'
                END as quality_tier,
                COUNT(*) as count
            FROM lyrics_cache 
            GROUP BY quality_tier
        """
        
        if sqlite3_prepare_v2(db, qualitySQL, -1, &statement, nil) == SQLITE_OK {
            while sqlite3_step(statement) == SQLITE_ROW {
                let tier = String(cString: sqlite3_column_text(statement, 0))
                let count = Int(sqlite3_column_int(statement, 1))
                analytics.qualityDistribution[tier] = count
            }
        }
        
        sqlite3_finalize(statement)
        
        return analytics
    }
    
    // MARK: - Maintenance
    
    private func schedulePeriodicCleanup() {
        // Run cleanup every 24 hours
        Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            self?.cleanupCache()
        }
    }
    
    /// Force rebuild database indexes for performance
    func rebuildIndexes() {
        cacheQueue.async { [weak self] in
            self?.performRebuildIndexes()
        }
    }
    
    private func performRebuildIndexes() {
        print("[Cache] 🔧 Rebuilding database indexes...")
        
        sqlite3_exec(db, "REINDEX;", nil, nil, nil)
        sqlite3_exec(db, "ANALYZE;", nil, nil, nil)
        
        print("[Cache] ✅ Database indexes rebuilt")
    }
    
    /// Clear all cached lyrics (useful after cache key format changes)
    func clearAllCache() {
        cacheQueue.async { [weak self] in
            guard let self = self, let db = self.db else { return }
            
            print("[Cache] 🗑️ Clearing all cached lyrics...")
            
            // Clear lyrics cache
            let clearLyricsSQL = "DELETE FROM lyrics_cache;"
            if sqlite3_exec(db, clearLyricsSQL, nil, nil, nil) == SQLITE_OK {
                let deletedCount = sqlite3_changes(db)
                print("[Cache] 🗑️ Removed \(deletedCount) lyrics cache entries")
            }
            
            // Clear search cache
            let clearSearchSQL = "DELETE FROM search_cache;"
            if sqlite3_exec(db, clearSearchSQL, nil, nil, nil) == SQLITE_OK {
                let deletedCount = sqlite3_changes(db)
                print("[Cache] 🗑️ Removed \(deletedCount) search cache entries")
            }
            
            // Clear legacy file cache
            self.clearLegacyFileCache()
            
            // Reset stats
            DispatchQueue.main.async {
                self.cacheStats = CacheStats(totalEntries: 0, totalAccesses: 0, hitRate: 0.0)
                self.sessionHits = 0
                self.sessionMisses = 0
            }
            
            print("[Cache] ✅ All cache cleared successfully")
        }
    }
    
    /// Clear legacy file cache directory
    private func clearLegacyFileCache() {
        let fileManager = FileManager.default
        let documentsPath = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        let lyricsPath = documentsPath.appendingPathComponent("Lyrics")
        
        do {
            if fileManager.fileExists(atPath: lyricsPath.path) {
                let files = try fileManager.contentsOfDirectory(atPath: lyricsPath.path)
                var deletedCount = 0
                
                for file in files {
                    if file.hasSuffix(".lrc") {
                        let filePath = lyricsPath.appendingPathComponent(file)
                        try fileManager.removeItem(at: filePath)
                        deletedCount += 1
                    }
                }
                
                print("[Cache] 🗑️ Removed \(deletedCount) legacy file cache entries")
            }
        } catch {
            print("[Cache] ⚠️ Error clearing legacy files: \(error)")
        }
    }
}

// MARK: - Data Models

struct CacheStats {
    var totalEntries: Int
    var totalAccesses: Int
    var hitRate: Double
    var averageQuality: Double = 0.0
    var totalSizeBytes: Int = 0
    
    var averageAccesses: Double {
        guard totalEntries > 0 else { return 0 }
        return Double(totalAccesses) / Double(totalEntries)
    }
    
    var totalSizeMB: Double {
        return Double(totalSizeBytes) / (1024 * 1024)
    }
}

struct CacheAnalytics {
    var sourceDistribution: [String: Int] = [:]
    var qualityDistribution: [String: Int] = [:]
    var accessPatterns: [String: Int] = [:]
}

// MARK: - String Extensions

extension String {
    var md5: String {
        let data = Data(self.utf8)
        let hash = data.withUnsafeBytes { bytes in
            var hash = [UInt8](repeating: 0, count: 16)
            // Simple hash implementation - in production, use CryptoKit
            for i in 0..<bytes.count {
                hash[i % 16] ^= bytes[i]
            }
            return hash
        }
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}