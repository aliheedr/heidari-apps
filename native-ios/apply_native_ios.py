#!/usr/bin/env python3
"""
Injects the native iOS 26 Liquid Glass + Face ID + Haptics + Quick Actions + Calendar layer
into any Capacitor iOS project by auto-reading capacitor.config.ts & www/index.html.
"""
import os
import plistlib
import re
import shutil
import sys

ROLE = sys.argv[1] if len(sys.argv) > 1 else "patient"
HERE = os.path.dirname(os.path.abspath(__file__))
IOS_APP_DIR = os.path.join("ios", "App", "App")
PBX = os.path.join("ios", "App", "App.xcodeproj", "project.pbxproj")
PLIST = os.path.join(IOS_APP_DIR, "Info.plist")

if not os.path.isdir(IOS_APP_DIR):
    print(f"::error::Directory {IOS_APP_DIR} not found; run npx cap add ios first.", file=sys.stderr)
    sys.exit(1)

cap_ts = open("capacitor.config.ts", encoding="utf-8").read() if os.path.exists("capacitor.config.ts") else ""
html = open(os.path.join("www", "index.html"), encoding="utf-8").read() if os.path.exists(os.path.join("www", "index.html")) else ""

def _match(pattern, text, default=""):
    m = re.search(pattern, text)
    return m.group(1) if m else default

app_name = _match(r"appName:\s*'([^']+)'", cap_ts, "Clinic App")
brand_hex = _match(r"backgroundColor:\s*'([^']+)'", cap_ts, "#123E33")
phone_url = _match(r"(tel:\+[0-9]+)", html, "")
is_heidari = "drmohsenheidari" in cap_ts

if is_heidari:
    base_url = "https://drmohsenheidari.ir"
    accent_hex = "#D4AF37"
    home_url = f"{base_url}/modir.html" if ROLE == "staff" else f"{base_url}/"
    booking_url = f"{base_url}/nobat.html"
    records_url = f"{base_url}/modir.html" if ROLE == "staff" else f"{base_url}/parvande.html"
    services_url = f"{base_url}/" if ROLE == "staff" else f"{base_url}/khadamat.html"
    subtitle = "مدیریت نوبت‌ها و پرونده بیماران" if ROLE == "staff" else "طب کلاسیک · طب سنتی · یومیهو · لاغری"
else:
    base_url = "https://parisad.ir"
    accent_hex = "#B8485F"
    home_url = f"{base_url}/console.html" if ROLE == "staff" else f"{base_url}/"
    booking_url = f"{base_url}/console.html" if ROLE == "staff" else f"{base_url}/"
    records_url = f"{base_url}/my.html"
    services_url = f"{base_url}/"
    subtitle = "مدیریت نوبت‌ها و پرونده بیماران" if ROLE == "staff" else "مامایی و سلامت بانوان · اصفهان"

cfg = {
    "__APP_TITLE__": app_name,
    "__APP_SUBTITLE__": subtitle,
    "__HOME_URL__": home_url,
    "__BOOKING_URL__": booking_url,
    "__RECORDS_URL__": records_url,
    "__SERVICES_URL__": services_url,
    "__PHONE_URL__": phone_url,
    "__BRAND_HEX__": brand_hex,
    "__ACCENT_HEX__": accent_hex,
    "__IS_STAFF__": "true" if ROLE == "staff" else "false",
}

src_swift = open(os.path.join(HERE, "ClinicNativeIOS.swift"), encoding="utf-8").read()
for k, v in cfg.items():
    src_swift = src_swift.replace(k, v)
with open(os.path.join(IOS_APP_DIR, "ClinicNativeIOS.swift"), "w", encoding="utf-8") as f:
    f.write(src_swift)

shutil.copyfile(os.path.join(HERE, "AppDelegate.swift"), os.path.join(IOS_APP_DIR, "AppDelegate.swift"))
for extra_swift in ("SceneDelegate.swift", "CapacitorView.swift"):
    src_extra = os.path.join(HERE, extra_swift)
    dst_extra = os.path.join(IOS_APP_DIR, extra_swift)
    if os.path.exists(src_extra) and os.path.exists(dst_extra):
        shutil.copyfile(src_extra, dst_extra)

# Ensure SwiftUI root view is 100% edge-to-edge (no colored safe-area bars top/bottom)
for candidate in ("ContentView.swift", "App.swift", "MainApp.swift"):
    p = os.path.join(IOS_APP_DIR, candidate)
    if os.path.exists(p):
        txt = open(p, encoding="utf-8").read()
        if "CapacitorView()" in txt and ".ignoresSafeArea" not in txt:
            txt = txt.replace("CapacitorView()", "CapacitorView().ignoresSafeArea()")
            with open(p, "w", encoding="utf-8") as f:
                f.write(txt)
