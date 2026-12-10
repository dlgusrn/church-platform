package kr.churchapp.church_app

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        PushBridge.permission(this, requestCode)
    }
    private val channelName = "church_app/secure_storage"
    private val keyAlias = "church_app_tokens"
    private val preferencesName = "encrypted_tokens"

    private var playback: PlaybackBridge? = null

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        playback?.close()
        playback = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PushBridge.attach(this, flutterEngine)
        val bridge = PlaybackBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        playback = bridge
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "church_app/video_controls", VideoControlsFactory(bridge) { onBackPressed() }
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "church_app/expense_print")
            .setMethodCallHandler { call, result ->
                val html = call.arguments as? String
                if (call.method != "print" || html == null) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val page = android.webkit.WebView(this)
                page.settings.allowFileAccess = false
                page.settings.allowContentAccess = false
                page.settings.blockNetworkLoads = true
                page.webViewClient = object : android.webkit.WebViewClient() {
                    private var handled = false
                    override fun onPageFinished(view: android.webkit.WebView, url: String) {
                        if (handled) return
                        handled = true
                        try {
                            val manager = getSystemService(PRINT_SERVICE) as android.print.PrintManager
                            val title = "지출결의서"
                            val attributes = android.print.PrintAttributes.Builder()
                                .setMediaSize(android.print.PrintAttributes.MediaSize.ISO_A4).build()
                            manager.print(title, view.createPrintDocumentAdapter(title), attributes)
                            result.success(null)
                        } catch (error: Exception) {
                            view.destroy()
                            result.error("print", "출력 실패", null)
                        }
                    }
                }
                page.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "read" -> result.success(read(call.argument<String>("key")!!))
                        "write" -> {
                            write(
                                call.argument<String>("key")!!,
                                call.argument<String>("value")!!,
                            )
                            result.success(null)
                        }
                        "deleteAll" -> {
                            preferences().edit().clear().apply()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("secure_storage", error.message, null)
                }
            }
    }

    private fun preferences() = getSharedPreferences(preferencesName, MODE_PRIVATE)

    private fun write(key: String, value: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, secretKey())
        val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        val payload = cipher.iv + encrypted
        preferences().edit().putString(key, Base64.encodeToString(payload, Base64.NO_WRAP)).apply()
    }

    private fun read(key: String): String? {
        val encoded = preferences().getString(key, null) ?: return null
        val payload = Base64.decode(encoded, Base64.NO_WRAP)
        if (payload.size <= 12) return null
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            secretKey(),
            GCMParameterSpec(128, payload.copyOfRange(0, 12)),
        )
        return String(cipher.doFinal(payload.copyOfRange(12, payload.size)), Charsets.UTF_8)
    }

    private fun secretKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (keyStore.getKey(keyAlias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                keyAlias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build(),
        )
        return generator.generateKey()
    }
}
