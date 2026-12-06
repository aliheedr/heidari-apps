# مجموعه ۴ اپلیکیشن مطب دکتر محسن حیدری (`drmohsenheidari.ir`)

این مخزن شامل هر ۴ اپلیکیشن مجزا با **به‌روزرسانی خودکار از سایت** است (هر تغییری روی `drmohsenheidari.ir` یا پنل مدیریت مطب بدهید، بلافاصله در هر ۴ اپلیکیشن اعمال می‌شود):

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

## ۲. ساخت خودکار هر ۴ پلتفرم بدون نصب Android Studio یا ویندوز (GitHub Actions)
این پوشه را به یک مخزن خصوصی در GitHub (`aliheedr/heidari-apps`) پوش کنید و از تب **Actions**:
- **Build & Publish GitHub Release (All 4 Apps)** را اجرا کنید ← فایل‌های **macOS (`.dmg`)**، **Windows (`.exe`)**، **Android (`.apk` و `.aab`)** و پروژهٔ آمادهٔ **iOS Xcode (`.zip`)** به‌صورت خودکار ساخته می‌شوند.
