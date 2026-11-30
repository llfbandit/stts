/// Word being spoken in the current utterance.
class TtsProgress {
  const TtsProgress(this.text, this.start, this.end, this.word);

  /// The text of the utterance being spoken.
  final String text;

  /// Start index of [word] in [text].
  final int start;

  /// End index (exclusive) of [word] in [text].
  final int end;

  /// The word being spoken.
  final String word;
}
