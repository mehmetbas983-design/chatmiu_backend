package com.chatmiu.app

import android.media.RingtoneManager

import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chatmiu/notification_sound")
            .setMethodCallHandler { call, result ->
                if (call.method != "play") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val sound = RingtoneManager.getActualDefaultRingtoneUri(
                    this, RingtoneManager.TYPE_NOTIFICATION
                )
                if (sound != null) RingtoneManager.getRingtone(this, sound)?.play()
                result.success(null)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chatmiu/translation")
            .setMethodCallHandler { call, result ->
                if (call.method != "translate") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val text = call.argument<String>("text")
                val target = call.argument<String>("target")?.let { TranslateLanguage.fromLanguageTag(it) }
                if (text.isNullOrBlank() || text.length > 4000 || target == null) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                val identifier = LanguageIdentification.getClient()
                identifier.identifyLanguage(text).addOnCompleteListener { detected ->
                    identifier.close()
                    val source = if (detected.isSuccessful) {
                        TranslateLanguage.fromLanguageTag(detected.result)
                    } else null
                    if (source == null || source == target) {
                        result.success(null)
                        return@addOnCompleteListener
                    }
                    val translator = Translation.getClient(
                        TranslatorOptions.Builder()
                            .setSourceLanguage(source).setTargetLanguage(target).build()
                    )
                    val conditions = DownloadConditions.Builder().build()
                    translator.downloadModelIfNeeded(conditions)
                        .continueWithTask { download ->
                            if (!download.isSuccessful) throw download.exception
                                ?: IllegalStateException("Model unavailable")
                            translator.translate(text)
                        }.addOnCompleteListener { translated ->
                            translator.close()
                            result.success(if (translated.isSuccessful) translated.result else null)
                        }
                }
            }
    }
}
