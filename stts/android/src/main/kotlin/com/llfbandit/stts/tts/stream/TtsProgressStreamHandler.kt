package com.llfbandit.stts.tts.stream

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.EventChannel.EventSink

class TtsProgressStreamHandler : EventChannel.StreamHandler {
  // Event producer
  private var eventSink: EventSink? = null

  private val uiThreadHandler = Handler(Looper.getMainLooper())

  override fun onListen(arguments: Any?, events: EventSink?) {
    this.eventSink = events
  }

  override fun onCancel(arguments: Any?) {
    eventSink = null
  }

  fun sendEvent(text: String, start: Int, end: Int) {
    if (eventSink == null) return

    // Some engines report ranges outside of the text.
    val wordEnd = end.coerceIn(0, text.length)
    val wordStart = start.coerceIn(0, wordEnd)

    val event = mapOf(
      "text" to text,
      "start" to wordStart,
      "end" to wordEnd,
      "word" to text.substring(wordStart, wordEnd)
    )

    uiThreadHandler.post {
      eventSink?.success(event)
    }
  }
}
