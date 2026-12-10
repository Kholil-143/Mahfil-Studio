#!/usr/bin/env bash
# Mahfil Studio — project setup installer.
# Runs in GitHub Actions AFTER: npm install && npx cap add android && npx cap sync android
# 1) Installs launcher icon from icon/res (base64)
# 2) Sets version (versionCode 1 / versionName "1.0")
# 3) Installs owner's fixed signing keystore (same key as his other apps)
# 4) Adds microphone permission for recording / live echo
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_MAIN="$ROOT/android/app/src/main"
APP="$ROOT/android/app"

if [ ! -d "$APP" ]; then
  echo "ERROR: $APP not found. Run 'npx cap add android' first." >&2
  exit 1
fi

echo "Installing Mahfil Studio launcher icon..."
ICON_RES="$ROOT/icon/res"
for density_dir in "$ICON_RES"/mipmap-*; do
  density="$(basename "$density_dir")"
  mkdir -p "$APP_MAIN/res/$density"
  for b64 in "$density_dir"/*.png.b64; do
    [ -e "$b64" ] || continue
    out="$APP_MAIN/res/$density/$(basename "${b64%.b64}")"
    base64 --decode "$b64" > "$out"
    echo "  $density/$(basename "$out")"
  done
done
mkdir -p "$APP_MAIN/res/values"
cp "$ICON_RES/values/ic_launcher_background.xml" "$APP_MAIN/res/values/"
echo "Launcher icon installation complete."

echo "Setting app version (versionName 1.0, versionCode 1)..."
python3 - "$APP/build.gradle" <<'PYEOF'
import sys, re
path = sys.argv[1]
s = open(path).read()
s, n1 = re.subn(r'versionCode\s+\d+', 'versionCode 1', s, count=1)
s, n2 = re.subn(r'versionName\s+"[^"]*"', 'versionName "1.0"', s, count=1)
if n1 != 1 or n2 != 1:
    sys.exit('ERROR: versionCode/versionName not found in ' + path)
open(path, 'w').write(s)
print('app/build.gradle: versionCode 1, versionName "1.0"')
PYEOF

echo "Installing fixed signing keystore..."
base64 --decode "$ROOT/signing/daily-islam.p12.b64" > "$APP/daily-islam.p12"
python3 - "$APP/build.gradle" <<'PYEOF'
import sys, re
path = sys.argv[1]
s = open(path).read()
if 'daily-islam.p12' not in s:
    signing = """
    signingConfigs {
        fixed {
            storeFile file('daily-islam.p12')
            storePassword 'dailyislam143'
            keyAlias 'android'
            keyPassword 'dailyislam143'
            storeType 'PKCS12'
            enableV1Signing true
            enableV2Signing true
            enableV3Signing true
        }
    }
"""
    if 'android {' not in s:
        sys.exit('ERROR: android { not found in app/build.gradle')
    s = s.replace('android {', 'android {' + signing, 1)
    bt = s.find('buildTypes {')
    if bt < 0:
        sys.exit('ERROR: buildTypes { not found in app/build.gradle')
    region = s[bt:]
    if not re.search(r'\bdebug\s*\{', region):
        s = s[:bt] + 'buildTypes {\n        debug {\n            signingConfig signingConfigs.fixed\n        }' + s[bt+len('buildTypes {'):]
    else:
        s = re.sub(r'(\bdebug\s*\{)', r'\1\n            signingConfig signingConfigs.fixed', s, count=1)
    s = re.sub(r'(\brelease\s*\{)', r'\1\n            signingConfig signingConfigs.fixed', s, count=1)
    open(path, 'w').write(s)
print('app/build.gradle: fixed signing config OK (v1/v2/v3)')
PYEOF
grep -q "daily-islam.p12" "$APP/build.gradle"
grep -q "enableV3Signing true" "$APP/build.gradle"

echo "Adding microphone permission..."
python3 - "$APP_MAIN/AndroidManifest.xml" <<'PYEOF'
import sys
path = sys.argv[1]
s = open(path).read()
perms = ('    <uses-permission android:name="android.permission.RECORD_AUDIO" />\n'
         '    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />\n')
if 'RECORD_AUDIO' not in s:
    if '</manifest>' not in s:
        sys.exit('ERROR: </manifest> not found')
    # insert before <application
    idx = s.find('<application')
    if idx < 0:
        sys.exit('ERROR: <application not found')
    s = s[:idx] + perms + '    ' + s[idx:]
    open(path, 'w').write(s)
print('AndroidManifest.xml: RECORD_AUDIO permission added')
PYEOF
grep -q "RECORD_AUDIO" "$APP_MAIN/AndroidManifest.xml"
echo "Setup complete."
