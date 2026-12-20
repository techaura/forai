package com.steppefort.keywallet_multios

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel.Result

// MainActivity owns the runtime permission. All callbacks run on its main thread.
@TargetApi(28)
@SuppressLint("MissingPermission")
internal class BluetoothKeyboard(private val activity: Activity) {
    private val handler = Handler(Looper.getMainLooper())
    private val adapter get() = activity.getSystemService(BluetoothManager::class.java)?.adapter
    private var session: Session? = null
    val pairing: Boolean get() = session?.let { it.registered && it.host == null } == true

    fun rename(): Boolean = pairing && adapter?.let {
        it.name == SERVICE_NAME || it.setName(SERVICE_NAME)
    } == true

    // Publish the HID SDP record before Windows enumerates the phone's services.
    // A peer may initiate a link, but it does not become an input target here.
    fun prepare(result: Result) {
        try {
            val radio = adapter ?: return result.error("unsupported", null, null)
            if (!radio.isEnabled) return result.error("disabled", null, null)
            if (pairing) return result.success(radio.name ?: "")
            if (session != null) return result.error("stopped", null, null)
            val current = Session(radio, null, result)
            session = current
            current.start()
        } catch (_: SecurityException) {
            if (session?.pending === result) close("permission") else result.error("permission", null, null)
        }
    }

    fun devices(result: Result) {
        try {
            val radio = adapter ?: return result.error("unsupported", null, null)
            if (!radio.isEnabled) return result.error("disabled", null, null)
            val active = session
            if (active?.host != null && !active.connected()) close()
            result.success(radio.bondedDevices.map { device ->
                mapOf(
                    "id" to device.address,
                    "name" to (device.name ?: ""),
                    "connected" to (session?.host == device && session?.connected() == true),
                )
            })
        } catch (_: SecurityException) {
            close()
            result.error("permission", null, null)
        }
    }

    fun handle(call: MethodCall, result: Result) {
        if (call.method == "devices") return devices(result)
        if (call.method == "prepare") return prepare(result)
        if (!activity.hasWindowFocus()) return result.error("stopped", null, null)
        val address = call.argument<String>("id")
        when (call.method) {
            "connect" -> {
                val listener = session
                if (listener != null && !pairing) return result.error("stopped", null, null)
                try {
                    val radio = adapter ?: return result.error("unsupported", null, null)
                    if (!radio.isEnabled) return result.error("disabled", null, null)
                    val host = radio.bondedDevices.firstOrNull { it.address == address }
                        ?: return result.error("stopped", null, null)
                    if (listener != null) {
                        listener.select(host, result)
                        return
                    }
                    val current = Session(radio, host, result)
                    session = current
                    current.start()
                } catch (_: SecurityException) {
                    if (session?.pending === result) close("permission") else result.error("permission", null, null)
                }
            }
            "send" -> {
                val current = session
                val keys = call.argument<ByteArray>("keys")
                if (address == null || current?.host?.address != address || keys == null) {
                    keys?.fill(0)
                    return result.error("stopped", null, null)
                }
                current.send(keys, call.argument<Boolean>("windowsCodes") == true, result)
            }
            else -> result.notImplemented()
        }
    }

    fun stopTyping() {
        if (session?.typing == true) close()
    }

    fun close(reason: String = "stopped") {
        val current = session ?: return
        session = null
        current.release(reason)
    }

    private inner class Session(
        val radio: BluetoothAdapter,
        var host: BluetoothDevice?,
        var pending: Result?,
    ) : BluetoothHidDevice.Callback(), BluetoothProfile.ServiceListener {
        private var hid: BluetoothHidDevice? = null
        private var registering = false
        var registered = false
            private set
        private var ready = false
        private var leds: Byte = 0
        private var ledHost: BluetoothDevice? = null
        private var windowsCodes = false
        private var keys: ByteArray? = null
        private var offset = 0
        private var pressed = false
        val typing get() = keys != null
        private val timeout = Runnable {
            if (session === this) close(if (registered) "timeout" else "registration")
        }
        private val step = Runnable { if (session === this) nextReport() }

        fun start() {
            handler.postDelayed(timeout, 15000)
            if (!radio.getProfileProxy(activity, this, BluetoothProfile.HID_DEVICE)) {
                close("unsupported")
            }
        }

        override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
            if (session !== this) {
                radio.closeProfileProxy(profile, proxy)
                return
            }
            val device = proxy as BluetoothHidDevice
            hid = device
            val sdp = BluetoothHidDeviceAppSdpSettings(
                SERVICE_NAME, "WalletWally", "Steppefort",
                BluetoothHidDevice.SUBCLASS1_KEYBOARD, DESCRIPTOR,
            )
            registering = runCatching {
                device.registerApp(sdp, null, null, activity.mainExecutor, this)
            }.getOrDefault(false)
            if (!registering) close("registration")
        }

