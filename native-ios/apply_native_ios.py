#!/usr/bin/env python3
"""
Injects the native iOS 26 Liquid Glass + Face ID + Haptics + Quick Actions + AppIntents
+ WidgetKit Extension + Calendar layer into any Capacitor iOS project by auto-reading
capacitor.config.ts & www/index.html.
"""
import os
import plistlib
import re
import shutil
import sys

ROLE = sys.argv[1] if len(sys.argv) > 1 else "patient"
HERE = os.path.dirname(os.path.abspath(__file__))
IOS_ROOT_DIR = os.path.join("ios", "App")
IOS_APP_DIR = os.path.join(IOS_ROOT_DIR, "App")
PBX = os.path.join(IOS_ROOT_DIR, "App.xcodeproj", "project.pbxproj")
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
app_id = _match(r"appId:\s*'([^']+)'", cap_ts, "ir.drmohsenheidari.staff" if ROLE == "staff" else "ir.drmohsenheidari.patient")
url_scheme = _match(r"scheme:\s*'([^']+)'", cap_ts, "HeidariStaff" if ROLE == "staff" else "HeidariPatient")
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
    "__URL_SCHEME__": url_scheme,
    "__IS_STAFF__": "true" if ROLE == "staff" else "false",
}

src_swift = open(os.path.join(HERE, "ClinicNativeIOS.swift"), encoding="utf-8").read()
for k, v in cfg.items():
    src_swift = src_swift.replace(k, v)
with open(os.path.join(IOS_APP_DIR, "ClinicNativeIOS.swift"), "w", encoding="utf-8") as f:
    f.write(src_swift)

shutil.copyfile(os.path.join(HERE, "AppDelegate.swift"), os.path.join(IOS_APP_DIR, "AppDelegate.swift"))
shutil.copyfile(os.path.join(HERE, "ClinicAppIntents.swift"), os.path.join(IOS_APP_DIR, "ClinicAppIntents.swift"))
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

pbx_text = open(PBX, encoding="utf-8").read()

def _inject_swift_into_pbx(pbx, filename, file_ref, build_file):
    if filename in pbx:
        return pbx
    pbx = pbx.replace(
        "/* Begin PBXBuildFile section */\n",
        f"/* Begin PBXBuildFile section */\n\t\t{build_file} /* {filename} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_ref} /* {filename} */; }};\n",
        1,
    )
    pbx = pbx.replace(
        "/* Begin PBXFileReference section */\n",
        f"/* Begin PBXFileReference section */\n\t\t{file_ref} /* {filename} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {filename}; sourceTree = \"<group>\"; }};\n",
        1,
    )
    pbx = re.sub(
        r"([0-9A-F]{24}\s*/\*\s*AppDelegate\.swift\s*\*/,)",
        r"\1\n\t\t\t\t" + file_ref + f" /* {filename} */,",
        pbx,
        count=1,
    )
    pbx = re.sub(
        r"([0-9A-F]{24}\s*/\*\s*AppDelegate\.swift in Sources\s*\*/,)",
        r"\1\n\t\t\t\t" + build_file + f" /* {filename} in Sources */,",
        pbx,
        count=1,
    )
    return pbx

pbx_text = _inject_swift_into_pbx(pbx_text, "ClinicNativeIOS.swift", "A1C000012600000000000001", "A1C000012600000000000002")
pbx_text = _inject_swift_into_pbx(pbx_text, "ClinicAppIntents.swift", "A1C000012600000000000003", "A1C000012600000000000004")

