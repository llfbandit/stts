#if os(iOS)
import Flutter

extension TtsMethodHandler {
  func handlePlatform(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "ios.setUseApplicationAudioSession":
      guard let use = call.arguments as? Bool else {
        return result(FlutterError.invalidArg("tts", "use"))
      }

      tts.setUseApplicationAudioSession(use)
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
#endif
