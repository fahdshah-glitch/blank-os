package com.fahd.tickstorm;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowManager;
import android.graphics.Color;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

public class MainActivity extends Activity {
    private WebView web;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        web = new WebView(this);
        WebSettings ws = web.getSettings();
        ws.setJavaScriptEnabled(true);
        ws.setDomStorageEnabled(true);
        web.setWebViewClient(new WebViewClient());
        // keep the engine's renderer at full priority even when the app is in the background
        web.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false);
        web.addJavascriptInterface(new Bridge(), "Android");
        setContentView(web);
        web.loadUrl("file:///android_asset/index.html");
    }

    // Deliberately do NOT pause the WebView or its timers in onPause: the bot must keep ticking.

    @Override public void onBackPressed() {
        // close a pop-up or return to Home first; only then send the app to the background (engine keeps running)
        web.evaluateJavascript("(window.tsCloseSheet&&window.tsCloseSheet())||0", r -> { if (!"1".equals(r)) moveTaskToBack(true); });
    }

    @Override protected void onDestroy() { stopService(new Intent(this, BotService.class)); web.destroy(); super.onDestroy(); }

    class Bridge {
        @JavascriptInterface public void bars(String hex, boolean lightBg) {
            runOnUiThread(() -> {
                try {
                    int c = Color.parseColor(hex);
                    getWindow().setStatusBarColor(c);
                    getWindow().setNavigationBarColor(c);
                    View d = getWindow().getDecorView();
                    int f = d.getSystemUiVisibility();
                    int light = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                    d.setSystemUiVisibility(lightBg ? (f | light) : (f & ~light));
                } catch (Exception ignored) {}
            });
        }
        @JavascriptInterface public void bg(boolean on) {
            runOnUiThread(() -> {
                Intent i = new Intent(MainActivity.this, BotService.class);
                if (on) { startForegroundService(i); getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON); }
                else { stopService(i); getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON); }
            });
        }
    }
}
