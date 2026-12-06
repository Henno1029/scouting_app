# Troop Manager App — Specification

This document is the guideline for how the app should be built. Features are added incrementally against this spec.

## App Structure (6 Screens)

| # | Screen | Route |
|---|--------|-------|
| 1 | Scout List Screen | `/scoutList` |
| 2 | Scout Detail Screen | `/scoutDetail` |
| 3 | Event Calendar Screen (month + year views) | `/eventList` |
| 4 | Event Detail Screen | `/eventDetail` |
| 5 | Home Screen | `/` |
| 6 | Calculation Page | `/calculation` |

## Home Screen (Screen 5)

First screen after signing in, titled "Navigation Hub". Shows the troop logo and name, then a centered column of buttons with icons, under small headings:

- **Scouts:** Scout Page → `/scoutList`, Merit Badge Planner → `/badgePlanner`
- **Events:** Event Page → `/eventList`, Monthly Email → `/newsletter`
- **Troop:** Ask Your Troop → `/ask`, Calculation Page → `/calculation`, Upload Data → `/import`, Troop Website (if set)

The app bar has Troop Members & Positions (`/members`, signed in to a troop), Troop Account (`/account`), Users & Permissions (`/users`, device-only mode) and Branding & Patrols (`/branding`).

### Campsite background

The home screen and the sign-in pages sit on a drawn campsite (`lib/widgets/campsite/`) that follows the device's clock. The buttons are on a light panel so they stay readable. It shows green wall tents on platforms, dome tents, a flagpole, a camp kitchen under a dining fly, the troop trailer and a fire pit with log benches.

| Time | Scene |
|---|---|
| 6–7 AM | Sunrise; Scouts coming out of their tents and stretching, one pacing and yawning. Two Scouts raise the flag (6:06 to 7:00), with a salute as it reaches the top |
| 7–8 AM | Breakfast cooking (eggs and pancakes): a cook, a helper stirring, two Scouts with plates |
| 8 AM–12 PM | Morning; Scouts walking around, two on a log talking over their handbook |
| 12–1 PM | Lunch cooking (hot dogs), same kitchen crew |
| 1–6 PM | Afternoon; frisbee: wind-up and throw, the catcher running and jumping for it. The trailer door is open with a Scout inside among the gear bins |
| 6–7 PM | Dinner cooking (Dutch oven stew), same kitchen crew |
| 7–8 PM | Sunset; Scouts carry wood in from off to the side, stack it on the wood pile by the fire pit and head back for more. Two Scouts lower the flag (7:00 to 7:54) and hold it folded |
| 8–10 PM | Bonfire; Scouts roasting marshmallows at the edge of the flames |
| 10 PM–6 AM | Night; fire down to embers, everyone in tents, leader included. Every tent has a lantern at 10 PM; they go out one by one, the last at midnight |

