package io.github.hilody.hilody;

import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Message;
import android.webkit.ConsoleMessage;
import android.webkit.GeolocationPermissions;
import android.webkit.JsPromptResult;
import android.webkit.JsResult;
import android.webkit.PermissionRequest;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebView;

/**
 * Passes every callback on to the package's client except the two of full screen. A WebView whose
 * client does not override those reports {@code document.fullscreenEnabled} false and refuses the
 * request, so no page can cover the app. Java, so that the signatures are exactly the platform's.
 * A callback the package starts to override has to be added here.
 */
final class NoFullscreenChromeClient extends WebChromeClient {
    private final WebChromeClient client;

    NoFullscreenChromeClient(WebChromeClient client) {
        this.client = client;
    }

    @Override
    public Bitmap getDefaultVideoPoster() {
        return client.getDefaultVideoPoster();
    }

    @Override
    public void onProgressChanged(WebView view, int progress) {
        client.onProgressChanged(view, progress);
    }

    @Override
    public void onReceivedTitle(WebView view, String title) {
        client.onReceivedTitle(view, title);
    }

    @Override
    public void onReceivedIcon(WebView view, Bitmap icon) {
        client.onReceivedIcon(view, icon);
    }

    @Override
    public void onReceivedTouchIconUrl(WebView view, String url, boolean precomposed) {
        client.onReceivedTouchIconUrl(view, url, precomposed);
    }

    @Override
    public boolean onJsAlert(WebView view, String url, String message, JsResult result) {
        return client.onJsAlert(view, url, message, result);
    }

    @Override
    public boolean onJsConfirm(WebView view, String url, String message, JsResult result) {
        return client.onJsConfirm(view, url, message, result);
    }

    @Override
    public boolean onJsPrompt(
            WebView view, String url, String message, String value, JsPromptResult result) {
        return client.onJsPrompt(view, url, message, value, result);
    }

    @Override
    public boolean onJsBeforeUnload(WebView view, String url, String message, JsResult result) {
        return client.onJsBeforeUnload(view, url, message, result);
    }

    @Override
    public boolean onCreateWindow(
            WebView view, boolean isDialog, boolean isUserGesture, Message resultMsg) {
        return client.onCreateWindow(view, isDialog, isUserGesture, resultMsg);
    }

    @Override
    public void onCloseWindow(WebView window) {
        client.onCloseWindow(window);
    }

    @Override
    public void onRequestFocus(WebView view) {
        client.onRequestFocus(view);
    }

    @Override
    public void onGeolocationPermissionsShowPrompt(
            String origin, GeolocationPermissions.Callback callback) {
        client.onGeolocationPermissionsShowPrompt(origin, callback);
    }

    @Override
    public void onGeolocationPermissionsHidePrompt() {
        client.onGeolocationPermissionsHidePrompt();
    }

    @Override
    public void onPermissionRequest(PermissionRequest request) {
        client.onPermissionRequest(request);
    }

    @Override
    public void onPermissionRequestCanceled(PermissionRequest request) {
        client.onPermissionRequestCanceled(request);
    }

    @Override
    public boolean onConsoleMessage(ConsoleMessage message) {
        return client.onConsoleMessage(message);
    }

    @Override
    public boolean onShowFileChooser(
            WebView view, ValueCallback<Uri[]> paths, FileChooserParams params) {
        return client.onShowFileChooser(view, paths, params);
    }
}
