package __PKG__;

import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import androidx.core.content.FileProvider;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import org.json.JSONArray;
import org.json.JSONObject;

/*
 * بررسی آخرین نسخه از گیتهاب + دانلود درون‌برنامه‌ای با گزارش درصد زنده (۰ تا ۱۰۰٪) و نصب خودکار APK در اندروید.
 * از وب:
 *   Capacitor.nativePromise('UpdateInstaller', 'checkGithubRelease', { repos: 'aliheedr/heidari-downloads,aliheedr/heidari-apps' })
 *   Capacitor.nativePromise('UpdateInstaller', 'downloadAndInstall', { url, version })
 */
@CapacitorPlugin(name = "UpdateInstaller")
public class UpdateInstallerPlugin extends Plugin {

    /* فقط دامنه‌ی مطب و گیتهاب (به همراه زیردامنه‌ها)؛ برای فایل‌های انتشار گیتهاب فقط دو میزبان دقیق دانلود */
    private static final String[] ALLOWED_HOSTS = {
        "drmohsenheidari.ir",
        "github.com"
    };
    private static final String[] ALLOWED_EXACT = {
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    };
    private static final String FILE_NAME = "clinic-update.apk";
    private static final long MIN_APK_BYTES = 10 * 1024;
    private volatile boolean busy = false;

    @PluginMethod
    public void canInstall(PluginCall call) {
        JSObject r = new JSObject();
        boolean ok = Build.VERSION.SDK_INT < Build.VERSION_CODES.O
                || getContext().getPackageManager().canRequestPackageInstalls();
        r.put("allowed", ok);
        call.resolve(r);
    }

    @PluginMethod
    public void pushReady(PluginCall call) {
        int id = getContext().getResources().getIdentifier("google_app_id", "string", getContext().getPackageName());
        JSObject r = new JSObject();
        r.put("ready", id != 0);
        call.resolve(r);
    }

