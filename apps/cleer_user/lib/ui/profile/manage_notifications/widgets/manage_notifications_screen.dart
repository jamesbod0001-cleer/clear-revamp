import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth, failureText;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ManageNotificationsScreen extends HookConsumerWidget {
  const ManageNotificationsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(notificationSettingsProvider);
    final busy = useState(false);
    Future<void> save(String channel, bool enabled) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), channel == 'shops' ? 'shopRemindersSet' : 'notificationSet', {if (channel != 'shops') 'channel': channel, 'enabled': enabled});
        await ref.refresh(notificationSettingsProvider.future);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally { if (context.mounted) busy.value = false; }
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr.manageNotifications)),
      body: settings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(failureText(e)),
          TextButton(onPressed: () => ref.invalidate(notificationSettingsProvider), child: Text(tr.tryAgain))])),
        data: (s) => ListView(padding: const EdgeInsets.all(20), children: [
          Text(tr.notificationPreferencesExplanation),
          const SizedBox(height: 16),
          for (final channel in ['push', 'email', 'sms']) SwitchListTile(
            key: ValueKey('notification-$channel'), contentPadding: EdgeInsets.zero,
            title: Text(switch (channel) { 'push' => tr.pushNotifications, 'email' => tr.emailNotifications, _ => tr.sms }),
            subtitle: s.available[channel] == true ? null : Text(tr.notificationChannelUnavailable),
            value: s.preferences[channel] ?? false,
            onChanged: busy.value || s.available[channel] != true ? null : (value) => guestGuard(context, ref, () => save(channel, value)),
          ),
          const Divider(height: 32),
          SwitchListTile(
            key: const ValueKey('notification-shops'), contentPadding: EdgeInsets.zero,
            title: Text(tr.shopRemindersTitle),
            subtitle: Text(tr.shopRemindersHelp),
            value: s.shopReminders,
            onChanged: busy.value ? null : (value) => guestGuard(context, ref, () => save('shops', value)),
          ),
          if (busy.value) const LinearProgressIndicator(),
        ]),
      ),
    );
  }
}
