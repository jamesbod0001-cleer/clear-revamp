import 'package:amplify_flutter/amplify_flutter.dart';

/// Reads every page of a list query. A filtered list without an index scans the table a page at a time, so
/// matching rows can sit on any page and an empty page does not mean the end.
Future<List<T>> fetchAllPages<T extends Model>(
  Future<PaginatedResult<T>> Function(String? nextToken) fetchPage,
) async {
  final rows = <T>[];
  final seen = <String>{};
  String? token;
  do {
    final page = await fetchPage(token);
    rows.addAll(page.items.whereType<T>());
    token = page.nextToken;
  } while (token != null && token.isNotEmpty && seen.add(token));
  return rows;
}
