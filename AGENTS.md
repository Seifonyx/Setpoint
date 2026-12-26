# Setpoint: guide for coding agents

Read this first. It is the whole project's context in one place, so a new session (Claude Code, Codex, Cursor or any
other agent) can work without the history of earlier ones. `CLAUDE.md` loads this file. **Keep it current**: when you
add a feature, change how something works, or learn something non-obvious, update the matching section here (and
`ios/FEATURES.md` for features) in the same change.

## What Setpoint is

A native iPhone app (SwiftUI, iOS 26+, Liquid Glass) for tracking food, nutrients and weight, with adaptive calorie
targets. It started as a web app (frozen now, see below); the iPhone app keeps the web app's data format and maths.

- One owner builds it, in Egypt, on a **Windows PC with no Mac**. Everything Apple-side (building, UI tests,
  screenshots, releases) runs on GitHub Actions. You can't run the app or Xcode locally; you can run the JavaScript
  engine and its checks with Node.
- The owner installs builds on their iPhone with **AltStore** (also works with SideStore) from the source file
  `sidestore.json`.
- Languages: English and **Egyptian Arabic** (follows the iPhone's language setting for Setpoint).
- Repo: `github.com/Seifonyx/Setpoint`, branch `main`. Local clone on the owner's PC: `D:\Development\Projects\Setpoint`.

## Rules

**Identity comes first.** Everything looks like Setpoint: its colours and fonts (`App/Design.swift`, `Brand`), green
for the main action, the system's Liquid Glass bars and sheets. When the owner shows a screenshot from another app,
take the idea and the layout, never its colours or style.

- `ios/` is the app (`project.yml` for XcodeGen). `engine/src/` is the app's search and maths in JavaScript, run in
  JavaScriptCore; after changing it run `node engine/build.js && node engine/search-check.js`. `foods.json` is the
  built-in food list (rebuilt by `tools/foods/`).
- The old web app at the repo root (`src/`, `index.html`, `app.js`, root `ar.js`, `tests/`, `tools/build.js`,
  `server.js`, the root `.html` pages…) is frozen and unused: don't touch it.
- Every user-facing string needs Egyptian Arabic: `ios/Setpoint/Resources/Localizable.xcstrings` (sorted keys,
  2-space JSON) and `engine/ar.js` for text the engine hands out.
- Food values are never made up: a blank means the label didn't say. Restaurant numbers live in
  `engine/src/06-food-database.js`.
- The repo is LF-only (`.gitattributes`). Write files with LF endings.
- Finish every change end to end without asking: commit it with its test, push it to a `test/<name>` branch, read
  the run, fix what fails, and once it passes release it to `main` (see Build and release).

## Repo map

```
ios/                      the iPhone app
  project.yml             XcodeGen project (targets: Setpoint, SetpointWidgets, SetpointUITests)
  FEATURES.md             feature list: done, partly, not yet
  WhatsNew.md             release notes (AltStore's What's New); its top heading is the version
  Setpoint/App/           app shell: RootView (tabs, launch, sign-in overlay), Design (Brand colours, fonts),
                          BrandTabBar (green + button), TabMemory, KeepChanges (swipe down asks to save), Components, Extras (settings tiles), Health,
                          Intents (Siri), WidgetBridge (widgets + Live Activity), UpdateCheck, DialHandoff, Sounds
  Setpoint/Model/         Store (all data, saving, undo), Engine (JavaScriptCore bridge), Account (sign-in + sync),
                          Models (FoodItem, WeighIn, DayPlan…), Format (Day dates, Fmt numbers), JSONValue
  Setpoint/Features/      screens: Diary/ (DiaryView, MealSection, FoodDetailSheet, Sheets), AddFood/ (AddFoodSheet,
                          FoodAmountView, UnitPicker, barcode, label scan, PhotoCamera, PlateAI + PlatePhoto, voice), Plan/ (PlanView,
                          PlanSheets, PlanOptions, GuestPlanView), FoodsView, DayPlanner (Plan my day, Saved days),
                          DayEditor (build a saved day), LogSheets (log from Foods' lists), MealsAndRepeats, MealEditor, RecipeEditor, ImportRecipe,
                          ProgressScreen, BodyFasting, PhotosView, YouView, AccountView, AuthFlow, Onboarding, Coaching,
                          WeekStory, WeekAndAchievements, Ramadan, TargetsView, TargetExplainer, NutrientsView,
                          Duplicates, ExportView, LegalView
  Setpoint/Shared/        code shared with the widget extension (WidgetShared, QuickActions)
  Setpoint/Resources/     Localizable.xcstrings, Demo.json (screenshot data), Legal.json, Fonts, Sounds, assets.
                          engine.js and foods.json here are build outputs (gitignored)
  Widgets/                widgets and the Live Activity
  UITests/                the UI tests: UITest.swift (checks), DiaryTests, FoodsTests, AddFoodTests, TabBarTests,
                          KeepChangesTests, JSONTests (JSONValue and Day on their own, no app), PlateTests (Snap your plate, with answers written out), CameraTests (your photos in each camera, barcodes in photos), LabelTests (photos of
                          labels in Labels/ through the reader, no app; and the page in the app)
  legal/                  legal pages; `node ios/legal/build.js` writes Resources/Legal.json
engine/
  src/01…16-*.js          search and maths, concatenated in order by build.js
  ar.js                   Egyptian Arabic for engine text
  build.js                writes ios/Setpoint/Resources/engine.js and copies foods.json into the app
  search-check.js         common searches must put the right food first
  pass-check.js           answers kept between questions are never old ones (readPass)
  plate-check.js          the foods named on a plate photo become the right foods and amounts (plateRead)
  plate-photo.js          a real photo through Gemini and the food list (needs GEMINI_API_KEY; not part of a run)
  label-check.js          a nutrition label's text, in every layout, gives the right numbers (readLabel)
  uses-check.js           a changed food or recipe reaches every place it's used (refreshItems)
  check-recipe-import.js  recipe import against real recipe sites (needs internet)
foods.json                the built-in food list
tools/labels/make.py      draws the label photos for LabelTests (needs Pillow, and Edge or Chrome); plate.py and barcode.py the others
tools/foods/              Python pipeline that rebuilds foods.json (build.py, off_fetch.py, egypt_dishes.py…)
.github/workflows/        ios.yml (every push: build, test, release), keeper.yml (a Mac kept for pushes)
ci/                       ci.sh (build and test), run.sh (check runs, release), publish.sh, version.sh, sidestore.py,
                          source.sh, store-shots.sh, keeper.sh, tested.sh,
                          shots.txt (screens photographed after a release), strings-check.js
sidestore.json            the AltStore/SideStore source (written by CI)
(everything else at the root is the frozen web app)
```

## How the app works

### Data: one JSON document
`Store.root` is one JSON object in the web app's synced format, saved to `Application Support/setpoint.json`
(progress photos are in `photos.json` next to it). Keys that sync (`Store.cloudKeys`):

| Key | What it holds |
| --- | --- |
| `v` | schema version (engine `SCHEMA`, currently 3) |
| `food` | day `"YYYY-MM-DD"` → list of food entries |
| `entries` | weigh-ins: `date`, `kg` (always kg), `note`, `x` (left out of the trend), `kcal` (a day logged as one total) |
| `water` | day → ml |
| `goals` | day → the targets recorded from that day on (`k`, `p`, `c`, `f`, training days `td`, `tx`/`rx`) |
| `profile`, `settings` | about you, plan settings (`unit` kg/lb, `meals`, `ramadan`, `flex`, `waterGoal`…); `profile.nutT` = your own nutrient ranges |
| `myFoods`, `recipes`, `meals`, `favs`, `offFoods`, `portions` | your foods, recipes, saved meals, favourites, Open Food Facts foods you used, remembered amounts |
| `repeats` | foods that repeat; each day's copy has id `rp<repeatId><YYYYMMDD>` |
| `dayType` | day → `"t"` training / `"r"` rest, overriding the weekly training days |
| `dayMode` | day → `"f"` refeed / `"b"` diet break |
| `del` | tombstones so deletions survive sync: food ids, `rp:<id>` (stopped repeat), `dm:<day>` / `dm+:<day>` (day mode off/on) |
| `phases`, `measures`, `fast`, `guest` | phases, body measurements, fasting timer, Plan › Someone else |
| `ios` | iPhone-only parts, e.g. `ios.savedDays` (Saved days) |

`sync` is local bookkeeping and never uploads: `uid`, `email`, `updatedAt`, `dirty`, `lastSync`.

A **food entry** (`FoodItem.raw`): `id`, `name`, `kcal`, `protein`, `carbs`, `fat`, `meal` (key), `t` (time, 24-hour
"HH:mm" in Western digits), `plan` (true = planned, not eaten yet), `u` (last-changed ms, for merging), `ref` (food
list / your food id), `qty` + `unit`, `note`, `n` (nutrients), `rep` (came from a repeat), `mid` + `mi` (a meal logged
as one entry and its foods; the engine drops `mi` without `mid`), `rc`/`adj` (adjusted for this day). Ids starting
`w-` are old "Daily total" entries. Unknown fields are kept as they are, so never rebuild an entry from scratch.

Days are `"YYYY-MM-DD"` strings in local time (`Day` in `Model/Format.swift`); compare them as strings. Days after
today hold planned food only. Planned food counts toward a day only on days still to come.

### Store (`Model/Store.swift`)
- `@MainActor @Observable` singleton (`Store.shared`), used by screens, Siri and widgets. `food`, `entries` and
  `water` are kept decoded, and `sync` apart; the rest stays JSON in `root`. `root` has none of those four (each change
  of `root` redraws every screen reading a setting, and food changes all day): `whole` puts everything back together
  for the file, the engine, uploads and backups. Use `whole`, not `root`, for "all the data".
- Every change calls `save()`: it updates `root` at once and writes the file (and hands the data to the engine)
  about 450 ms later, so several quick changes write once and nothing lands mid-animation. `flushSave()` writes now
  (done when the app leaves the foreground, before backups, and for settings/profile changes).
- Keep the main thread light, it's all of the user's data: a save compares foods and the synced parts as values with
  the last save's copy (`itemSnaps`, `lastCloud`; unchanged foods share storage, so it's quick), never by encoding
  them. The JSON text is made once off the main thread (`EncodedData`, used by the file write and the engine), and
  the upload's text too (`cloudParts()` is async). Set screen state from the engine only when it changed
  (`refreshOverview`): setting an equal value still redraws every screen that reads it.