for extra_swift in ("SceneDelegate.swift", "CapacitorView.swift"):
    src_extra = os.path.join(HERE, extra_swift)
    dst_extra = os.path.join(IOS_APP_DIR, extra_swift)
    if os.path.exists(src_extra) and os.path.exists(dst_extra):
        shutil.copyfile(src_extra, dst_extra)

pbx_text = open(PBX, encoding="utf-8").read()
if "ClinicNativeIOS.swift" not in pbx_text:
    FILE_REF = "A1C000012600000000000001"
    BUILD_FILE = "A1C000012600000000000002"
    pbx_text = pbx_text.replace(
        "/* Begin PBXBuildFile section */\n",
        f"/* Begin PBXBuildFile section */\n\t\t{BUILD_FILE} /* ClinicNativeIOS.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {FILE_REF} /* ClinicNativeIOS.swift */; }};\n",
        1,
    )
    pbx_text = pbx_text.replace(
        "/* Begin PBXFileReference section */\n",
        f"/* Begin PBXFileReference section */\n\t\t{FILE_REF} /* ClinicNativeIOS.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = ClinicNativeIOS.swift; sourceTree = \"<group>\"; }};\n",
        1,
    )
    pbx_text = re.sub(
        r"([0-9A-F]{24}\s*/\*\s*AppDelegate\.swift\s*\*/,)",
        r"\1\n\t\t\t\t" + FILE_REF + " /* ClinicNativeIOS.swift */,",
        pbx_text,
        count=1,
    )
    pbx_text = re.sub(
        r"([0-9A-F]{24}\s*/\*\s*AppDelegate\.swift in Sources\s*\*/,)",
        r"\1\n\t\t\t\t" + BUILD_FILE + " /* ClinicNativeIOS.swift in Sources */,",
        pbx_text,
        count=1,
    )
    with open(PBX, "w", encoding="utf-8") as f:
        f.write(pbx_text)
    assert "ClinicNativeIOS.swift in Sources" in pbx_text

with open(PLIST, "rb") as f:
    data = plistlib.load(f)

data["NSFaceIDUsageDescription"] = f"ورود سریع و حفظ محرمانگی اطلاعات در {app_name} با Face ID"
data["NSCalendarsUsageDescription"] = f"افزودن خودکار نوبت {app_name} به تقویم آیفون شما"
data["NSCalendarsWriteOnlyAccessUsageDescription"] = f"افزودن خودکار نوبت {app_name} به تقویم آیفون شما"
data["UIStatusBarStyle"] = "UIStatusBarStyleDarkContent"

if ROLE == "staff":
    data["UIApplicationShortcutItems"] = [
        {
            "UIApplicationShortcutItemType": "clinic.records",
            "UIApplicationShortcutItemTitle": "پنل مدیریت مطب",
            "UIApplicationShortcutItemIconSymbolName": "stethoscope",
        },
        {
            "UIApplicationShortcutItemType": "clinic.booking",
            "UIApplicationShortcutItemTitle": "نوبت‌دهی آنلاین",
            "UIApplicationShortcutItemIconSymbolName": "calendar.badge.plus",
        },
        {
            "UIApplicationShortcutItemType": "clinic.call",
            "UIApplicationShortcutItemTitle": "تماس با مطب",
            "UIApplicationShortcutItemIconSymbolName": "phone.fill",
        },
    ]
else:
    data["UIApplicationShortcutItems"] = [
        {
            "UIApplicationShortcutItemType": "clinic.booking",
            "UIApplicationShortcutItemTitle": "رزرو سریع نوبت",
            "UIApplicationShortcutItemSubtitle": "نوبت‌گیری آنلاین مطب",
            "UIApplicationShortcutItemIconSymbolName": "calendar.badge.plus",
        },
        {
            "UIApplicationShortcutItemType": "clinic.records",
            "UIApplicationShortcutItemTitle": "پرونده پزشکی من",
            "UIApplicationShortcutItemIconSymbolName": "doc.text.fill",
        },
        {
            "UIApplicationShortcutItemType": "clinic.call",
            "UIApplicationShortcutItemTitle": "تماس با مطب",
            "UIApplicationShortcutItemIconSymbolName": "phone.fill",
        },
    ]

with open(PLIST, "wb") as f:
    plistlib.dump(data, f)

print(f"Native iOS 26 Liquid Glass layer applied cleanly for {app_name} ({ROLE})")
