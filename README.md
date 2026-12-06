# مجموعه ۳ اپلیکیشن مطب دکتر محسن حیدری (`drmohsenheidari.ir`)

این مخزن شامل هر ۳ اپلیکیشن مجزا با **به‌روزرسانی خودکار از سایت** است (هر تغییری روی `drmohsenheidari.ir` یا پنل مدیریت مطب بدهید، بلافاصله در هر ۳ اپلیکیشن اعمال می‌شود):

1. **`apps/patient-mobile`** (`ir.drmohsenheidari.patient`): اپ موبایل بیماران (Android + iOS) — متصل به `https://drmohsenheidari.ir/`
2. **`apps/staff-mobile`** (`ir.drmohsenheidari.staff`): اپ موبایل کادر مطب (Android + iOS) — متصل به پنل مدیریت مطب
3. **`apps/staff-desktop`** (`ir.drmohsenheidari.staff.desktop`): اپ دسکتاپ کادر مطب و مدیریت برای **macOS (`.dmg`)** و **Windows (`.exe`)**

## ۱. اجرای فوری دسکتاپ روی مک
```bash
cd "apps/staff-desktop"
npm install
npm start
```
برای ساخت فایل نصبی مک (`.dmg`) روی همین مک:
```bash
npm run build:mac
```
خروجی در پوشهٔ `apps/staff-desktop/dist/` ساخته می‌شود.

## ۲. ساخت خودکار همهٔ پلتفرم‌ها بدون نصب Android Studio یا ویندوز (GitHub Actions)
این پوشه را به یک مخزن خصوصی در GitHub (`aliheedr/heidari-apps`) پوش کنید و از تب **Actions**:
- **Build & Publish GitHub Release (All Apps)** را اجرا کنید ← فایل‌های **macOS (`.dmg`)**، **Windows (`.exe`)**، **Android (`.apk` و `.aab`)** و برای iOS پروژهٔ **Xcode (`.zip`)** ساخته می‌شود. اگر Secrets امضای iOS (بخش زیر) تنظیم شده باشد، فایل **`.ipa`** امضاشده هم ساخته می‌شود.
- شمارهٔ نسخهٔ اندروید (`versionCode`) و iOS (`CURRENT_PROJECT_VERSION`) از شمارهٔ اجرای گردش‌کار گرفته می‌شود و هر بار بالاتر می‌رود.

### Secrets لازم (در Settings ← Secrets and variables ← Actions)
| نام | کاربرد | الزامی |
|---|---|---|
| `ANDROID_KEYSTORE_BASE64`، `ANDROID_KEYSTORE_PASSWORD`، `ANDROID_KEY_ALIAS`، `ANDROID_KEY_PASSWORD` | امضای APK و AAB اندروید. بدون آنها ساخت اندروید شکست می‌خورد و چون انتشار یک‌جاست، هیچ فایلی منتشر نمی‌شود | بله |
| `MAC_CSC_LINK`، `MAC_CSC_KEY_PASSWORD`، `APPLE_ID`، `APPLE_APP_SPECIFIC_PASSWORD`، `APPLE_TEAM_ID` | امضا و نوتاریزیشن نصب‌کنندهٔ macOS (گواهی Developer ID) | برای نصب بدون هشدار Gatekeeper |
| `IOS_DIST_P12_BASE64`، `IOS_DIST_P12_PASSWORD`، `IOS_PROFILE_PATIENT_BASE64`، `IOS_PROFILE_STAFF_BASE64`، `APPLE_TEAM_ID` | فایل `.ipa` امضاشده برای App Store یا Unlisted: گواهی Apple Distribution (`.p12` به‌صورت base64) و پروفایل Provisioning هر اپ (base64) | برای `.ipa`؛ بدون آنها فقط `.zip` پروژه ساخته می‌شود |
| `WIN_CSC_LINK`، `WIN_CSC_KEY_PASSWORD` | امضای نصب‌کنندهٔ Windows (گواهی Code Signing) | برای نصب بدون هشدار SmartScreen |
| `PUBLIC_RELEASE_TOKEN` | کپی APK بیماران در مخزن عمومی `aliheedr/heidari-downloads` | برای لینک دانلود سایت |

مخزن `aliheedr/heidari-downloads` (عمومی) باید جداگانه ساخته شود؛ اگر نباشد، گردش‌کار فقط هشدار می‌دهد و بقیهٔ انتشار انجام می‌شود:

```bash
gh repo create aliheedr/heidari-downloads --public --description "دانلود اپلیکیشن بیماران مطب دکتر حیدری"
```
