package com.lanshare.lanshare_android

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Android 默认会丢弃入站组播包，必须持有 WifiManager.MulticastLock
/// 才能稳定收到 mDNS 与 UDP 心跳。该锁只能由原生侧申请，
/// 因此这里通过 MethodChannel 暴露给 Dart 层。
class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "acquire" -> result.success(acquireMulticastLock())
                    "release" -> {
                        releaseMulticastLock()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun acquireMulticastLock(): Boolean {
        if (multicastLock?.isHeld == true) return true

        return try {
            val wifi = applicationContext
                .getSystemService(Context.WIFI_SERVICE) as WifiManager
            val lock = wifi.createMulticastLock(LOCK_TAG).apply {
                // 不做引用计数，重复 acquire 不会累积，release 一次即释放。
                setReferenceCounted(false)
            }
            lock.acquire()
            multicastLock = lock
            true
        } catch (error: Exception) {
            // 部分设备（如仅有以太网、无 WiFi 的盒子）不提供该锁，
            // 失败不应阻断启动，发现通道会退化为仅发送。
            false
        }
    }

    private fun releaseMulticastLock() {
        try {
            multicastLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {
        }
        multicastLock = null
    }

    override fun onDestroy() {
        releaseMulticastLock()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "lanshare/multicast"
        private const val LOCK_TAG = "lanshare-discovery"
    }
}