- `edits` goes up with each change as it's made (`version` only at the save). Work that waited on something and then
  loads a copy (`adoptEngineState`, `applyCloud`) compares it first, so a change made meanwhile is never overwritten.
- Sync bookkeeping (`setSync`) writes the file only: no engine hand-over, no `version` bump, no redraw.
- JSON text goes through `JSONValue.parse` / `encoded`, never `JSONDecoder` for a `JSONValue` (many times slower).
- Undo: `remember(label)` snapshots `food`, `entries` and `water` and shows the label in the undo banner; `undo()`
  puts the snapshot back. Changes outside those three need their own `undoAction` (see `mergeFoods`, `tick`).
- `changeKind`/`changeCount` drive haptics and the tick sound; `rowsChange` animates the Diary list.
- `plans[day]` holds each visible day's targets from the engine; `plan(day)` is a fallback from `goals`.

### Engine (`Model/Engine.swift` + `engine/`)
- An actor around a `JSContext` running `engine.js` (global `SP`). Calls go in and come back as JSON text.
  The app stages its latest data before each call (`stage`/`takeStaged`), so the engine never works on an old copy.
- Modules: 01 storage defaults, 02 date helpers, 03 migrate (old formats), 04 weight trend, 05 energy (expenditure,
  targets, adaptive tuning), 06 food database (and restaurant/Egyptian dishes), 07 language (Arabic), 08 sync merge,
  09 cycle/Ramadan/insights, 10 nutrients, 11 water, 12 diary maths (streaks), 13 week review, 14 achievements,
  15 day planner (Plan my day) nutrition labels (15-label) and plate photos (15-plate), 16 the API the app calls (last: it returns the API).
