# Setpoint

Native iPhone app (SwiftUI, iOS 26+) for tracking food, nutrients and weight.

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
