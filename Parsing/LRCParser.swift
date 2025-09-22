import Foundation

/// Enhanced LRC parser supporting word-level timestamps and AI-generated timing
class EnhancedLRCParser {
    
    /// Parse LRC content with support for word-level timing
    static func parse(_ lrcContent: String) -> [EnhancedLyricEntry] {
        let lines = lrcContent.components(separatedBy: .newlines)
        var entries: [EnhancedLyricEntry] = []
        
        for line in lines {
            if let entry = parseLine(line) {
                entries.append(entry)
            }
        }
        
        return entries.sorted { $0.time < $1.time }
    }
    
    /// Convert enhanced entries back to simple tuple format for compatibility
    static func parseToLegacyFormat(_ lrcContent: String) -> [LyricEntry] {
        let enhancedEntries = parse(lrcContent)
        return enhancedEntries.map { entry in
            (time: entry.time, line: entry.text)
        }
    }
    
    private static func parseLine(_ line: String) -> EnhancedLyricEntry? {
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        guard !trimmedLine.isEmpty else { return nil }
        
        // Enhanced regex for both line-level and word-level timestamps
        let pattern = #"\[(\d{2}):(\d{2})\.(\d{2,3})\](.+)"#
        
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(in: trimmedLine, options: [], range: NSRange(location: 0, length: trimmedLine.count)) else {
            return nil
        }
        
        let minutes = Int((trimmedLine as NSString).substring(with: match.range(at: 1))) ?? 0
        let seconds = Int((trimmedLine as NSString).substring(with: match.range(at: 2))) ?? 0
        let milliseconds = Int((trimmedLine as NSString).substring(with: match.range(at: 3))) ?? 0
        
        let text = (trimmedLine as NSString).substring(with: match.range(at: 4))
        let time = TimeInterval(minutes * 60 + seconds) + TimeInterval(milliseconds) / (milliseconds > 99 ? 1000 : 100)
        
        // Check if this line contains word-level timestamps
        let words = parseWordLevelTimestamps(text)
        
        return EnhancedLyricEntry(
            time: time,
            text: words.isEmpty ? text : words.map(\.text).joined(separator: " "),
            words: words
        )
    }
    
    /// Parse word-level timestamps like: <00:15.50>Hello <00:15.80>world
    /// Also supports Netease format: [00:15.50]Hello[00:15.80]world
    /// Enhanced format: {00:15.500}Hello {00:15.800}world (millisecond precision)
    /// Whisper format: <|00:15.500|>Hello <|00:15.800|>world
    private static func parseWordLevelTimestamps(_ text: String) -> [WordEntry] {
        var words: [WordEntry] = []
        
        // Pattern 1: <mm:ss.ms>word format (standard)
        words = parsePattern(text, pattern: #"<(\d{2}):(\d{2})\.(\d{2,3})>([^<]+)"#, precision: .auto)
        if !words.isEmpty { return words }
        
        // Pattern 2: [mm:ss.ms]word format (Netease style)
        words = parsePattern(text, pattern: #"\[(\d{2}):(\d{2})\.(\d{2,3})\]([^\[]+)"#, precision: .auto)
        if !words.isEmpty { return words }
        
        // Pattern 3: {mm:ss.ms}word format (enhanced precision)
        words = parsePattern(text, pattern: #"\{(\d{2}):(\d{2})\.(\d{2,3})\}([^{]+)"#, precision: .auto)
        if !words.isEmpty { return words }
        
        // Pattern 4: <|mm:ss.ms|>word format (Whisper-style)
        words = parsePattern(text, pattern: #"<\|(\d{2}):(\d{2})\.(\d{2,3})\|>([^<]+)"#, precision: .auto)
        if !words.isEmpty { return words }
        
        // Pattern 5: JSON-style format: {"start": 15.500, "text": "Hello"}
        words = parseJSONTimestamps(text)
        if !words.isEmpty { return words }
        
        return words
    }
    
    /// Helper method to parse timestamp patterns with different precisions
    private static func parsePattern(_ text: String, pattern: String, precision: TimestampPrecision) -> [WordEntry] {
        var words: [WordEntry] = []
        
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return words }
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: text.count))
        
        for match in matches {
            let minutes = Int((text as NSString).substring(with: match.range(at: 1))) ?? 0
            let seconds = Int((text as NSString).substring(with: match.range(at: 2))) ?? 0
            let msString = (text as NSString).substring(with: match.range(at: 3))
            let wordText = (text as NSString).substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespaces)
            
            // Handle different millisecond precisions
            let milliseconds: Double
            switch precision {
            case .auto:
                milliseconds = msString.count == 3 ? Double(Int(msString) ?? 0) : Double(Int(msString) ?? 0) * 10
            case .centiseconds:
                milliseconds = Double(Int(msString) ?? 0) * 10
            case .milliseconds:
                milliseconds = Double(Int(msString) ?? 0)
            }
            
            let time = TimeInterval(minutes * 60 + seconds) + milliseconds / 1000
            
            if !wordText.isEmpty {
                words.append(WordEntry(time: time, text: wordText))
            }
        }
        
        return words
    }
    
