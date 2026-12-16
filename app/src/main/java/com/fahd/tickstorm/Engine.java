package com.fahd.tickstorm;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.MutableContextWrapper;
import android.graphics.Color;
import android.net.Uri;
import android.os.PowerManager;
import android.provider.Settings;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/**
 * Owns the single WebView that runs the trading engine. It lives in the app process, not in the
 * Activity, so closing or swiping away the app does not stop the engine; the Activity just
 * attaches to it while it is open. The foreground BotService keeps the process alive.
 */
public final class Engine {
    static WebView web;
    static MutableContextWrapper ctx;
    static Activity activity;
    static volatile boolean running;
    static volatile String status = "Paper trading on live Polymarket data";

    static WebView get(Context c) {
        if (web == null) {
            Context app = c.getApplicationContext();
            ctx = new MutableContextWrapper(app);
            web = new WebView(ctx);
            WebSettings ws = web.getSettings();
            ws.setJavaScriptEnabled(true);
            ws.setDomStorageEnabled(true);
            web.setWebViewClient(new WebViewClient());
            web.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false);
            web.addJavascriptInterface(new Bridge(app), "Android");
            web.loadUrl("file:///android_asset/index.html");
        }
        return web;
    }

    static WebView attach(Activity a) {
        get(a);
        activity = a;
        ctx.setBaseContext(a); // dropdowns and dialogs need an Activity context
        ViewGroup p = (ViewGroup) web.getParent();
        if (p != null) p.removeView(web);
        return web;
    }

    static void detach(Activity a) {
        if (web == null || activity != a) return;
        ViewGroup p = (ViewGroup) web.getParent();
        if (p != null) p.removeView(web);
        ctx.setBaseContext(a.getApplicationContext());
        activity = null;
        if (!running) { // nothing to keep alive
            web.destroy();
            web = null;
        }
    }

    // While running in the background Android slows a hidden page's timers down to about once a minute.
    // A native once-a-second heartbeat keeps the page's own clock ticking on time.
    static final android.os.Handler main = new android.os.Handler(android.os.Looper.getMainLooper());
    static boolean beating;
    static final Runnable beat = new Runnable() { public void run() {
        if (!beating) return;
        WebView w = web;
        if (w != null) { w.onResume(); w.resumeTimers(); w.evaluateJavascript("window.tsTick&&window.tsTick()", null); }
        main.postDelayed(this, 1000);
    }};
    static void heartbeat(boolean on) {
        main.post(() -> { if (on && !beating) { beating = true; main.post(beat); } else if (!on) { beating = false; main.removeCallbacks(beat); } });
    }

    static final class Bridge {
        private final Context app;
        Bridge(Context app) { this.app = app; }

        /** Engine (or any Lab bot) running: keep the background service up; stopped: let it go. */
        @JavascriptInterface public void bg(boolean on) {
            running = on;
            heartbeat(on);
            Intent i = new Intent(app, BotService.class);
            try {
                if (on) app.startForegroundService(i); else app.stopService(i);
            } catch (Exception ignored) {}
        }

        /** Download public market data natively (no browser CORS limits); answers via window.tsHttp(id, code, body). */
        @JavascriptInterface public void httpGet(String url, String id) {
            if (url == null || !(url.startsWith("https://api.elections.kalshi.com/") || url.startsWith("https://external-api.kalshi.com/")
                || url.startsWith("https://query1.finance.yahoo.com/") || url.startsWith("https://query2.finance.yahoo.com/"))) return;
            new Thread(() -> {
                int code = 0; String body = "";
                try {
                    HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
                    c.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android) ForecastStorm/1");
                    c.setRequestProperty("Accept", "application/json");
                    c.setConnectTimeout(15000); c.setReadTimeout(20000);
                    code = c.getResponseCode();
                    InputStream in = code < 400 ? c.getInputStream() : c.getErrorStream();
                    ByteArrayOutputStream out = new ByteArrayOutputStream();
                    if (in != null) { byte[] buf = new byte[16384]; int n; while ((n = in.read(buf)) > 0) out.write(buf, 0, n); in.close(); }
                    body = out.toString("UTF-8");
                    c.disconnect();
                } catch (Exception e) { code = 0; body = String.valueOf(e.getMessage()); }
                final String js = "window.tsHttp&&window.tsHttp(" + JSONObject.quote(id) + "," + code + "," + JSONObject.quote(body) + ")";
                WebView w = web;
                if (w != null) w.post(() -> w.evaluateJavascript(js, null));
            }).start();
        }

        @JavascriptInterface public void status(String text) {
            status = text;
            BotService.refresh(app);
        }

        /** True while the phone is plugged in (charger, USB or wireless). */
        @JavascriptInterface public boolean charging() {
            try {
                Intent b = app.registerReceiver(null, new android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED));
                return b != null && b.getIntExtra(android.os.BatteryManager.EXTRA_PLUGGED, 0) != 0;
            } catch (Exception e) { return false; }
        }

        @JavascriptInterface public boolean batteryOk() {
            PowerManager pm = (PowerManager) app.getSystemService(Context.POWER_SERVICE);
            return pm != null && pm.isIgnoringBatteryOptimizations(app.getPackageName());
        }

        @JavascriptInterface public void askBattery() {
            Activity a = activity;
            if (a == null) return;
            a.runOnUiThread(() -> {
                try {
                    Intent i = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + a.getPackageName()));
                    a.startActivity(i);
                } catch (Exception e) {
                    try { a.startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)); } catch (Exception ignored) {}
                }
            });
        }

        @JavascriptInterface public void bars(String hex, boolean lightBg) {
            Activity a = activity;
            if (a == null) return;
            a.runOnUiThread(() -> {
                try {
                    int c = Color.parseColor(hex);
                    a.getWindow().setStatusBarColor(c);
                    a.getWindow().setNavigationBarColor(c);
                    View d = a.getWindow().getDecorView();
                    int f = d.getSystemUiVisibility();
                    int light = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                    d.setSystemUiVisibility(lightBg ? (f | light) : (f & ~light));
                } catch (Exception ignored) {}
            });
        }
    }
}
