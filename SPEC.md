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
| 8 AM–12 PM | Morning; two Scouts play baseball on the left (pitch, swing, and usually a pop fly the pitcher catches), two on a log talk over their handbook, and the Scoutmaster walks the back of camp |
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

**Today's calendar** changes the camp too: on a **campout** day, more tents are pitched in the field behind camp; on a **Court of Honor** day, a red, white and blue banner says "Court of Honor tonight"; on a **No Meeting** day the camp is empty, with a "No meeting today" sign, no fire, no flag, no cooking and nobody around. Other kinds of event each add something: **Committee** (two leaders at a folding table with papers and coffee), **Council Activity** (a purple "Council Activity today" banner and a canopy tent), **OA** (lit torches around the fire ring, glowing at night), **Holiday** (colored string lights across camp, twinkling), **Elections** (a ballot box and a "Vote today" sign), **Service Project** (a rake, a shovel and full trash bags by the trailer), **Advancement** (a board of review table with three chairs, and one for the Scout), **Swim** (a lake with a dock past the tents, and a swim buddy board), **Fundraiser** (a popcorn stand) and **Hike** (backpacks lined up by a trail sign; found by the word hike in the title too). PLC, Roundtable and Special Event days look like a normal day. No Meeting wins over everything, then Court of Honor, then a campout, then the first other event of the day. It rereads the calendar when the day changes or another leader changes it.

