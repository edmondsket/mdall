package com.mdall.app

import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "mdall/process_text"
    private val clipboardChannelName = "mdall/clipboard"
    private var pendingProcessText: String? = null
    private var processTextChannel: MethodChannel? = null
    private var clipboardChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingProcessText = extractProcessText(intent)
        processTextChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        processTextChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitialText" -> {
                    val text = pendingProcessText
                    pendingProcessText = null
                    result.success(text)
                }
                "copyContentUri", "copySharedUri" -> {
                    val uriText = call.argument<String>("uri")
                    if (uriText.isNullOrBlank()) {
                        result.error("missing_uri", "URI is empty", null)
                    } else {
                        try {
                            result.success(copySharedUriToCache(uriText))
                        } catch (error: Exception) {
                            result.error("copy_failed", error.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        clipboardChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, clipboardChannelName)
        clipboardChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "readClipboard" -> {
                    try {
                        result.success(readClipboardPayload())
                    } catch (error: Exception) {
                        result.error("clipboard_failed", error.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        pendingProcessText = extractProcessText(intent)
        pendingProcessText?.let { text ->
            processTextChannel?.invokeMethod("processText", text)
            pendingProcessText = null
        }
    }

    private fun extractProcessText(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_PROCESS_TEXT) return null
        return intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
            ?: intent.getStringExtra(Intent.EXTRA_TEXT)
    }

    private fun copySharedUriToCache(uriText: String): String {
        val uri = Uri.parse(uriText)
        val inputName = when (uri.scheme) {
            "content" -> displayNameFor(uri)
            "file" -> uri.lastPathSegment
            null -> File(uriText).name
            else -> null
        }
        val name = safeSharedFileName(inputName ?: "shared-file")
        val targetDir = File(cacheDir, "mdall-shared")
        targetDir.mkdirs()
        val target = uniqueCacheFile(targetDir, name)
        val inputStream = when (uri.scheme) {
            "content" -> contentResolver.openInputStream(uri)
            "file" -> File(requireNotNull(uri.path) { "File URI has no path" }).inputStream()
            null -> File(uriText).inputStream()
            else -> throw IllegalArgumentException("Unsupported URI scheme: ${uri.scheme}")
        }
        inputStream.use { input ->
            requireNotNull(input) { "Unable to open shared content" }
            target.outputStream().use { output -> input.copyTo(output) }
        }
        return target.absolutePath
    }

    private fun copyContentUriToCache(uriText: String): String = copySharedUriToCache(uriText)

    private fun readClipboardPayload(): Map<String, Any> {
        val manager = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = manager.primaryClip ?: return mapOf("texts" to emptyList<String>(), "files" to emptyList<String>())
        val texts = mutableListOf<String>()
        val files = mutableListOf<String>()
        for (index in 0 until clip.itemCount) {
            val item = clip.getItemAt(index)
            val uri = item.uri
            if (uri != null) {
                try {
                    files.add(copySharedUriToCache(uri.toString()))
                    continue
                } catch (_: Exception) {
                    // If the URI cannot be copied, still try to keep any textual representation below.
                }
            }
            val text = item.text?.toString()?.trim()
                ?: item.coerceToText(this)?.toString()?.trim()
            if (!text.isNullOrBlank()) {
                texts.add(text)
            }
        }
        return mapOf("texts" to texts.distinct(), "files" to files.distinct())
    }

    private fun displayNameFor(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) return cursor.getString(index)
            }
        }
        return uri.lastPathSegment
    }

    private fun safeSharedFileName(name: String): String {
        val cleaned = name.replace(Regex("""[\\/:*?"<>|\u0000-\u001F]"""), "-").trim()
        return if (cleaned.isBlank()) "shared-file" else cleaned.take(120)
    }

    private fun uniqueCacheFile(dir: File, name: String): File {
        val dot = name.lastIndexOf('.')
        val stem = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        var candidate = File(dir, name)
        var index = 2
        while (candidate.exists()) {
            candidate = File(dir, "$stem-$index$ext")
            index += 1
        }
        return candidate
    }
}
