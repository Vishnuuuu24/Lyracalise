import Foundation
import Combine

/// Multi-source lyrics fetcher with parallel API calls for instant loading
class LyricsService: ObservableObject {
    static let shared = LyricsService()
    
    private let session = URLSession.shared
    private var cancellables = Set<AnyCancellable>()
    
    // API endpoints in priority order (fastest to slowest)
    private let lyricSources: [LyricSource] = [
        .lrclib,     // Fastest, already implemented
        .lrcapi,     // HisAtri/LrcApi - Self-hostable LRC server
        .textalive,  // TextAlive - Word-level timing specialist
        .netease,    // Has word-level timing sometimes
        .genius,     // Fallback for plain text
        .musixmatch  // Premium source with timing
    ]
    
    private init() {}
    
    /// Fetch lyrics from multiple sources in parallel - returns first successful result
    func fetchLyrics(artist: String, title: String, duration: TimeInterval? = nil) -> AnyPublisher<LyricResult, Never> {
        let cleanArtist = cleanSearchQuery(artist)
        let cleanTitle = cleanSearchQuery(title)
        
        print("[LyricsService] 🚀 Parallel fetch for: '\(cleanTitle)' by '\(cleanArtist)'")
        print("[LyricsService] 🔍 Original: '\(title)' by '\(artist)'")
        print("[LyricsService] 🧹 Cleaned: '\(cleanTitle)' by '\(cleanArtist)'")
        
        // Create parallel requests to all sources
        let publishers = lyricSources.map { source in
            fetchFromSource(source, artist: cleanArtist, title: cleanTitle, duration: duration)
                .catch { error in
                    print("[LyricsService] ❌ \(source.rawValue) failed: \(error.localizedDescription)")
                    return Just(LyricResult.empty)
                }
                .eraseToAnyPublisher()
        }
        
        // Collect all results and return the first non-empty one
        return Publishers.MergeMany(publishers)
            .collect(lyricSources.count) // Wait for all to complete
            .map { results in
                // Prioritize by source order (accuracy over speed)
                for source in self.lyricSources {
                    if let result = results.first(where: { $0.source == source && !$0.lyrics.isEmpty }) {
                        print("[LyricsService] ✅ Got lyrics from \(result.source.rawValue) (prioritized)")
                        return result
                    }
                }
                print("[LyricsService] ❌ No lyrics found from any source")
                return LyricResult.empty
            }
            .eraseToAnyPublisher()
    }
    
    /// Search for lyrics across multiple sources and return ranked results
    func searchLyrics(artist: String, title: String) -> AnyPublisher<[LyricSearchResult], Never> {
        let cleanArtist = cleanSearchQuery(artist)
        let cleanTitle = cleanSearchQuery(title)
        
        print("[LyricsService] 🔍 Multi-source search for: '\(cleanTitle)' by '\(cleanArtist)'")
        
        // Search all sources in parallel
        let searchPublishers = lyricSources.map { source in
            searchFromSource(source, artist: cleanArtist, title: cleanTitle)
                .catch { _ in Just([LyricSearchResult]()) }
                .eraseToAnyPublisher()
        }
        
        return Publishers.MergeMany(searchPublishers)
            .collect(lyricSources.count) // Wait for all searches to complete
            .map { resultArrays in
                // Flatten and rank results
                let allResults = resultArrays.flatMap { $0 }
                return self.rankSearchResults(allResults, targetArtist: cleanArtist, targetTitle: cleanTitle)
            }
            .eraseToAnyPublisher()
    }
    
    // MARK: - Source Implementations
    
    private func fetchFromSource(_ source: LyricSource, artist: String, title: String, duration: TimeInterval?) -> AnyPublisher<LyricResult, Error> {
        switch source {
        case .lrclib:
            return fetchFromLRCLib(artist: artist, title: title, duration: duration)
        case .lrcapi:
            return fetchFromLRCApi(artist: artist, title: title, duration: duration)
        case .textalive:
            return fetchFromTextAlive(artist: artist, title: title)
        case .netease:
            return fetchFromNetease(artist: artist, title: title)
        case .genius:
            return fetchFromGenius(artist: artist, title: title)
        case .musixmatch:
            return fetchFromMusixmatch(artist: artist, title: title)
        }
    }
    
    private func searchFromSource(_ source: LyricSource, artist: String, title: String) -> AnyPublisher<[LyricSearchResult], Error> {
        switch source {
        case .lrclib:
            return searchLRCLib(artist: artist, title: title)
        case .lrcapi:
            return searchLRCApi(artist: artist, title: title)
        case .textalive:
            return searchTextAlive(artist: artist, title: title)
        case .netease:
            return searchNetease(artist: artist, title: title)
        case .genius:
            return searchGenius(artist: artist, title: title)
        case .musixmatch:
            return searchMusixmatch(artist: artist, title: title)
        }
    }
    