- To add an engine call: add it to `engine/src/16-api.js`, wrap it in `Engine.swift`, run
  `node engine/build.js && node engine/search-check.js`.
- Questions share their work through `readPass` (04): the day-by-day sums are kept until the data (`dataVer`) or the day
  changes. In 16's lists, `READS` are calls that change nothing (they keep it) and `NEITHER` ones that look after it
  themselves; every other call drops it. A call that changes data must not be in `READS`.
- Several days' targets: `dayPlans`, not `dayPlan` in a loop.
- When the engine changes data itself (weekly target tuning, repeats, merges), the app takes its copy with
  `Store.adoptEngineState()`.

### Account and sync (`Model/Account.swift`)
- Setpoint needs an account: signed out, the sign-in screens cover the app (demo mode excepted). Firebase REST, project
  `setpoint-tracker`; email/password and Google (OAuth with PKCE in a web sheet). The session lives in the Keychain.
- Firestore: `users/{uid}/setpoint/state` holds everything but food (field `data`, JSON text, plus `updatedAt`,
  `split: 2`); the food log is by month in `…/state/food/YYYY-MM`. Photos: `…/state/photos/{id}` plus
  `…/state/photomap/index`.
- A local change sets `sync.dirty` and `sync.updatedAt`, then pushes about 1.2 s later. Opening the app pulls. With
  local changes, or the first sync on a phone, the two copies are merged by the engine's `mergeData`
  (`engine/src/08-sync-merge.js`): food entries one by one, the newest `u` wins and a `del` tombstone newer than the
  entry keeps it deleted; weigh-ins, phases and measurements by date, and lists like myFoods by id, with the newer copy
  winning. Months whose contents didn't change aren't re-uploaded.