        override fun onServiceDisconnected(profile: Int) {
            if (session === this) close()
        }

        override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, registered: Boolean) {
            if (session !== this) return
            if (!registered) return close("registration")
            if (this.registered) return
            this.registered = true
            handler.removeCallbacks(timeout)
            val target = host
            if (target == null) {
                pending?.success(runCatching { radio.name }.getOrNull() ?: "")
                pending = null
            } else {
                connectTo(target)
            }
        }

        fun select(target: BluetoothDevice, result: Result) {
            host = target
            pending = result
            connectTo(target)
        }

        private fun connectTo(target: BluetoothDevice) {
            val device = hid ?: return close("registration")
            handler.postDelayed(timeout, 15000)
            val ok = runCatching {
                if (device.connectedDevices.any { it != target }) return close("otherHost")
                when (device.getConnectionState(target)) {
                    BluetoothProfile.STATE_CONNECTED -> {
                        markReady()
                        true
                    }
                    BluetoothProfile.STATE_CONNECTING -> true
                    else -> device.connect(target)
                }
            }.getOrDefault(false)
            if (!ok) close("refused")
        }

        override fun onConnectionStateChanged(device: BluetoothDevice, state: Int) {
            if (session !== this || host == null || !registered) return
            if (device != host) {
                if (state == BluetoothProfile.STATE_CONNECTED) close("otherHost")
                return
            }
            when (state) {
                BluetoothProfile.STATE_CONNECTED -> markReady()
                BluetoothProfile.STATE_DISCONNECTED -> close(if (ready) "stopped" else "failed")
                BluetoothProfile.STATE_DISCONNECTING -> if (ready) close()
            }
        }

        private fun markReady() {
            if (ready) return
            handler.removeCallbacks(timeout)
            ready = true
            pending?.success(null)
            pending = null
        }

        override fun onVirtualCableUnplug(device: BluetoothDevice) {
            if (session === this && device == host) close()
        }

        // Standard eight-byte keyboard input and one-byte LED output, no report IDs.
        override fun onGetReport(device: BluetoothDevice, type: Byte, id: Byte, bufferSize: Int) {
            if (session !== this || (host != null && device != host)) return
            val data = when (type) {
                BluetoothHidDevice.REPORT_TYPE_INPUT -> ByteArray(8)
                BluetoothHidDevice.REPORT_TYPE_OUTPUT -> byteArrayOf(leds)
                else -> null
            }
            runCatching {
                if (id.toInt() == 0 && data != null && (bufferSize == 0 || bufferSize >= data.size)) {
                    hid?.replyReport(device, type, id, data)
                } else {
                    hid?.reportError(device, BluetoothHidDevice.ERROR_RSP_INVALID_PARAM)
                }
            }
        }

        override fun onSetReport(device: BluetoothDevice, type: Byte, id: Byte, data: ByteArray) {
            if (session !== this || (host != null && device != host)) return
            val valid = type == BluetoothHidDevice.REPORT_TYPE_OUTPUT && id.toInt() == 0 && data.size == 1
            runCatching {
                hid?.reportError(device, if (valid) BluetoothHidDevice.ERROR_RSP_SUCCESS
                    else BluetoothHidDevice.ERROR_RSP_INVALID_PARAM)
            }
            if (valid) onInterruptData(device, id, data)
        }

        override fun onInterruptData(device: BluetoothDevice, id: Byte, data: ByteArray) {
            if (session !== this || (host != null && device != host) || id.toInt() != 0 || data.size != 1) return
            leds = data[0]
            ledHost = device
            if (typing) lockError(windowsCodes)?.let { close(it) }
        }

        private fun lockError(windows: Boolean): String? = when {
            ledHost != host -> null
            windows && (leds.toInt() and 1) == 0 -> "numLock"
            !windows && (leds.toInt() and 2) != 0 -> "caps"
            else -> null
        }

        fun connected() = ready && runCatching {
            val target = host ?: return@runCatching false
            hid?.getConnectionState(target) == BluetoothProfile.STATE_CONNECTED &&
                target.bondState == BluetoothDevice.BOND_BONDED
        }.getOrDefault(false)

        private fun printableCodes(data: ByteArray): Boolean {
            if (data.size !in 4..1024 || data.size % 4 != 0) return false
            for (i in data.indices step 4) {
                var code = 0
                for (j in i..i+3) {
                    val usage = data[j].toInt()
                    if (usage !in 0x59..0x62) return false
                    code = code * 10 + (usage - 0x58) % 10
                }
                if (code !in 32..126) return false
            }
            return true
        }

        fun send(data: ByteArray, windows: Boolean, result: Result) {
            // Only printable ASCII, either Shift + US key or a four-digit keypad code.
            val valid = if (windows) printableCodes(data) else data.size in 2..512 && data.size % 2 == 0 &&
                (data.indices step 2).all { i ->
                    val code = data[i + 1].toInt()
                    (data[i].toInt() == 0 || data[i].toInt() == 2) &&
                        (code in 4..39 || code in 44..49 || code in 51..56)
                }
            val problem = when {
                !valid -> "invalid"
                typing || !connected() -> "stopped"
                else -> lockError(windows)
            }
            if (problem != null) {
                data.fill(0)
                return result.error(problem, null, null)
            }
            keys = data
            windowsCodes = windows
            pending = result
            offset = 0
            nextReport()
        }

        private fun nextReport() {
            val data = keys ?: return
            if (!activity.hasWindowFocus() || !ready) return close()
            if (offset == (if (windowsCodes) data.size / 4 * 10 else data.size)) {
                data.fill(0)
                keys = null
                pending?.success(null)
                pending = null
                return
            }
            val report = ByteArray(8)
            if (windowsCodes) {
                // Alt down, four distinct down/up pairs, then release Alt.
                // Repeated digits require an intervening digit-up report.
                val phase = offset % 10
                if (phase < 9) {
                    report[0] = 4
                    if (phase % 2 == 1) report[2] = data[offset / 10 * 4 + phase / 2]
                }
            } else if (offset % 2 == 0) {
                report[0] = data[offset]
                report[2] = data[offset + 1]
            }
            val target = host ?: return close()
            val sent = runCatching { hid?.sendReport(target, 0, report) == true }.getOrDefault(false)
            if (sent) pressed = report[0].toInt() != 0 || report[2].toInt() != 0
            report.fill(0)
            if (!sent) return close()
            offset++
            handler.postDelayed(step, if (windowsCodes) 12L else 18L)
        }

        fun release(reason: String) {
            handler.removeCallbacks(timeout)
            handler.removeCallbacks(step)
            keys?.fill(0)
            keys = null
            hid?.let { device ->
                if (pressed) host?.let { runCatching { device.sendReport(it, 0, ByteArray(8)) } }
                if (registering) runCatching { device.unregisterApp() }
                runCatching { radio.closeProfileProxy(BluetoothProfile.HID_DEVICE, device) }
            }
            hid = null
            pending?.error(reason, null, null)
            pending = null
        }
    }

    private companion object {
        const val SERVICE_NAME = "Steppefort Bluetooth Keyboard"
        // HID keyboard boot layout, six key slots, LED output with three padding bits.
        val DESCRIPTOR = byteArrayOf(
            5, 1, 9, 6, 0xa1.toByte(), 1, 5, 7, 0x19, 0xe0.toByte(), 0x29, 0xe7.toByte(),
            0x15, 0, 0x25, 1, 0x75, 1, 0x95.toByte(), 8, 0x81.toByte(), 2,
            0x95.toByte(), 1, 0x75, 8, 0x81.toByte(), 1,
            0x95.toByte(), 5, 0x75, 1, 5, 8, 0x19, 1, 0x29, 5, 0x91.toByte(), 2,
            0x95.toByte(), 1, 0x75, 3, 0x91.toByte(), 1,
            0x95.toByte(), 6, 0x75, 8, 0x15, 0, 0x25, 101, 5, 7,
            0x19, 0, 0x29, 101, 0x81.toByte(), 0, 0xc0.toByte(),
        )
    }
}
