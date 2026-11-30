#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif

class TtsStateStreamHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  var currentState = TtsState.stop
  
  public func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink) -> FlutterError? {
      
      self.eventSink = events
      return nil
    }
  
  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }
  
  func sendEvent(_ state: TtsState) {
    guard currentState != state else { return }
      
    currentState = state
    
    if let eventSink = eventSink {
      DispatchQueue.main.async {
        eventSink(state.rawValue)
      }
    }
  }
  
  func sendErrorEvent(_ error: Error) {
    if let eventSink = eventSink {
      DispatchQueue.main.async {
        eventSink(FlutterError(code: "tts", message: error.localizedDescription, details: nil))
      }
    }
  }
}

class TtsProgressStreamHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  
  public func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink) -> FlutterError? {
      
      self.eventSink = events
      return nil
    }
  
  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }
  
  func sendEvent(_ text: String, range: NSRange) {
    let nsText = text as NSString
    // Some voices report ranges outside of the text. Clamp without overflowing.
    let start = min(range.location, nsText.length)
    let end = start + min(range.length, nsText.length - start)

    if let eventSink = eventSink {
      DispatchQueue.main.async {
        eventSink([
          "text": text,
          "start": start,
          "end": end,
          "word": nsText.substring(with: NSRange(location: start, length: end - start))
        ])
      }
    }
  }
}