- Signing in with a different account than the phone's last one erases the local data first (two people's data never
  mix). Failed pushes retry 10 s, 20 s, 40 s… up to 5 min, and when the network comes back.

### Screens
- Tabs: Diary, Progress, **+** (`AppTab.add`: never a tab, it asks the Diary for Add food), Foods, You. The tab bar is
  Setpoint's own (`App/BrandTabBar.swift`), not the system's: a Liquid Glass capsule (`.glassEffect`) floating where the
  system's sits (62 pt tall, 21 pt from the sides and bottom), with the big green circle and white + in the middle as a
  plain SwiftUI button in the same view. Bar, highlight and + are drawn together, so the + can't lag, flicker or jump.
  The system's bar is gone for good: it recoloured anything inside its glass, and a button laid beside it had to chase
  its private views frame by frame, always a frame behind (1.0.1 to 1.0.5 were all patches on that). Don't bring it back.
  Press the bar and the highlight comes to your finger as a lens; slide and it follows, letting go opens the nearest tab (above the bar too; on the + after a slide, the tab beside it on your side). The
  tabs' screens stay in SwiftUI's own `TabView` with the system's bar hidden on each tab (`TabPage`: `.toolbar(.hidden,
  for: .tabBar)`, and the full bar's room as the tab controller's `additionalSafeAreaInsets` (`TabRoom`), so pages never
  move as it shrinks and bottom bars and banners on every screen in a tab sit above it; a SwiftUI `safeAreaInset` on the
  tab only reached its main screen, not screens pushed inside it). Keep them there: holding each tab in its own `UIHostingController` (tried in 1.1.0's first
  builds) broke every menu inside a sheet opened from a tab, and a `safeAreaBar` didn't reach inside a NavigationStack.
  Tapping the open tab on its main screen scrolls it to the top (`TabMemory.scrollTop` → `TabScroll.toTop`). UI tests find
  the tabs as buttons `tab-diary`, `tab-progress`, `tab-add`, `tab-foods`, `tab-you` (`tab(app, "Diary")`).
- RootView's body must not read values that change often: every redraw rebuilds the `TabView`. The bar's size
  is watched by the bar itself, and haptics, the tick sound, widgets and Siri requests by `StoreEffects`, the You badge
  by `WeekBadge`. Anything that reads `store.root` counts as changing often: every save replaces it.
- Tabs stay alive in the background. A tab's screen that reloads from the engine on `store.version` uses
  `.taskWhenShown(tab, id:)` (`App/TabMemory.swift`), not `.task(id:)`: in the background it waits, and catches up
  when opened. Otherwise every food added on the Diary set off Progress' and You's sums too, queued in the engine ahead
  of the Diary's own.
- A screen several tabs open, or a sheet, uses `.taskWhenShown(id:)`: it waits while its own tab (`homeTab`, set by
  `TabPage`) is away. And set state from the engine only when it's different: an equal value still redraws.
- Tab behaviour (re-tap goes back to the tab's main screen, fresh after an hour away or on a new day) is in
  `App/TabMemory.swift`.
- Diary: day summary dial, weight and water tiles, meals (drag to reorder or move between meals, swipe for options),
  ⋯ menu (Select, Refeed day, Training day, Plan tomorrow like today, Copy this day, Save as a day, Share day),
  undo banner. Planned foods show a tick circle.
- Plan (from You): target, macros, goal and pace, expenditure, training days, flexible week, Ramadan, Someone else.
- Layers: inside a sheet, going deeper (a saved day's meal or recipe via `FoodDetailSheet` with `onSave`, choosing a food
  with `AddFoodSheet(pick:)`) pushes on that sheet's own screen with a back button. Only
  small question sheets (an amount, which day, with detents), the camera and web pages open over a sheet.
- Swiping down a page with a Save button must never lose changes: put `.keepsChanges(changed, canSave:, save:)`
  (`App/KeepChanges.swift`) on the sheet's NavigationStack, with `changed` comparing the fields with how they opened.
  Untouched, it closes; changed, it asks Save / Discard changes / Keep editing. Cancel still discards. Load a page's
  fields once (`.task` runs again on coming back from a pushed screen, which wiped what was added there). Inside a saved
  day, `FoodDetailSheet` hands each change back as it's made.
- Choosing foods for something (a saved day, a meal, a recipe, a repeat) is the Diary's Add food with `pick:`: each
  food is handed back instead of logged, and it's pushed on the caller's screen. There is no other food picker.
- Logging from a list is the round + at the end of the row (`AddRowButton` in `App/Components.swift`): Add food's
  results, My foods and Recipes (the amount screen), Meals (which meal and day), Saved days (which day). After it, an
  `AddedNote` says where it went.
- Foods: cards for My foods, Recipes, Meals and Saved days, each with its New button. Saved days is a list like Meals:
  New day (`DayEditor`) builds one meal by meal, tapping one opens it to change or add to the diary, swiping right puts
  it on today, and each row's round + puts it on a day you pick. Plan my day isn't on the card or in the list: it
  has its own Save day (bottom bar). A saved day
  is a `DayPlanResult` in `ios.savedDays`; the engine's `dayFromItems` / `dayAsPlan` turn foods into one.
- Search in Foods (`FoodSearch` in `FoodsView.swift`): the Foods page searches all four lists at once (results open their
  editor), and each list has its own. The box is Setpoint's own glass capsule (`FoodSearch.Field`, like Add food's),
  pinned under the title with `safeAreaInset(edge: .top)`, never at the bottom where the tab bar is. Not `.searchable`:
  the system's box looked different on each page, vanished for a moment on going back, and slid the page on leaving it.
- Update where it's used (`Features/UpdateUses.swift`): saving a change to your food, a recipe or a meal (not a new
  one) runs `Uses.find`, which finds every copy still holding the old numbers and redoes it: diary foods (split into
  today and days ahead / earlier days), meals' foods, repeats' foods and saved days (made again with `dayFromItems`).
  Foods and recipes are redone by the engine's `refreshItems` (`refFixer` in 06: directly, inside a recipe, inside a
  meal logged as one entry; a rename follows where the old name was kept); a meal logged as one entry (`mid`) is made
  again with `logMeal` at the servings it had. Recipes need no update: they work their numbers out from their foods each
  time. `UpdateUsesSheet` shows each place with its count and a switch (earlier days start off), and
  `Store.applyUses` writes the ones picked as one undo. Nothing changed (or nothing uses it): no question.

### Other parts
- Widgets and Live Activity: `App/WidgetBridge.swift` writes today's summary to the shared app group; water added and
  planned foods ticked on a widget come back through pending keys.
- Siri/Shortcuts (`App/Intents.swift`): log water, log weight, add food. They run inside the app (no extension).
- Apple Health (`App/Health.swift`): imports weigh-ins and steps, optionally saves weigh-ins. CI builds two .ipa files:
  `Setpoint.ipa` with HealthKit and `Setpoint-no-health.ipa` without (a free Apple ID may refuse HealthKit).
- AltStore refuses an app whose permissions aren't all listed in the source (`appPermissions`); the workflow reads them
  from the built .ipa and the `.entitlements` files (`ci/sidestore.py`), so a new permission is picked up by itself. The in-app Update
  button (`App/UpdateCheck.swift`) opens `altstore://install?url=…`.