# Inject real WidgetKit Extension target (ClinicWidgetExtension.appex) embedded inside App.app/PlugIns/
def _inject_widget_extension(pbx):
    if "ClinicWidgetExtension" in pbx or os.environ.get("SKIP_IOS_WIDGET") == "1":
        return pbx

    widget_dir = os.path.join(IOS_ROOT_DIR, "ClinicWidget")
    os.makedirs(widget_dir, exist_ok=True)

    w_swift = open(os.path.join(HERE, "ClinicWidget", "ClinicWidget.swift"), encoding="utf-8").read()
    for k, v in cfg.items():
        w_swift = w_swift.replace(k, v)
    with open(os.path.join(widget_dir, "ClinicWidget.swift"), "w", encoding="utf-8") as f:
        f.write(w_swift)

    w_plist = {
        "CFBundleDevelopmentRegion": "$(DEVELOPMENT_LANGUAGE)",
        "CFBundleDisplayName": app_name,
        "CFBundleExecutable": "$(EXECUTABLE_NAME)",
        "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": "$(PRODUCT_NAME)",
        "CFBundlePackageType": "XPC!",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)",
        "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        "NSExtension": {
            "NSExtensionPointIdentifier": "com.apple.widgetkit-extension",
        },
    }
    with open(os.path.join(widget_dir, "Info.plist"), "wb") as f:
        plistlib.dump(w_plist, f)

    widget_bundle_id = f"{app_id}.widget"
    # Detect dynamic IDs from Capacitor's project.pbxproj
    m_proj = re.search(r"([0-9A-F]{24})\s*/\*\s*Project object\s*\*/", pbx)
    m_app_target = re.search(r"([0-9A-F]{24})\s*/\*\s*App\s*\*/\s*=\s*\{\s*isa = PBXNativeTarget;", pbx)
    if not m_proj or not m_app_target:
        print("::warning::Could not locate PBXProject/PBXNativeTarget; skipping WidgetKit target.", file=sys.stderr)
        return pbx

    PROJ_ID = m_proj.group(1)

    W_SWIFT_REF = "A1C000012600000000000011"
    W_PLIST_REF = "A1C000012600000000000012"
    W_APPEX_REF = "A1C000012600000000000013"
    W_SWIFT_BUILD = "A1C000012600000000000014"
    W_EMBED_BUILD = "A1C000012600000000000015"
    W_GROUP = "A1C000012600000000000016"
    W_SOURCES_PHASE = "A1C000012600000000000017"
    W_FRAMEWORKS_PHASE = "A1C000012600000000000018"
    W_RESOURCES_PHASE = "A1C000012600000000000019"
    W_COPY_PHASE = "A1C00001260000000000001A"
    W_TARGET = "A1C00001260000000000001B"
    W_PROXY = "A1C00001260000000000001C"
    W_DEP = "A1C00001260000000000001D"
    W_CFG_DEBUG = "A1C00001260000000000001E"
    W_CFG_RELEASE = "A1C00001260000000000001F"
    W_CFG_LIST = "A1C000012600000000000020"

    # 1. PBXBuildFile
    pbx = pbx.replace(
        "/* Begin PBXBuildFile section */\n",
        (
            "/* Begin PBXBuildFile section */\n"
            f"\t\t{W_SWIFT_BUILD} /* ClinicWidget.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {W_SWIFT_REF} /* ClinicWidget.swift */; }};\n"
            f"\t\t{W_EMBED_BUILD} /* ClinicWidgetExtension.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {W_APPEX_REF} /* ClinicWidgetExtension.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n"
        ),
        1,
    )

    # 2. PBXFileReference
    pbx = pbx.replace(
        "/* Begin PBXFileReference section */\n",
        (
            "/* Begin PBXFileReference section */\n"
            f"\t\t{W_SWIFT_REF} /* ClinicWidget.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = ClinicWidget.swift; sourceTree = \"<group>\"; }};\n"
            f"\t\t{W_PLIST_REF} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};\n"
            f"\t\t{W_APPEX_REF} /* ClinicWidgetExtension.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = ClinicWidgetExtension.appex; sourceTree = BUILT_PRODUCTS_DIR; }};\n"
        ),
        1,
    )

    # 3. PBXGroup: add ClinicWidget group, add to root group & Products group
    pbx = pbx.replace(
        "/* Begin PBXGroup section */\n",
        (
            "/* Begin PBXGroup section */\n"
            f"\t\t{W_GROUP} /* ClinicWidget */ = {{\n"
            "\t\t\tisa = PBXGroup;\n"
            "\t\t\tchildren = (\n"
            f"\t\t\t\t{W_SWIFT_REF} /* ClinicWidget.swift */,\n"
            f"\t\t\t\t{W_PLIST_REF} /* Info.plist */,\n"
            "\t\t\t);\n"
            "\t\t\tpath = ClinicWidget;\n"
            "\t\t\tsourceTree = \"<group>\";\n"
            "\t\t};\n"
        ),
        1,
    )
    pbx = re.sub(
        r"([0-9A-F]{24}\s*/\*\s*Products\s*\*/,)",
        r"\1\n\t\t\t\t" + W_GROUP + " /* ClinicWidget */,",
        pbx,
        count=1,
    )
    pbx = re.sub(
        r"([0-9A-F]{24}\s*/\*\s*App\.app\s*\*/,)",
        r"\1\n\t\t\t\t" + W_APPEX_REF + " /* ClinicWidgetExtension.appex */,",
        pbx,
        count=1,
    )

    # 4. PBXFrameworksBuildPhase, PBXResourcesBuildPhase, PBXSourcesBuildPhase
    pbx = pbx.replace(
        "/* Begin PBXFrameworksBuildPhase section */\n",
        (
            "/* Begin PBXFrameworksBuildPhase section */\n"
            f"\t\t{W_FRAMEWORKS_PHASE} /* Frameworks */ = {{\n"
            "\t\t\tisa = PBXFrameworksBuildPhase;\n"
            "\t\t\tbuildActionMask = 2147483647;\n"
            "\t\t\tfiles = (\n"
            "\t\t\t);\n"
            "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n"
            "\t\t};\n"
        ),
        1,
    )
    pbx = pbx.replace(
        "/* Begin PBXResourcesBuildPhase section */\n",
        (
            "/* Begin PBXResourcesBuildPhase section */\n"
            f"\t\t{W_RESOURCES_PHASE} /* Resources */ = {{\n"
            "\t\t\tisa = PBXResourcesBuildPhase;\n"
            "\t\t\tbuildActionMask = 2147483647;\n"
            "\t\t\tfiles = (\n"
            "\t\t\t);\n"
            "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n"
            "\t\t};\n"
        ),
        1,
    )
    pbx = pbx.replace(
        "/* Begin PBXSourcesBuildPhase section */\n",
        (
            "/* Begin PBXSourcesBuildPhase section */\n"
            f"\t\t{W_SOURCES_PHASE} /* Sources */ = {{\n"
            "\t\t\tisa = PBXSourcesBuildPhase;\n"
            "\t\t\tbuildActionMask = 2147483647;\n"
            "\t\t\tfiles = (\n"
            f"\t\t\t\t{W_SWIFT_BUILD} /* ClinicWidget.swift in Sources */,\n"
            "\t\t\t);\n"
            "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n"
            "\t\t};\n"
        ),
        1,
    )

    # 5. Add PBXCopyFilesBuildPhase, PBXContainerItemProxy, PBXTargetDependency sections
    extra_sections = (
        "\n/* Begin PBXContainerItemProxy section */\n"
        f"\t\t{W_PROXY} /* PBXContainerItemProxy */ = {{\n"
        "\t\t\tisa = PBXContainerItemProxy;\n"
        f"\t\t\tcontainerPortal = {PROJ_ID} /* Project object */;\n"
        "\t\t\tproxyType = 1;\n"
        f"\t\t\tremoteGlobalIDString = {W_TARGET};\n"
        "\t\t\tremoteInfo = ClinicWidgetExtension;\n"
        "\t\t};\n"
        "/* End PBXContainerItemProxy section */\n"
        "\n/* Begin PBXCopyFilesBuildPhase section */\n"
        f"\t\t{W_COPY_PHASE} /* Embed Foundation Extensions */ = {{\n"
        "\t\t\tisa = PBXCopyFilesBuildPhase;\n"
        "\t\t\tbuildActionMask = 2147483647;\n"
        "\t\t\tdstPath = \"\";\n"
        "\t\t\tdstSubfolderSpec = 13;\n"
        "\t\t\tfiles = (\n"
        f"\t\t\t\t{W_EMBED_BUILD} /* ClinicWidgetExtension.appex in Embed Foundation Extensions */,\n"
        "\t\t\t);\n"
        "\t\t\tname = \"Embed Foundation Extensions\";\n"
        "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n"
        "\t\t};\n"
        "/* End PBXCopyFilesBuildPhase section */\n"
        "\n/* Begin PBXTargetDependency section */\n"
        f"\t\t{W_DEP} /* PBXTargetDependency */ = {{\n"
        "\t\t\tisa = PBXTargetDependency;\n"
        f"\t\t\ttarget = {W_TARGET} /* ClinicWidgetExtension */;\n"
        f"\t\t\ttargetProxy = {W_PROXY} /* PBXContainerItemProxy */;\n"
        "\t\t};\n"
        "/* End PBXTargetDependency section */\n"
    )
    pbx = pbx.replace("/* Begin PBXNativeTarget section */\n", extra_sections + "\n/* Begin PBXNativeTarget section */\n", 1)

    # 6. Attach copy phase + dependency to App target AND add ClinicWidgetExtension target
    pbx = re.sub(
        r"([0-9A-F]{24}\s*/\*\s*Resources\s*\*/,)",
        r"\1\n\t\t\t\t" + W_COPY_PHASE + " /* Embed Foundation Extensions */,",
        pbx,
        count=1,
    )
    pbx = re.sub(
        r"(dependencies\s*=\s*\(\s*)",
        r"\1\n\t\t\t\t" + W_DEP + " /* PBXTargetDependency */,\n\t\t\t",
        pbx,
        count=1,
    )
    widget_target_block = (
        f"\t\t{W_TARGET} /* ClinicWidgetExtension */ = {{\n"
        "\t\t\tisa = PBXNativeTarget;\n"
        f"\t\t\tbuildConfigurationList = {W_CFG_LIST} /* Build configuration list for PBXNativeTarget \"ClinicWidgetExtension\" */;\n"
        "\t\t\tbuildPhases = (\n"
        f"\t\t\t\t{W_SOURCES_PHASE} /* Sources */,\n"
        f"\t\t\t\t{W_FRAMEWORKS_PHASE} /* Frameworks */,\n"
        f"\t\t\t\t{W_RESOURCES_PHASE} /* Resources */,\n"
        "\t\t\t);\n"
        "\t\t\tbuildRules = (\n"
        "\t\t\t);\n"
        "\t\t\tdependencies = (\n"
        "\t\t\t);\n"
        "\t\t\tname = ClinicWidgetExtension;\n"
        "\t\t\tproductName = ClinicWidgetExtension;\n"
        f"\t\t\tproductReference = {W_APPEX_REF} /* ClinicWidgetExtension.appex */;\n"
        "\t\t\tproductType = \"com.apple.product-type.app-extension\";\n"
        "\t\t};\n"
    )
    pbx = pbx.replace("/* End PBXNativeTarget section */", widget_target_block + "/* End PBXNativeTarget section */", 1)

    # 7. Add ClinicWidgetExtension to PBXProject targets
    pbx = re.sub(
        r"(targets\s*=\s*\(\s*[0-9A-F]{24}\s*/\*\s*App\s*\*/,)",
        r"\1\n\t\t\t\t" + W_TARGET + " /* ClinicWidgetExtension */,",
        pbx,
        count=1,
    )

    # 8. XCBuildConfiguration & XCConfigurationList
    def _cfg_block(cfg_id, cfg_name):
        return (
            f"\t\t{cfg_id} /* {cfg_name} */ = {{\n"
            "\t\t\tisa = XCBuildConfiguration;\n"
            "\t\t\tbuildSettings = {\n"
            "\t\t\t\tAPPLICATION_EXTENSION_API_ONLY = YES;\n"
            "\t\t\t\tCODE_SIGN_STYLE = Automatic;\n"
            "\t\t\t\tCURRENT_PROJECT_VERSION = 1;\n"
            "\t\t\t\tGENERATE_INFOPLIST_FILE = NO;\n"
            "\t\t\t\tINFOPLIST_FILE = ClinicWidget/Info.plist;\n"
            "\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 16.0;\n"
            "\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (\n"
            "\t\t\t\t\t\"$(inherited)\",\n"
            "\t\t\t\t\t\"@executable_path/Frameworks\",\n"
            "\t\t\t\t\t\"@executable_path/../../Frameworks\",\n"
            "\t\t\t\t);\n"
            "\t\t\t\tMARKETING_VERSION = 1.0;\n"
            f"\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {widget_bundle_id};\n"
            "\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";\n"
            "\t\t\t\tSDKROOT = iphoneos;\n"
            "\t\t\t\tSKIP_INSTALL = YES;\n"
            "\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;\n"
            "\t\t\t\tSWIFT_VERSION = 5.0;\n"
            "\t\t\t\tTARGETED_DEVICE_FAMILY = \"1,2\";\n"
            "\t\t\t};\n"
            f"\t\t\tname = {cfg_name};\n"
            "\t\t};\n"
        )

    pbx = pbx.replace(
        "/* End XCBuildConfiguration section */",
        _cfg_block(W_CFG_DEBUG, "Debug") + _cfg_block(W_CFG_RELEASE, "Release") + "/* End XCBuildConfiguration section */",
        1,
    )
    cfg_list_block = (
        f"\t\t{W_CFG_LIST} /* Build configuration list for PBXNativeTarget \"ClinicWidgetExtension\" */ = {{\n"
        "\t\t\tisa = XCConfigurationList;\n"
        "\t\t\tbuildConfigurations = (\n"
        f"\t\t\t\t{W_CFG_DEBUG} /* Debug */,\n"
        f"\t\t\t\t{W_CFG_RELEASE} /* Release */,\n"
        "\t\t\t);\n"
        "\t\t\tdefaultConfigurationIsVisible = 0;\n"
        "\t\t\tdefaultConfigurationName = Release;\n"
        "\t\t};\n"
    )
    pbx = pbx.replace("/* End XCConfigurationList section */", cfg_list_block + "/* End XCConfigurationList section */", 1)
    return pbx

pbx_text = _inject_widget_extension(pbx_text)

with open(PBX, "w", encoding="utf-8") as f:
    f.write(pbx_text)
assert "ClinicNativeIOS.swift in Sources" in pbx_text
assert "ClinicAppIntents.swift in Sources" in pbx_text
if os.environ.get("SKIP_IOS_WIDGET") != "1":
    assert "ClinicWidgetExtension.appex in Embed Foundation Extensions" in pbx_text

with open(PLIST, "rb") as f:
    data = plistlib.load(f)

data["NSFaceIDUsageDescription"] = f"ورود سریع و حفظ محرمانگی اطلاعات در {app_name} با Face ID"
data["NSCalendarsUsageDescription"] = f"افزودن خودکار نوبت {app_name} به تقویم آیفون شما"
data["NSCalendarsWriteOnlyAccessUsageDescription"] = f"افزودن خودکار نوبت {app_name} به تقویم آیفون شما"
data["UIStatusBarStyle"] = "UIStatusBarStyleDarkContent"
data["UIViewControllerBasedStatusBarAppearance"] = False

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

print(f"Native iOS 26 Liquid Glass + WidgetKit layer applied cleanly for {app_name} ({ROLE})")