    /// Parse JSON-style timestamps for modern word-level formats
    private static func parseJSONTimestamps(_ text: String) -> [WordEntry] {
        var words: [WordEntry] = []
        
        // Look for JSON array of word objects
        let pattern = #"\{"start":\s*(\d+\.?\d*),\s*"text":\s*"([^"]+)"\}"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return words }
        
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: text.count))
        
        for match in matches {
            let timeString = (text as NSString).substring(with: match.range(at: 1))
            let wordText = (text as NSString).substring(with: match.range(at: 2))
            
            if let time = Double(timeString) {
                words.append(WordEntry(time: TimeInterval(time), text: wordText))
            }
        }
        
        return words
    }
    
    /// Timestamp precision helper
    private enum TimestampPrecision {
        case auto           // Auto-detect based on length
        case centiseconds   // 2 digits = centiseconds (multiply by 10)
        case milliseconds   // 3 digits = milliseconds
    }
    
    /// Export entries to enhanced LRC format with word-level timing
    static func exportToEnhancedLRC(_ entries: [EnhancedLyricEntry], includeWordTimestamps: Bool = true) -> String {
        var lrcLines: [String] = []
        
        for entry in entries {
            let timeString = formatTime(entry.time, precision: .milliseconds)
            
            if includeWordTimestamps && entry.hasWordLevelTimestamps {
                // Export with word-level timestamps using enhanced format
                var wordTimedLine = "[\(timeString)]"
                
                for word in entry.words {
                    let wordTimeString = formatTime(word.time, precision: .milliseconds)
                    wordTimedLine += "<\(wordTimeString)>\(word.text) "
                }
                
                lrcLines.append(wordTimedLine.trimmingCharacters(in: .whitespaces))
            } else {
                // Standard line-level format
                lrcLines.append("[\(timeString)]\(entry.text)")
            }
        }
        
        return lrcLines.joined(separator: "\n")
    }
    
    /// Format time with specified precision
    private static func formatTime(_ time: TimeInterval, precision: TimestampPrecision) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        
        switch precision {
        case .centiseconds:
            let centiseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 100)
            return String(format: "%02d:%02d.%02d", minutes, seconds, centiseconds)
        case .milliseconds, .auto:
            let milliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 1000)
            return String(format: "%02d:%02d.%03d", minutes, seconds, milliseconds)
        }
    }
    
    /// Export to JSON format for modern applications
    static func exportToJSON(_ entries: [EnhancedLyricEntry]) -> String {
        let jsonEntries = entries.map { entry in
            let words = entry.words.map { word in
                """
                {"start": \(word.time), "text": "\(word.text)"}
                """
            }
            
            return """
            {
                "time": \(entry.time),
                "text": "\(entry.text)",
                "words": [\(words.joined(separator: ", "))]
            }
            """
        }
        
        return """
        {
            "lyrics": [
                \(jsonEntries.joined(separator: ",\n    "))
            ]
        }
        """
    }
    
    /// Generate word-level timestamps using AI estimation for regular LRC files
    static func generateWordTimestamps(for entry: EnhancedLyricEntry, nextEntryTime: TimeInterval?) -> EnhancedLyricEntry {
        guard entry.words.isEmpty else { return entry }
        
        let words = entry.text.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard words.count > 1 else { return entry }
        
        // Calculate duration until next line or use default 4 seconds
        let duration = (nextEntryTime ?? (entry.time + 4.0)) - entry.time
        let baseTimePerWord = duration / Double(words.count)
        
        var wordEntries: [WordEntry] = []
        
        for (index, word) in words.enumerated() {
            // Add slight variation to make timing more natural
            let variation = Double.random(in: 0.8...1.2)
            let adjustedTimePerWord = baseTimePerWord * variation
            let wordTime = entry.time + (adjustedTimePerWord * Double(index))
            
            wordEntries.append(WordEntry(time: wordTime, text: word))
        }
        
        return EnhancedLyricEntry(
            time: entry.time,
            text: entry.text,
            words: wordEntries
        )
    }
    
    /// Generate word timestamps for an entire lyrics set
    static func enhanceWithWordTimestamps(_ entries: [EnhancedLyricEntry]) -> [EnhancedLyricEntry] {
        return entries.enumerated().map { index, entry in
            let nextTime = index + 1 < entries.count ? entries[index + 1].time : nil
            return generateWordTimestamps(for: entry, nextEntryTime: nextTime)
        }
    }
    
    /// Convert legacy LyricEntry array to enhanced format
    static func enhanceLegacyEntries(_ legacyEntries: [LyricEntry]) -> [EnhancedLyricEntry] {
        return legacyEntries.map { entry in
            EnhancedLyricEntry(
                time: entry.time,
                text: entry.line,
                words: []
            )
        }
    }
    
    /// Smart timing algorithm that analyzes syllables and word complexity
    static func generateSmartWordTimestamps(for entry: EnhancedLyricEntry, nextEntryTime: TimeInterval?) -> EnhancedLyricEntry {
        guard entry.words.isEmpty else { return entry }
        
        let words = entry.text.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard words.count > 1 else { return entry }
        
        let duration = (nextEntryTime ?? (entry.time + 4.0)) - entry.time
        
        // Calculate relative weights based on word length and complexity
        let wordWeights = words.map { word -> Double in
            let baseWeight = Double(word.count)
            let syllableWeight = Double(estimateSyllables(in: word))
            return max(baseWeight, syllableWeight * 0.5)
        }
        
        let totalWeight = wordWeights.reduce(0, +)
        
        var wordEntries: [WordEntry] = []
        var currentTime = entry.time
        
        for (index, word) in words.enumerated() {
            let wordDuration = (wordWeights[index] / totalWeight) * duration
            wordEntries.append(WordEntry(time: currentTime, text: word))
            currentTime += wordDuration
        }
        
        return EnhancedLyricEntry(
            time: entry.time,
            text: entry.text,
            words: wordEntries
        )
    }
    
    private static func estimateSyllables(in word: String) -> Int {
        let vowels = CharacterSet(charactersIn: "aeiouyAEIOUY")
        let consonants = CharacterSet.letters.subtracting(vowels)
        
        var syllableCount = 0
        var previousWasVowel = false
        
        for char in word {
            if let scalar = UnicodeScalar(String(char)), vowels.contains(scalar) {
                if !previousWasVowel {
                    syllableCount += 1
                }
                previousWasVowel = true
            } else if let scalar = UnicodeScalar(String(char)), consonants.contains(scalar) {
                previousWasVowel = false
            }
        }
        
        // Handle silent 'e' and minimum syllable count
        if word.lowercased().hasSuffix("e") && syllableCount > 1 {
            syllableCount -= 1
        }
        
        return max(syllableCount, 1)
    }
}

