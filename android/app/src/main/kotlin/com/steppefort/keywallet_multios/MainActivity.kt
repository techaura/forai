package com.steppefort.keywallet_multios

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.content.Intent
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ClipDescription
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.PersistableBundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    companion object {
        private const val CLIPBOARD_CHANNEL =
            "com.steppefort.keywallet_multios/clipboard"
    }

    private var ownedClipboardFingerprint: ByteArray? = null
    private var clipboardAppWasPaused = false
    private var keyboard: BluetoothKeyboard? = null
    private var permissionResult: MethodChannel.Result? = null
    private var pairingPermission = false
    private var discoverResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.steppefort.walletwally/keyboard",
        ).setMethodCallHandler { call, result ->
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
                result.error("unsupported", null, null)
            } else if (call.method == "close") {
                keyboard?.close()
                permissionResult?.error("stopped", null, null)
                permissionResult = null
                discoverResult?.error("stopped", null, null)
                discoverResult = null
                result.success(null)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                (checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED ||
                    (call.method == "prepare" && checkSelfPermission(Manifest.permission.BLUETOOTH_ADVERTISE) !=
                        PackageManager.PERMISSION_GRANTED))
            ) {
                if ((call.method == "devices" || call.method == "prepare") && permissionResult == null) {
                    permissionResult = result
                    pairingPermission = call.method == "prepare"
                    val permissions = if (pairingPermission) {
                        arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE)
                    } else arrayOf(Manifest.permission.BLUETOOTH_CONNECT)
                    requestPermissions(permissions, 5142)
                } else {
                    result.error("permission", null, null)
                }
            } else if (call.method == "discover") {
                if (discoverResult != null || keyboard?.pairing != true) {
                    result.error("registration", null, null)
                    return@setMethodCallHandler
                }
                try {
                    if (call.argument<Boolean>("rename") == true && keyboard?.rename() != true) {
                        result.error("renameFailed", null, null)
                        return@setMethodCallHandler
                    }
                    discoverResult = result
                    val intent = Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                        .putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 120)
                    startActivityForResult(intent, 5143)
                } catch (_: RuntimeException) {
                    discoverResult = null
                    result.error("visibility", null, null)
                }
            } else {
                val service = keyboard ?: BluetoothKeyboard(this).also { keyboard = it }
                service.handle(call, result)
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CLIPBOARD_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSensitiveText" -> {
                    val text = call.argument<String>("text")
                    val trackForClear =
                        call.argument<Boolean>("trackForClear") ?: false

                    if (text == null) {
                        result.error(
                            "invalid_argument",
                            "Missing clipboard text",
                            null,
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val clipboard =
                            getSystemService(Context.CLIPBOARD_SERVICE)
                                as ClipboardManager
                        val clip = ClipData.newPlainText("WalletWally", text)

                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            val extras = PersistableBundle()

                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                extras.putBoolean(
                                    ClipDescription.EXTRA_IS_SENSITIVE,
                                    true,
                                )
                            } else {
                                extras.putBoolean(
                                    "android.content.extra.IS_SENSITIVE",
                                    true,
                                )
                            }

                            clip.description.extras = extras
                        }

                        clipboard.setPrimaryClip(clip)

                        ownedClipboardFingerprint =
                            if (trackForClear) sha256(text) else null
                        clipboardAppWasPaused = false

                        result.success(null)
                    } catch (error: Exception) {
                        ownedClipboardFingerprint = null
                        clipboardAppWasPaused = false
                        result.error(
                            "clipboard_write_failed",
                            error.message,
                            null,
                        )
                    }
                }

                "disableOwnedClear" -> {
                    ownedClipboardFingerprint = null
                    clipboardAppWasPaused = false
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 5142 || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val result = permissionResult ?: return
        permissionResult = null
        if (grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }) {
            val service = keyboard ?: BluetoothKeyboard(this).also { keyboard = it }
            if (pairingPermission) service.prepare(result) else service.devices(result)
        } else {
            result.error("permission", null, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 5143) return
        val result = discoverResult ?: return
        discoverResult = null
        if (resultCode > 0) result.success(resultCode) else result.error("visibility", null, null)
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) keyboard?.close()
        permissionResult?.error("stopped", null, null)
        permissionResult = null
        discoverResult?.error("stopped", null, null)
        discoverResult = null
        super.onDestroy()
    }

    override fun onPause() {
        // Android's discoverability and pairing prompts pause the Activity.
        // Keep only an unselected HID listener. Never continue typing here.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && keyboard?.pairing != true) {
            keyboard?.close()
        }
        if (ownedClipboardFingerprint != null) {
            clipboardAppWasPaused = true
        }
        super.onPause()
    }

    override fun onStop() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) keyboard?.close()
        super.onStop()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)

        if (!hasFocus && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) keyboard?.stopTyping()
        if (!hasFocus || !clipboardAppWasPaused) {
            return
        }

        val expected = ownedClipboardFingerprint ?: return
        clipboardAppWasPaused = false

        // Run after the focus callback has completed. At this point Android
        // should grant this foreground Activity clipboard read access.
        window.decorView.post {
            clearOwnedClipboardIfStillPresent(expected)
        }
    }

    private fun clearOwnedClipboardIfStillPresent(expected: ByteArray) {
        val currentExpected = ownedClipboardFingerprint ?: return

        if (!MessageDigest.isEqual(currentExpected, expected)) {
            return
        }

        try {
            val clipboard =
                getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val clip = clipboard.primaryClip
            val currentText =
                if (clip != null && clip.itemCount > 0) {
                    clip.getItemAt(0).text?.toString()
                } else {
                    null
                }

            if (currentText == null ||
                !MessageDigest.isEqual(sha256(currentText), expected)
            ) {
                // Another app changed or cleared the clipboard.
                ownedClipboardFingerprint = null
                return
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                clipboard.clearPrimaryClip()
            } else {
                clipboard.setPrimaryClip(
                    ClipData.newPlainText("WalletWally", ""),
                )
            }

            ownedClipboardFingerprint = null
        } catch (_: SecurityException) {
            // Keep ownership so a later pause/focus cycle can retry.
        } catch (_: RuntimeException) {
            // Vendor clipboard implementations can throw runtime errors.
            // Keep ownership for a later retry rather than touching unknown data.
        }
    }

    private fun sha256(value: String): ByteArray {
        return MessageDigest
            .getInstance("SHA-256")
            .digest(value.toByteArray(Charsets.UTF_8))
    }
}
