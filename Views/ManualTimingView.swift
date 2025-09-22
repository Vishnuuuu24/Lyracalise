//
//  ManualTimingView.swift
//  Lyracalise
//
//  Created by Lyracalise on 12/26/24.
//

import SwiftUI

struct ManualTimingView: View {
    @ObservedObject var lyricSyncManager: LyricSyncManager
    @Environment(\.dismiss) private var dismiss
    
    @State private var selectedLineIndex: Int = 0
    @State private var timeOffset: Double = 0
    @State private var isPlaying = false
    @State private var currentTime: Double = 0
    @State private var editingTime: String = ""
    @State private var showingTimeEditor = false
    
    private var lyrics: [LyricEntry] {
        lyricSyncManager.loadedLyrics
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Header
                headerSection
                
                // Playback Controls
                playbackControls
                
                // Lyrics List
                lyricsListSection
                
                // Timing Adjustment Controls
                timingAdjustmentSection
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Manual Timing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        saveTimingAdjustments()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .onAppear {
            if let currentIndex = lyricSyncManager.currentLineIndex {
                selectedLineIndex = currentIndex
            }
        }
        .sheet(isPresented: $showingTimeEditor) {
            TimeEditorSheet(
                time: lyrics.indices.contains(selectedLineIndex) ? lyrics[selectedLineIndex].time : 0,
                onSave: { newTime in
                    updateLineTime(at: selectedLineIndex, to: newTime)
                }
            )
        }
    }
    
    // MARK: - Header Section
    
