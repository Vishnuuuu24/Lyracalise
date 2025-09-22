# Lyracalise - Real-time Lyrics for Your Music

**Transform your music experience with synchronized lyrics that dance with every beat.**

## App Store Description

Lyracalise brings your music to life with real-time synchronized lyrics that perfectly match your favorite songs. Whether you're listening to Spotify or any other music app, Lyracalise seamlessly displays lyrics with beautiful animations and premium Apple Music-style design.

### ✨ Key Features

**🎵 Real-time Lyric Sync**
- Automatically detects what you're playing
- Displays perfectly synchronized lyrics
- Smooth line-by-line highlighting
- Works with Spotify and other music apps

**🎨 Premium Design**
- Apple Music-inspired glassmorphism UI
- Dynamic backgrounds that match your album art
- Elegant typography optimized for readability
- Dark and light mode support

**🚀 Smart Caching**
- 30-day intelligent lyrics caching
- Instant loading for frequently played songs
- Offline access to cached lyrics
- Automatic cleanup of unused files

**📱 iOS Native Features**
- Live Activities on Lock Screen
- Widgets for your Home Screen
- Background sync support
- Haptic feedback

**🔒 Privacy First**
- No personal data collection
- Secure token storage in Keychain
- Location used only for background execution
- All lyrics cached locally

### Perfect For
- Music lovers who sing along
- Language learners studying song lyrics
- Anyone who wants to understand their favorite songs
- Users who enjoy premium, polished app experiences

### Technical Excellence
- Built with SwiftUI for maximum performance
- iOS 16+ optimization
- Memory efficient caching system
- Smooth 60fps animations

## App Store Keywords

music, lyrics, spotify, sync, real-time, karaoke, sing along, apple music, premium, glassmorphism, background, widget, live activity, cache, offline

## App Store Categories

Primary: Music
Secondary: Entertainment

## Target Audience

- Age: 13+
- Music enthusiasts
- Spotify users
- iOS power users
- People who enjoy premium app experiences

## Competitive Advantages

1. **Premium Design**: Apple Music-quality UI with glassmorphism effects
2. **Smart Caching**: Intelligent 30-day lyrics storage system
3. **iOS Native**: Full Live Activities and Widget support
4. **Privacy Focused**: No data collection, local storage only
5. **Performance**: Smooth animations and efficient memory usage

## App Store Submission Checklist

### Required Assets
- [ ] App Icon (1024x1024) - **MISSING - NEEDS CREATION**
- [ ] Screenshots for all device sizes
- [ ] App Store description (above)
- [ ] Keywords (above)
- [ ] Privacy policy URL
- [ ] Support URL

### Technical Requirements
- [x] Privacy usage descriptions added
- [x] Secure credential configuration
- [x] Proper .gitignore setup
- [x] Background modes declared
- [x] Live Activities support
- [ ] Release build configuration audit
- [ ] Error handling improvements

### App Review Guidelines Compliance
- [x] No hardcoded API keys in source (moved to configuration)
- [x] Proper privacy descriptions
- [x] User-friendly error messages
- [x] Graceful offline handling
- [ ] App icon required for submission

## Next Steps for App Store Readiness

1. **CRITICAL**: Create app icon in all required sizes
2. **CRITICAL**: Create App Store screenshots
3. **IMPORTANT**: Set up app store metadata and descriptions
4. **IMPORTANT**: Create privacy policy and support documentation
5. **NICE TO HAVE**: Enhanced error messages and user guidance

---

## Background Modes Rationale (What to enable and why)

- `audio`: Allows more consistent background timers/polling while media is playing. Aligns with music-related experiences.
- `background-processing`: For periodic maintenance (cache cleanup) when the system grants time.
- `remote-notification`: Future expansion for server-triggered refreshes (optional at present).

Not enabled: `location` (not required; would raise privacy review scope), `voip`, `external-accessory`, etc.

---

## Privacy Policy Guidance

- State clearly: no analytics, no third‑party tracking, lyrics cached locally, Spotify tokens secured in Keychain.
- Mention App Group data sharing for widgets and Live Activities state.
- Clarify background networking is limited to lyrics fetch and now‑playing checks; no location collection.
- Provide contact email and support URL.

Template outline:
- What data we collect (none personal), what we store (lyrics files, tokens), where (device only), retention (30‑day cache), and user control (remove app to erase data).

---

## Assets & Metadata

- App Icon: 1024×1024 source + Xcode asset catalog sizes.
- Screenshots: 6.7", 6.5", 5.5" (and iPad if Universal later). Show Live Activity, Widgets, main lyrics screen, caching speed, and premium UI.
- Description: Use the section above (“App Store Description”).
- Keywords: Provided above.
- Support URL and Privacy Policy URL: add to App Store Connect.

---

## Release Build Checklist

- Scheme set to `Release` for all targets.
- Bitcode N/A; strip debug symbols as appropriate.
- Remove test/unneeded files from bundle.
- Verify Info.plist privacy strings exist in app and extensions.
- Confirm App Group id across all entitlements.
- Live Activity/Widget working on device in Release.

---

## Known Review Sensitivities

- Background behavior: ensure descriptions match actual background usage; avoid implying continuous tracking.
- Spotify: do not ship hardcoded client secrets; ensure the OAuth flow is production‑safe.
- Lyrics sources: ensure TOS compliance; cache is for user convenience, not redistribution.