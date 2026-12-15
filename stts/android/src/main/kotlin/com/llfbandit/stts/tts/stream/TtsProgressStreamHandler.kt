package com.llfbandit.stts.tts.stream

import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.EventChannel.EventSink

class TtsProgressStreamHandler : EventChannel.StreamHandler {
  // Event producer
  private var eventSink: EventSink? = null

  override fun onListen(arguments: Any?, events: EventSink?) {
    this.eventSink = events
  }

  override fun onCancel(arguments: Any?) {
    eventSink = null
  }

  // Must be called on the main thread.
  fun sendEvent(text: String, start: Int, end: Int) {
    eventSink?.success(
      mapOf(
        "text" to text,
        "start" to start,
        "end" to end
      )
    )
  }
}
