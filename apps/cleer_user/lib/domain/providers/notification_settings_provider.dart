import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

class NotificationSettings {
  const NotificationSettings(this.preferences, this.available, {this.shopReminders = true, this.hideDetails = false, this.reminders = defaultReminders, this.events = defaultEvents});
  /// Prototype v2 per-event switches: 'delivery', 'chat' and 'offers'. Money notices have no switch: they always go.
  final Map<String, bool> events;
  static const defaultEvents = {'delivery': true, 'chat': true, 'offers': false};
  final Map<String, bool> preferences, available;
  /// "Hide notification details": a push then says only that there is an update.
  final bool hideDetails;
  /// Back-3-Reminders switches: 'suggestions' (dates and suggestions) and 'quietHours'.
  final Map<String, bool> reminders;
  static const defaultReminders = {'suggestions': true, 'quietHours': true};
  /// Warm-lead reminders from shops the person showed interest in.
  final bool shopReminders;
  factory NotificationSettings.fromJson(Map<String, dynamic> json) => NotificationSettings(
    {for (final e in (json['preferences'] as Map).entries) if (e.value is bool && e.key != 'hideDetails') '${e.key}': e.value as bool}, Map<String, bool>.from(json['available'] as Map), shopReminders: json['shopReminders'] != false, hideDetails: json['hideDetails'] == true,
    reminders: json['reminders'] is Map ? {...defaultReminders, ...Map<String, bool>.from(json['reminders'] as Map)} : defaultReminders,
    events: json['events'] is Map ? {...defaultEvents, for (final e in (json['events'] as Map).entries) if (e.value is bool) '${e.key}': e.value as bool} : defaultEvents);
}

final notificationSettingsProvider = FutureProvider<NotificationSettings>((ref) async {
  // Email and SMS become available when the address or number is verified, which happens on another page.
  rereadOnChange(ref);
  if (ref.watch(guestModeProvider)) return const NotificationSettings({'push': true, 'email': false, 'sms': false}, {'push': true, 'email': true, 'sms': true});
  final result = await runGrowth(ref.watch(growthRepositoryProvider), 'notificationGet');
  return NotificationSettings.fromJson(Map<String, dynamic>.from(result as Map));
});
