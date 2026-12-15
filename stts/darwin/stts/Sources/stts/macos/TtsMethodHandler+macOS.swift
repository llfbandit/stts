#if os(macOS)
import FlutterMacOS

extension TtsMethodHandler {
  func handlePlatform(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    result(FlutterMethodNotImplemented)
  }
}
#endif
