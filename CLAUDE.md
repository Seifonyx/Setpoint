# Setpoint

Native iPhone app (SwiftUI, iOS 26+) for tracking food, nutrients and weight.

**Identity comes first.** Everything looks like Setpoint: its colours and fonts (`App/Design.swift`, `Brand`), green
for the main action, the system's Liquid Glass bars and sheets. When the user shows a screenshot from another app, take
the idea and the layout, never its colours or style.

- `ios/` is the app (`project.yml` for XcodeGen). `engine/src/` is the app's search and maths in JavaScript, run in
  JavaScriptCore; after changing it run `node engine/build.js && node engine/search-check.js`. `foods.json` is the
  built-in food list (rebuilt by `tools/foods/`).
- The old web app at the repo root (`src/`, `index.html`, `app.js`, root `ar.js`, `tests/`, `tools/build.js`…) is
  frozen and unused: don't touch it.
- There's no Mac. GitHub Actions (`.github/workflows/ios.yml`) builds, runs the UI tests and screenshots, and releases
  to the `ios-latest` release and `sidestore.json`. Results land on the `ios-preview` release; read them with
  `gh api repos/Seifonyx/Setpoint/releases/tags/ios-preview` (the `gh release` commands are blocked).
- Every user-facing string needs Egyptian Arabic: `ios/Setpoint/Resources/Localizable.xcstrings` (sorted keys, 2-space
  JSON) and `engine/ar.js` for engine text.
- Data is one JSON document (`Store.root`) in the original synced format; iPhone-only parts live under `root["ios"]`.
- The user installs with AltStore, from the source file `sidestore.json` (AltStore reads the same format).
- Demo and screenshot launch arguments: `-demo YES`, `-tab diary|progress|foods|you`, `-sheet …`, `-open …`.
- The repo is LF-only.

## Useful to know
- A push to `main` that touches `ios/`, `engine/`, `foods.json` or the workflow is built and tested; it reaches AltStore
  only if the UI tests pass and nothing crashed. A push that only changes the food list skips the UI tests. Put
  `[preview]` in the commit message to build without releasing.
- The UI tests are three methods in `ios/UITests/DiaryDragTests.swift` (`testDragFoods`, `testInputsAndCrashes`,
  `testMenusAndSignIn`), each on its own Mac; keep them about equally long. They write notes to `check-results-*.txt`
  and `drag-results.txt`, and screenshots, on `ios-preview`.
- AltStore refuses an app whose permissions aren't all listed in the source (`appPermissions`); the workflow reads them
  from the built .ipa and the `.entitlements` files, so a new permission is picked up by itself. The in-app Update
  button (`App/UpdateCheck.swift`) opens `altstore://install?url=…`.
- Food values are never made up: a blank means the label didn't say. Restaurant numbers live in
  `engine/src/06-food-database.js`.
- A meal logged as one entry keeps its foods (`mi`) only if it has a meal id (`mid`); the engine drops `mi` otherwise.
- A saved food's unit can be a shorter name than the food list's ("medium" vs "medium (7" to 7-7/8" long)"); match by
  weight, never fall back to the first unit.
- `.hidesTabBar()` makes the tab bar come back a second late after going back, so it's only on the planner (which has
  its own bottom bar). Tab behaviour (re-tap to go back, fresh after an hour away) is in `App/TabMemory.swift`.
- Sign-in and sync: `Model/Account.swift` (Firebase REST, project `setpoint-tracker`), merged with the engine's
  `syncMerge`. Barcodes and online search use Open Food Facts.
- The tab bar has + in the middle (`AppTab.add`): it never opens as a tab, it asks the Diary for Add food. It's drawn as
  a big green circle with a black + and no name (`AddButton` in `App/BrandTabBar.swift`), laid on the bar outside the
  glass because the glass recolours anything inside it white or black. The Diary's ⋯
  has Select, Refeed day, Training day and copy/share; refeed days are `dayMode`, kept through sync by `dm:`/`dm+:` in `del`.
- Feature list and what's left: `ios/FEATURES.md`.
