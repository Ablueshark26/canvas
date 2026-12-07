# Lookout Canvass

<img src="assets/brand/app_icon.png" width="72" align="right" alt="">

A Flutter app for door-to-door canvassing. **Organizers** build groups of
houses and hand them to canvassers. **Canvassers** knock the doors in their
groups, in whatever order makes sense on the ground, and record a survey or
what happened at each door. Results show up for the organizer live.

| Canvasser working a group | Organizer editing a group |
| --- | --- |
| ![](docs/screenshots/view.png) | ![](docs/screenshots/editor.png) |

## How it works

### House groups (not routes)

A *house group* is a set of doors, not an ordered path. Organizers make one by:

- **Drawing an area.** Drop points around the blocks you want, in any
  order. The app draws the shape around all of them (tap a point to take it
  out again), then **Find houses**. Every address inside the outline is pulled from
  OpenStreetMap (via the free Overpass API; no key needed). Shops, offices
  and other non-homes are skipped and duplicates merged. Where map data has
  few addresses, turn on *Include buildings without addresses*.
- **Tapping houses.** Tap the map to add a single house, or search an
  address (with a Mapbox token).
- **Editing.** Tap any pin to fix its address, remove it, or *split it into
  apartments* (one door per unit).

Each group has a name, optional notes for canvassers, and **one or more
assigned canvassers**. People sharing a group see each other's results live,
so nobody knocks the same door twice.

Houses are listed in walk order: street by street, the odd side then the even
side, by house number. Canvassers can switch to **Nearest first** using their
location.

### Door outcomes

Survey completed · Not home · Come back later · Declined · Moved / vacant ·
Inaccessible. *Not home* and *Come back later* count as **revisits** and have
their own filter. Saving again updates the door and counts the visit.

The survey asks name, age (optional), whether they plan to vote
(Yes / No / Undecided) and notes. Earlier surveys can be edited.

### Organizer tabs

- **Groups**: search, active/archived, progress per group. Open a group to
  see every door, reassign it, edit houses, export, archive or delete.
- **Map**: every active group as a shaded area, with each door colored by
  outcome.
- **Team**: each canvasser's doors, surveys and doors today, plus their
  groups.
- **Results**: totals, contact rate, outcome breakdown, plans to vote, and
  **Copy CSV** (copies straight to the clipboard: one row per house,
  unvisited doors included, safe to paste into Excel or Google Sheets).

### Canvassers

The home map shows their groups as shaded areas with progress and a count of
doors knocked today. Inside a group, the filters are *To knock / Revisit /
Done*. Tapping a door gives one-tap outcomes, the survey, walking directions
(opens the maps app), and undo.

Firestore keeps working offline, so results recorded without signal sync when
the phone reconnects.

## Setup

1. **Firebase**: the project is already wired to `lookout-3141` via
   `lib/firebase_options.dart`. To use your own, run `flutterfire configure`.
   Enable **Email/Password** sign-in and create a **Firestore** database.
2. **Security rules**: deploy the included rules:
   ```bash
   firebase deploy --only firestore:rules
   ```
   No composite indexes are needed.
3. **Run**:
   ```bash
   flutter pub get
   flutter run --dart-define=MAPBOX_TOKEN=pk.your_token_here
   ```
   While developing, the Mapbox token is optional: without it the app uses
   OpenStreetMap's free tiles and shows coordinates for tapped-in houses
   that have no typed address.
