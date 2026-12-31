package com.usehomeganizr.app

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PersistableBundle
import android.view.WindowManager.LayoutParams.FLAG_SECURE
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The other side of `lib/design/base/secret_on_screen.dart`. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "homeganizr/secret").setMethodCallHandler { call, answer ->
            when (call.method) {
                "shows" -> showsSecret(call.arguments as Boolean)
                "copy" -> copySecret(call.arguments as String)
                "open" -> return@setMethodCallHandler answer.success(openAuthenticator(call.arguments as String))
            }
            answer.success(null)
        }
    }

    /** Before Android 13, only a flag that also stops a screenshot keeps the picture out of the list of recent apps. */
    private fun showsSecret(shows: Boolean) = when {
        Build.VERSION.SDK_INT >= 33 -> setRecentsScreenshotEnabled(!shows)
        shows -> window.addFlags(FLAG_SECURE)
        else -> window.clearFlags(FLAG_SECURE)
    }

    /** False when no app takes such an address. The system asks which one when there are several. */
    private fun openAuthenticator(address: String): Boolean {
        val uri = Uri.parse(address)
        if (uri.scheme != "otpauth") return false
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    private fun copySecret(text: String) {
        val clip = ClipData.newPlainText(null, text)
        // The name has a constant only since Android 13.
        clip.description.extras = PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }
}