    private var headerSection: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lyricSyncManager.nowPlayingTitle)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                    
                    Text(lyricSyncManager.nowPlayingArtist)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(lyrics.count) lines")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(.secondary)
                    
                    Text("Offset: \(timeOffset >= 0 ? "+" : "")\(String(format: "%.1f", timeOffset))s")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(timeOffset == 0 ? .secondary : .blue)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            
            Divider()
        }
        .background(.ultraThinMaterial)
    }
    
    // MARK: - Playback Controls
    
    private var playbackControls: some View {
        HStack(spacing: 20) {
            // Previous Line
            Button(action: previousLine) {
                Image(systemName: "backward.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.blue)
            }
            .disabled(selectedLineIndex <= 0)
            
            // Play/Pause
            Button(action: togglePlayback) {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundColor(.blue)
            }
            
            // Next Line
            Button(action: nextLine) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.blue)
            }
            .disabled(selectedLineIndex >= lyrics.count - 1)
            
            Spacer()
            
            // Current Time
            VStack(alignment: .trailing, spacing: 2) {
                Text("Current Time")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
                
                Text(timeString(from: currentTime))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial)
    }
    
    // MARK: - Lyrics List
    
    private var lyricsListSection: some View {
        ScrollViewReader { proxy in
            List(lyrics.indices, id: \.self) { index in
                lyricRowView(at: index)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .onChange(of: selectedLineIndex) { newIndex in
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(newIndex, anchor: .center)
                }
            }
        }
    }
    
    private func lyricRowView(at index: Int) -> some View {
        let lyric = lyrics[index]
        let isSelected = index == selectedLineIndex
        let isCurrent = index == lyricSyncManager.currentLineIndex
        
        return Button(action: {
            selectedLineIndex = index
            HapticManager.shared.impact(.touch)
        }) {
            HStack(spacing: 16) {
                // Time display
                VStack(alignment: .trailing, spacing: 2) {
                    Text(timeString(from: lyric.time))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(isSelected ? .blue : .secondary)
                    
                    Button(action: {
                        editingTime = timeString(from: lyric.time)
                        showingTimeEditor = true
                    }) {
                        Image(systemName: "pencil.circle")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.blue.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
                .frame(width: 60)
                
                // Lyric text
                VStack(alignment: .leading, spacing: 4) {
                    Text(lyric.line.isEmpty ? "♪ Instrumental ♪" : lyric.line)
                        .font(.system(size: 16, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundColor(isSelected ? .blue : .primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                    
                    if isCurrent {
                        Text("Currently Playing")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.green)
                    }
                }
                
                Spacer()
                
                // Selection indicator
                if isSelected {
                    Circle()
                        .fill(.blue)
                        .frame(width: 8, height: 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.blue.opacity(0.1) : Color.clear)
                    .stroke(isSelected ? Color.blue.opacity(0.3) : Color.clear, lineWidth: 1)
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Timing Adjustment
    
    private var timingAdjustmentSection: some View {
        VStack(spacing: 16) {
            Divider()
            
            VStack(spacing: 12) {
                Text("Fine-tune Timing")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                
                HStack(spacing: 16) {
                    // Decrease timing
                    adjustmentButton(
                        icon: "minus.circle.fill",
                        label: "-0.5s",
                        action: { adjustTiming(by: -0.5) }
                    )
                    
                    adjustmentButton(
                        icon: "minus.circle",
                        label: "-0.1s",
                        action: { adjustTiming(by: -0.1) }
                    )
                    
                    // Reset
                    Button(action: resetTiming) {
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise.circle.fill")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundColor(.orange)
                            
                            Text("Reset")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundColor(.orange)
                        }
                    }
                    .buttonStyle(.plain)
                    
                    // Increase timing
                    adjustmentButton(
                        icon: "plus.circle",
                        label: "+0.1s",
                        action: { adjustTiming(by: 0.1) }
                    )
                    
                    adjustmentButton(
                        icon: "plus.circle.fill",
                        label: "+0.5s",
                        action: { adjustTiming(by: 0.5) }
                    )
                }
                
                // Sync to current time
                Button(action: syncToCurrentTime) {
                    HStack {
                        Image(systemName: "target")
                            .font(.system(size: 16, weight: .semibold))
                        
                        Text("Sync to Current Time")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(
                        LinearGradient(
                            colors: [.blue, .cyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .background(.ultraThinMaterial)
    }
    
    private func adjustmentButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.blue)
                
                Text(label)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.blue)
            }
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Helper Methods
    
    private func timeString(from seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        let remainingSeconds = Int(seconds) % 60
        let milliseconds = Int((seconds.truncatingRemainder(dividingBy: 1)) * 100)
        return String(format: "%d:%02d.%02d", minutes, remainingSeconds, milliseconds)
    }
    
    private func previousLine() {
        if selectedLineIndex > 0 {
            selectedLineIndex -= 1
            HapticManager.shared.impact(.touch)
        }
    }
    
    private func nextLine() {
        if selectedLineIndex < lyrics.count - 1 {
            selectedLineIndex += 1
            HapticManager.shared.impact(.touch)
        }
    }
    
    private func togglePlayback() {
        isPlaying.toggle()
        // TODO: Implement actual playback control
        HapticManager.shared.impact(.press)
    }
    
    private func adjustTiming(by offset: Double) {
        timeOffset += offset
        // Apply offset to selected line
        if lyrics.indices.contains(selectedLineIndex) {
            let newTime = max(0, lyrics[selectedLineIndex].time + offset)
            updateLineTime(at: selectedLineIndex, to: newTime)
        }
        HapticManager.shared.impact(.touch)
    }
    
    private func resetTiming() {
        timeOffset = 0
        // TODO: Reset all timing adjustments
        HapticManager.shared.impact(.press)
    }
    
    private func syncToCurrentTime() {
        if lyrics.indices.contains(selectedLineIndex) {
            updateLineTime(at: selectedLineIndex, to: currentTime)
        }
        HapticManager.shared.impact(.emphasis)
    }
    
    private func updateLineTime(at index: Int, to newTime: TimeInterval) {
        lyricSyncManager.updateLyricTiming(at: index, to: newTime)
        HapticManager.shared.impact(.touch)
    }
    
    private func saveTimingAdjustments() {
        lyricSyncManager.saveManualTimingAdjustments()
        HapticManager.shared.impact(.emphasis)
    }
}

// MARK: - Time Editor Sheet

struct TimeEditorSheet: View {
    let time: TimeInterval
    let onSave: (TimeInterval) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var minutes: String = ""
    @State private var seconds: String = ""
    @State private var milliseconds: String = ""
    
    var body: some View {
        NavigationView {
            VStack(spacing: 32) {
                VStack(spacing: 16) {
                    Text("Edit Timing")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundColor(.primary)
                    
                    Text("Adjust the exact timing for this lyric line")
                        .font(.system(size: 16, weight: .regular, design: .rounded))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                
                VStack(spacing: 20) {
                    HStack(spacing: 16) {
                        timeField(title: "Minutes", value: $minutes, range: 0...59)
                        
                        Text(":")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(.secondary)
                        
                        timeField(title: "Seconds", value: $seconds, range: 0...59)
                        
                        Text(".")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(.secondary)
                        
                        timeField(title: "Milliseconds", value: $milliseconds, range: 0...99)
                    }
                    
                    Text("Format: MM:SS.MS")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                }
                
                Spacer()
            }
            .padding(24)
            .navigationTitle("Edit Time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        let newTime = calculateTime()
                        onSave(newTime)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValidTime())
                }
            }
        }
        .onAppear {
            setupInitialValues()
        }
    }
    
    private func timeField(title: String, value: Binding<String>, range: ClosedRange<Int>) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundColor(.secondary)
            
            TextField("00", text: value)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .keyboardType(.numberPad)
                .frame(width: 60)
        }
    }
    
    private func setupInitialValues() {
        let totalMinutes = Int(time) / 60
        let totalSeconds = Int(time) % 60
        let totalMilliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 100)
        
        minutes = String(totalMinutes)
        seconds = String(format: "%02d", totalSeconds)
        milliseconds = String(format: "%02d", totalMilliseconds)
    }
    
    private func calculateTime() -> TimeInterval {
        let m = Double(minutes) ?? 0
        let s = Double(seconds) ?? 0
        let ms = Double(milliseconds) ?? 0
        
        return m * 60 + s + ms / 100
    }
    
    private func isValidTime() -> Bool {
        guard let m = Int(minutes), m >= 0,
              let s = Int(seconds), s >= 0, s < 60,
              let ms = Int(milliseconds), ms >= 0, ms < 100 else {
            return false
        }
        return true
    }
}