- Snap your plate: `PlateAI.swift` sends the photo (made smaller, its place and time removed) to Gemini over REST with the
  person's own free key (Keychain; `PlateSetup` says where photos go and turns it on, also in You › Settings). Gemini only
  names the foods and judges their weight; the engine (`15-plate.js`: `plateAsk` the question, `plateRead` the answer)
  finds each one in the food list, using Gemini's rough numbers per 100 g only to choose between foods with the same name.
  A food the list doesn't have stays empty for the person to choose: Gemini's calories are never logged. Two models in
  turn (`PlateAI.models`), as each has its own free daily limit. Not through Firebase AI Logic: it only answers apps
  that pass App Check, which one installed with AltStore can't. Never put a key in the repo or the app.
  UI tests: `-platephoto <file> -plateanswer <file, offline, limit or key>`.
- Cameras: plates and labels use `PhotoCamera` (iOS's camera with its own buttons left out, as they have no place for your
  photos; Setpoint's shutter, photos and flash around it), barcodes `BarcodeScreen` (Apple's live scanner). Your photos are
  a button inside each, never a separate menu item; `.choosesPhoto($open) { image in }` is the one way to choose a photo.
  `LabelOCR.barcode` reads a barcode in a photo. The simulator has no camera: UI tests put a photo in front of it with
  `-camera <file>` and choose one with `-choosephoto <file>`; the live picture only shows on a real iPhone.
