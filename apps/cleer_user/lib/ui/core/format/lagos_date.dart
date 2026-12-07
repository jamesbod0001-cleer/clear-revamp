/// Today's date in Lagos (UTC+1, no daylight saving). Deal dates are Lagos calendar days: the server refuses a day
/// that has already ended there, so a phone abroad must not offer its own "today" when Lagos is already on tomorrow.
DateTime lagosToday([DateTime? now]) {
  final lagos = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 1));
  return DateTime(lagos.year, lagos.month, lagos.day);
}

/// [picked] if it is still a valid deal date in Lagos, otherwise Lagos today (a date picker can't open before its first day).
DateTime notBeforeLagosToday(DateTime? picked) {
  final first = lagosToday();
  return picked == null || picked.isBefore(first) ? first : picked;
}
