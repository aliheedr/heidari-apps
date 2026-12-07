#!/usr/bin/env bash
# اعمال کدهای بومی اندروید روی پروژه‌ای که `npx cap add android` ساخته است.
# استفاده (از پوشه‌ی اپ، بعد از cap sync):  bash native-android/apply-native.sh ir.drmohsenheidari.patient
# اگر GOOGLE_SERVICES_B64 ست باشد، google-services.json برای پوش (FCM) نوشته می‌شود.
set -euo pipefail

PKG="${1:?پکیج اندروید را بدهید}"
HERE="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="android/app"
SRC_DIR="$APP_DIR/src/main"
JAVA_DIR="$SRC_DIR/java/$(echo "$PKG" | tr '.' '/')"

mkdir -p "$JAVA_DIR" "$SRC_DIR/res/xml"

sed "s/__PKG__/$PKG/g" "$HERE/UpdateInstallerPlugin.java" > "$JAVA_DIR/UpdateInstallerPlugin.java"
sed "s/__PKG__/$PKG/g" "$HERE/MainActivity.java" > "$JAVA_DIR/MainActivity.java"
cp "$HERE/update_paths.xml" "$SRC_DIR/res/xml/update_paths.xml"

python3 - "$SRC_DIR/AndroidManifest.xml" <<'PY'
import re, sys
path = sys.argv[1]
s = open(path, encoding="utf-8").read()
perm = '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />\n'
provider = (
    '        <provider\n'
    '            android:name="androidx.core.content.FileProvider"\n'
    '            android:authorities="${applicationId}.updatefileprovider"\n'
    '            android:exported="false"\n'
    '            android:grantUriPermissions="true">\n'
    '            <meta-data\n'
    '                android:name="android.support.FILE_PROVIDER_PATHS"\n'
    '                android:resource="@xml/update_paths" />\n'
    '        </provider>\n'
)
if "REQUEST_INSTALL_PACKAGES" not in s:
    s = re.sub(r"(<manifest\b[^>]*>\n)", lambda m: m.group(1) + perm, s, count=1)
if "updatefileprovider" not in s:
    s = s.replace("</application>", provider + "    </application>", 1)
open(path, "w", encoding="utf-8").write(s)
print("manifest patched")
PY

if [ -n "${GOOGLE_SERVICES_B64:-}" ]; then
  echo "$GOOGLE_SERVICES_B64" | base64 -d > "$APP_DIR/google-services.json"
  echo "google-services.json written"
else
  echo "google-services.json not provided; push disabled in this build"
fi

grep -q "REQUEST_INSTALL_PACKAGES" "$SRC_DIR/AndroidManifest.xml"
grep -q "updatefileprovider" "$SRC_DIR/AndroidManifest.xml"
test -f "$JAVA_DIR/UpdateInstallerPlugin.java"
echo "native files applied for $PKG"
