# CLAUDE.md — Nomm iOS App

## What This Is

Nomm is a native iOS (SwiftUI) social restaurant discovery app. Friends log visits to restaurants, see each other's pins on a live map, and organize into groups. No star ratings — just trusted friend recommendations.

## Tech Stack

- **UI:** SwiftUI, iOS 17.0+ deployment target, dark mode only
- **Maps & Search:** MapKit + MKLocalSearch (native, no Google dependency)
- **Backend:** Supabase (Postgres + Auth + Storage) via `supabase-swift` SPM package
- **Auth:** Sign in with Apple
- **Build:** XcodeGen (`project.yml` → `Nomm.xcodeproj`)
- **Config:** `config.xcconfig` (gitignored) — contains `SUPABASE_HOST`, `SUPABASE_ANON_KEY`
- **Tests:** XCTest unit test target `NommTests` (54 tests)

## Architecture: MVVM

```
NommApp.swift              # Auth state machine → routes to MainTabView
MainTabView.swift          # Snapchat-style 3-tab container (edge-swipe gesture)
AppNavigation.swift        # @Observable shared nav state (selectedTab, deepLinkJoinCode, etc.)
```

**Tab layout:**
- Tab 0: Recommendations (friend recs + personal stats)
- Tab 1: Map (home — full-bleed with friend pins + discovery layer)
- Tab 2: Groups

## Folder Structure

```
Nomm/
├── App/           # NommApp, MainTabView, AppNavigation
├── Models/        # DTOs + display models (CaptureDTO, GroupDTO, CapturePin, LocalCapture, VenueInfo)
├── Views/
│   ├── Auth/      # SignInView, AppleSignInButton
│   ├── Onboarding/ # OnboardingView, UsernameSetupView
│   ├── Capture/   # VenuePickerSheet, CaptureDetailsSheet
│   ├── Groups/    # GroupsView, GroupDetailView, CreateGroupView, JoinGroupView
│   ├── Map/       # MapView, VenuePin, DiscoveryPinView, PinDetailView, InitialsAvatarView
│   ├── Recommendations/ # RecommendationsView (recs + personal stats)
│   └── Settings/  # SettingsView
├── ViewModels/    # AuthViewModel, MapViewModel, CaptureViewModel, GroupViewModel,
│                  # VenueDetailViewModel, ForYouViewModel, RecommendationViewModel
├── Services/      # SupabaseService (singleton), AppDataStore, ImageUploadService, LocationService
└── Utilities/     # ColorExtensions, EmojiKeyboard, EdgeSwipeView, ImageCache, UsernameValidator
NommTests/         # Unit tests for models, view models, utilities
```

## Data Flow

**Three-tier persistence:**
1. **Network:** Supabase (source of truth)
2. **Disk:** `nomm_captures.json` + `nomm_feed_cache.json` in Documents directory
3. **Memory:** `AppDataStore` (@Observable) holds `[LocalCapture]` and `[GroupDTO]`

**Sync strategy:**
- Cold launch: Load from disk instantly, then background sync
- Foreground: `syncIfNeeded()` with 5-min debounce
- Pull-to-refresh: `forceSync()` ignores cooldown

**AppDataStore** is the single source of truth for session data. It's injected as an environment object from `NommApp`.

## Key Design Decisions

- **MapKit over Google Places:** `GooglePlacesService.swift` was deleted. Venue search now uses `MKLocalSearch` in `CaptureViewModel`. No external API key required for map features.
- **LocalCapture vs CaptureDTO:** `CaptureDTO` is for Supabase deserialization; `LocalCapture` is a flat Codable struct for disk + memory. Conversion happens once on sync.
- **Rate limiting:** 12-hour cooldown per user per venue, checked in `CaptureViewModel.checkRateLimit()`.
- **Content moderation:** `ImageUploadService` uses Vision framework to check image acceptability before upload.
- **Custom emoji keyboard:** `EmojiKeyboard.swift` wraps a UIViewRepresentable to force system emoji keyboard (`.emoji` UIKeyboardType unavailable in iOS 17+ SwiftUI directly).
- **Username validation:** Centralized in `UsernameValidator` — single source of truth for format rules (3–20 chars, alphanumeric + underscore).
- **Venue detail enrichment:** `VenueDetailViewModel` checks Supabase first, then falls back to MapKit for phone/website. Results are cached in-memory.
- **Discovery layer:** Popular venues (2+ captures from any users) show as muted pins on the map when user has no friend pins nearby. Grows naturally with the userbase.
- **Recommendations engine:** `RecommendationViewModel` queries venues friends visited that user hasn't, scored by friend count + recency + proximity + rating.
- **Any-emoji reactions:** Feed reactions support any emoji (not just fire). One reaction per user per capture; selecting a new emoji replaces the old one.
- **Future-ready group types:** `GroupDTO.groupType` supports "private", "school", "city" for future discoverable groups without invite codes.

## Development Setup

1. Install XcodeGen: `brew install xcodegen`
2. Create `config.xcconfig` in repo root:
   ```
   SUPABASE_HOST = your-project.supabase.co
   SUPABASE_ANON_KEY = your-anon-key
   ```
3. Run `xcodegen generate`
4. Open `Nomm.xcodeproj` and build
5. Run tests: `xcodebuild test -scheme NommTests -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`

## Known Issues / Technical Debt

- Feed deduplication across groups is done in Swift rather than at the Supabase query level
- `LocalCapture.groupColor` / `groupName` only stores first group's data (minor — pins look up groups directly)
- Captures capped at 500 with no pagination (sufficient for early users)

## Future Features (Require Server/Domain Infrastructure)

### Universal Links for Invites (HIGH PRIORITY)
Current `nomm://join/CODE` only works if app is installed. Need `https://nomm.app/join/CODE` with `apple-app-site-association` file. Routes through App Store if not installed, completes join on first launch. **Prerequisite: domain ownership + hosting for AASA file.**

### Live Activities / Dynamic Island
Show "Sophie just captured The Smith — 0.2 mi away" on Dynamic Island when a friend captures nearby. Uses ActivityKit (iOS 16.1+). Needs Supabase Realtime subscription to detect friend captures in real-time. **Most powerful iOS engagement tool for this use case.**

### Push Notifications
Standard APNs for: friend captures, reactions on your captures, group invites. Requires Supabase Edge Functions or a lightweight server to send pushes via APNs.

### Supabase Realtime
Subscribe to new captures in your groups. Pins appear live on map without pull-to-refresh. Feed updates in real-time. Foundation for Live Activities.

### Discoverable Groups (School/City)
`groups.type` column already supports "school"/"city". Build: discovery UI, location-based group suggestions, school email verification. No invite code needed for public groups.
