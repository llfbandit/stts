/// Progress of the utterance being spoken: the range of the next spoken word.
///
/// Indexes are UTF-16 code unit indexes, like [String] indexes.
class TtsProgress {
  /// The text of the utterance being spoken, as given to start().
  final String text;

  /// Start index of [word] in [text].
  final int start;

  /// End index (exclusive) of [word] in [text].
  final int end;

  const TtsProgress({
    required this.text,
    required this.start,
    required this.end,
  });

  /// The word being spoken.
  String get word => text.substring(start, end);

  /// Map progress from platform value.
  factory TtsProgress.fromMap(Map map) {
    return TtsProgress(
      text: map['text'] as String,
      start: map['start'] as int,
      end: map['end'] as int,
    );
  }

  @override
  String toString() => 'TtsProgress(start: $start, end: $end, word: $word)';
}