Every other page has the same campsite behind it, washed out to about a fifth of its strength (`CampsiteBackground.faint`, added to every page through the theme's page transitions). It holds still there, so it costs almost nothing to draw. Scouts walking around camp take real steps, with their legs and arms swinging in time with how far they move.

An adult leader in a campaign hat walks slowly around the back of camp in every scene except late night, with a flashlight during the bonfire.

On phones (under 600 pixels wide) the camp has its own layout, spread over rows so nothing sits on top of anything else: the five tents across the top, the flagpole and the Scouts doing things in the middle, then the trailer with the wood pile (above and to the left of the fire), and the kitchen and fire pit at the bottom.

**Seasons** start at that year's real equinoxes and solstices (northern hemisphere), worked out in the app from Jean Meeus's formulas, to within about a minute and with nothing looked up online: spring from the March equinox, summer from the June solstice, fall from the September equinox and winter from the December solstice. Spring has fresh green grass, blossoming trees and wildflowers; summer is green; fall has orange and red trees and falling leaves; winter has snow on the ground, tents, trailer, kitchen and pine trees, bare trees, and falling snow.

**Today's calendar** changes the camp too: on a **campout** day, more tents are pitched in the field behind camp; on a **Court of Honor** day, a red, white and blue banner says "Court of Honor tonight"; on a **No Meeting** day the camp is empty, with a "No meeting today" sign, no fire, no flag, no cooking and nobody around. It rereads the calendar when the day changes or another leader changes it.

**Reduce motion**: when the phone or computer is set to reduce motion (the browser's `prefers-reduced-motion`), the campsite holds still and only changes with the time.

The sun crosses the sky from 6 AM to 8 PM and the moon from 8 PM to 6 AM. The sky color and light change gradually. The flag is raised at sunrise and lowered at sunset.

Debug tools (temporary): the bug button in the corner picks any time, jumps to each scene, fast-forwards a whole day in 2 minutes, and picks a season and a calendar day (campout, Court of Honor, No Meeting). `?camp_hour=21`, `?camp_season=winter` and `?camp_day=campout` (or `courtOfHonor`, `noMeeting`) in the address start with those. Turn both off by setting `debugTools` to `false` in `campsite_clock.dart`.

The Upload Data page offers five file types: Roster, Advancements, Advancement Record (IAR), Activities and Program Calendar. Program Calendar reads both the yearly planning grid and plain date lists.

## Scout List Screen (Screen 1)

Shows a list of scouts with:

- Name
- Patrol
- Rank

Tapping a scout opens Scout Detail.

## Scout Detail Screen (Screen 2)

Shows:

- Name
- Patrol
- Rank
- Advancement info
- Edit button — **only visible if user has permission**

## Event Calendar Screen (Screen 3)

Full calendar page with month and year views:

- **Month view** — weekday header, tappable day cells showing event chips, and a list of that month's events below.
- **Year view** — 12 mini-months; tapping a month jumps to that month's view.
- **Add event** dialog (title, type, date picker, location, notes).
- **Show/hide by event type** filter (tap a legend chip or open the filter dialog to hide any type, e.g. meetings, campouts, service).
- App bar actions: **export year PDF** and **add event**.
- The year-event list and the PDF export both respect the hidden-type filter.
- Tap an event or day to see details and delete.
- Events come from manual entries plus the CSV calendar and Program Grid imports.

## Year Calendar PDF Export

- One-page Letter-landscape 12-month grid (like a school wall calendar), Scouting America themed.
- Header shows troop name (from Branding), optional troop logo, and the year.
- Days with events are colored by event type, each type a clearly different color (blue meetings, green campouts, purple PLC, cyan committee, orange roundtable, magenta council activities, yellow OA, red holidays, lime Courts of Honor, pink elections, grey No Meeting, brown service projects, peach advancement, mint swim, white general events). A day with more than one kind of event is split diagonally into one band per kind of event, each color once and each band the same size, with the day number on a small white patch. A legend is at the bottom; weekday letters shown.
- Exported via the browser print dialog (choose "Save as PDF") using the `printing` + `pdf` packages.

## Event Detail Screen (Screen 4)

Shows:

- Title
- Date
- Location
- Activities
- Edit button — **only visible if user has permission**

## Calculation Page (Screen 5)

Two tabs sharing one event picker: **Event Calculations** and **Event Plans**. The picker combines consecutive days with the same title and type into one entry, such as a multi-day campout. The calendar still shows each day.

### Event Calculations

User selects:

- An event
- Scouts attending

App outputs:

- Which requirements each scout can complete at that event
- A printable checklist of the results

### Event Plans

For the selected event, the user builds a plan. The draft is kept on the device while typing, and **Save** writes a summary into the description of every day of the event, replacing any earlier summary and keeping other description text. The description shows in the calendar's day sheet and the PDF export.

- **Agenda or planning phases** — starter rows matching the event's official form, with items that can be edited, added, reordered and removed. Each has a title, minutes, who and details, with a running total of minutes.
- **Requirements to cover** — suggested from the event type, most needed first, counted across the scouts ticked on Event Calculations or the whole roster if none are ticked.
- **Materials and notes** — free text.
- **Sorting rows into sections** — on the Meeting Plan, a row added in the user's own words, such as "instruction", goes into the matching section using the local Ollama model only, with an Undo. If Ollama isn't running or nothing matches, the row stays and goes on the form's attached page.
- **Official form** — a button fills out the official form for the event and opens the print dialog: the **Meeting Plan** for meetings and the **Scout Planning Worksheet** (No. 512-505) for everything else, such as campouts. The form's own questions are answered on the tab. Anything with no box on the form, or too long for its box, goes in full on an attached page.

## Scout Roster and Statistics printouts

Both buttons are on the Scout List Screen and open the print dialog.

- **Print Scout Roster** — every scout's name, rank, patrol and member ID, sorted by patrol.
- **Print out Statistics** — the user picks a start date, and the report runs from then through today: each scout's ranks and merit badges earned, plus troop totals such as campouts, camping nights, service projects and hours, miles hiked, awards, requirements, events by type and most-earned badges.
- **Meeting attendance**: troop meetings in the dates with attendance taken, each scout's "meetings attended, of how many", scouts at an average meeting, and the attendance rate (share of the roster at an average meeting).
- Campouts come from finished calendar campouts, with a multi-day campout counted once, plus others found only in the activity report. Service hours, nights and miles come from the activity report's Hours, Nights and Miles columns, or text like "3 hours" in Notes.

## More screens

- **Event Detail** (`/eventDetail`): opens from an event in the calendar's month list or day view, with a multi-day campout shown as one event. It shows the event's details, attendance, and the requirements the scouts who came can complete. Saving attendance writes those scouts into the activity report, so Statistics counts the campout, nights and service hours.
- **Merit Badge Planner** (`/badgePlanner`): type the badges a camp offers to see who still needs each, with Eagle-required badges first. Each badge shows its counselors from the counselor list, or "No counselor listed".
- **Merit Badge Counselors** (`/counselors`, the contact icon on the Merit Badge Planner): the adults who counsel merit badges, with phone, email and the badges each counsels. Searchable by name or badge; Editors and Admins add, edit and remove them. Badge names match however they're typed ("First Aid MB" and "first aid"). Stored under `mb_counselors`.
- **Take Attendance** (`/attendance`, a button on the hub under Events): made for a phone at the meeting. It opens today's meeting (or else the most recent event in the last two weeks, or the next one in the coming week; No Meeting days are left out), lists every scout with a big checkbox, counts who's here, and saves with one button at the bottom. It warns before leaving with unsaved ticks. Viewers can look but not change it. Attendance is the same as on Event Detail.
- **Calculation Page**: choosing an event that had attendance taken ticks the scouts who were there.
- **Permission slips & payments** (a card on Event Detail): the cost per scout, and a Slip and a Paid box for each scout, saved as they're ticked. It lists scouts ticked as coming plus anyone with paperwork in (or everyone), and counts slips, payments and money collected. Stored per event under `event_paperwork`; Viewers can only look.
- **Ask Your Troop** (`/ask`): plain-language questions about the troop, answered by the local Ollama model only from a summary of the troop's data.
- **Users & Permissions** (`/users`): opened from the person icon on the hub. See Permission System below.
- **Scout Detail** also shows progress toward the next rank, the Eagle-required merit badges, age, and the 18th-birthday Eagle deadline when a birthday is known.
- **Upload Data** also has Backup and restore: save everything to one file and load it back.
- Scouts are matched to imported records by BSA member ID, falling back on the whole name with or without a middle name.

- **Scout Detail** also shows, for Star, Life and Eagle, months active in the current rank, months in a leadership position since earning it (positions are added on the scout's page), and service hours logged, each against what the next rank needs.
- **Requirements from attendance**: the activity report and saved attendance count toward Tenderfoot 1b and 7b, Second Class 1a and 8e, First Class 1a and 9d, and Star and Life service. A met requirement is labelled "met from attendance" for a leader to record in Scoutbook; it is not counted as complete.
- **Event Detail** also has a **Duty roster** for campouts (jobs rotated fairly within each patrol, printable), **Email parents** (opens the email app with parents in BCC, or copies the message), **Add to calendar** (.ics file), and **Export attendance** (a spreadsheet file). The calendar's app bar saves every shown event as one .ics file.
- Roster imports also keep **Parent Email**.
- The web app can be installed and works offline through `web/offline_worker.js`.
- **New versions**: a tab or installed window left open keeps running the version it loaded. While open, the app asks its own website every 5 minutes (and when you come back to it) which build it serves, using the app code's ETag. When a newer one has been published, a bar at the bottom says "A new version of Troop Manager is ready" with **Reload** and **Later** (`UpdateService`, `UpdateBanner`).

- **Monthly Email** (`/newsletter`, a button on the hub): a formatted troop newsletter for a chosen month, with a Scoutmaster's message (saved per month), the month's events, campouts, congratulations for ranks and merit badges earned the month before, birthdays (first names), and the first events of next month. Names can be left out. It copies as a formatted email to paste into Gmail or Outlook, opens the email app with parents in BCC, or saves as a web page.
- The app is published with Firebase Hosting at troop-manager-welle.web.app. Hosting serves only the app; scout data reaches Firebase only through troop sync (see Troop Accounts below).

## Troop Accounts (`/account`, the cloud icon on the hub)

- Leaders sign in with email and password. A troop is created by one leader, who becomes its Admin and gets a 10-character join code; others join with it as Viewers.
- Signed in to a troop, the troop's role (Viewer, Editor, Admin) replaces this device's own users. Admins change roles and remove members on the Troop Account screen.
- All of the app's saved data except who uses the device is kept in the troop's Cloud Firestore and synced: changes here upload within seconds, and other leaders' changes arrive live. If the same thing changed in two places before they met, this device's change wins. Viewers only receive.
- Joining a troop, or signing in on a new device, replaces that device's data with the troop's. Signing out can remove the troop's data from the device.
- `firestore.rules` limits each troop's data to its members and changes to its Editors and Admins; `firestore-rules-test/` and `test/firestore_troop_cloud_test.dart` check it.

## Permission System, as built

- With no users added, everyone can do everything. The first user added is always an Admin.
- Viewers can look at and print everything, but editing controls are hidden or disabled.
- The special password unlocks editing for the session and lets that user change their own level. Once a password is set, switching to an Editor or Admin profile needs it.
- There is always at least one Admin.
- This is stored on the device and stops accidental changes. It is not security against someone with access to the computer.

## Planned: Activity Requirements Check

- Use each scout's imported activity log (past activities) to indicate whether they have met the participation/activity requirements for the first three ranks: **Tenderfoot**, **Second Class**, and **First Class**.
- Surfaced as an indicator on the Calculation Page (and/or Scout Detail) showing counted activities against the requirement (# nights / # activities as defined by the handbooks).
- Data source: `import_activity` records; combines with advancement data for a per-scout readiness view.

## CSV Import Screen (`/import`)

Upload report CSVs and map their columns to app fields:

- Supported import types: **Advancements** (Scoutbook Plus Quick Export preset), **Activities**, **Program Calendar**, **Program Grid** (troop annual planning sheet auto-parsed into meetings/campouts/PLC/committee/roundtable/OA events), **Roster** (Scoutbook roster export → creates/merges scout-list entries with patrol + member ID), and **Advancement Record (IAR)** (per-scout auto-parsed file).
- When advancement data is imported, any scout not already on the roster is **auto-created** with their highest earned rank.
- User picks a `.csv`/`.tsv` file, sees detected columns, and remaps any column per field.
- Required-field columns are enforced before saving.
- Preview of the first 5 rows before import.
- Imported records are stored in shared_preferences; the Program Calendar import feeds the calendar page.

## Branding & Patrols Screen (`/branding`)

- Upload/remove the troop logo (shown on the hub and in the year-calendar PDF).
- Set the troop name.
- Upload/remove a patrol emblem for each patrol; emblems show next to scouts in the scout list.
- Register patrol names manually.

## Permission System

Three permission levels only:

- **Viewer** — cannot edit anything
- **Editor** — can edit scouts/events
- **Admin** — can edit everything AND change other users' permissions

Rules:

- Viewer cannot edit anything.
- Editor can edit scouts/events.
- Admin can edit everything and change other users' permissions.
- Special password unlocks editing AND allows the user to change their own permission level.
- Only Admins can change OTHER users' permissions.
- Do NOT add any other permission levels.

## Data Models

**Scout:**
- id
- name
- patrol
- rank
- birthday
- advancement
- permissions

**Event:**
- id
- title
- date
- location
- type
- activities[]

**User:**
- id
- name
- permissionLevel (Viewer | Editor | Admin)
- unlocked (bool)

## Routing

Use named routes:

- `/` → Home Screen
- `/scoutList`
- `/eventList`
- `/calculation`
- `/attendance`
- `/counselors`
- `/import`
- `/branding`