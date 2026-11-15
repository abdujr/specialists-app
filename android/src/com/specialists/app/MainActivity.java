package com.specialists.app;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/** Thin native shell: loads the hosted app (always the latest build) and falls back to the copy bundled in the APK. */
public class MainActivity extends Activity {
    static final String HOSTED = "https://abdujr.github.io/specialists-app/";
    static final String BUNDLED = "file:///android_asset/index.html";
    WebView web;
    ValueCallback<Uri[]> fileCb;
    boolean usingBundled = false;

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        web = new WebView(this);
        setContentView(web);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(true);
        s.setMediaPlaybackRequiresUserGesture(true);
        s.setUserAgentString(s.getUserAgentString() + " SpecialistsApp/1.0");
        web.setWebViewClient(new AppClient(this));
        web.setWebChromeClient(new AppChrome(this));
        if (b != null) web.restoreState(b); else web.loadUrl(HOSTED);
    }

    void fallback() {
        if (usingBundled) return;
        usingBundled = true;
        web.loadUrl(BUNDLED);
    }

    @Override protected void onActivityResult(int req, int res, Intent data) {
        if (req != 7 || fileCb == null) return;
        Uri[] out = null;
        if (res == RESULT_OK && data != null) {
            if (data.getClipData() != null) {
                int n = data.getClipData().getItemCount();
                out = new Uri[n];
                for (int i = 0; i < n; i++) out[i] = data.getClipData().getItemAt(i).getUri();
            } else if (data.getData() != null) out = new Uri[]{data.getData()};
        }
        fileCb.onReceiveValue(out);
        fileCb = null;
    }

    @Override protected void onSaveInstanceState(Bundle out) { super.onSaveInstanceState(out); web.saveState(out); }

    @Override public void onBackPressed() { web.evaluateJavascript("(window.appBack&&window.appBack())?1:0", new BackCb(this)); }
}

@SuppressWarnings("rawtypes")
class BackCb implements ValueCallback {
    final MainActivity a; BackCb(MainActivity a) { this.a = a; }
    @Override public void onReceiveValue(Object v) { if (!"1".equals(String.valueOf(v))) a.finish(); }
}

class AppClient extends WebViewClient {
    final MainActivity a; AppClient(MainActivity a) { this.a = a; }
    @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
        String u = r.getUrl().toString();
        if (u.startsWith(MainActivity.HOSTED) || u.startsWith("file:///android_asset/")) return false;
        try { a.startActivity(new Intent(Intent.ACTION_VIEW, r.getUrl())); } catch (Exception e) { }
        return true;
    }
    @Override public void onReceivedError(WebView v, WebResourceRequest r, WebResourceError e) { if (r.isForMainFrame()) a.fallback(); }
    @Override public void onReceivedHttpError(WebView v, WebResourceRequest r, WebResourceResponse resp) { if (r.isForMainFrame() && resp.getStatusCode() >= 400) a.fallback(); }
}

class AppChrome extends WebChromeClient {
    final MainActivity a; AppChrome(MainActivity a) { this.a = a; }
    @Override public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, WebChromeClient.FileChooserParams p) {
        if (a.fileCb != null) a.fileCb.onReceiveValue(null);
        a.fileCb = cb;
        Intent i = new Intent(Intent.ACTION_GET_CONTENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("image/*");
        i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, p.getMode() == WebChromeClient.FileChooserParams.MODE_OPEN_MULTIPLE);
        try { a.startActivityForResult(Intent.createChooser(i, "Choose photo"), 7); }
        catch (Exception e) { a.fileCb = null; return false; }
        return true;
    }
}