4. **Publishing**: release builds need the token. The free OpenStreetMap
   tile server doesn't allow published apps to rely on it
   ([policy](https://operations.osmfoundation.org/policies/tiles)), so a
   release build without a token shows a "Street map unavailable" notice
   instead of streets.
   ```bash
   flutter build appbundle --dart-define=MAPBOX_TOKEN=pk.your_token_here
   flutter build ipa --dart-define=MAPBOX_TOKEN=pk.your_token_here
   ```
   In your Mapbox account, limit the token to the scopes it needs (styles
   and tiles reads, geocoding). The Mapbox logo and the "© Mapbox
   © OpenStreetMap / Improve this map" credits are already on every map
   (tap the credit for the links).

### Account deletion

Any signed-in user can delete their account from the avatar menu
(**Delete account**, password required). It removes their sign-in and
profile, takes them off every group, and replaces their email with
"Deleted account" on doors they recorded. The door results themselves stay
with the campaign. The security rules allow exactly these changes, so
**redeploy the rules** after updating, or deletion fails with "permission
denied". Google Play also asks for a web page where people can request
deletion without the app; a line in your privacy policy with a contact
email works.

### Upgrading from the route-based version

Old `routes` are left untouched. Organizers see an **Import** card on the
Groups tab that turns each route into a house group (stops become houses) and
copies its results.

## Data model

| Collection | Doc id | Notes |
| --- | --- | --- |
| `users` | uid | `email`, `role` (`organizer`/`canvasser`), `displayName` |
| `groups` | auto | `name`, `instructions`, `houses[]` (`id`, `lat`, `lng`, `address?`, `unit?`), `area[]`, `assigneeIds[]`, `assigneeNames{}`, `status` |
| `responses` | `{groupId}_{houseId}` | latest result per door: `outcome`, survey fields, `canvasserId`, `visits`, `updatedAt` |

Houses are stored inside the group document (up to 1,000 per group). Results
are keyed by a stable house id, so editing a group never mixes up results.
Addresses from Mapbox lookups are not stored, per Mapbox's terms.
OpenStreetMap addresses are stored, which ODbL allows with the attribution
the app shows.

## Code map

```
lib/
  main.dart                 auth + role gate
  brand.dart                Lookout colors, fonts, logo widgets, app theme
  login_screen.dart         sign in / sign up (name, role)
  models.dart               AppUser, House, HouseGroup, HouseResult, Outcome, GroupStats
  firestore_service.dart    every Firestore read/write (+ legacy route import)
  geo.dart                  point-in-polygon, hull, walk-order sorting, address parsing
  overpass_service.dart     "find houses in this area" from OpenStreetMap
  mapbox_service.dart       reverse geocoding + address search
  location_service.dart     device location (optional everywhere)
  csv_export.dart           CSV builder
  organizer_home.dart       Groups / Map / Team / Results tabs
  group_editor_screen.dart  draw area, tap houses, assign, save
  group_detail_screen.dart  organizer view of one group
  group_view.dart           shared map + filterable house list
  canvasser_home.dart       canvasser's groups
  canvasser_group_screen.dart  knock doors, record outcomes
  survey_form.dart
  map_widgets.dart, widgets.dart
firestore.rules             security rules
test/                       unit + widget tests
```

## Tests

```bash
flutter analyze
flutter test
```

To click through the whole app locally without touching your real
Firebase project, start the emulators and point the app at them:

```bash
firebase emulators:start --only auth,firestore
```
```bash
flutter run -d chrome --dart-define=USE_EMULATORS=true
```

The security rules were checked against the Firestore emulator: role
changes, cross-group reads and writes, spoofed canvasser ids, list queries
and the legacy import.

## Known limits / next steps

- Anyone can sign up as an organizer. For real use, add an invite code or
  promote organizers by hand in the console.
- The survey questions are fixed in `survey_form.dart`. Making them
  configurable per campaign is the natural next step.
- CSV export copies to the clipboard. Native file sharing would need
  `share_plus`.

## Brand

- Colors: navy `#18213F`, orange `#F07C2E` (used sparingly), cream
  `#F4F3EF` background, slate `#545B73` for secondary text.
- Fonts (bundled, SIL Open Font License): Space Grotesk for headings and
  the wordmark, Inter for everything else.
- The binoculars mark is drawn in code (`LookoutMark` in `lib/brand.dart`)
  and as SVG in `assets/brand/`. To change the app icon, edit
  `assets/brand/app_icon.png` (and `app_icon_foreground.png` for Android)
  and run `dart run flutter_launcher_icons`.
- The home-screen label is "Lookout" because "Lookout Canvass" gets cut
  off on iPhones. Change `CFBundleDisplayName` (iOS) and `android:label`
  (Android) if you prefer the full name.
