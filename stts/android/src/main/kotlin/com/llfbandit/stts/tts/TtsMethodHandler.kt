package com.llfbandit.stts.tts

import com.llfbandit.stts.tts.model.TtsOptions
import com.llfbandit.stts.tts.model.TtsQueueMode
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

class TtsMethodHandler(private val tts: Tts) : MethodCallHandler {
  private var isInitialized = false

  override fun onMethodCall(call: MethodCall, result: Result) {
    // These calls don't need the engine.
    val withoutEngine = call.method == "dispose" || call.method == "setUseApplicationAudioSession"
    if (isInitialized || withoutEngine) {
      onSafeCall(call, result)
      return
    }

    // TextToSpeech is fully initialized from a listener. Answer the call once done.
    // Dart side runs calls one at a time, no other call is received meanwhile.
    tts.create {
      isInitialized = true
      onSafeCall(call, result)
    }
  }

  private fun onSafeCall(call: MethodCall, result: Result) {
    when (call.method) {
      "isSupported" -> {
        result.success(tts.isSupported())
      }

      "start" -> {
        callOrError<String>(call, result, "text") { text ->
          callOrError<String>(call, result, "mode") { queueMode ->
            val options = TtsOptions(
              TtsQueueMode.valueOf(queueMode.replaceFirstChar { it.uppercaseChar() }),
              call.argument<Int>("preSilence"),
              call.argument<Int>("postSilence")
            )
            tts.start(text, options)
            result.success(null)
          }
        }
      }

      "pause" -> {
        tts.pause()
        result.success(null)
      }

      "resume" -> {
        tts.resume()
        result.success(null)
      }

      "stop" -> {
        tts.stop()
        result.success(null)
      }

      "setLanguage" -> {
        callOrError<String>(call, result, "language", onCall = { lang ->
          tts.setLanguage(lang)
          result.success(null)
        })
      }

      "getLanguage" -> {
        result.success(tts.getLanguage())
      }

      "getLanguages" -> {
        result.success(tts.getLanguages())
      }

      "isLanguageAvailable" -> {
        callOrError<String>(call, result, "language", onCall = { lang ->
          result.success(tts.isLanguageAvailable(lang))
        })
      }

      "getEngines" -> {
        result.success(tts.getEngines())
      }

      "setVoice" -> {
        callOrError<String>(call, result, "voiceId", onCall = { voiceId ->
          tts.setVoice(voiceId)
          result.success(null)
        })
      }

      "getVoices" -> {
        result.success(tts.getVoices())
      }

      "getVoicesByLanguage" -> {
        callOrError<String>(call, result, "language", onCall = { lang ->
          result.success(tts.getVoicesByLanguage(lang))
        })
      }

      "setPitch" -> {
        callOrError<Double>(call, result, "pitch", onCall = { pitch ->
          tts.setPitch(pitch.toFloat())
          result.success(null)
        })
      }

      "setRate" -> {
        callOrError<Double>(call, result, "rate", onCall = { rate ->
          tts.setRate(rate.toFloat())
          result.success(null)
        })
      }

      "setVolume" -> {
        callOrError<Double>(call, result, "volume", onCall = { volume ->
          tts.setVolume(volume.toFloat())
          result.success(null)
        })
      }

      // iOS only.
      "setUseApplicationAudioSession" -> {
        result.success(null)
      }

      "dispose" -> {
        tts.dispose()
        isInitialized = false
        result.success(null)
      }

      else -> {
        result.notImplemented()
      }
    }
  }

  private fun <T> callOrError(
    call: MethodCall, result: Result, argName: String, onCall: (arg: T) -> Unit
  ) {
    val arg = call.argument<T>(argName)
    if (arg == null) {
      result.error("Tts", "'$argName' argument is missing.", null)
    } else {
      onCall(arg)
    }
  }
}