import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth, failureText;
import 'package:cleer/ui/home/home/widgets/setup_checklist_card.dart' show pushPermissionAskerProvider, pushSupportedProvider;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/home/reminders/reminders_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp/connect_whatsapp_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ManageNotificationsScreen extends HookConsumerWidget {
  const ManageNotificationsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(notificationSettingsProvider);
    final busy = useState(false);
    // The switch being saved shows its new position at once, not after the save and the re-read (two trips on a slow
    // network). None of these is about money. If the save fails, it goes back to what the server has.
    final pending = useState<(String, bool)?>(null);
    bool shown(String channel, bool saved) => pending.value?.$1 == channel ? pending.value!.$2 : saved;
    // A browser has no device to push to, so the switch must not read as on there.
    final pushHere = ref.watch(pushSupportedProvider);
    bool usable(NotificationSettings s, String channel) => s.available[channel] == true && (channel != 'push' || pushHere);
    Future<void> save(String channel, bool enabled) async {
      if (busy.value) return;
      busy.value = true;
      pending.value = (channel, enabled);
      try {
        // Turning push on in the phone app: the phone must allow Cleer's alerts first, or nothing would ever arrive.
        if (channel == 'push' && enabled && pushHere && !await ref.read(pushPermissionAskerProvider)()) {
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.pushAllowInPhoneSettings)));
          return;
        }
        final event = channel.startsWith('event:') ? channel.substring(6) : null;
        if (event != null) {
          await runGrowth(ref.read(growthRepositoryProvider), 'notificationEventSet', {'key': event, 'enabled': enabled});
        } else {
          await runGrowth(ref.read(growthRepositoryProvider), channel == 'shops' ? 'shopRemindersSet' : 'notificationSet', {if (channel != 'shops') 'channel': channel, 'enabled': enabled});
        }
        ref.invalidate(notificationSettingsProvider);
        await ref.read(notificationSettingsProvider.future);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) {
          busy.value = false;
          pending.value = null;
        }
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr.manageNotifications)),
      body: settings.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(failureText(e)),
          TextButton(onPressed: () => ref.invalidate(notificationSettingsProvider), child: Text(tr.tryAgain))])),
        data: (s) => ListView(padding: const EdgeInsets.all(20), children: [
          // Back-3-Reminders: what is coming up, suggestions and quiet hours.
          ListTile(
            key: const ValueKey('notification-reminders'), contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_note_outlined),
            title: Text(tr.buy2RemTitle),
            subtitle: Text(tr.buy2RemEntrySub),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => RemindersScreen.open(context),
          ),
          const Divider(height: 24),
          // Prototype v2: what Cleer tells you about. Money always goes; the rest can be turned off.
          Text(tr.pfxNotifMoneyGroup, style: Theme.of(context).textTheme.titleSmall),
          SwitchListTile(
            key: const ValueKey('notification-event-money'), contentPadding: EdgeInsets.zero,
            title: Text(tr.pfxNotifMoney),
            subtitle: Text('${tr.pfxNotifRequired} · ${tr.pfxNotifMoneySub}'),
            value: true,
            onChanged: null,
          ),
          for (final (key, title, sub) in [('delivery', tr.pfxNotifDelivery, tr.pfxNotifDeliverySub), ('chat', tr.pfxNotifChat, tr.pfxNotifChatSub), ('offers', tr.pfxNotifOffers, tr.pfxNotifOffersSub)])
            SwitchListTile(
              key: ValueKey('notification-event-$key'), contentPadding: EdgeInsets.zero,
              title: Text(title),
              subtitle: Text(sub),
              value: shown('event:$key', s.events[key] ?? false),
              onChanged: busy.value ? null : (value) => guestGuard(context, ref, () => save('event:$key', value)),
            ),
          const Divider(height: 24),
          Text(tr.notificationPreferencesExplanation),
          const SizedBox(height: 16),
          for (final channel in ['push', 'email', 'sms']) SwitchListTile(
            key: ValueKey('notification-$channel'), contentPadding: EdgeInsets.zero,
            title: Text(switch (channel) { 'push' => tr.pushNotifications, 'email' => tr.emailNotifications, _ => tr.sms }),
            subtitle: channel == 'push' && !pushHere ? Text(tr.pushOnlyInMobileApp) : usable(s, channel) ? null : Text(tr.notificationChannelUnavailable),
            value: usable(s, channel) && shown(channel, s.preferences[channel] ?? false),
            onChanged: busy.value || !usable(s, channel) ? null : (value) => guestGuard(context, ref, () => save(channel, value)),
          ),
          const Divider(height: 32),
          const WhatsAppConnectionTile(),
          const Divider(height: 32),
          SwitchListTile(
            key: const ValueKey('notification-shops'), contentPadding: EdgeInsets.zero,
            title: Text(tr.shopRemindersTitle),
            subtitle: Text(tr.shopRemindersHelp),
            value: shown('shops', s.shopReminders),
            onChanged: busy.value ? null : (value) => guestGuard(context, ref, () => save('shops', value)),
          ),
          if (busy.value) const LinearProgressIndicator(),
        ]),
      ),
    );
  }
}
