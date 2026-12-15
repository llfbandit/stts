## 1.2.0
* feat(TTS): Add onProgress, the word about to be spoken.
* fix(TTS): Ignore pause when nothing is spoken.

## 1.1.2
* fix(TTS): Ignore end event from cancelled utterances.
* fix(TTS): Wait for browser to load voices.
* fix(TTS): Reset resume position per utterance.
* fix(STT): Guard against double start.
* fix(TTS): Ignore resume when not paused.
* fix(TTS): Keep voice and language in sync, apply language to speech.
* fix(STT): Detach handlers of stopped recognizers.
* fix(STT): Report browser language when the recognizer has none.
* fix: Keep state streams open after dispose.

## 1.1.1
* fix(STT): Don't emit SttState.stop twice.

## 1.1.0
* feat(TTS): Add queue flush option.

## 1.0.0
* chore: Update to 1.0.0

## 0.9.3
* fix: Platform interface version.

## 0.9.2
* feat(STT): Add recognition options.

## 0.9.1
* fix: pub.dev score.

## 0.9.0

* Initial release.