    @PluginMethod
    public void openInstallSettings(PluginCall call) {
        Intent i = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + getContext().getPackageName()));
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        getContext().startActivity(i);
        call.resolve();
    }

    @PluginMethod
    public void checkGithubRelease(PluginCall call) {
        final String reposRaw = call.getString("repos", call.getString("repo", ""));
        if (reposRaw == null || reposRaw.trim().isEmpty()) {
            call.reject("نام مخزن گیتهاب مشخص نیست.", "bad_repo");
            return;
        }
        final String[] repos = reposRaw.split(",");
        new Thread(() -> {
            for (String raw : repos) {
                String repo = raw.trim();
                if (!repo.matches("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")) continue;
                HttpURLConnection c = null;
                try {
                    URL u = new URL("https://api.github.com/repos/" + repo + "/releases/latest");
                    c = (HttpURLConnection) u.openConnection();
                    c.setConnectTimeout(15000);
                    c.setReadTimeout(20000);
                    c.setRequestProperty("User-Agent", "ClinicApp-Updater");
                    c.setRequestProperty("Accept", "application/vnd.github+json");
                    int code = c.getResponseCode();
                    if (code != 200) continue;

                    StringBuilder sb = new StringBuilder();
                    try (BufferedReader br = new BufferedReader(new InputStreamReader(c.getInputStream(), "UTF-8"))) {
                        String line;
                        while ((line = br.readLine()) != null) sb.append(line);
                    }
                    JSONObject rel = new JSONObject(sb.toString());
                    String tag = rel.optString("tag_name", "");
                    if (tag.isEmpty()) continue;
                    String ver = tag.replaceFirst("^[vV]", "");
                    JSObject res = new JSObject();
                    res.put("version", ver);
                    res.put("tag", tag);
                    res.put("repo", repo);
                    res.put("htmlUrl", rel.optString("html_url", ""));
                    JSArray assetsOut = new JSArray();
                    JSONArray arr = rel.optJSONArray("assets");
                    if (arr != null) {
                        for (int i = 0; i < arr.length(); i++) {
                            JSONObject a = arr.optJSONObject(i);
                            if (a == null) continue;
                            JSObject item = new JSObject();
                            item.put("name", a.optString("name", ""));
                            item.put("url", a.optString("browser_download_url", ""));
                            item.put("size", a.optLong("size", 0));
                            assetsOut.put(item);
                        }
                    }
                    res.put("assets", assetsOut);
                    call.resolve(res);
                    return;
                } catch (Exception ignored) {
                } finally {
                    if (c != null) c.disconnect();
                }
            }
            call.reject("نسخه جدیدی از گیتهاب دریافت نشد.", "fetch_failed");
        }).start();
    }

    @PluginMethod
    public void downloadAndInstall(PluginCall call) {
        final String url = call.getString("url", "");
        final String version = call.getString("version", "");
        if (!isAllowedUrl(url)) {
            call.reject("آدرس دانلود مجاز نیست.", "bad_url");
            return;
        }
        if (!version.matches("^[0-9.]{1,12}$")) {
            call.reject("شماره نسخه درست نیست.", "bad_version");
            return;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                && !getContext().getPackageManager().canRequestPackageInstalls()) {
            call.reject("اجازه‌ی نصب از این اپ داده نشده است.", "permission_required");
            return;
        }
        if (busy) {
            call.reject("دانلود دیگری در جریان است.", "busy");
            return;
        }
        busy = true;
        new Thread(() -> {
            try {
                emitProgress(0, 0, 0);
                File apk = download(url);
                emitProgress(100, apk.length(), apk.length());
                startInstall(apk);
                JSObject r = new JSObject();
                r.put("started", true);
                r.put("version", version);
                call.resolve(r);
            } catch (Exception e) {
                call.reject("دانلود نشد: " + e.getMessage(), "download_failed");
            } finally {
                busy = false;
            }
        }).start();
    }

    private boolean isAllowedUrl(String raw) {
        try {
            URL u = new URL(raw);
            if (!"https".equalsIgnoreCase(u.getProtocol())) return false;
            String host = u.getHost().toLowerCase();
            for (String h : ALLOWED_HOSTS) {
                if (host.equals(h) || host.endsWith("." + h)) return true;
            }
            for (String h : ALLOWED_EXACT) {
                if (host.equals(h)) return true;
            }
            return false;
        } catch (Exception e) {
            return false;
        }
    }

    private HttpURLConnection openWithRedirects(String rawUrl) throws Exception {
        String current = rawUrl;
        for (int i = 0; i < 8; i++) {
            if (!isAllowedUrl(current)) throw new Exception("آدرس دانلود مجاز نیست");
            HttpURLConnection c = (HttpURLConnection) new URL(current).openConnection();
            c.setInstanceFollowRedirects(false);
            c.setConnectTimeout(20000);
            c.setReadTimeout(60000);
            c.setRequestProperty("User-Agent", "ClinicApp-Updater");
            int code = c.getResponseCode();
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                String loc = c.getHeaderField("Location");
                c.disconnect();
                if (loc == null || loc.isEmpty()) throw new Exception("ریدایرکت نامعتبر");
                current = new URL(new URL(current), loc).toString();
                continue;
            }
            if (code / 100 != 2) {
                c.disconnect();
                throw new Exception("HTTP " + code);
            }
            return c;
        }
        throw new Exception("تعداد ریدایرکت بیش از حد مجاز");
    }

    private File download(String url) throws Exception {
        File dir = new File(getContext().getCacheDir(), "updates");
        if (!dir.exists() && !dir.mkdirs()) throw new Exception("پوشه‌ی موقت ساخته نشد");
        File out = new File(dir, FILE_NAME);
        if (out.exists() && !out.delete()) throw new Exception("فایل قبلی پاک نشد");

        HttpURLConnection c = openWithRedirects(url);
        try {
            long total = c.getContentLengthLong();
            long got = 0;
            int lastSent = -1;
            long lastEmitMs = 0;
            try (InputStream in = c.getInputStream(); OutputStream os = new FileOutputStream(out)) {
                byte[] buf = new byte[65536];
                int n;
                while ((n = in.read(buf)) != -1) {
                    os.write(buf, 0, n);
                    got += n;
                    if (total > 0) {
                        int pct = (int) Math.min(100, (got * 100) / total);
                        if (pct != lastSent) {
                            lastSent = pct;
                            emitProgress(pct, got, total);
                        }
                    } else {
                        long now = System.currentTimeMillis();
                        if (now - lastEmitMs >= 300) {
                            lastEmitMs = now;
                            emitProgress(-1, got, 0);
                        }
                    }
                }
            }
        } finally {
            c.disconnect();
        }

        if (out.length() < MIN_APK_BYTES) throw new Exception("فایل ناقص است");
        try (InputStream chk = new FileInputStream(out)) {
            if (chk.read() != 'P' || chk.read() != 'K') throw new Exception("فایل APK معتبر نیست");
        }
        return out;
    }

    private void emitProgress(int pct, long received, long total) {
        if (getActivity() == null) return;
        JSObject ev = new JSObject();
        ev.put("percent", pct);
        ev.put("received", received);
        ev.put("total", total);
        getActivity().runOnUiThread(() -> notifyListeners("downloadProgress", ev));
    }

    private void startInstall(File apk) {
        Uri uri = FileProvider.getUriForFile(getContext(),
                getContext().getPackageName() + ".updatefileprovider", apk);
        Intent i = new Intent(Intent.ACTION_VIEW);
        i.setDataAndType(uri, "application/vnd.android.package-archive");
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
        getContext().startActivity(i);
    }
}