    // MARK: - LRCLib Implementation (Enhanced)
    
    private func fetchFromLRCLib(artist: String, title: String, duration: TimeInterval?) -> AnyPublisher<LyricResult, Error> {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title)
        ]
        
        if let duration = duration {
            components.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(duration))))
        }
        
        let searchURL = components.url!
        print("[LyricsService] 🔍 LRCLib search: \(searchURL)")
        
        return session.dataTaskPublisher(for: searchURL)
            .timeout(.seconds(5), scheduler: DispatchQueue.global()) // Increased timeout
            .map(\.data)
            .handleEvents(receiveOutput: { data in
                print("[LyricsService] 📦 LRCLib search response: \(data.count) bytes")
            })
            .decode(type: [LRCLibSearchResult].self, decoder: JSONDecoder())
            .handleEvents(receiveOutput: { results in
                print("[LyricsService] 📝 LRCLib found \(results.count) results")
            })
            .flatMap { results -> AnyPublisher<LyricResult, Error> in
                guard let first = results.first else { 
                    print("[LyricsService] ❌ LRCLib: No search results found")
                    return Fail(error: LyricsError.notFound).eraseToAnyPublisher()
                }
                
                print("[LyricsService] 🎯 LRCLib using result: \(first.name) by \(first.artistName) (ID: \(first.id))")
                // Fetch the full lyrics using a separate publisher
                return self.fetchLRCLibLyricsPublisher(id: first.id)
            }
            .eraseToAnyPublisher()
    }
    
    private func fetchLRCLibLyricsPublisher(id: Int) -> AnyPublisher<LyricResult, Error> {
        let url = URL(string: "https://lrclib.net/api/get/\(id)")!
        print("[LyricsService] 📥 LRCLib fetching lyrics: \(url)")
        
        return session.dataTaskPublisher(for: url)
            .timeout(.seconds(5), scheduler: DispatchQueue.global())
            .map(\.data)
            .handleEvents(receiveOutput: { data in
                print("[LyricsService] 📦 LRCLib lyrics response: \(data.count) bytes")
            })
            .decode(type: LRCLibLyricsResponse.self, decoder: JSONDecoder())
            .map { response in
                let lyrics = response.syncedLyrics ?? response.plainLyrics ?? ""
                print("[LyricsService] 🎵 LRCLib lyrics length: \(lyrics.count) chars, synced: \(response.syncedLyrics != nil)")
                return LyricResult(
                    lyrics: lyrics,
                    source: .lrclib,
                    hasTimestamps: response.syncedLyrics != nil,
                    wordLevel: false
                )
            }
            .eraseToAnyPublisher()
    }
    
    private func searchLRCLib(artist: String, title: String) -> AnyPublisher<[LyricSearchResult], Error> {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title)
        ]
        
        return session.dataTaskPublisher(for: components.url!)
            .timeout(.seconds(3), scheduler: DispatchQueue.global())
            .map(\.data)
            .decode(type: [LRCLibSearchResult].self, decoder: JSONDecoder())
            .map { results in
                return results.map { result in
                    LyricSearchResult(
                        id: String(result.id),
                        title: result.name,
                        artist: result.artistName,
                        album: result.albumName,
                        duration: Int(result.duration),
                        source: .lrclib,
                        hasTimestamps: true,
                        confidence: self.calculateConfidence(
                            resultTitle: result.name,
                            resultArtist: result.artistName,
                            targetTitle: title,
                            targetArtist: artist
                        )
                    )
                }
            }
            .eraseToAnyPublisher()
    }
    
    // MARK: - LRCApi Implementation (HisAtri/LrcApi)
    
    private func fetchFromLRCApi(artist: String, title: String, duration: TimeInterval?) -> AnyPublisher<LyricResult, Error> {
        // Using public instance - can be configured to use self-hosted instance
        let baseURL = "https://api.lrc.cx" // Correct public instance URL
        
        var components = URLComponents(string: "\(baseURL)/lyrics")!
        components.queryItems = [
            URLQueryItem(name: "artist", value: artist),
            URLQueryItem(name: "title", value: title)
        ]
        
        let searchURL = components.url!
        print("[LyricsService] 🔍 LRCApi search: \(searchURL)")
        
        return session.dataTaskPublisher(for: searchURL)
            .timeout(.seconds(6), scheduler: DispatchQueue.global())
            .map(\.data)
            .handleEvents(receiveOutput: { data in
                print("[LyricsService] 📦 LRCApi response: \(data.count) bytes")
            })
            .tryMap { data in
                // LRCApi returns raw LRC text, not JSON
                guard let lrcString = String(data: data, encoding: .utf8) else {
                    throw LyricsError.parseError
                }
                return lrcString
            }
            .map { lrcString in
                print("[LyricsService] 🎵 LRCApi lyrics length: \(lrcString.count) chars, synced: \(lrcString.contains("["))")
                return LyricResult(
                    lyrics: lrcString,
                    source: .lrcapi,
                    hasTimestamps: lrcString.contains("["), // Check for LRC timestamps
                    wordLevel: false // LRCApi provides line-level timing
                )
            }
            .eraseToAnyPublisher()
    }
    
    private func searchLRCApi(artist: String, title: String) -> AnyPublisher<[LyricSearchResult], Error> {
        // LRCApi doesn't have a separate search endpoint - it returns direct results
        return fetchFromLRCApi(artist: artist, title: title, duration: nil)
            .map { result in
                if result.lyrics.isEmpty {
                    return []
                } else {
                    return [LyricSearchResult(
                        id: "\(artist)-\(title)",
                        title: title,
                        artist: artist,
                        album: "",
                        duration: 0,
                        source: .lrcapi,
                        hasTimestamps: result.hasTimestamps,
                        confidence: 0.9 // High confidence since it's a direct match
                    )]
                }
            }
            .catch { _ in Just([LyricSearchResult]()).setFailureType(to: Error.self) }
            .eraseToAnyPublisher()
    }
    
    // MARK: - TextAlive Implementation (Word-level timing specialist)
    
    private func fetchFromTextAlive(artist: String, title: String) -> AnyPublisher<LyricResult, Error> {
        // TextAlive API requires developer token and works with specific song IDs
        // This is a simplified implementation - requires proper API key and song discovery
        
        print("[LyricsService] ⚠️ TextAlive requires developer token and song ID mapping")
        
        // For now, return empty result with proper word-level capability flag
        return Just(LyricResult(lyrics: "", source: .textalive, hasTimestamps: false, wordLevel: true))
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }
    
    private func searchTextAlive(artist: String, title: String) -> AnyPublisher<[LyricSearchResult], Error> {
        // TextAlive search would require proper API integration with developer token
        return Just([LyricSearchResult]())
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }
    
    // MARK: - Netease Implementation (Chinese service with great timing)
    
    private func fetchFromNetease(artist: String, title: String) -> AnyPublisher<LyricResult, Error> {
        // TODO: Implement Netease API
        print("[LyricsService] ⚠️ Netease not implemented yet")
        return Just(LyricResult.empty)
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }
    
    private func fetchNeteaseLyrics(songId: Int) -> AnyPublisher<LyricResult, Error> {
        let url = URL(string: "https://music.163.com/api/song/lyric?id=\(songId)&lv=1&kv=1&tv=-1")!
        
        return session.dataTaskPublisher(for: url)
            .timeout(.seconds(3), scheduler: DispatchQueue.global())
            .map(\.data)
            .decode(type: NeteaseLyricsResult.self, decoder: JSONDecoder())
            .map { result in
                let lyrics = result.lrc?.lyric ?? ""
                let wordLevelLyrics = result.klyric?.lyric ?? ""
                
                // Prefer word-level lyrics if available
                let finalLyrics = !wordLevelLyrics.isEmpty ? wordLevelLyrics : lyrics
                
                return LyricResult(
                    lyrics: finalLyrics,
                    source: .netease,
                    hasTimestamps: finalLyrics.contains("["),
                    wordLevel: !wordLevelLyrics.isEmpty
                )
            }
            .eraseToAnyPublisher()
    }
    
    private func searchNetease(artist: String, title: String) -> AnyPublisher<[LyricSearchResult], Error> {
        let searchQuery = "\(artist) \(title)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let url = URL(string: "https://music.163.com/api/search/get/web?s=\(searchQuery)&type=1&offset=0&total=true&limit=10")!
        
        return session.dataTaskPublisher(for: url)
            .timeout(.seconds(4), scheduler: DispatchQueue.global())
            .map(\.data)
            .decode(type: NeteaseSearchResult.self, decoder: JSONDecoder())
            .map { searchResult in
                return searchResult.result.songs.map { song in
                    LyricSearchResult(
                        id: String(song.id),
                        title: song.name,
                        artist: song.artists.first?.name ?? "",
                        album: song.album?.name ?? "",
                        duration: song.duration / 1000, // Convert from ms
                        source: .netease,
                        hasTimestamps: true,
                        confidence: self.calculateConfidence(
                            resultTitle: song.name,
                            resultArtist: song.artists.first?.name ?? "",
                            targetTitle: title,
                            targetArtist: artist
                        )
                    )
                }
            }
            .eraseToAnyPublisher()
    }
    
    // MARK: - Genius Implementation (Plain text fallback)
    
    private func fetchFromGenius(artist: String, title: String) -> AnyPublisher<LyricResult, Error> {
        // Note: Genius requires API key and web scraping for full lyrics
        // For now, return empty result. Can be implemented later with proper API key
        return Just(LyricResult.empty)
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }
    
    private func searchGenius(artist: String, title: String) -> AnyPublisher<[LyricSearchResult], Error> {
        return Just([LyricSearchResult]())
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }
    
    // MARK: - Musixmatch Implementation (Premium service)
    
    private func fetchFromMusixmatch(artist: String, title: String) -> AnyPublisher<LyricResult, Error> {
        // Note: Musixmatch requires API key and has rate limits
        // Can be implemented later with proper API credentials
        return Just(LyricResult.empty)
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }
    
    private func searchMusixmatch(artist: String, title: String) -> AnyPublisher<[LyricSearchResult], Error> {
        return Just([LyricSearchResult]())
            .setFailureType(to: Error.self)
            .eraseToAnyPublisher()
    }
    
    // MARK: - Helper Methods
    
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
    
    private func calculateConfidence(resultTitle: String, resultArtist: String, targetTitle: String, targetArtist: String) -> Double {
        let titleMatch = stringSimilarity(resultTitle.lowercased(), targetTitle.lowercased())
        let artistMatch = stringSimilarity(resultArtist.lowercased(), targetArtist.lowercased())
        
        // Weight title match more heavily
        return (titleMatch * 0.7) + (artistMatch * 0.3)
    }
    
    private func stringSimilarity(_ s1: String, _ s2: String) -> Double {
        let longer = s1.count > s2.count ? s1 : s2
        let shorter = s1.count > s2.count ? s2 : s1
        
        if longer.count == 0 { return 1.0 }
        
        let editDistance = levenshteinDistance(shorter, longer)
        return (Double(longer.count) - Double(editDistance)) / Double(longer.count)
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
    
    private func rankSearchResults(_ results: [LyricSearchResult], targetArtist: String, targetTitle: String) -> [LyricSearchResult] {
        return results
            .sorted { $0.confidence > $1.confidence }
            .prefix(10) // Limit to top 10 results
            .map { $0 }
    }
}

// MARK: - Data Models

enum LyricSource: String, CaseIterable, Codable {
    case lrclib = "LRCLib"
    case lrcapi = "LRCApi"
    case textalive = "TextAlive"
    case netease = "Netease"
    case genius = "Genius"
    case musixmatch = "Musixmatch"
}

struct LyricResult {
    let lyrics: String
    let source: LyricSource
    let hasTimestamps: Bool
    let wordLevel: Bool
    
    static let empty = LyricResult(lyrics: "", source: .lrclib, hasTimestamps: false, wordLevel: false)
}

struct LyricSearchResult: Identifiable, Codable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: Int
    let source: LyricSource
    let hasTimestamps: Bool
    let confidence: Double
}

enum LyricsError: Error {
    case notFound
    case networkError
    case parseError
}

// MARK: - API Response Models

struct LRCLibSearchResult: Codable {
    let id: Int
    let name: String
    let artistName: String
    let albumName: String
    let duration: Double
    let instrumental: Bool
}

struct LRCLibLyricsResponse: Codable {
    let id: Int
    let name: String
    let artistName: String
    let albumName: String?
    let duration: Double
    let plainLyrics: String?
    let syncedLyrics: String?
    let instrumental: Bool
}

struct NeteaseSearchResult: Codable {
    let result: NeteaseResult
}

struct NeteaseResult: Codable {
    let songs: [NeteaseSong]
}

struct NeteaseSong: Codable {
    let id: Int
    let name: String
    let artists: [NeteaseArtist]
    let album: NeteaseAlbum?
    let duration: Int
}

struct NeteaseArtist: Codable {
    let name: String
}

struct NeteaseAlbum: Codable {
    let name: String
}

struct NeteaseLyricsResult: Codable {
    let lrc: NeteaseLRC?
    let klyric: NeteaseLRC? // Word-level lyrics
}

struct NeteaseLRC: Codable {
    let lyric: String
}

// Note: LRCApi returns raw LRC text, so no specific response model needed