- Nutrition labels: `AddFood/LabelOCR.swift` reads the photo's text with places (up to six tries: plain, Arabic, enlarged and
  sharpened, turned), stopping when the engine's `readLabel` (`15-label.js`) is `sure`: it puts each number beside its name
  and in its column (serving, 100 g; `lbPass` tries the tilts a photo could have and keeps the one that adds up), puts right a misread only when the calories or the % prove it, and names in `check`
  what doesn't add up. `LabelSheet` (`LabelScan.swift`) shows it; `CustomFoodSheet(label:)` is the form.
- iOS calls Vision's, Speech's and AVFoundation's callbacks on its own threads, and Swift stops the app if the closure was
  written in `@MainActor` code (the label crash of 1.3.0). Use calls that wait for the answer on a
  `DispatchQueue` of their own (`LabelOCR.atDesk`; never inside `Task.detached`: Swift's few shared threads filled up with
  two readings and Vision waited for one of them forever, stuck on "Reading the label…"), or
  build the closure in a `nonisolated` function (`VoiceInput`).
- Barcodes and online search use Open Food Facts. Describe-what-you-ate uses the on-device model.

## Build, test and release

What you can run locally (Windows, Node):
```
node engine/build.js && node engine/search-check.js && node engine/uses-check.js && node engine/pass-check.js && node engine/label-check.js && node engine/plate-check.js && node ci/strings-check.js
node engine/check-recipe-import.js        # needs internet; some sites block scripts
```

Everything Apple-side runs on GitHub Actions (`.github/workflows/ios.yml`, scripts in `ci/`). The rules:

- **Every change people will notice gets a line in `ios/WhatsNew.md`**, under the top heading, written for them (it's
  AltStore's What's New), with one short summary line first (AltStore folds the rest). If the top version is already out (listed in `sidestore.json`), start a new heading first:
  a feature bumps the middle number (1.1.0), fixes only the last (1.0.1), a redesign the first (2.0.0).
- **Every change gets a test that proves the real behaviour**: a UI test class in `ios/UITests/` that drives the real
  app on demo data, or a case in `engine/search-check.js` / a check script for engine and data changes. Each test
  prints one line per check and ends with `<Name> checks: X of Y right -- PASS` (or `-- FAIL`). Use `check(...)` in UI
  tests (a `note(...)` proves nothing); a test that makes no checks fails.
- **Push the test and the fix together in one commit to a `test/<name>` branch**, read that one run, then release:
  `git fetch origin && git rebase origin/main && git push origin HEAD:main`. Main's run sees the same content passed
  (`ci/tested.sh`: same files under `ios/`, `engine/`, `foods.json`, `ci/`, workflows) and only builds and publishes.
  Pushing straight to `main` also works: it tests, then releases only if everything passed.
- `[quick]` in the message on `main`: builds and publishes without waiting for tests (small, low-risk changes); push
  the same commit to a test branch so it's tested meanwhile.
- `[only LabelInApp LabelPhotos]` in the message on a `test/` branch: just those UI tests and no iPhone build, about 8
  minutes instead of 40. Use it to try a fix, then push without it: it ends `neutral` and never counts as tested.
- A newer push to a `test/` branch cancels its older run; `main` never cancels. Pushes that only change `*.md` don't
  run. A push that changes only the food list runs the engine checks, not the UI tests.
- Each UI test has 90 s (Xcode rounds up to 2 min) and is run once more if it fails, so a simulator hiccup doesn't
  block a release but a real failure (twice) does. There are no timing tests; one would run alone after the others.
