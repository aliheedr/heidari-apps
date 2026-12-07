package __PKG__;

import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import androidx.core.content.FileProvider;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/*
 * دانلود و نصب نسخه‌ی جدید داخل خود اپ (فقط اندروید، بیرون از فروشگاه).
 * صفحه از وب فراخوانی می‌کند: Capacitor.nativePromise('UpdateInstaller', 'downloadAndInstall', {url, version})
 * فقط آدرس https روی دامنه‌های مجاز پذیرفته می‌شود و فایل قبل از نصب بررسی می‌شود.
 */
@CapacitorPlugin(name = "UpdateInstaller")
public class UpdateInstallerPlugin extends Plugin {

    private static final String[] ALLOWED_HOSTS = {"drmohsenheidari.ir", "github.com"};
    private static final String FILE_NAME = "heidari-update.apk";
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

    /* google-services.json فقط وقتی هست که Firebase ساخته شده؛ آن وقت منبع string به نام google_app_id تولید می‌شود */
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
                File apk = download(url);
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
            return false;
        } catch (Exception e) {
            return false;
        }
    }

    private File download(String url) throws Exception {
        File dir = new File(getContext().getCacheDir(), "updates");
        if (!dir.exists() && !dir.mkdirs()) throw new Exception("پوشه‌ی موقت ساخته نشد");
        File out = new File(dir, FILE_NAME);
        if (out.exists() && !out.delete()) throw new Exception("فایل قبلی پاک نشد");

        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setInstanceFollowRedirects(true);
        c.setConnectTimeout(20000);
        c.setReadTimeout(60000);
        c.setRequestProperty("User-Agent", "HeidariApp-Updater");
        try {
            int code = c.getResponseCode();
            if (code / 100 != 2) throw new Exception("HTTP " + code);
            long total = c.getContentLengthLong();
            long got = 0;
            int lastSent = -1;
            try (InputStream in = c.getInputStream(); OutputStream os = new FileOutputStream(out)) {
                byte[] buf = new byte[65536];
                int n;
                while ((n = in.read(buf)) != -1) {
                    os.write(buf, 0, n);
                    got += n;
                    if (total > 0) {
                        int pct = (int) (got * 100 / total);
                        if (pct != lastSent && pct % 2 == 0) {
                            lastSent = pct;
                            emitProgress(pct);
                        }
                    }
                }
            }
        } finally {
            c.disconnect();
        }

        if (out.length() < MIN_APK_BYTES) throw new Exception("فایل ناقص است");
        try (InputStream chk = new FileInputStream(out)) {
            // هر APK یک فایل zip است و با «PK» شروع می‌شود
            if (chk.read() != 'P' || chk.read() != 'K') throw new Exception("فایل APK معتبر نیست");
        }
        return out;
    }

    private void emitProgress(int pct) {
        if (getActivity() == null) return;
        JSObject ev = new JSObject();
        ev.put("percent", pct);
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
