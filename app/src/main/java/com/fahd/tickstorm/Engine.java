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
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.util.Iterator;
import java.util.concurrent.ConcurrentHashMap;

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
    static volatile String status = "Paper trading on live OANDA forex prices";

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

    static final class Bridge {
        private final Context app;
        Bridge(Context app) { this.app = app; }

        /** Engine (or any Lab bot) running: keep the background service up; stopped: let it go. */
        @JavascriptInterface public void bg(boolean on) {
            running = on;
            Intent i = new Intent(app, BotService.class);
            try {
                if (on) app.startForegroundService(i); else app.stopService(i);
            } catch (Exception ignored) {}
        }

        /** Download public market data natively (no browser CORS limits); answers via window.tsHttp(id, code, body). */
        @JavascriptInterface public void httpGet(String url, String id) {
            if (url == null || !(url.startsWith("https://api.kraken.com/") || url.startsWith("https://api.exchange.coinbase.com/"))) return;
            new Thread(() -> {
                int code = 0; String body = "";
                try {
                    HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
                    c.setRequestProperty("User-Agent", "TickStorm/3");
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


        static final ConcurrentHashMap<String, HttpURLConnection> streams = new ConcurrentHashMap<>();
        static boolean oanda(String url) {
            return url != null && (url.startsWith("https://api-fxpractice.oanda.com/") || url.startsWith("https://api-fxtrade.oanda.com/")
                || url.startsWith("https://stream-fxpractice.oanda.com/") || url.startsWith("https://stream-fxtrade.oanda.com/"));
        }
        static void js(String code) { WebView w = web; if (w != null) w.post(() -> w.evaluateJavascript(code, null)); }

        /** Authenticated OANDA request (the API key is sent only to OANDA's own servers); answers via window.tsHttp(id, code, body). */
        @JavascriptInterface public void httpReq(String method, String url, String headersJson, String body, String id) {
            if (!oanda(url)) { js("window.tsHttp&&window.tsHttp(" + JSONObject.quote(id) + ",0,'blocked')"); return; }
            new Thread(() -> {
                int code = 0; String res = "";
                try {
                    HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
                    c.setRequestMethod("GET".equals(method) || method == null ? "GET" : method);
                    c.setRequestProperty("User-Agent", "ForexStorm/1");
                    JSONObject h = new JSONObject(headersJson == null || headersJson.isEmpty() ? "{}" : headersJson);
                    for (Iterator<String> it = h.keys(); it.hasNext(); ) { String k = it.next(); c.setRequestProperty(k, h.getString(k)); }
                    c.setConnectTimeout(15000); c.setReadTimeout(30000);
                    if (body != null && !body.isEmpty() && !"GET".equals(method)) {
                        c.setDoOutput(true); c.setRequestProperty("Content-Type", "application/json");
                        OutputStream o = c.getOutputStream(); o.write(body.getBytes("UTF-8")); o.close();
                    }
                    code = c.getResponseCode();
                    InputStream in = code < 400 ? c.getInputStream() : c.getErrorStream();
                    ByteArrayOutputStream out = new ByteArrayOutputStream();
                    if (in != null) { byte[] buf = new byte[16384]; int n; while ((n = in.read(buf)) > 0) out.write(buf, 0, n); in.close(); }
                    res = out.toString("UTF-8");
                    c.disconnect();
                } catch (Exception e) { code = 0; res = String.valueOf(e.getMessage()); }
                js("window.tsHttp&&window.tsHttp(" + JSONObject.quote(id) + "," + code + "," + JSONObject.quote(res) + ")");
            }).start();
        }

        /** OANDA price stream: one JSON line per price or heartbeat, passed to window.tsStream(id, line); window.tsStreamEnd(id, code, msg) when it ends. */
        @JavascriptInterface public void streamStart(String url, String token, String id) {
            if (!oanda(url)) { js("window.tsStreamEnd&&window.tsStreamEnd(" + JSONObject.quote(id) + ",0,'blocked')"); return; }
            new Thread(() -> {
                int code = 0; String msg = "ended";
                HttpURLConnection c = null;
                try {
                    c = (HttpURLConnection) new URL(url).openConnection();
                    streams.put(id, c);
                    c.setRequestProperty("Authorization", "Bearer " + token);
                    c.setRequestProperty("Accept-Datetime-Format", "UNIX");
                    c.setRequestProperty("User-Agent", "ForexStorm/1");
                    c.setConnectTimeout(15000); c.setReadTimeout(20000); // OANDA sends a heartbeat every 5 s; 20 s of silence = dead
                    code = c.getResponseCode();
                    if (code == 200) {
                        BufferedReader r = new BufferedReader(new InputStreamReader(c.getInputStream(), "UTF-8"));
                        String line;
                        while (streams.containsKey(id) && (line = r.readLine()) != null) {
                            if (line.isEmpty()) continue;
                            js("window.tsStream&&window.tsStream(" + JSONObject.quote(id) + "," + JSONObject.quote(line) + ")");
                        }
                        r.close();
                    } else {
                        InputStream e = c.getErrorStream();
                        if (e != null) { ByteArrayOutputStream out = new ByteArrayOutputStream(); byte[] b = new byte[4096]; int n; while ((n = e.read(b)) > 0) out.write(b, 0, n); msg = out.toString("UTF-8"); }
                    }
                } catch (Exception e) { msg = String.valueOf(e.getMessage()); }
                finally { try { if (c != null) c.disconnect(); } catch (Exception ignored) {} }
                if (streams.remove(id) != null || code != 200)
                    js("window.tsStreamEnd&&window.tsStreamEnd(" + JSONObject.quote(id) + "," + code + "," + JSONObject.quote(msg) + ")");
            }).start();
        }

        @JavascriptInterface public void streamStop(String id) {
            HttpURLConnection c = streams.remove(id);
            if (c != null) new Thread(() -> { try { c.disconnect(); } catch (Exception ignored) {} }).start();
        }

        /** Small private store in the app's own storage (used to remember the OANDA key). */
        @JavascriptInterface public String prefGet(String k) {
            return app.getSharedPreferences("forexstorm", Context.MODE_PRIVATE).getString(k, "");
        }
        @JavascriptInterface public void prefSet(String k, String v) {
            app.getSharedPreferences("forexstorm", Context.MODE_PRIVATE).edit().putString(k, v == null ? "" : v).apply();
        }

        @JavascriptInterface public void status(String text) {
            status = text;
            BotService.refresh(app);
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
