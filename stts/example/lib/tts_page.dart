import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:stts/stts.dart';

class TtsPage extends StatefulWidget {
  const TtsPage({super.key});

  @override
  State<TtsPage> createState() => _TtsPageState();
}

class _TtsPageState extends State<TtsPage> {
  final _tts = Tts();
  final _texts = [
    'Bonjour à tous!',
    'Bienvenue à cette démonstration.',
    '1 2 3, un deux trois.',
    'Cocorico!',
  ];
  final _lang = 'fr-FR';
  StreamSubscription<TtsState>? _stateSubscription;
  TtsState _ttsState = TtsState.stop;
  StreamSubscription<TtsProgress>? _progressSubscription;
  TtsProgress? _progress;

  double _pitch = 1.0; // 0.0 - 2.0
  double _rate = 1.0; // 0.1 - 10.0
  double _volume = 1.0; // 0.0 - 1.0

  @override
  void initState() {
    super.initState();

    _tts.getLanguages().then((languages) {
      debugPrint('Supported languages: $languages');

      if (languages.contains(_lang)) {
        _tts.setLanguage(_lang).then((_) {
          _tts.getLanguage().then((lang) {
            debugPrint('Current language: $lang');
          });
        });
      }
    });

    _tts.getVoices().then((voices) {
      debugPrint('Available voices: $voices');
    });

    _tts.getVoicesByLanguage(_lang).then((voices) {
      debugPrint('Available voices for $_lang: $voices');
    });

    _stateSubscription = _tts.onStateChanged.listen(
      (ttsState) {
        setState(() {
          _ttsState = ttsState;
          if (ttsState == TtsState.stop) _progress = null;
        });
      },
      onError: (err) {
        debugPrint(err.toString());
      },
    );

    _progressSubscription = _tts.onProgress.listen((progress) {
      setState(() => _progress = progress);
    });
  }

  @override
  void dispose() {
    super.dispose();

    _stateSubscription?.cancel();
    _progressSubscription?.cancel();
    _tts.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Text to speech')),
      body: Center(
        child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Pitch'),
                  SizedBox(
                    width: constraints.maxWidth / 2,
                    child: Slider(
                      value: _pitch,
                      min: 0.0,
                      max: 2.0,
                      label: _pitch.round().toString(),
                      onChanged: (double value) {
                        _tts.setPitch(value);
                        setState(() => _pitch = value);
                      },
                    ),
                  ),
                  Text(_pitch.toStringAsFixed(2)),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Rate'),
                  SizedBox(
                    width: constraints.maxWidth / 2,
                    child: Slider(
                      value: _rate,
                      min: 0.1,
                      max: 10.0,
                      label: _rate.round().toString(),
                      onChanged: (double value) {
                        _tts.setRate(value);
                        setState(() => _rate = value);
                      },
                    ),
                  ),
                  Text(_rate.toStringAsFixed(2)),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Volume'),
                  SizedBox(
                    width: constraints.maxWidth / 2,
                    child: Slider(
                      value: _volume,
                      min: 0.0,
                      max: 1.0,
                      label: _volume.round().toString(),
                      onChanged: (double value) {
                        _tts.setVolume(value);
                        setState(() => _volume = value);
                      },
                    ),
                  ),
                  Text(_volume.toStringAsFixed(2)),
                ],
              ),
              SizedBox(height: 50),
              SizedBox(height: 50, child: _buildProgress(context)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_ttsState == TtsState.pause) ...[
                    TextButton(
                      onPressed: () => _tts.resume(),
                      child: Text('Resume'),
                    ),
                  ],
                  if (_ttsState == TtsState.start) ...[
                    TextButton(
                      onPressed: () => _tts.pause(),
                      child: Text('Pause'),
                    ),
                  ],
                  if (_ttsState == TtsState.stop) ...[
                    TextButton(
                      onPressed: () async {
                        for (var text in _texts) {
                          await _tts.start(text);
                        }
                      },
                      child: Text('Start'),
                    ),
                  ],
                  if (_ttsState == TtsState.start ||
                      _ttsState == TtsState.pause) ...[
                    TextButton(
                      onPressed: () => _tts.stop(),
                      child: Text('Stop'),
                    ),
                  ],
                ],
              ),
            ],
          );
        }),
      ),
    );
  }

  // Highlights the word being spoken.
  Widget _buildProgress(BuildContext context) {
    final progress = _progress;
    if (progress == null) return const SizedBox.shrink();

    final text = progress.text;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: text.substring(0, progress.start)),
          TextSpan(
            text: progress.word,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            ),
          ),
          TextSpan(text: text.substring(progress.end)),
        ],
      ),
    );
  }
}
