/// A universal exception for when the backend returns a "Success" 200 OK
/// but with GraphQL errors inside.
class BackendException implements Exception {
  final String message;
  final String? code; // e.g., "LimitExceededException"
  final String? recoverySuggestion;

  BackendException(this.message, {this.code, this.recoverySuggestion});

  /// Server functions refuse with "CODE|Sentence for the customer". The sentence becomes the message and the
  /// code is kept apart, so the code never reaches the screen.
  factory BackendException.fromServer(String raw) {
    final match = _coded.firstMatch(raw);
    if (match == null) return BackendException(raw);
    return BackendException(match.group(2)!.trim(), code: match.group(1));
  }

  static final _coded = RegExp(r'^([A-Za-z0-9][A-Za-z0-9_:]*)\|(.*)$', dotAll: true);

  @override
  String toString() => 'BackendException: $message';
}
