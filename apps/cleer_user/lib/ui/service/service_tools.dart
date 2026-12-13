import 'package:cleer/ui/business/tools/biz_mode.dart';
import 'package:cleer/ui/service/service_booking_screens.dart';
import 'package:cleer/ui/service/service_staged_screens.dart';
import 'package:flutter/widgets.dart';

/// The service-seller screens behind Business tools keys, for preview and signed-in sellers alike (each screen shows
/// samples only in preview). Null when the key isn't one of them in this business mode.
Widget? serviceToolScreen(String key, BizMode mode) {
  final service = mode == BizMode.services || mode == BizMode.contractors;
  if (!service) return null;
  return switch (key) {
    'today' => const SvcTodayScreen(),
    'booking' => const SvcBookingsScreen(),
    'quote' => const SvcQuoteScreen(),
    _ => null,
  };
}
