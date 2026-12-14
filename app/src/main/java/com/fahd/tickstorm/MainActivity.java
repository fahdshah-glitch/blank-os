package com.fahd.tickstorm;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.webkit.WebView;

public class MainActivity extends Activity {
    private WebView web;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        web = Engine.attach(this);
        setContentView(web);
        // refresh the page's view of the theme and background state now that it is visible again
        web.evaluateJavascript("window.tsVisible&&window.tsVisible()", null);
    }

    // The WebView is never paused here: the engine must keep ticking with the app in the background.

    @Override public void onBackPressed() {
        // close a pop-up or return to Home first; only then send the app to the background (engine keeps running)
        web.evaluateJavascript("(window.tsCloseSheet&&window.tsCloseSheet())||0", r -> { if (!"1".equals(r)) moveTaskToBack(true); });
    }

    @Override protected void onDestroy() {
        Engine.detach(this); // keeps the engine alive if it is running
        super.onDestroy();
    }
}
