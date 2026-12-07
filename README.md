# Troop Manager App

## Project Overview

The Troop Manager App is a Flutter-based application that helps manage a scouting troop. Built as a programming merit badge project, it provides tools to track scout data, events, calculations, and profiles through a central navigation hub.

A core feature of this project: **AI will be used to automatically build a calendar of events based on scout advancement reports and activity reports**. The app will analyze these reports to generate and schedule troop events intelligently.

## Active Layouts / Widgets

### 1. TroopApp
- **Type**: StatelessWidget
- **Purpose**: Main entry point. Uses `MaterialApp` to configure the app title, initial route, and the named route table.
- **Routes**:
  - `/` → `NavigationHub`
  - `/scoutList` → `ScoutListScreen`
  - `/eventList` → `Placeholder` (temporary)
  - `/calculation` → `Placeholder` (temporary)
  - `/profile` → `Placeholder` (temporary)

### 2. HomeScreen (`lib/screens/home_screen.dart`)
- **Type**: StatefulWidget
- **Purpose**: The home screen, titled "Navigation Hub". Shows the troop logo and name, then a centered column of buttons, each with an icon, under small Scouts, Events and Troop headings. The app bar has the Troop Members & Positions (when signed in to a troop), troop account, users and Branding & Patrols icons. Behind it (and the sign-in pages) is a drawn campsite that changes with the time of day (meals cooking at 7 AM, noon and 6 PM, and a bonfire with marshmallows from 8 to 10 PM), the season, and today's calendar (extra tents on a campout, a Court of Honor banner, an empty camp on a No Meeting day). It holds still when the device asks for reduced motion. See SPEC.md.
- **Widgets Used**: `Scaffold`, `AppBar`, `Column`, `ElevatedButton.icon`, `Divider`

### 3. Event types from keywords
- **Where**: `ProgramTypeClassifier` in `lib/services/ollama_classifier.dart`
- **Purpose**: Reads keywords in an event's title to work out its type, such as Court of Honor, No Meeting, Elections, Advancement (boards of review), PLC, Committee, Holiday, Fundraiser, Swim, Campout or Service Project. Keywords match whole words only. A type someone chose on purpose is kept; only blank or general types (Meeting, Event, Other, Special Event) are filled in. A weekly meeting only changes to a meeting kind, so "Klondike Prep" stays a meeting.

### 4. ScoutListScreen
- **Type**: StatefulWidget
- **Purpose**: Manages a dynamic list of scouts. A scout's name is entered in a text field, their rank is selected from a dropdown (Tenderfoot through Eagle), and an **Add Scout** button appends them to a scrollable `ListView`.
- **Widgets Used**: `Scaffold`, `AppBar`, `TextField` (+ `TextEditingController`), `DropdownButtonFormField`, `ElevatedButton`, `ListView.builder`, `ListTile`

## Dependencies

The app currently relies on the Flutter core package:

- `flutter/material.dart` — the Material Design library providing widgets, themes, and components used throughout the app.

## Setup Instructions

1. **Clone the Repository**
   ```bash
   git clone git@github.com:Henno1029/scouting_app.git
   ```

2. **Install Flutter**
   - Download and install Flutter from the [official Flutter website](https://flutter.dev/docs/get-started/install).

3. **Get Dependencies**
   ```bash
   flutter pub get
   ```

4. **Run the App**
   ```bash
   flutter run
   ```

5. **Build the App** (Android release)
   ```bash
   flutter build apk
   ```

6. **Install on Device**
   - Once the build completes, install the generated APK on your Android device.

## Roadmap

- Implement the `/eventList`, `/calculation`, and `/profile` sections (currently placeholders).
- Integrate AI to generate a troop event calendar from scout advancement reports and activity reports.
- Add data persistence, user authentication, and richer analytics.
- Continue refining the UI/UX.

## Contact

For inquiries or support, please contact the developer.

## Install as an app (works offline)

1. Build the app with everything bundled, so it doesn't need Google's servers:
   ```bash
   flutter build web --release --no-web-resources-cdn
   ```
2. Serve the `build/web` folder, for example with `python -m http.server 8090` from inside it, and open `http://localhost:8090` in Chrome.
3. Use Chrome's install button in the address bar, or the menu's **Cast, save and share > Install page as app**.

After the first visit the app opens with no internet connection. Data is stored per web address, so a new address starts empty: use **Upload Data > Save backup** on the old one and **Restore backup** on the new one to move everything over.

## Publish to the web

The app is hosted on Firebase at **https://troop-manager-welle.web.app**. Only the app itself is uploaded: scout data stays in each person's own browser. To publish a new version:

```bash
flutter build web --release --no-web-resources-cdn
firebase deploy --only hosting
```

## Troop accounts (shared data)

Leaders can each sign in with their own account and share one troop's scouts, events and plans. On the home screen, tap the cloud icon:

1. One leader signs in, then **Starts a new troop**. Everything on that device becomes the troop's data, and they become its Admin.
2. They share the **join code** with the troop's other adult leaders.
3. Each leader creates an account and **Joins** with the code, and says they're an adult leader. They start as Viewers; the Admin confirms them on Troop Members, and can make them Editors or Admins.
4. Parents and Scouts can join too. They pick which Scouts are theirs and see the calendar and only those Scouts' records.

The troop's data lives in the troop's Firebase project (`troop-manager-welle`). Only its Editors, Admins and confirmed leaders can read all of it; parents and Scouts can read only their own copy, which leaders' devices keep up to date (see `firestore.rules` and SPEC.md, "Families see only their own Scouts"). Without an account, the app works on one device as before.

To check the rules after changing them (needs Java):

```bash
cd firestore-rules-test && npm install && npm test
firebase emulators:exec --only auth,firestore --project demo-troop-manager "flutter test --platform chrome test/firestore_troop_cloud_test.dart"
firebase deploy --only firestore:rules
```

## AI on phones (the troop computer's AI helper)

Ask Your Troop and the AI sorting tools use Ollama on the device. Phones don't have it, so they use the troop computer's instead, through the troop's own Firebase and never any outside AI service. On the computer with Ollama, run `tool/ai_helper/start_ai_helper.bat` (see `tool/ai_helper/README.md`), then an Admin picks it on Troop Members. When that computer is off, questions can be put on queue, and the answer arrives in the app's notification bell. Scanning meal worksheets, sign-in sheets and permission slips needs the picture model too: `ollama pull qwen3-vl:8b` on that computer. The skit generator uses `qwen3:8b`, the same as Ask Your Troop.

## Weather

Event pages show the forecast from [Open-Meteo](https://open-meteo.com) (free, no account or key). Only the event's location is sent to it, never anything about Scouts.

## Leader guide

The guide for the troop's adult leaders is in the app: the book icon at the top of the home page, with a print button. Its text is in `lib/services/leader_guide.dart`, and `docs/Leader_Guide.pdf` is a printed copy to share when leaders join (print it again from the app after changing the guide).

## Tests

Run `flutter test`. Every push to GitHub also runs the tests automatically (see `.github/workflows/tests.yml`), except the five that read real scout reports from `data/`, which stays off GitHub.
