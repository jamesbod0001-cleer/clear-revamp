import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

class NotificationSettings {
  const NotificationSettings(this.preferences, this.available, {this.shopReminders = true});
  final Map<String, bool> preferences, available;
  /// Warm-lead reminders from shops the person showed interest in.
  final bool shopReminders;
  factory NotificationSettings.fromJson(Map<String, dynamic> json) => NotificationSettings(
    Map<String, bool>.from(json['preferences'] as Map), Map<String, bool>.from(json['available'] as Map), shopReminders: json['shopReminders'] != false);
}

final notificationSettingsProvider = FutureProvider<NotificationSettings>((ref) async {
  if (ref.watch(guestModeProvider)) return const NotificationSettings({'push': true, 'email': false, 'sms': false}, {'push': true, 'email': true, 'sms': true});
  final result = await runGrowth(ref.watch(growthRepositoryProvider), 'notificationGet');
  return NotificationSettings.fromJson(Map<String, dynamic>.from(result as Map));
});