- Keep tests quick. Every element query (`el`, `y`, `.exists`) makes XCUITest read the whole screen again, 1 to 4 s on
  the Diary: when you need several places, take one `look(app)` and read them from it, and press by `point(app, frame)`
  (pressing an element made XCUITest find it again several times per drag; `drag` takes `spot("id")`s). Wait for what
  you need (`waitForExistence`), not a fixed `settle`/`sleep`: taps and swipes already wait for the app to go idle.
  `launch` passes `-uitest`, which skips the opening dial animation.

How a run goes (`ci/run.sh` → `ci/ci.sh`, one job on one Mac): engine build and checks, XcodeGen (pinned, cached), the
simulator build, the simulator booted (then the iPhone build starts in the background, at low priority: compiling
while it booted made booting take 5½ minutes), then every UI test class one after another on
**one simulator** (GitHub's Mac has 3 cores and 7 GB: two simulators testing at once made opening the app take 95 s,
and Xcode's own parallel testing took 7 minutes to start; one runs a test in 20 to 60 s). Every `final class …: UITest`
must end with its PASS line, or it fails as "no result" (one with no result gets one more run of its own at the end:
Xcode doesn't re-run a test that ran out of time, and on GitHub's Mac about one a run did, a different one each time). Then crash reports (any crash fails) and the iPhone build's
result. A run has 52 minutes (the UI tests 45); one out of time stops what it started and still writes its check run. On `main`
it then publishes (`ci/publish.sh`) like an app store release: the version (`ci/version.sh`: the top heading of
`ios/WhatsNew.md`) gets its own release `v<version>` with both .ipa files and its What's New as notes, `ios-latest` gets the
newest .ipa files too, and `sidestore.json` (`ci/sidestore.py`, committed by `ci/source.sh`) lists the version with its
What's New above the earlier versions, as "SideStore source: <version> (build N)" (so after a release your clone is
behind: `git pull --rebase` before pushing). The build number is the commit count on main (`git rev-list --count HEAD`).
After a release, the screenshots of every screen (`ci/shots.txt`, `ci/ci.sh shots`) go onto `ios-preview`, and the
four AltStore shows onto the version's release under names made from their content (`ci/store-shots.sh`: a new picture
gets a new address, so AltStore doesn't keep showing the one it saved), with the source pointing at them ("SideStore
source: screenshots of build N"); they don't hold up the release. On the keeper they don't hold up the next push
either: it takes them (`sh ci/run.sh shots`) only when no push is waiting, and stops them when one comes (they're
taken again at the next quiet moment).

The keeper's simulator stays booted between pushes, so `ci.sh` takes the UI test runner off it before each run (once
it ran the previous push's tests from the runner it already had).

**The keeper** (`.github/workflows/keeper.yml`, `ci/keeper.sh`): GitHub takes 5 to 15 minutes to hand out a Mac, so
a push starts a keeper that holds one Mac and builds each new push of `main` and `test/*` at once (the push workflow's
own Mac job is then skipped). It ends after 45 minutes without a push, and hands over to a new one before its 6 hours
are up. The repo is public, so Mac minutes are free; if it ever goes private, Mac minutes are billed: set the
repository variable `KEEPER_OFF=yes` (and cancel the running keeper) before that.