// MARK: - Enhanced Data Models

/// Enhanced lyric entry with word-level support
struct EnhancedLyricEntry: Identifiable {
    let id = UUID()
    let time: TimeInterval
    let text: String
    let words: [WordEntry]
    
    var hasWordLevelTimestamps: Bool {
        !words.isEmpty
    }
    
    /// Get the currently active word at a given time
    func activeWord(at time: TimeInterval) -> WordEntry? {
        guard hasWordLevelTimestamps else { return nil }
        return words.last { $0.time <= time }
    }
    
    /// Get the progress through this line (0.0 to 1.0)
    func progress(at time: TimeInterval, nextLineTime: TimeInterval?) -> Double {
        let endTime = nextLineTime ?? (self.time + 4.0)
        guard time >= self.time else { return 0.0 }
        guard time < endTime else { return 1.0 }
        
        return (time - self.time) / (endTime - self.time)
    }
}

/// Individual word with timestamp
struct WordEntry: Identifiable {
    let id = UUID()
    let time: TimeInterval
    let text: String
    
    /// Check if this word is active at a given time
    func isActive(at time: TimeInterval, nextWordTime: TimeInterval?) -> Bool {
        let endTime = nextWordTime ?? (self.time + 2.0)
        return time >= self.time && time < endTime
    }
} 