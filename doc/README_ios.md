# iOS

Minimum version: 13.0

## Speech-to-Text

Permissions to set in `ios/Runner/Info.plist`:
```xml
<key>NSSpeechRecognitionUsageDescription</key>
<string>Allow speech recognition for speech-to-text feature</string>
<key>NSMicrophoneUsageDescription</key>
<string>We need to access to the microphone for speech-to-text feature</string>
```

## Text-to-Speech

By default, speech uses an audio session managed by the system.
To control speech with your app's audio session (category, mixing, silent switch):
```dart
await tts.ios?.setUseApplicationAudioSession(true);
```
You then activate and deactivate the session yourself.
A change applies to the next speech after Stop.

When you also use Speech-to-Text, stop it from managing the session.
Otherwise stopping recognition deactivates the session and can stop speech:
```dart
await stt.ios?.manageAudioSession(false);
```
