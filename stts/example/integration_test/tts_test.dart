import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:stts/stts.dart';

import 'support/platform.dart';
import 'support/stream_recorder.dart';

const _shortText = 'Hello.';
const _longText =
    'This sentence is long enough to be paused, resumed and '
    'stopped while it is being spoken by the text to speech engine.';
const _speakTimeout = Duration(seconds: 30);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Tts tts;
  late StreamRecorder<TtsState> states;
  late StreamRecorder<TtsProgress> progress;
  var ready = false;

  // Returns false and skips the test when TTS can't be used on this device.
  Future<bool> ttsReady() async {
    if (!await tts.isSupported()) {
      return skipTest('TTS is not supported.');
    }
    if ((await tts.getVoices()).isEmpty) {
      return skipTest('No TTS voice available.');
    }
    return ready = true;
  }

  // Stop must mean silence. States alone can't tell, e.g. a Start of replayed
  // speech is deduplicated when already started.
  Future<void> expectNoAudio() async {
    if (!isAndroid) return;

    // Let the audio tail end.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    for (var i = 0; i < 6; i++) {
      expect(
        await TestHooks.isMusicActive(),
        isFalse,
        reason: 'Audio still playing after stop',
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  setUp(() {
    ready = false;
    tts = Tts();
    states = StreamRecorder(tts.onStateChanged);
    progress = StreamRecorder(tts.onProgress);
  });

  tearDown(() async {
    // Each test ends on Stop.
    await expectNoAudio();

    await tts.stop();
    await tts.dispose();
    await states.cancel();
    await progress.cancel();

    // An unsupported engine reports its initialisation error.
    if (ready) {
      expect(states.errors, isEmpty, reason: 'Unexpected TTS errors');
    }
  });

  testWidgets('lists languages and voices', (_) async {
    if (!await ttsReady()) return;

    final languages = await tts.getLanguages();
    expect(languages, isNotEmpty);

    final voices = await tts.getVoices();
    expect(voices, isNotEmpty);

    final language = voices.first.language;
    expect(await tts.getVoicesByLanguage(language), isNotEmpty);
  });

  testWidgets('sets language', (_) async {
    if (!await ttsReady()) return;

    final language = (await tts.getVoices()).first.language;
    await tts.setLanguage(language);

    expect((await tts.getLanguage()).toLowerCase(), language.toLowerCase());
  });

  testWidgets('voices have unique ids', (_) async {
    if (!await ttsReady()) return;

    final ids = (await tts.getVoices()).map((v) => v.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
  });

  // One installed voice per language, a few languages at most.
  Future<List<TtsVoice>> voicePerLanguage() async {
    final voices = <String, TtsVoice>{};
    for (final voice in await tts.getVoices()) {
      if (voice.languageInstalled && !voice.networkRequired) {
        voices.putIfAbsent(voice.language, () => voice);
      }
    }
    return voices.values.take(5).toList();
  }

  testWidgets('sets each language', (_) async {
    if (!await ttsReady()) return;

    for (final voice in await voicePerLanguage()) {
      await tts.setLanguage(voice.language);
      expect(
        (await tts.getLanguage()).toLowerCase(),
        voice.language.toLowerCase(),
      );
    }
  });

  testWidgets('sets each voice', (_) async {
    if (!await ttsReady()) return;

    for (final voice in await voicePerLanguage()) {
      await tts.setVoice(voice.id);
      expect(
        (await tts.getLanguage()).toLowerCase(),
        voice.language.toLowerCase(),
        reason: 'Voice ${voice.name} not selected',
      );
    }
  });

  testWidgets('normalizes language tag', (_) async {
    if (!await ttsReady()) return;

    final language = (await tts.getVoices()).first.language;
    await tts.setLanguage(language.replaceAll('-', '_').toLowerCase());

    expect(await tts.getLanguage(), language);
    expect(await tts.getVoicesByLanguage(language.toLowerCase()), isNotEmpty);
  }, skip: !isAndroid && !isIOS && !isMacOS);

  testWidgets('speaks: start then stop', (_) async {
    if (!await ttsReady()) return;

    await tts.start(_shortText);

    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
  });

  testWidgets('gives iOS methods only on iOS', (_) async {
    expect(tts.ios, isIOS ? isNotNull : isNull);
  });

  testWidgets('speaks with the application audio session', (_) async {
    if (!await ttsReady()) return;

    // Speaks and waits for the end, returns the index of the stop event.
    Future<int> speak([int from = 0]) async {
      await tts.start(_shortText);
      final started = await states.waitFor(TtsState.start, from: from);
      return states.waitFor(
        TtsState.stop,
        from: started,
        timeout: _speakTimeout,
      );
    }

    var stopped = await speak();

    // Changed after the speech ended by itself, without stop().
    await tts.ios!.setUseApplicationAudioSession(true);
    stopped = await speak(stopped);

    // Kept after stop(), which creates a new synthesizer.
    await tts.stop();
    stopped = await speak(stopped);

    // And back to the session managed by the system.
    await tts.ios!.setUseApplicationAudioSession(false);
    await speak(stopped);
  }, skip: !isIOS);

  testWidgets('add mode: stops once after all utterances', (_) async {
    if (!await ttsReady()) return;

    await tts.start('One.');
    await tts.start('Two.');
    await tts.start('Three.');

    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
    await states.eventsDuring(const Duration(seconds: 2));

    expect(states.events.where((s) => s == TtsState.stop), hasLength(1));
    expect(states.events.last, TtsState.stop);
  });

  testWidgets('add mode: honors pre and post silences', (_) async {
    if (!await ttsReady()) return;

    await tts.start(
      _shortText,
      options: const TtsOptions(
        preSilence: Duration(milliseconds: 300),
        postSilence: Duration(milliseconds: 300),
      ),
    );

    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
  });

  testWidgets('flush mode replaces current speech', (_) async {
    if (!await ttsReady()) return;

    await tts.start(_longText);
    final started = await states.waitFor(TtsState.start);

    await tts.start(
      _shortText,
      options: const TtsOptions(mode: TtsQueueMode.flush),
    );

    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
    final after = await states.eventsDuring(const Duration(seconds: 2));

    // Flushed speech doesn't end the session on its own.
    expect(states.events.where((s) => s == TtsState.stop), hasLength(1));
    expect(after, isNot(contains(TtsState.start)));
  });

  testWidgets('stop while speaking', (_) async {
    if (!await ttsReady()) return;

    await tts.start(_longText);
    await tts.start(_longText);
    final started = await states.waitFor(TtsState.start);

    await tts.stop();
    await states.waitFor(
      TtsState.stop,
      from: started,
      timeout: const Duration(seconds: 3),
    );

    // Nothing is left to speak.
    final after = await states.eventsDuring(const Duration(seconds: 3));
    expect(after, isNot(contains(TtsState.start)));
  });

  testWidgets('speaks again right after stop', (_) async {
    if (!await ttsReady()) return;

    await tts.start(_longText);
    await states.waitFor(TtsState.start);

    await tts.stop();
    await tts.start(_longText);
    await Future<void>.delayed(const Duration(seconds: 2));

    // The stopped speech doesn't end the new one.
    expect(states.events.last, TtsState.start, reason: '${states.events}');

    final restarted = states.events.length - 1;
    await tts.stop();
    await states.waitFor(
      TtsState.stop,
      from: restarted,
      timeout: const Duration(seconds: 3),
    );
  });

  testWidgets('pause and resume', (_) async {
    if (!await ttsReady()) return;

    await tts.start(_longText);
    final started = await states.waitFor(TtsState.start);
    await Future<void>.delayed(const Duration(seconds: 1));

    await tts.pause();
    final paused = await states.waitFor(TtsState.pause, from: started);

    // Paused speech doesn't end by itself.
    final whilePaused = await states.eventsDuring(const Duration(seconds: 1));
    expect(whilePaused, isNot(contains(TtsState.stop)));

    await tts.resume();
    final resumed = await states.waitFor(TtsState.start, from: paused);
    await states.waitFor(TtsState.stop, from: resumed, timeout: _speakTimeout);
  });

  testWidgets('resume without pause does not replay', (_) async {
    if (!await ttsReady()) return;

    await tts.start(_shortText);
    final started = await states.waitFor(TtsState.start);

    await tts.resume();

    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
    // A replay would still be playing right after Stop.
    await expectNoAudio();

    final after = await states.eventsDuring(const Duration(seconds: 2));
    expect(after, isNot(contains(TtsState.start)));
  });

  testWidgets('pause while idle does nothing', (_) async {
    if (!await ttsReady()) return;

    await tts.pause();
    await tts.resume();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(states.events, isEmpty);

    // Speaking still works, and doesn't stay paused.
    await tts.start(_shortText);
    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
    expect(states.events, isNot(contains(TtsState.pause)));
  });

  // Returns false and skips the test when words can't be reported.
  Future<bool> progressReady() async {
    if (!await ttsReady()) return false;
    if (isAndroid && await TestHooks.getSdkInt() < 26) {
      return skipTest('Word ranges need API 26.');
    }
    return true;
  }

  // Each event is a word of [text], in speaking order.
  void expectWordsOf(String text, List<TtsProgress> events) {
    expect(events, isNotEmpty, reason: 'No word reported');

    for (final event in events) {
      expect(event.text, text);
      expect(event.start, greaterThanOrEqualTo(0));
      expect(event.end, lessThanOrEqualTo(text.length));
      expect(event.word, text.substring(event.start, event.end));
      expect(event.word.trim(), isNotEmpty, reason: '$event');
    }

    final starts = events.map((e) => e.start).toList();
    expect(starts, orderedEquals([...starts]..sort()));
  }

  testWidgets('reports words being spoken', (_) async {
    if (!await progressReady()) return;

    await tts.start(_longText);

    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);

    expectWordsOf(_longText, progress.events);
    // The last word is reported.
    expect(progress.events.last.end, greaterThan(_longText.length - 10));
  });

  testWidgets('reports words against the whole text after resume', (_) async {
    if (!await progressReady()) return;

    await tts.start(_longText);
    final started = await states.waitFor(TtsState.start);
    // Pause in the middle of the text.
    await progress.waitUntil(() => progress.events.length >= 4);

    await tts.pause();
    final paused = await states.waitFor(TtsState.pause, from: started);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final beforeResume = progress.events.length;
    final lastStart = progress.events.last.start;

    await tts.resume();
    final resumed = await states.waitFor(TtsState.start, from: paused);
    await states.waitFor(TtsState.stop, from: resumed, timeout: _speakTimeout);

    final afterResume = progress.events.sublist(beforeResume);
    expectWordsOf(_longText, afterResume);
    // Speech goes on from the paused word, not from the start of the text.
    expect(afterResume.first.start, greaterThanOrEqualTo(lastStart));
  });

  testWidgets('reports words of each queued utterance', (_) async {
    if (!await progressReady()) return;

    const first = 'First sentence here.';
    const second = 'Second sentence there.';
    await tts.start(first);
    await tts.start(second);

    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);

    final texts = progress.events.map((e) => e.text).toSet().toList();
    expect(texts, [first, second]);
    expectWordsOf(
      first,
      progress.events.where((e) => e.text == first).toList(),
    );
    expectWordsOf(
      second,
      progress.events.where((e) => e.text == second).toList(),
    );
  });

  testWidgets('reports words after flushing several queued utterances', (
    _,
  ) async {
    if (!await progressReady()) return;

    for (var i = 0; i < 3; i++) {
      await tts.start(_longText);
    }
    final started = await states.waitFor(TtsState.start);
    await progress.waitUntil(() => progress.events.isNotEmpty);

    // Windows numbers streams from 1 again after a purge.
    const text = 'One two three four five six seven eight.';
    await tts.start(text, options: const TtsOptions(mode: TtsQueueMode.flush));
    final flushed = progress.events.length;

    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
    final after = await states.eventsDuring(const Duration(seconds: 2));

    expect(states.events.where((s) => s == TtsState.stop), hasLength(1));
    expect(after, isNot(contains(TtsState.start)));

    // Words of the flushed speech may still come right after the flush.
    final words = progress.events
        .skip(flushed)
        .where((e) => e.text == text)
        .toList();
    expectWordsOf(text, words);
    // Stop comes after the last word.
    expect(words.last.end, greaterThan(text.length - 10));
  });

  testWidgets('reports words of a flush right after stop', (_) async {
    if (!await progressReady()) return;

    await tts.start(_longText);
    final started = await states.waitFor(TtsState.start);
    await progress.waitUntil(() => progress.events.isNotEmpty);
    await tts.stop();

    // Windows numbers the stop and the next streams from 1 again.
    const text = 'One two three four five six seven eight.';
    await tts.start(text, options: const TtsOptions(mode: TtsQueueMode.flush));
    final restarted = await states.waitFor(TtsState.start, from: started + 1);
    await states.waitFor(
      TtsState.stop,
      from: restarted,
      timeout: _speakTimeout,
    );

    final words = progress.events.where((e) => e.text == text).toList();
    expectWordsOf(text, words);
    expect(words.last.end, greaterThan(text.length - 10));
  });

  testWidgets('reports words of a flush right after start', (_) async {
    if (!await progressReady()) return;

    // Not awaited: the flush comes before events of the first speech are handled.
    // Windows numbers the flushed and the new streams alike.
    final first = tts.start(_longText);
    const text = 'One two three four five six seven eight.';
    await tts.start(text, options: const TtsOptions(mode: TtsQueueMode.flush));
    await first;

    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
    final after = await states.eventsDuring(const Duration(seconds: 2));

    expect(states.events.where((s) => s == TtsState.stop), hasLength(1));
    expect(after, isNot(contains(TtsState.start)));

    final words = progress.events.where((e) => e.text == text).toList();
    expectWordsOf(text, words);
    // Stop comes after the last word.
    expect(words.last.end, greaterThan(text.length - 10));
  });

  testWidgets('flush while paused speaks the new text', (_) async {
    if (!await progressReady()) return;

    await tts.start(_longText);
    final started = await states.waitFor(TtsState.start);
    await progress.waitUntil(() => progress.events.isNotEmpty);

    await tts.pause();
    final paused = await states.waitFor(TtsState.pause, from: started);

    const text = 'One two three four five six seven eight.';
    await tts.start(text, options: const TtsOptions(mode: TtsQueueMode.flush));
    final resumed = await states.waitFor(TtsState.start, from: paused);
    await states.waitFor(TtsState.stop, from: resumed, timeout: _speakTimeout);

    final words = progress.events.where((e) => e.text == text).toList();
    expectWordsOf(text, words);
    expect(words.last.end, greaterThan(text.length - 10));
  });

  testWidgets('reports words of escaped text', (_) async {
    if (!await progressReady()) return;

    // Windows speaks XML, these are escaped.
    const text = 'Tom & Jerry <3 cheese > bread.';
    await tts.start(text);

    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);

    expectWordsOf(text, progress.events);
    expect(progress.events.map((e) => e.word), contains('Jerry'));
  });

  testWidgets('speaks again after dispose', (_) async {
    if (!await ttsReady()) return;

    await tts.dispose();
    await tts.start(_shortText);

    final started = await states.waitFor(TtsState.start);
    await states.waitFor(TtsState.stop, from: started, timeout: _speakTimeout);
  });

  testWidgets('first call after dispose waits for the new engine', (_) async {
    if (!await ttsReady()) return;

    // Back to an uninitialized engine.
    await tts.dispose();

    final languages = tts.getLanguages();
    expect(await languages.timeout(const Duration(seconds: 10)), isNotEmpty);
  });
}
