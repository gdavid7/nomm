# Nomm

**Connecting Bite by Bite**

Nomm is a native iOS app for discovering restaurants through trusted social circles. See where your friends ate, log where you ate, and discover new spots — all on a live map.

## What It Does

- **Map-first discovery** — Full-bleed MapKit map with friend avatar pins at captured venues
- **Social proof over reviews** — No star ratings or anonymous reviews. A friend's recommendation is worth more than a 4.2/5 from strangers
- **Capture flow** — Tap + to log a restaurant visit with an emoji rating
- **Groups** — Organize friends into groups, filter the map by group, invite with share codes
- **Sign in with Apple** — One-tap authentication, zero friction

## Tech Stack

| Layer | Choice |
|-------|--------|
| UI | SwiftUI (iOS 17+) |
| Maps | MapKit (native) |
| Venue Search | MapKit (MKLocalSearch) |
| Database | Supabase (Postgres + Auth + Storage) |
| Auth | Sign in with Apple |
| Package | `supabase-swift` (SPM) — only third-party dependency |

## Project Structure

```
Nomm/
├── App/           # Entry point, tab navigation, routing
├── Models/        # Data models and DTOs
├── Views/
│   ├── Map/       # Map screen, venue pins, detail sheets
│   ├── Auth/      # Sign-in, username setup
│   ├── Capture/   # Capture flow, venue picker, emoji picker
│   ├── Groups/    # Group list, detail, create/join
│   ├── Settings/  # Profile, settings
│   └── ...
├── ViewModels/    # Business logic (MVVM)
├── Services/      # Supabase, Location, data caching
└── Utilities/     # Extensions, helpers
```

## Setup

1. Clone the repo
2. Create `config.xcconfig` in the project root with your credentials:
   ```
   SUPABASE_HOST = your-project.supabase.co
   SUPABASE_ANON_KEY = your-anon-key
   ```
3. Run `xcodegen generate` to regenerate the Xcode project
4. Open `Nomm.xcodeproj` and build

> **Note:** `config.xcconfig` is gitignored — never commit API keys.

## Requirements

- iOS 17.0+
- Xcode 15+
- Swift 5.0+
