package app.cinematex

import android.app.AlertDialog
import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.text.InputType
import android.view.KeyEvent
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "dev.cinematex.app/tv_input"
        private const val MEDIA3_VIEW_TYPE = "dev.cinematex.app/media3_player"
    }

    private val ftpProxy = FtpHttpProxyServer()
    private val keepScreenOnViewIds = mutableSetOf<Int>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            MEDIA3_VIEW_TYPE,
            Media3PlayerViewFactory(
                flutterEngine.dartExecutor.binaryMessenger,
                ftpProxy,
                ::setKeepScreenOn,
            ),
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAndroidTv" -> result.success(isTelevision())
                    "showTextInputDialog" -> {
                        val title = call.argument<String>("title") ?: ""
                        val initialText = call.argument<String>("initialText") ?: ""
                        val hint = call.argument<String>("hint")
                        val obscureText = call.argument<Boolean>("obscureText") ?: false
                        val inputKind = call.argument<String>("inputType") ?: "text"
                        showNativeTextDialog(
                            title = title,
                            initialText = initialText,
                            hint = hint,
                            obscureText = obscureText,
                            inputKind = inputKind,
                            result = result,
                        )
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isTelevision(): Boolean {
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        val isTvMode = uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
        val hasLeanback = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        return isTvMode || hasLeanback
    }

    private fun showNativeTextDialog(
        title: String,
        initialText: String,
        hint: String?,
        obscureText: Boolean,
        inputKind: String,
        result: MethodChannel.Result,
    ) {
        var replied = false
        fun replyOnce(value: String?) {
            if (replied) return
            replied = true
            result.success(value)
        }

        val editText = EditText(this).apply {
            setText(initialText)
            setSelection(initialText.length)
            if (!hint.isNullOrEmpty()) {
                this.hint = hint
            }
            isSingleLine = true
            imeOptions = EditorInfo.IME_ACTION_DONE
            inputType = when {
                obscureText || inputKind == "password" ->
                    InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
                inputKind == "email" ->
                    InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS
                inputKind == "number" ->
                    InputType.TYPE_CLASS_NUMBER
                else ->
                    InputType.TYPE_CLASS_TEXT
            }
        }

        val paddingPx = (20 * resources.displayMetrics.density).toInt()
        val container = FrameLayout(this).apply {
            setPadding(paddingPx, paddingPx / 2, paddingPx, 0)
            addView(editText)
        }

        val dialog = AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
            .setTitle(title)
            .setView(container)
            .setPositiveButton(android.R.string.ok) { _, _ ->
                replyOnce(editText.text.toString())
            }
            .setNegativeButton(android.R.string.cancel) { _, _ ->
                replyOnce(null)
            }
            .setOnCancelListener {
                replyOnce(null)
            }
            .create()

        editText.setOnEditorActionListener { _, actionId, event ->
            val isDone = actionId == EditorInfo.IME_ACTION_DONE ||
                actionId == EditorInfo.IME_ACTION_GO ||
                actionId == EditorInfo.IME_ACTION_NEXT ||
                (event?.keyCode == KeyEvent.KEYCODE_ENTER && event.action == KeyEvent.ACTION_DOWN)
            if (isDone) {
                replyOnce(editText.text.toString())
                dialog.dismiss()
                true
            } else {
                false
            }
        }

        dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE)
        dialog.show()
        editText.requestFocus()
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
        imm?.showSoftInput(editText, InputMethodManager.SHOW_IMPLICIT)
    }

    private fun setKeepScreenOn(viewId: Int, enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                keepScreenOnViewIds.add(viewId)
            } else {
                keepScreenOnViewIds.remove(viewId)
            }
            if (keepScreenOnViewIds.isNotEmpty()) {
                window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    override fun onDestroy() {
        keepScreenOnViewIds.clear()
        window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        ftpProxy.stop()
        super.onDestroy()
    }
}
