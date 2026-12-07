package com.meteor.kikoeruflutter

import android.content.Intent
import android.content.res.Configuration
import android.system.Os
import android.util.Base64
import android.view.WindowManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.ProxySelector
import java.net.URI
import java.security.KeyStore
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

class MainActivity : AudioServiceActivity() {
    private var floatingLyricPlugin: FloatingLyricPlugin? = null
    private var audioHapticsBridge: AudioHapticsBridge? = null
    private var subtitleDirectoryPicker: SubtitleDirectoryPicker? = null
    private var localVideoFolderBridge: LocalVideoFolderBridge? = null
    private var missavBrowserBridge: MissavBrowserBridge? = null
    private var jableBrowserBridge: JableBrowserBridge? = null
    private var videoPlayerBridge: VideoPlayerBridge? = null
    private var appKeepScreenOn = false
    private var videoKeepScreenOn = false
    private val webViewProxyCoordinator = WebViewProxyCoordinator
    private val screenAwakeChannelName = "com.meteor.kikoeruflutter/screen_awake"
    private val systemProxyChannelName = "com.meteor.kikoeruflutter/system_proxy"
    private val nativeAudioCaFile by lazy { exportNativeAudioCaFile() }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        videoPlayerBridge = VideoPlayerBridge(this, flutterEngine.dartExecutor.binaryMessenger) { enabled ->
            videoKeepScreenOn = enabled
            applyKeepScreenOn()
        }
        
        // 注册悬浮字幕插件
        floatingLyricPlugin = FloatingLyricPlugin.getInstance(this)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            FloatingLyricPlugin.CHANNEL
        )
        floatingLyricPlugin?.attachChannel(channel)
        channel.setMethodCallHandler(floatingLyricPlugin)
        audioHapticsBridge = AudioHapticsBridge(
            context = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger
        )
        subtitleDirectoryPicker = SubtitleDirectoryPicker(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger
        )
        localVideoFolderBridge = LocalVideoFolderBridge(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger
        )
        missavBrowserBridge = MissavBrowserBridge(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
            proxyCoordinator = webViewProxyCoordinator
        )
        jableBrowserBridge = JableBrowserBridge(
            messenger = flutterEngine.dartExecutor.binaryMessenger,
            proxyCoordinator = webViewProxyCoordinator
        )

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            systemProxyChannelName
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getSystemProxy" -> result.success(getSystemProxy())
                "updateWebViewProxy" -> updateWebViewProxy(call, result)
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            screenAwakeChannelName
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setKeepScreenOn" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        appKeepScreenOn = enabled
                        applyKeepScreenOn()
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.meteor.kikoeruflutter/performance"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getDisplayRefreshRate" -> result.success(
                    window.decorView.display?.refreshRate?.toDouble()
                )
                else -> result.notImplemented()
            }
        }

        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger,
            "com.meteor.kikoeruflutter/native_audio",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getCaFile" -> try {
                    result.success(nativeAudioCaFile)
                } catch (error: Exception) {
                    result.error("ca_file_unavailable", error.message, null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun exportNativeAudioCaFile(): String {
        val factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
        factory.init(null as KeyStore?)
        val certificates = factory.trustManagers.filterIsInstance<X509TrustManager>()
            .first().acceptedIssuers
        check(certificates.isNotEmpty()) { "Android returned no trusted CA certificates" }

        val bundle = File(noBackupFilesDir, "native-audio-ca.pem")
        val temporary = File.createTempFile("native-audio-ca-", ".pem", noBackupFilesDir)
        try {
            temporary.bufferedWriter().use { writer ->
                for (certificate in certificates) {
                    val encoded = Base64.encodeToString(certificate.encoded, Base64.NO_WRAP)
                    writer.appendLine("-----BEGIN CERTIFICATE-----")
                    writer.appendLine(encoded.chunked(64).joinToString("\n"))
                    writer.appendLine("-----END CERTIFICATE-----")
                }
            }
            Os.rename(temporary.absolutePath, bundle.absolutePath)
            return bundle.absolutePath
        } finally {
            temporary.delete()
        }
    }

    private fun applyKeepScreenOn() {
        if (appKeepScreenOn || videoKeepScreenOn) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    private fun getSystemProxy(): String? {
        val proxySelector = ProxySelector.getDefault() ?: return null
        val urls = listOf(
            URI("https://api.asmr-200.com/"),
            URI("http://api.asmr-200.com/")
        )

        for (url in urls) {
            try {
                val proxy = proxySelector.select(url).firstOrNull {
                    it.type() == Proxy.Type.HTTP
                } ?: continue
                val address = proxy.address() as? InetSocketAddress ?: continue
                return "${address.hostString}:${address.port}"
            } catch (_: Exception) {
                // Try the next URL, then fall back to the legacy JVM properties.
            }
        }

        val host = System.getProperty("http.proxyHost")
        val port = System.getProperty("http.proxyPort")
        return if (!host.isNullOrBlank() && !port.isNullOrBlank()) {
            "$host:$port"
        } else {
            null
        }
    }

    private fun updateWebViewProxy(call: MethodCall, result: MethodChannel.Result) {
        val arguments = call.arguments as? Map<*, *>
        val mode = arguments?.get("mode") as? String
        val rawProxyUrl = arguments?.get("proxyUrl")
        if (arguments == null || mode == null ||
            (rawProxyUrl != null && rawProxyUrl !is String)
        ) {
            result.error("invalid_arguments", "Invalid proxy configuration.", null)
            return
        }

        webViewProxyCoordinator.updateConfiguration(mode, rawProxyUrl as? String) { failure ->
            if (failure == null) result.success(null)
            else result.error(failure.code, failure.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (videoPlayerBridge?.handleActivityResult(requestCode) == true) return
        if (subtitleDirectoryPicker?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (localVideoFolderBridge?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onPostResume() {
        super.onPostResume()
        // Flutter restores edge-to-edge on resume, so reapply video fullscreen.
        videoPlayerBridge?.onPostResume()
    }

    override fun onUserLeaveHint() {
        videoPlayerBridge?.onUserLeaveHint()
        super.onUserLeaveHint()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        videoPlayerBridge?.onPictureInPictureModeChanged(isInPictureInPictureMode)
    }

    override fun onDestroy() {
        videoPlayerBridge?.dispose()
        videoPlayerBridge = null
        // 不在 Activity 销毁时清理悬浮窗，以便在后台（如侧滑返回桌面）时保持显示
        // floatingLyricPlugin?.cleanup()
        audioHapticsBridge?.dispose()
        audioHapticsBridge = null
        subtitleDirectoryPicker?.dispose()
        subtitleDirectoryPicker = null
        localVideoFolderBridge?.dispose()
        localVideoFolderBridge = null
        missavBrowserBridge?.dispose()
        missavBrowserBridge = null
        jableBrowserBridge?.dispose()
        jableBrowserBridge = null
        super.onDestroy()
    }
}
