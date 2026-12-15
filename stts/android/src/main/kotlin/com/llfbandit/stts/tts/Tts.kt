package com.llfbandit.stts.tts

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.util.Log
import com.llfbandit.stts.normalizeLanguageTag
import com.llfbandit.stts.tts.model.TtsError
import com.llfbandit.stts.tts.model.TtsOptions
import com.llfbandit.stts.tts.model.TtsQueueMode
import com.llfbandit.stts.tts.model.TtsState
import com.llfbandit.stts.tts.stream.TtsProgressStreamHandler
import com.llfbandit.stts.tts.stream.TtsStateStreamHandler
import java.util.UUID

// Speaks text from offset, resume cuts what was already spoken.
data class UtteranceInfo(
  val id: String,
  val text: String,
  val silenceMs: Long? = null,
  val offset: Int = 0
) {
  val spokenText: String get() = text.substring(offset)
}

class Tts(
  private val context: Context,
  private val ttsStateStreamHandler: TtsStateStreamHandler,
  private val ttsProgressStreamHandler: TtsProgressStreamHandler
) {
  companion object {
    private const val LOG_TAG = "Tts"
    private const val SIL_PRE = "SIL_PRE_"
    private const val SIL_POST = "SIL_POST_"
  }

  private var tts: TextToSpeech? = null
  private var volume = 1.0f
  private var isSupported = false
  private val utterances = ArrayList<UtteranceInfo>()
  // Index of the last word spoken in the whole text of the first utterance.
  private var utteranceLastPosition = 0
  private var utterancePaused = false
  private val uiThreadHandler = Handler(Looper.getMainLooper())
  // Identifies the current engine. Ignores init of an engine disposed meanwhile (plugin detached).
  private var engineGeneration = 0

  fun create(onResult: () -> Unit) {
    if (tts == null) {
      val generation = ++engineGeneration
      // The engine may call onInit before the constructor returns.
      tts = TextToSpeech(context) { status -> onInit(generation, status, onResult) }.apply {
        setOnUtteranceProgressListener(utteranceProgressListener)
      }
    }
  }

  fun isSupported(): Boolean {
    if (!isSupported) {
      Log.e(LOG_TAG, "TTS is not supported.")
    }

    return isSupported
  }

  fun start(text: String, options: TtsOptions) {
    if (!isSupported()) return

    if (options.queueMode == TtsQueueMode.Flush) {
      resetUtteranceInfos()
    }

    val id = UUID.randomUUID().toString()

    val utteranceBlocks = ArrayList<UtteranceInfo>()

    if (options.preSilenceMs != null) {
      utteranceBlocks.add(UtteranceInfo(SIL_PRE + id, "", options.preSilenceMs.toLong()))
    }

    utteranceBlocks.add(UtteranceInfo(id, text))

    if (options.postSilenceMs != null) {
      utteranceBlocks.add(UtteranceInfo(SIL_POST + id, "", options.postSilenceMs.toLong()))
    }

    utterances.addAll(utteranceBlocks)

    if (utterancePaused) {
      resume()
    } else {
      // Only the first utterance of this sequence takes queue mode, further utterances are enqueued
      speak(utteranceBlocks[0], options.queueMode)
      for (i in 1 until utteranceBlocks.size) {
        speak(utteranceBlocks[i])
      }
    }
  }

  fun pause() {
    if (!isSupported()) return

    if (tts?.isSpeaking == true) {
      utterancePaused = true
      tts?.stop()
      ttsStateStreamHandler.sendEvent(TtsState.Pause)
    }
  }

  fun resume() {
    if (!isSupported()) return
    // Otherwise queued utterances would be spoken twice.
    if (!utterancePaused) return

    utterancePaused = false
    if (utterances.isEmpty()) return

    // New IDs tell late callbacks of the stopped speech apart.
    for (i in utterances.indices) {
      utterances[i] = utterances[i].copy(id = UUID.randomUUID().toString())
    }

    // Replay first utterance from last known position
    val info = utterances[0]
    if (utteranceLastPosition != 0 && info.text.isNotEmpty() && info.silenceMs == null) {
      utterances[0] = info.copy(offset = utteranceLastPosition.coerceIn(0, info.text.length - 1))
    }

    utterances.forEach { speak(it) }
  }

  fun stop() {
    if (!isSupported()) return

    tts?.stop()

    resetUtteranceInfos()

    ttsStateStreamHandler.sendEvent(TtsState.Stop)
  }

  fun setLanguage(lang: String) {
    if (!isSupported()) return

    val languageTag = normalizeLanguageTag(lang)
    val locale = tts!!.availableLanguages.firstOrNull {
      it.toLanguageTag() == languageTag
    }
    if (locale != null) {
      tts!!.language = locale
    }
  }

  fun getLanguage(): String {
    if (!isSupported()) return ""

    return tts!!.voice?.locale?.toLanguageTag() ?: ""
  }

  fun getLanguages(): List<String> {
    if (!isSupported()) return emptyList()

    return tts!!.availableLanguages.map { it.toLanguageTag() }
  }

  fun setVoice(voiceId: String) {
    if (!isSupported()) return

    val voice = tts!!.voices.find { it.name == voiceId }

    if (voice != null) {
      tts!!.setVoice(voice)
    }
  }

  fun getVoices(): List<Map<String, Any>> {
    if (!isSupported()) return emptyList()

    return tts!!.voices.map { mapVoice(it) }
  }

  fun getVoicesByLanguage(language: String): List<Map<String, Any>> {
    if (!isSupported()) return emptyList()

    val languageTag = normalizeLanguageTag(language)
    return tts!!.voices.filter {
      it.locale.toLanguageTag() == languageTag
    }.map { mapVoice(it) }
  }

  fun setPitch(pitch: Float) {
    if (!isSupported()) return

    tts!!.setPitch(pitch.coerceIn(0.0f, 2.0f))
  }

  fun setRate(rate: Float) {
    if (!isSupported()) return

    tts!!.setSpeechRate(rate.coerceIn(0.1f, 10.0f))
  }

  fun setVolume(vol: Float) {
    volume = vol.coerceIn(0.0f, 1.0f)
  }

  fun dispose() {
    stop()

    tts?.shutdown()
    tts = null
    engineGeneration++

    isSupported = false
    volume = 1.0f
  }

  private fun onInit(generation: Int, status: Int, onResult: () -> Unit) {
    // This engine has been disposed while initializing (plugin detached).
    if (generation != engineGeneration) return

    isSupported = status == TextToSpeech.SUCCESS

    if (!isSupported) {
      Log.e(LOG_TAG, "TTS Initialisation failed")
      ttsStateStreamHandler.sendErrorEvent(TtsError(-1, "initialisation"))
    }

    onResult()
  }

  private fun speak(utterance: UtteranceInfo, queueMode: TtsQueueMode = TtsQueueMode.Add) {
    val queue = if (queueMode == TtsQueueMode.Add) {
      TextToSpeech.QUEUE_ADD
    } else {
      TextToSpeech.QUEUE_FLUSH
    }

    if (utterance.silenceMs != null) {
      tts?.playSilentUtterance(utterance.silenceMs, queue, utterance.id)
    } else {
      val params = Bundle()
      params.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume)

      tts?.speak(utterance.spokenText, queue, params, utterance.id)
    }
  }

  private fun resetUtteranceInfos() {
    utterances.clear()
    utteranceLastPosition = 0
    utterancePaused = false
  }

  // The engine calls us from its own thread.
  // Post to the main thread to keep utterance data consistent.
  private val utteranceProgressListener = object : UtteranceProgressListener() {
    override fun onStart(utteranceId: String) {
      uiThreadHandler.post {
        // Ignore an utterance stopped or flushed meanwhile.
        if (utterances.any { info -> info.id == utteranceId }) {
          ttsStateStreamHandler.sendEvent(TtsState.Start)
        }
      }
    }

    override fun onDone(utteranceId: String) {
      uiThreadHandler.post {
        // Position belongs to the current utterance only.
        if (utterances.firstOrNull()?.id == utteranceId) {
          utteranceLastPosition = 0
        }
        utterances.removeAll { info -> info.id == utteranceId }

        if (utterances.isEmpty()) {
          ttsStateStreamHandler.sendEvent(TtsState.Stop)
        }
      }
    }

    @Deprecated("Deprecated in Java", ReplaceWith("onError(utteranceId: String, errorCode: Int)"))
    override fun onError(utteranceId: String) {
      onError(utteranceId, TextToSpeech.ERROR)
    }

    override fun onError(utteranceId: String, errorCode: Int) {
      val error = when (errorCode) {
        TextToSpeech.ERROR_NETWORK -> TtsError(errorCode, "network")
        TextToSpeech.ERROR_NETWORK_TIMEOUT -> TtsError(errorCode, "network_timeout")
        TextToSpeech.ERROR_OUTPUT -> TtsError(errorCode, "output")
        TextToSpeech.ERROR_SERVICE -> TtsError(errorCode, "service")
        TextToSpeech.ERROR_SYNTHESIS -> TtsError(errorCode, "synthesis")
        TextToSpeech.ERROR_INVALID_REQUEST -> TtsError(errorCode, "invalid_request")
        TextToSpeech.ERROR_NOT_INSTALLED_YET -> TtsError(errorCode, "not_installed_yet")
        else -> TtsError(errorCode, "unknown")
      }

      Log.e(LOG_TAG, "TTS error: $errorCode - ${error.message} error.")
      uiThreadHandler.post {
        // Ignore an utterance stopped or flushed meanwhile, don't stop speech started after it.
        if (utterances.any { info -> info.id == utteranceId }) {
          ttsStateStreamHandler.sendErrorEvent(error)
          stop()
        }
      }
    }

    // Keep track of current utterance and its progress
    // Called only on API 26+, otherwise resume will replay from index 0
    override fun onRangeStart(utteranceId: String, startAt: Int, endAt: Int, frame: Int) {
      uiThreadHandler.post {
        // Ignore ranges from an utterance already flushed, done or paused.
        val info = utterances.firstOrNull()
        if (utterancePaused || info?.id != utteranceId) return@post

        // Ranges are relative to the spoken text, report them against the whole text.
        // Some engines report ranges outside of the text.
        val start = (info.offset + startAt).coerceIn(0, info.text.length)
        val end = (info.offset + endAt).coerceIn(start, info.text.length)

        utteranceLastPosition = start

        if (start < end) {
          ttsProgressStreamHandler.sendEvent(info.text, start, end)
        }
      }

      super.onRangeStart(utteranceId, startAt, endAt, frame)
    }
  }

  private fun mapVoice(voice: Voice): Map<String, Any> {
    return mapOf(
      "id" to voice.name,
      "language" to voice.locale.toLanguageTag(),
      "languageInstalled" to !voice.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED),
      "name" to voice.name,
      "networkRequired" to voice.isNetworkConnectionRequired,
      "gender" to "unspecified"
    )
  }
}