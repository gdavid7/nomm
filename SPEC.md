# 🍽 Nomm — Technical Specification
**Connecting Bite by Bite** · iOS / Swift · v1.0 · 2025

---

## 1. Product Overview

Nomm is a native iOS app for discovering restaurants through trusted social circles. Users see friend check-ins pinned to a map, organized by groups. No anonymous reviews — only people you know.

> **Core loop:** Open app → see where friends ate → log where you ate. Everything else is secondary.

- **Target audience:** Ages 16–24, college students, US & Canada
- **Scope v1:** Restaurants and bars only
- **Platform:** iOS only — SwiftUI, native-first throughout

---

## 2. Design Philosophy & Tone

> ⚠️ **This is a social app — NOT a review app.**
> Nomm should feel like Instagram or Snapchat, not Yelp or Google Maps. Friends and their faces are the hero element. Food discovery is the byproduct.

### 2.1 What This Means in Practice

| Principle | Implementation |
|---|---|
| **Social first** | Profile photos dominate the UI. The map is alive with faces, not restaurant logos or star ratings. |
| **No Yelp vibes** | No aggregate scores, no review cards, no "top 10 lists". A single friend's 🔥 is worth more than a 4.2/5 from strangers. |
| **Capture ≠ Review** | Logging a restaurant is a social act — "I was here" — not a formal review. Language and UI should reflect this. |
| **Full-bleed, bold** | Dark-mode friendly. Full-bleed map. Bold typography. Feels premium and social, not utilitarian. |
| **Faces over data** | When a pin is tapped, the friend's avatar and name appear before any venue info. |
| **Clout is a feature** | People want to show off where they've eaten. Lean into this — don't sanitize it into a utility. |

### 2.2 Visual Reference Points

