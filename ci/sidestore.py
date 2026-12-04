# The AltStore/SideStore source (sidestore.json) for build N, printed. AltStore installs only if the source lists every
# permission the app (and its widgets) has: the entitlements they're signed with and every NS…UsageDescription in their
# Info.plist, read from the real .ipa.
#     python3 ci/sidestore.py <N> ios/out/Setpoint.ipa > sidestore.json
import datetime, json, os, plistlib, re, sys, zipfile

run, ipa = sys.argv[1], sys.argv[2]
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
raw = "https://raw.githubusercontent.com/Seifonyx/Setpoint/main/"
rel = "https://github.com/Seifonyx/Setpoint/releases/download/ios-latest/"
icon = raw + "ios/Setpoint/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
src = {
    "name": "Setpoint", "identifier": "app.setpoint.source", "sourceURL": raw + "sidestore.json",
    "iconURL": icon, "website": "https://github.com/Seifonyx/Setpoint", "tintColor": "1C1C1E",
    "apps": [{
        "name": "Setpoint", "bundleIdentifier": "app.setpoint.ios", "developerName": "Seifonyx",
        "subtitle": "Food, nutrition and weight tracker", "tintColor": "1C1C1E",
        "localizedDescription": "Track food, nutrients and your weight trend, with targets that learn from your results.",
        "iconURL": icon,
        "screenshots": [rel + n for n in ("diary-light.png", "progress-light.png", "foods-light.png", "you-light.png")],
        "versions": [{
            "version": "0.1." + run, "buildVersion": run,
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": "Build " + run + ".", "downloadURL": rel + "Setpoint.ipa",
            "size": os.path.getsize(ipa), "minOSVersion": "26.0"
        }],
        "appPermissions": {"entitlements": sorted(ents), "privacy": privacy}
    }],
    "news": []
}
json.dump(src, sys.stdout, indent=2)
