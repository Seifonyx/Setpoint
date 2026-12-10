# The AltStore/SideStore source (sidestore.json), printed.
#     SOURCE_OLD=<main's sidestore.json> python3 ci/sidestore.py release <N> <version> <ipa> [screenshot URLs, comma separated]
#     SOURCE_OLD=<main's sidestore.json> python3 ci/sidestore.py shots <N> <screenshot URLs>   (exits 3 if build N isn't the newest)
# (ci/source.sh runs it and commits the result to main)
# release: the source for build N of <version>. Its What's New is that version's lines in ios/WhatsNew.md; earlier
# versions stay listed below it (each with its own .ipa on its own release, v<version>), like an App Store version
# history. AltStore installs only if the source lists every permission the app (and its widgets) has: the entitlements
# they're signed with and every NS…UsageDescription in their Info.plist, read from the real .ipa.
# shots: the same source with new screenshots (taken after the release; each has its own name, so AltStore doesn't keep
# showing old ones it saved).
import datetime, json, os, plistlib, re, sys, zipfile

REPO = "https://github.com/Seifonyx/Setpoint"
RAW = "https://raw.githubusercontent.com/Seifonyx/Setpoint/main/"
ICON = RAW + "ios/Setpoint/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
ABOUT = (
    "Track food, nutrients and weight, with calorie targets that adapt to your real results.\n\n"
    "Setpoint learns from what you eat and how your weight moves, and turns the two into calorie and macro targets "
    "that follow what actually happens.\n\n"
    "• Log in seconds: search, barcode scan, nutrition label scan, a photo of your plate, or just say what you ate.\n"
    "• Calories, protein, carbs and fat for every meal, plus the vitamins and minerals behind them.\n"
    "• A weight trend that smooths out day-to-day swings, and targets that adjust each week to how your weight "
    "actually moves.\n"
    "• Plan my day builds a day of food around your targets; save meals, recipes and whole days to log again in one tap.\n"
    "• Home Screen widgets, a Live Activity, Siri and Apple Health.\n"
    "• In English and Egyptian Arabic.\n\n"
    "Your log syncs to your account, and you can export all of it at any time."
)


def load(path):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return {}


def notes(version):
    """That version's notes in ios/WhatsNew.md: its one-line summary first (what AltStore shows before "more"), then
    its changes as bullets."""
    summary, lines, on = [], [], False
    for line in open("ios/WhatsNew.md", encoding="utf-8"):
        m = re.match(r"^##\s*(\S+)", line)
        if m:
            on = m.group(1) == version
            continue
        if not on or not line.strip():
            continue
        if line.startswith("- "):
            lines.append("• " + line[2:].strip())
        else:
            summary.append(line.strip())
    text = "\n".join(lines)
    if summary:
        text = " ".join(summary) + ("\n\n" + text if text else "")
    return text or "Improvements and fixes."


def permissions(ipa):
    ents = set()
    for f in ("ios/Setpoint/Setpoint-health.entitlements", "ios/Widgets/Widgets.entitlements"):
        ents |= set(plistlib.load(open(f, "rb")).keys())
    ents -= {"application-identifier", "com.apple.developer.team-identifier"}
    privacy = {}
    with zipfile.ZipFile(ipa) as z:
        for n in z.namelist():
            if re.fullmatch(r"Payload/[^/]+\.app/(PlugIns/[^/]+\.appex/)?Info\.plist", n):
                for k, v in plistlib.loads(z.read(n)).items():
                    if k.endswith("UsageDescription") and isinstance(v, str):
                        privacy.setdefault(k, v)
    print("permissions:", sorted(ents), sorted(privacy), file=sys.stderr)
    return {"entitlements": sorted(ents), "privacy": privacy}


def release(n, version, ipa, old, shots):
    app_old = (old.get("apps") or [{}])[0]
    entry = {
        "version": version, "buildVersion": n,
        "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "localizedDescription": notes(version),
        "downloadURL": REPO + "/releases/download/v" + version + "/Setpoint.ipa",
        "size": os.path.getsize(ipa), "minOSVersion": "26.0",
    }
    # the history: earlier versions, each still installable from its own release (builds from before versions had
    # their own release all pointed at one file that's since been replaced, so they're left out)
    history = [v for v in app_old.get("versions", [])
               if v.get("version") != version and "/ios-latest/" not in v.get("downloadURL", "")][:15]
    return {
        "name": "Setpoint", "identifier": "app.setpoint.source", "subtitle": "Food, nutrition and weight tracking",
        "description": "Setpoint for iPhone, installed with AltStore or SideStore.",
        "sourceURL": RAW + "sidestore.json", "iconURL": ICON, "website": REPO, "tintColor": "1C1C1E",
        "apps": [{
            "name": "Setpoint", "bundleIdentifier": "app.setpoint.ios", "developerName": "Seifonyx",
            "subtitle": "Food, nutrition and weight tracker", "tintColor": "1C1C1E",
            "localizedDescription": ABOUT, "iconURL": ICON, "category": "lifestyle",
            "screenshots": shots or app_old.get("screenshots", []),
            "versions": [entry] + history,
            "appPermissions": permissions(ipa),
        }],
        "news": old.get("news", []),
    }


def with_shots(n, old, shots):
    app = (old.get("apps") or [{}])[0]
    if not app.get("versions") or str(app["versions"][0].get("buildVersion")) != n:
        print("build " + n + " isn't the newest in the source: its screenshots aren't used", file=sys.stderr)
        sys.exit(3)
    app["screenshots"] = shots
    return old


kind, old = sys.argv[1], load(os.environ.get("SOURCE_OLD", "sidestore.json"))
if kind == "release":
    n, version, ipa = sys.argv[2:5]
    shots = [u for u in (sys.argv[5] if len(sys.argv) > 5 else "").split(",") if u]
    src = release(n, version, ipa, old, shots)
elif kind == "shots":
    n, urls = sys.argv[2:4]
    src = with_shots(n, old, [u for u in urls.split(",") if u])
else:
    sys.exit("usage: sidestore.py release|shots …")
json.dump(src, sys.stdout, indent=2, ensure_ascii=False)
print()