- **Snapchat Snap Map** — tight zoom, faces on a live map, social energy
- **Instagram Stories** — bold, full-bleed, photo-forward
- **Life360** — group switcher UI pattern
- **Uber** — clean elegant map style (use MapKit's equivalent)

> ❌ Avoid: form-like layouts, star ratings, long text blocks, Yelp-style review cards, anything that looks like a directory.

---

## 3. Technology Stack

| Layer | Choice |
|---|---|
| UI | SwiftUI — all screens and components |
| Maps | MapKit (native iOS) — pins, map style, location |
| Venue Search | MKLocalSearch — nearby restaurant lookup, free |
| Database | Supabase (Postgres) — fully serverless, no managed backend |
| Auth | Sign in with Apple + Supabase Auth |
| Storage | Supabase Storage — photos, avatars |
| Realtime | Supabase Realtime — live feed *(post-MVP)* |
| Local Cache | SwiftData — offline support *(post-MVP)* |
| Push | APNs via Supabase Edge Functions *(post-MVP)* |
| Moderation | Apple Vision framework — on-device photo check *(post-MVP)* |
| Package | `supabase-swift` (SPM) — only third-party dependency |

> Auth note: Sign in with Apple for v1. Phone/OTP is a Phase 2 option if contact discovery becomes a priority — adds SMS cost and complexity.

---

## 4. Database Schema (Supabase / Postgres)

### users
| Column | Type / Notes |
|---|---|
| id | uuid PK — Supabase Auth user id |
| apple_user_id | text — from Sign in with Apple |
| username | text — editable, defaults to Apple display name |
| avatar_url | text — Supabase Storage path |
| created_at | timestamptz |

### venues
| Column | Type / Notes |
|---|---|
| id | uuid PK |
| name | text |
| latitude / longitude | double — WGS84 |
| address | text |
| map_item_id | text — MKMapItem identifier, nullable |
| created_by | uuid FK → users.id |
| created_at | timestamptz |

### captures
| Column | Type / Notes |
|---|---|
| id | uuid PK |
| user_id | uuid FK → users.id |
| venue_id | uuid FK → venues.id |
| emoji_rating | text — single emoji e.g. 🔥 😐 💀 |
| note | text — optional, max 150 chars |
| photo_url | text — Supabase Storage path, nullable |
| visited_at | timestamptz |
| created_at | timestamptz |

### groups
| Column | Type / Notes |
|---|---|
| id | uuid PK |
| name | text |
| logo_url | text — nullable |
| color_hex | text — 6-char hex for map ring color |
| invite_code | text — short unique join code |
| is_invite_only | bool — admin toggle, default false |
| type | enum: `tight` \| `campus` |
| created_by | uuid FK → users.id (auto admin) |
| created_at | timestamptz |

### group_members
| Column | Type / Notes |
|---|---|
| group_id | uuid FK → groups.id |
| user_id | uuid FK → users.id |
| role | enum: `admin` \| `member` |
| joined_at | timestamptz |

### capture_groups *(join table)*
Links a capture to one or more groups. User selects which groups to share to at capture time.

| Column | Type / Notes |
|---|---|
| capture_id | uuid FK → captures.id |
| group_id | uuid FK → groups.id |

---

## 5. Screens & Features

### 5.1 Map Screen *(default tab)*
- Full-bleed MapKit map, opens on user location at **0.008° span (~600m radius)** — Snapchat-like tight zoom
- Friend avatar pins at captured venues; ring color = group color; split ring if multiple groups
- Stacked pins (multiple friends, same venue) expand on tap to show individual pins
- Tapping a pin → Venue Detail Card (bottom sheet)
- Group filter pills at top — tap to isolate/re-add groups; haptic feedback on toggle
- Settings avatar icon top-right → Settings sheet

**Venue Detail Card**
- Hero: friend avatar + username + timestamp — shown *before* venue info
- Venue name and address
- Photo: user's capture photo → MKMapItem thumbnail fallback → no photo if neither exists
- Emoji rating + note (if any)
- Multiple captures at same venue → swipeable cards, one per friend
- Tap venue name → opens native Maps app for navigation

**Pin Ordering Algorithm**
`Score = (capture_count × 0.6) + (recency × 0.4)` where `recency = 1 / (1 + days_since_last_capture)`. Highest score renders on top.

---

### 5.2 Capture Flow
1. Tap **+** → `MKLocalSearch` fires for restaurants within 300m
2. Bottom sheet shows ranked nearby venues by distance — tap one to select
3. If venue missing: type name, drop pin → saved to `venues` table, visible to all future users at that location
4. Optional drawer: emoji rating picker (🔥 😋 😐 💀), note (max 150 chars), photo, group selector
5. Tap **Capture** → insert to Supabase → pin appears immediately (optimistic update) → haptic success

---

### 5.3 Groups Tab

**Group List**
- List of all user's groups — logo, name, member count, last activity
- Tap → Group Detail · **+** button → Create Group

**Group Detail**
- Activity feed: *"[Avatar] Sophie captured The Clove Bar · 2h ago 🔥"* — tapping jumps to map pin
- Members tab — avatar grid with usernames
- Admin controls: rename, change logo/color, toggle invite-only, regenerate invite link, remove members

**Group Types**
| Type | Behavior |
|---|---|
| `tight` | 5–30 members. Push notifications on capture and join. Typical: friend group, intern cohort, run club. |
| `campus` | Unlimited members. No push notifications (spam prevention). Typical: university, city food scene. |

**Joining & Creating**
- Every group has a short invite code (e.g. `NOMM-7X2K`) and a shareable deep link
- Admin can regenerate code anytime; old code expires immediately
- Create group: name, logo (photo or emoji), type, color — creator becomes admin

---

### 5.4 Recommendations Tab *(post-MVP)*
Personalized venue suggestions based on capture history and group activity. Implementation TBD.

---

### 5.5 Auth & Onboarding
- Sign in with Apple — one tap, zero friction, required by App Store
- Username screen on first login — pre-filled with Apple display name, fully editable
- Prompt to join or create first group before reaching map
- Supabase Auth session persists; silent re-auth on open

---

## 6. Backend Architecture (Supabase)

### 6.1 Row Level Security (RLS)
- **users** — read/update own row only
- **captures** — readable by group members who share a group with author; writable by author only
- **venues** — readable and insertable by all authenticated users
- **groups** — readable by members; updates by admins only
- **group_members** — readable by group members; insertable on valid invite code

### 6.2 Storage Buckets
| Bucket | Rules |
|---|---|
| `avatars` | Public read. JPEG/PNG, max 2MB. |
| `capture-photos` | Public read. JPEG/PNG, max 10MB. Vision-checked before upload. |
| `group-logos` | Public read. JPEG/PNG, max 2MB. |

### 6.3 Edge Functions *(post-MVP)*
- `send-notification` — DB webhook on captures INSERT → APNs push to group members
- `moderate-content` — server-side fallback if on-device Vision confidence is low

### 6.4 Realtime *(post-MVP)*
- `captures` channel — INSERT events filtered by user's group_ids → live map pins + activity feed
- `group_members` channel — INSERT events → "someone joined" push

---

## 7. Xcode Project Structure

| Folder | Contents |
|---|---|
| `App/` | Entry point, scene config |
| `Models/` | SwiftData models, Supabase DTOs |
| `Views/Map/` | MapView, PinView, VenueDetailCard |
| `Views/Capture/` | CaptureSheet, VenuePicker, EmojiPicker |
| `Views/Groups/` | GroupList, GroupDetail, CreateGroup, JoinGroup |
| `Views/Onboarding/` | SignInView, UsernameSetup, FirstGroupView |
| `Views/Settings/` | SettingsView, ProfileEditView |
| `ViewModels/` | MapViewModel, CaptureViewModel, GroupViewModel |
| `Services/` | SupabaseService, LocationService, NotificationService, ModerationService |
| `Utilities/` | Extensions, constants, helpers |

---

## 8. MVP Build Instructions

> ⚠️ **Instructions for Claude Code:**
> This is the full north-star spec. **Do NOT build everything at once.** Build MVP 0–4 below, then stop. The owner will return for post-MVP phases.
> **When in doubt: working and simple beats polished and complex.**

### 8.1 MVP Goal
A small group of real people can install the app, sign in, join a shared group, drop a pin at a restaurant, and see each other's pins on the map.

### 8.2 MVP Phases

| Phase | Goal | Build — Nothing More |
|---|---|---|
| MVP 0 | Setup | Xcode project, Supabase schema, Sign in with Apple, 3-tab nav shell |
| MVP 1 | Map | Full-bleed MapKit, CoreLocation, 0.008° zoom, fetch + render avatar pins from Supabase |
| MVP 2 | Capture | Tap + → MKLocalSearch list → tap venue → insert row → pin appears. No emoji/photo/note yet. |
| MVP 3 | Groups | Create group (name + color), invite code, join by code, group filter pills on map |
| MVP 4 | Detail + Emoji | Tap pin → detail card (avatar, name, timestamp, venue). Emoji picker in capture flow. Edit username in settings. |

### 8.3 Cut from MVP

| Feature | Reason |
|---|---|
| Photo uploads | Storage + moderation complexity. Cut entirely. |
| Push notifications | APNs is its own project. Poll on foreground only. |
| Realtime | Poll Supabase on foreground. Add post-MVP. |
| Capture notes | Nice-to-have. Not core. |
| Campus group type | One type only for MVP. |
| SwiftData caching | Fetch fresh every time. Optimize later. |
| Admin controls | Creator has no special MVP powers. |
| Haptics + animations | Post-MVP polish phase. |
| Recommendations tab | Placeholder shell only. |

---

## 9. Open Questions

- **Emoji palette** — finalize default set (suggested: 🔥 😋 😐 💀 🤑 🫶)
- **Venue deduplication** — fuzzy name + proximity match if two users add the same restaurant manually
- **Group color palette** — define 10 default colors for auto-assignment
- **Profile page** — public capture map per user? (supports the "clout" angle)
- **Capture editing** — can users delete a past capture?
- **Rate limiting** — suggested: 1 capture per user per venue per 12h

---

*— End of Specification —*