**Reading a result** (one call, no log download):
```
gh api repos/Seifonyx/Setpoint/commits/<sha>/check-runs --jq '.check_runs[] | "\(.name): \(.status) \(.conclusion) · \(.output.title)", .output.summary'
gh api repos/Seifonyx/Setpoint/commits/<sha>/check-runs --jq '.check_runs[] | select(.name=="tests") | .output.text'   # the end of the log, with times
```
Check runs: `tests` (test branches, and a release that tested) and `release` (main). The summary is the PASS/FAIL
lines and any build errors; the text is the end of the log, each line with its time. The latest tested run's
test screenshots and `results.zip` (each test's lines, the logs, crash reports) are on the `ios-preview` release
(`gh api repos/Seifonyx/Setpoint/releases/tags/ios-preview`, then
`gh api -H "Accept: application/octet-stream" repos/Seifonyx/Setpoint/releases/assets/<asset id> > file`; the
`gh release` commands are blocked here). Runs on the push workflow's own Mac also keep them as artifacts for a week
(`gh api repos/Seifonyx/Setpoint/actions/runs/<run id>/artifacts`).

- Demo and screenshot launch arguments: `-demo YES` (Demo.json, dates moved to end today, never syncs), `-tab
  diary|progress|foods|you`, `-sheet …`, `-addtab …`, `-open …` (search `forKey: "open"` for the full list), `-auth`,
  `-onboarding`.

## Conventions
- Code comments and UI text are plain, friendly English that describes what the user sees ("Foods added a moment ago
  (the Diary lights them up)"). Match that voice.
- Keep UI text short, but not bare: a card, tile or setting gets one short subtitle line saying what it is (like
  Cronometer's lists), never a paragraph. No "Tap X to…" instructions for standard gestures
  (tap, swipe, drag), no selling the feature. A footer earns its place only if it says something the screen doesn't
  (what a number means, where something is saved, what can't be undone).
- Commit messages: `Area: what changed, in the user's words` (e.g. "Tab bar: the + on the big green Add button is
  black"). One subject line, often long.
- Strings: add every new one to `Localizable.xcstrings` with its Egyptian Arabic, keys sorted, 2-space JSON.
- Numbers shown to the user go through `Fmt` (locale digits). Numbers written into text boxes use
  `en_US_POSIX` so they read back the same.

## Things that bite
- A `fullScreenCover` put inside a sheet's NavigationStack is made anew by iOS 26 as soon as anything opens over it, which
  closes that at once and forgets what the page held. Put it on the NavigationStack itself, from outside
  (`AddFoodSheet.cameras`). Only a test that opens the real thing (`LibraryOpens`) shows it, not one with a stand-in.
- A saved food's unit can be a shorter name than the food list's ("medium" vs "medium (7" to 7-7/8" long)"); match
  by weight, never fall back to the first unit.
- A meal logged as one entry keeps its foods (`mi`) only if it has a meal id (`mid`).
- A screen with its own bottom bar puts it above the tab bar (`safeAreaInset`); the tab bar stays on every screen
  inside a tab.
- The tab bar changes size once per scroll (`ShrinksTabBar`): 40 pt down to shrink, 80 pt up to grow, at most once a
  second on any page (`TabBarState.lastScrollChange`), shrinking only past the first 80 pt, and "at the top" only when
  a scroll crosses into it. Size changes go through `TabBarState.set(_:byScroll:)`.
- The bar's feel (the lens, the springs) only shows on a real iPhone; the simulator's screenshots show how it looks
  standing still. Ask the owner how it feels rather than guessing.
- Refeed days are `dayMode`, kept through sync by `dm:`/`dm+:` in `del`.
- In Arabic the app shows Arabic-Indic digits ("٨٥٫٩"), and the keypad can type them. Swift's `Double()` reads only
  0-9.
- Ramadan mode renames Breakfast to Suhoor and Dinner to Iftar (keys stay `breakfast`/`dinner`).

## Known bugs (review of build 217, 2026-12-04, not fixed yet)
Remove an item when it's fixed.
1. Arabic digits aren't read by most number boxes. Editing a weigh-in in Arabic can't be saved, because the box is
   filled with "٨٥٫٩" and `WeightSheet.value` drops those digits (`Features/Diary/Sheets.swift:66`). Same for goal
   weight (`Plan/PlanSheets.swift:136`), amounts, quick add, the food editor, About you and onboarding. Only
   `GuestPlanView.num` converts them; make it one shared helper.
2. Undo does nothing after "Meal saved", "Repeat saved" and "Stopped repeating" (`Store.saveMeal`, `saveRepeat`,
   `stopRepeat`): the snapshot doesn't cover `meals` or `repeats`.
3. Undo restores the whole food log, so it also reverses changes made after it without their own undo (a drag via
   `place`, a tick via `markEaten`).
4. A weigh-in deleted in Setpoint comes back from Apple Health on the next open (`Health.sync` fills any day without
   an entry).
5. No plural forms in the string catalog: "Planned 1 foods", "Removed 1 foods"; Arabic counts read wrong too.
6. The Arabic Diary still shows "kcal" and "g P · g C · g F" in English.
7. Siri water/weight with the app closed relies on the 450 ms save timer; the change could be lost if iOS suspends the
   app first (unverified).
8. A pull asked for while a push is running is turned into a push (`Account.run`), so pull-to-refresh can skip
   bringing in another device's changes.
9. Recipe import needs schema.org Recipe data on the page; BBC Good Food has none.
