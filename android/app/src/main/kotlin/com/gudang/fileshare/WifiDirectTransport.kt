package com.gudang.fileshare

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.NetworkInfo
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class WifiDirectTransport(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "fileshare/wifiDirect"

        fun register(messenger: BinaryMessenger, context: Context) {
            val channel = MethodChannel(messenger, CHANNEL)
            channel.setMethodCallHandler(WifiDirectTransport(context.applicationContext))
        }
    }

    private val manager: WifiP2pManager? =
        context.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
    private val handler = Handler(Looper.getMainLooper())
    private var channel: WifiP2pManager.Channel? = null
    private var peerList: List<WifiP2pDevice> = emptyList()
    private var pendingConnect: MethodChannel.Result? = null
    private var connectReceiver: BroadcastReceiver? = null
    private var connectTimeout: Runnable? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val p2p = manager
        if (p2p == null) {
            if (call.method == "isSupported") {
                result.success(false)
            } else {
                result.error("UNSUPPORTED", "Wi-Fi Direct tidak didukung perangkat ini", null)
            }
            return
        }
        when (call.method) {
            "isSupported" -> result.success(true)
            "connect" -> handleConnect(call, result)
            "open" -> handleOpen(result)
            "close" -> handleClose(result)
            "discoverPeers" -> handleDiscover(result)
            else -> result.notImplemented()
        }
    }

    private fun ensureChannel(): WifiP2pManager.Channel? {
        val p2p = manager ?: return null
        if (channel == null) {
            channel = p2p.initialize(context, Looper.getMainLooper(), null)
        }
        return channel
    }

    private fun hasPermission(): Boolean {
        if (Build.VERSION.SDK_INT >= 33) {
            if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(
                    Manifest.permission.NEARBY_WIFI_DEVICES
                ) == PackageManager.PERMISSION_GRANTED
            ) {
                return true
            }
        }
        return context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun locationEnabled(): Boolean {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return false
        return if (Build.VERSION.SDK_INT >= 28) {
            lm.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                @Suppress("DEPRECATION")
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    private fun handleConnect(call: MethodCall, result: MethodChannel.Result) {
        val p2p = manager!!
        val deviceId = call.argument<String>("deviceId")
        if (deviceId.isNullOrBlank()) {
            result.error("BAD_ARGS", "deviceId kosong", null)
            return
        }
        if (!hasPermission()) {
            result.error("PERMISSION_DENIED", "Izin lokasi/perangkat sekitar belum diberikan", null)
            return
        }
        if (!locationEnabled()) {
            result.error("LOCATION_OFF", "Location Mode harus aktif untuk Wi-Fi Direct", null)
            return
        }
        val ch = ensureChannel() ?: run {
            result.error("NO_CHANNEL", "Channel Wi-Fi Direct gagal dibuat", null)
            return
        }
        cleanupConnect()
        pendingConnect = result
        val filter = IntentFilter(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent) {
                @Suppress("DEPRECATION")
                val info = intent.getParcelableExtra<NetworkInfo>(
                    WifiP2pManager.EXTRA_NETWORK_INFO
                )
                if (info != null && info.isConnected) {
                    p2p.requestConnectionInfo(ch) { connection ->
                        if (connection.groupFormed) {
                            finishConnect(true, null)
                        }
                    }
                }
            }
        }
        connectReceiver = receiver
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(receiver, filter)
        }
        val timeout = Runnable {
            finishConnect(false, "Koneksi Wi-Fi Direct timeout")
        }
        connectTimeout = timeout
        handler.postDelayed(timeout, 15000)
        // Prefer the peer to become group owner so its address is 192.168.49.1.
        val config = WifiP2pConfig().apply {
            deviceAddress = deviceId
            groupOwnerIntent = 0
        }
        p2p.connect(ch, config, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                // Wait for WIFI_P2P_CONNECTION_CHANGED broadcast.
            }

            override fun onFailure(reason: Int) {
                finishConnect(false, "Gagal connect Wi-Fi Direct (reason=$reason)")
            }
        })
    }

    private fun cleanupConnect() {
        connectTimeout?.let { handler.removeCallbacks(it) }
        connectTimeout = null
        connectReceiver?.let {
            try {
                context.unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        connectReceiver = null
    }

    private fun finishConnect(success: Boolean, error: String?) {
        val result = pendingConnect ?: return
        pendingConnect = null
        cleanupConnect()
        if (success) {
            result.success(true)
        } else {
            result.error("CONNECT_FAILED", error ?: "Gagal connect Wi-Fi Direct", null)
        }
    }

    private fun handleOpen(result: MethodChannel.Result) {
        val p2p = manager!!
        val ch = ensureChannel()
        if (ch == null) {
            result.error("NO_CHANNEL", "Channel Wi-Fi Direct belum siap", null)
            return
        }
        p2p.requestConnectionInfo(ch) { info ->
            val host = info.groupOwnerAddress?.hostAddress
            if (host != null && host.isNotEmpty()) {
                result.success(host)
            } else {
                // Default group owner address used by Android Wi-Fi Direct.
                result.success("192.168.49.1")
            }
        }
    }

    private fun handleClose(result: MethodChannel.Result) {
        val p2p = manager!!
        val ch = ensureChannel()
        if (ch == null) {
            result.success(true)
            return
        }
        p2p.removeGroup(ch, object : WifiP2pManager.ActionListener {
            override fun onSuccess() = result.success(true)
            override fun onFailure(reason: Int) = result.success(true)
        })
    }

    private fun handleDiscover(result: MethodChannel.Result) {
        val p2p = manager!!
        if (!hasPermission()) {
            result.error("PERMISSION_DENIED", "Izin lokasi/perangkat sekitar belum diberikan", null)
            return
        }
        if (!locationEnabled()) {
            result.error("LOCATION_OFF", "Location Mode harus aktif untuk Wi-Fi Direct", null)
            return
        }
        val ch = ensureChannel() ?: run {
            result.error("NO_CHANNEL", "Channel Wi-Fi Direct gagal dibuat", null)
            return
        }
        p2p.discoverPeers(ch, object : WifiP2pManager.ActionListener {
            override fun onSuccess() {
                handler.postDelayed({
                    p2p.requestPeers(ch) { peers ->
                        peerList = peers.deviceList.toList()
                        val items = peerList.map {
                            mapOf(
                                "id" to it.deviceAddress,
                                "name" to (it.deviceName?.takeIf { n -> n.isNotBlank() } ?: it.deviceAddress)
                            )
                        }
                        result.success(items)
                    }
                }, 1200)
            }

            override fun onFailure(reason: Int) {
                result.error("DISCOVER_FAILED", "Gagal mencari peer (reason=$reason)", null)
            }
        })
    }
}