**Reduce motion**: when the phone or computer is set to reduce motion (the browser's `prefers-reduced-motion`), the campsite holds still and only changes with the time.

The sun crosses the sky from 6 AM to 8 PM and the moon from 8 PM to 6 AM. The sky color and light change gradually. The flag is raised at sunrise and lowered at sunset.

Debug tools (off for the troop; turn on with `debugTools` for development): the bug button in the corner picks any time, jumps to each scene, fast-forwards a whole day in 2 minutes, and picks a season and a calendar day (any of the event scenes). `?camp_hour=21`, `?camp_season=winter` and `?camp_day=campout` (or `courtOfHonor`, `noMeeting`, `committee`, `councilActivity`, `oa`, `holiday`, `elections`, `serviceProject`, `advancement`, `swim`, `fundraiser`, `hike`) in the address start with those. Turn both off by setting `debugTools` to `false` in `campsite_clock.dart`.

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
- **Sign-in sheet** (a button on Event Detail, and the printer icon on Take Attendance): a printable sheet for when no phone is handy. Every scout by patrol with a box to tick and space for notes, six blank lines for visitors and new scouts (with parent contact), and "Scouts here: __ of N" and a leader signature at the bottom.
- **Ready for Review** (`/reviewReady`, a button on the hub under Scouts): scouts ready for their Scoutmaster conference (everything else for the next rank done), ready for their board of review (conference done too), or almost ready (one or two other things left, listed). Scout to First Class use the requirement numbers (conference and board: Scout 7 / none, Tenderfoot 10 / 11, Second Class 11 / 12, First Class 12 / 13). Star, Life and Eagle use merit badges, Eagle-required badges, months in rank, months in a position and service hours, with a reminder to check Scout spirit (and for Eagle, the project and references).
- **Eagle Projects** (`/eagle`, a button on the hub under Scouts): each candidate's project, who it helps, total hours, notes, and a dated check for each step: proposal approved, fundraising approved (only if needed), work started, project finished, final report signed, Eagle application sent, Eagle board of review. The list shows a progress bar and the next step. Stored under `eagle_projects`.
- **Gear & Trailer** (`/gear`, a button on the hub under Troop): the troop's gear by category with how many, condition (good, needs repair, retired), who has it checked out, and notes. Filter to checked out or needs repair, search, and check out, return, mark for repair or fixed from each item's menu. Stored under `gear_inventory`. **Print QR labels** (Editors and Admins) prints 12 stickers to a page, each with a QR code (`TROOPGEAR:<id>`), the gear's name and category; retired gear is left out. **Scan a label** reads the QR code from a photo on the device itself (zxing2; nothing is sent anywhere) and opens that item with Check it out / Check it back in / It needs repair (or It's fixed); Viewers just see where it is.
- **Meal Plan** (a button on Event Detail for campouts): each patrol going gets the campout's meals (from the dates, with a **Cracker Barrel** campfire snack every night but the last), a menu for each in four boxes (**Main**, **Side**, **Vegetables** if any, **Fruit**; Cracker Barrel has one **Snack** box), and ingredients with amount and estimated cost. Plans saved before a meal was added get it in its place, and a plan saved with the old single menu box keeps it as the main. It shows the patrol's food cost and cost per scout, a fair duty roster (cook, assistant cook and two on cleanup; everyone does as close to the same number of jobs as the numbers allow, nobody does the same job two meals in a row, and nobody has two jobs at one meal unless the patrol is too small; **Shuffle** makes a new fair roster). Each meal has a **Head cook** dropdown: the Scout picked is that meal's cook (for a rank requirement, say), and everything else is fitted around them; left on "Pick at random", the roster picks. Only the dropdown says head cook; the roster and printout just say Cook, and a shopping list that combines the same item from different meals. **Use as the event's cost** puts the highest cost per scout, rounded up to the dollar, into the event's permission slips and payments card. **Print** makes a PDF: a summary page (patrols, scouts, meals, total food, each patrol's cost per scout, and what each job involves), then for each patrol its menu with each part labeled (breakfast orange, lunch green, dinner blue, Cracker Barrel purple), duty roster and jobs per scout, and a shopping list with tick boxes to take to the store. Stored under `meal_plans`.
- **Meal worksheets** (Meal Plan → Print → **Blank worksheets**): a paper worksheet for each patrol to plan its meals by hand at a patrol meeting. Each page has scanner-style marks: a square target with a blue center in each corner (the bottom right one smaller, so which way is up is clear) inside a thin bracket, a dashed timing strip along the top and bottom, compass targets with red centers halfway along each edge (the top one with a red north arrow), and a ruler down each side (a tick every quarter inch, longer at each inch); the app doesn't need them, but they help line up a photo. Each patrol's first page has the big heading (patrol, campout, dates and number of scouts) and short instructions, with a bold red line: only write inside the boxes, and don't draw, write or color on the marks around the edges; its pages count from 1 ("Fox Patrol - page 2"); then each meal gets a block in its color (never split across pages) with boxes for **Main**, **Side**, **Vegetables (if any)** and **Fruit** (Cracker Barrel: one **Snack** box) and a table of ingredients to buy, how much, and about what it costs (5 rows, 3 for Cracker Barrel). The footer names the patrol. No duty roster: that's made in the app.
- **Scan a worksheet** (Meal Plan's scanner button, Editors and Admins): take or choose a photo of each page. The local Ollama's picture model (`qwen3.5`) reads the handwriting into the meal's boxes and ingredients, a few seconds a page; on a phone it goes to the troop computer's AI helper instead (request kind `scan`, Editors and Admins only in firestore.rules), and if that's off it says to try again when it's on (no queue). Photos are shrunk to 1600 pixels first. The patrol is read from the footer (and can be changed), and pages are put together. Then a check screen shows each meal read, with every box and ingredient row editable, rows that can be removed or added, the photos to zoom in on, and a checkbox per meal; **Put in the … meal plan** replaces the checked meals' menu and ingredients, keeping the head cook. (`MealWorksheetService`, `MealScanScreen`.)
- **Permission slips & payments** (a card on Event Detail): the cost per scout, and a Slip and a Paid box for each scout, saved as they're ticked. It lists scouts ticked as coming plus anyone with paperwork in (or everyone), and counts slips, payments and money collected. Stored per event under `event_paperwork`; Viewers can only look.
- **Leader Guide** (`/leaderGuide`, the book icon on the hub's app bar): the guide for adult leaders, in cards, with a print button. The text lives in `lib/services/leader_guide.dart`; `docs/Leader_Guide.pdf` is the same guide printed.
- **Patrol Points** (`/patrolPoints`, a button on the hub under Scouts): the patrol competition. Each Scout at an event with attendance saved earns their patrol a point (can be turned off), and Editors give points with a reason (quick picks: uniform inspection 5, campsite inspection 10, patrol yell 3, good turn 5, won a game 5, patrol spirit 2; a minus takes points away). Standings with medals and bars, the history (each can be taken back), and **Start a new season** (only points and events from that day on count). The patrol in the lead (no ties) flies its flag on a patrol staff beside the campsite's flagpole: a swallowtail pennant in a color picked from its name, with the name and a gold star on top. Stored under `patrol_points`.
- **Health Forms** (`/healthForms`, Editors and Admins, a button on the hub under Scouts): the date of each Scout's Annual Health and Medical Record Parts A and B and Part C. Each is good for 12 months; it shows OK, expires soon (within 30 days), ran out, or none, and can show only those to fix. The hub shows Editors a red note when any have run out or run out soon. Event Detail (not meetings) shows a red card listing Scouts ticked as coming whose Parts A and B, or Part C for events over 72 hours, are missing or will have run out by the last day. Only dates are kept; the forms stay on paper. Stored under `health_forms`.
- **Weather** (a card on Event Detail, not meetings): the daily forecast from Open-Meteo (free, no account) once the event is 16 days away: high and low (°F), rain chance and wind (mph), with warnings for storms, freezing (below 32°F) or cold (below 40°F) nights, snow, likely rain (60%+), wind (gusts 25 mph+) and heat (90°F+). The event's location is looked up (the whole thing, then each part between commas; when it names a US state, only a place in that state); Editors can type a different place or latitude, longitude (`event_weather_places`). Only the location is sent. Forecasts are kept for half an hour.
- **Packing List** (Plan and share, campouts and hikes): worked out from the nights (socks and underwear for each day), the forecast or else the month (warm or winter sleeping bag, hats and gloves, rain things, sun and bug things), plus the Ten Essentials. Editors take items off and add their own (`packing_lists`). Prints in two columns with tick boxes and any weather warnings.
- **Campfire Program** (Plan and share, campouts): the acts in order: opening, songs, a skit for each patrol going, cheers and run-ons taking turns, a story, the Scoutmaster's Minute and the closing. Drag to reorder; tap to change what, name, who, minutes and notes, or remove. Skit acts have a button to write one with the skit generator. Prints the running order with start times and a Done box for the emcee, then each skit's script on its own page. Stored per event under `campfire_programs`.
- **Skit Generator** (`/skits`, Editors and Admins, a button on the hub under Events, and from a campfire program): writes a campfire skit from an idea (or a surprise) for 2 to 8 actors, with the local Ollama's `qwen3:8b`, or the troop computer's (request kind `skit`, Editors and Admins). The prompt sets the rules: kind humor, no put-downs or making fun of anyone, no hazing or tricks on volunteers, nothing thrown or poured on anyone, no bathroom humor, romance, weapons, fake injuries, drugs or alcohol, safe to act out, and role names only (never Scouts' names). A word check throws out a skit that breaks them and writes another. Only the idea is sent. It shows cast, props, setup, lines and ending, with a reminder for leaders to read it through, Copy, and Use this skit.
- **Ask Your Troop** (`/ask`): plain-language questions about the troop, answered by the local Ollama model only from a summary of the troop's data. Any member, Viewers too, can ask.
- **The troop computer's AI** (for phones and computers without Ollama): Ask Your Troop, sorting imported event types (Upload Data) and sorting meeting plan rows (Event Plans) try Ollama on the device first, then the AI helper on the troop's own computer (`tool/ai_helper/`, see its README). The request goes into the troop's own Firebase (`troops/{id}/aiJobs`), the helper runs it on that computer's Ollama and writes the answer back; nothing goes to any other service, and the request (with troop data) is cleared once answered. Answers are deleted after 30 days. The helper checks in every 30 seconds while Ollama is running (`troops/{id}/aiStatus/helper`); after 2 minutes without one, the computer counts as off. When it's off, Ask Your Troop says "Sorry, unable to do that at this very moment. Would you like to put it on queue so that when it is online, it will do it then?" with Yes and No; Yes leaves the question waiting. The two sorting tools don't queue (the screen that wanted the answer will have moved on); they keep the keyword types or leave rows as they are. The helper joins the troop as a Viewer named "AI helper (computer name)", and an Admin picks it on **Troop Members** (a **Troop computer AI** card shows whether it's on, and lets Admins pick or stop using it; the troop's `aiHelper` field). firestore.rules: anyone in the troop can ask a question, only Editors and Admins can ask for sorting, each person sees only their own requests, and only the chosen helper answers or says it's on.
- **Notification center**: a bell on the home page and Ask Your Troop, with the number of unread answers. It lists questions waiting for the troop computer and answers that came back ("It answered your question. Here is the answer:"), on any of the account's devices. An answer arriving while the app is open also pops up with **See answer**. Opening the list marks them read; each can be removed.
- **Users & Permissions** (`/users`): opened from the person icon on the hub. See Permission System below.
- **Scout Detail** also shows progress toward the next rank, the Eagle-required merit badges, age, and the 18th-birthday Eagle deadline when a birthday is known.
- **Upload Data** also has Backup and restore: save everything to one file and load it back.
- Scouts are matched to imported records by BSA member ID, falling back on the whole name with or without a middle name.

- **Scout Detail** also shows, for Star, Life and Eagle, months active in the current rank, months in a leadership position since earning it (positions are added on the scout's page), and service hours logged, each against what the next rank needs.
- **Requirements from attendance**: the activity report and saved attendance count toward Tenderfoot 1b and 7b, Second Class 1a and 8e, First Class 1a and 9d, and Star and Life service. A met requirement is labelled "met from attendance" for a leader to record in Scoutbook; it is not counted as complete.
- **Event Detail** also has a **Duty roster** for campouts (jobs rotated fairly within each patrol the same way as the meal plan's; list a job twice for two Scouts, printable), **Email parents** (opens the email app with parents in BCC, or copies the message), **Add to calendar** (.ics file), and **Export attendance** (a spreadsheet file). The calendar's app bar saves every shown event as one .ics file.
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

## Parents and Scouts

When someone joins a troop, they start as a Viewer and, before going in, say who they are (`WhoAreYouPage` in `troop_gate.dart`): a **Parent** (and tick which Scouts are theirs, up to 10), a **Scout** (and pick which one) or an **Adult leader**. The names come from the troop's Scout list. It's asked once; a Viewer who joined before this is asked next time they open the app, and a choice made on another device is picked up. Editors and Admins aren't asked. It's saved on their member record (`relation`, `scouts`). Troop Members shows it for everyone ("Parent of Alex and Sam", "Scout: Sam Chen", or "Hasn't said who they are yet"), and Admins change it with the family button. firestore.rules: a member can set it once for themselves and nothing else at the same time; after that only Admins change it; a parent has 1 to 10 Scouts, a Scout exactly one, a leader none. What it does to what they see is below.

### Families see only their own Scouts

Who sees the troop's whole copy (`troops/{id}/data`, and the member list): Editors, Admins, and Viewers who said they're an adult leader **and** an Admin confirmed it (`approved: true` on their member record; only an Admin can set it, and nobody can join with it). This is `seesAll()` in firestore.rules and `canSeeAll()` in `troop_cloud.dart`. Everyone else (parents, Scouts, unconfirmed leaders, and new members who haven't said yet) can read only:

- their own member record,
- `troops/{id}/family/{their uid}`: their own copy, stored in parts like the troop's data,
- `troops/{id}/roster/names`: the Scouts' names only, to pick theirs when joining.

The own copy is a JSON map of key to saved value, built by `FamilyData.bundle` (`lib/services/cloud/family_data.dart`). It holds the calendar, event plans, packing lists, campfire programs and the troop's name, logo and patrols as they are, plus only their Scouts' entries from the Scout list, advancement and activity imports, attendance, positions, Eagle projects, health forms and paperwork. Anything else (counselors, gear, patrol points, newsletter notes, meal plans and any new kind of data) is left out until it's added on purpose. Records are matched to a Scout the same ways the app already matches them (member ID, then name forms such as "Chen, Sam").

Editors' and Admins' devices write the copies (`SyncService._shareWithFamilies`): after each sync pass where something changed, they rebuild each family member's copy and the names list, send only those that changed (remembered in `sync_family_hashes`), and delete copies for members who left or now see everything. So a new parent's copy appears the next time a leader's device is open; until then the app says so. A family device (`SyncService.startFamily`) removes any troop data it had, keeps only its copy, follows changes to it and never uploads. If someone gains or loses sight of the whole troop (role change, confirmed as a leader), the app switches over straight away. Troop Members is hidden for families. Firestore can't filter inside a document, which is why the copies are separate documents rather than a filter on the shared ones.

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
- `/leaderGuide`, `/patrolPoints`, `/healthForms`, `/skits`

## Printouts

- Every printout except the year calendar keeps each section on one page: a section that won't fit in the space left starts on a new page (`PdfStyle.keepSections`). One longer than a whole page runs on, with its table's header row repeated.
- A patrol's name gets "Patrol" after it only if it doesn't already say patrol (`patrolTitle`), so there's never "Duck Patrol Patrol" or "No patrol Patrol".
- Event type colors are the same in the app (calendar, lists, chips), the monthly email and the year calendar PDF (`AppTheme.eventTypeColor`). General events (and any type without its own color) are olive gold; special events are teal; service projects are indigo.

## Fill-in printouts and scanning

Printouts that are filled in by hand and scanned back in share `ScanSheet` (`lib/services/scan_sheet.dart`): the scanner marks, set 26 points (about 0.36 inch) in from the paper's edge so printers don't cut them off, with page margins that keep clear of them; the red warning to only write inside the boxes and never draw, write or color on the marks; shrinking a photo to 1600 pixels; and reading it with the local Ollama's `qwen3.5`, or the troop computer's AI helper when the device has none. Speed: `qwen3.5` is asked not to think (`think: false`), which it obeys, so a page takes 1 to 3 seconds on the troop computer's graphics card. The earlier `qwen3-vl:8b` thought anyway (thousands of hidden words a page), taking 7 to 30 seconds and sometimes running out of room and trying again, and read no better on the test pages. The context is 8,192 tokens (a photo is about 2,200), since a larger one didn't fit in graphics memory beside other programs. The model stays loaded for 30 minutes (`ScanSheet.keepAlive`), and `ScanSheet.warmUp` starts loading it on this device while the leader picks photos, since a cold load (up to 20 seconds) takes longer than a page. Sign-in sheets ask for every row with what's in its box (empty, check, x, dot, line or scribble) rather than only the names that came; without that the model skipped or added rows. The model is asked to answer straight away (`/no_think`), has a limit on how long it can go on, and an empty answer (it thought in circles) is tried again, up to 3 times. They are:

- **Meal worksheets** (above): read into the meal plan after a check screen.
- **Sign-in sheet** (Take Attendance's printer button): scanned with Take Attendance's scanner button (Editors and Admins). Each page's photo is read for the scouts whose Here box has any mark (check, X, dot, line or scribble) and the visitors written in with their contact. Those scouts are ticked, with a scanner mark beside each and a card saying how many; nobody is unticked. Visitors are listed with a Copy button; they aren't in the attendance. Nothing is saved until **Save attendance**. Request kind `signin` in firestore.rules (Editors and Admins).

- **Permission slips** (Event Detail's Permission slips card, Editors and Admins): **Print slips** makes a page for each Scout going (everyone, if nobody is ticked) with the Scout's name printed large, the event, dates, place and cost, the permission wording, boxes for the parent's name, emergency phone, signature and date, a Payment enclosed tick box when there's a cost, and a box for anything leaders should know. **Scan signed slips** reads only three things from each photo: whose slip it is (one of the troop's names), whether the signature box is signed, and whether the payment box is ticked; medical notes are never read. Signed slips tick Slip (and Paid); unsigned ones are listed but not ticked; then it shows who is still missing. Request kind `slip` (Editors and Admins).

- **Scanner Challenge** (`ScanTestScreen`, from the Scan Meal Worksheet screen's "First time? Try the Scanner Challenge"): a one-page test of how well the AI reads a Scout's writing. It has a name box, 10 camp-food words, amounts and prices to copy, and 6 tick boxes to mark a given way (a check, an X, a dot, a scribble, and two left empty). Scanning it scores each box: copied text counts as right when it matches apart from capitals, spaces and punctuation, so a misspelling counts as wrong; tick boxes are right when marked or empty as asked. The score earns a rank: Scout (any score), Tenderfoot 50%, Second Class 60%, First Class 70%, Star 80%, Life 90%, Eagle 100%. Below 80% it gives tips. Nothing is saved.

The Calculation Page printout isn't scanned: which requirements are signed off comes from the Scoutbook reports, and the app has nowhere of its own to record them.
