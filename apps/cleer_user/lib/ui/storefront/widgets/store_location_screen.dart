import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, myStorefrontProvider;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show currentPosition;
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The owner's settings for where buyers find the shop. Server: storefront-action `shopLocation` / `update`.
typedef ShopLocation = ({String? area, int? reachKm, bool offerPickup, bool inFind});

const sampleShopLocation = (area: 'Computer Village, Ikeja', reachKm: 5, offerPickup: true, inFind: true);

final shopLocationProvider = FutureProvider.autoDispose<ShopLocation>((ref) async {
  if (ref.watch(guestModeProvider)) return sampleShopLocation;
  final r = await ref.watch(storefrontRepositoryProvider).action('shopLocation');
  final j = r.getOrThrow();
  return (area: j['area'] as String?, reachKm: (j['reachKm'] as num?)?.toInt(), offerPickup: j['offerPickup'] == true, inFind: j['inFind'] == true);
});

/// Store-Location: shop area, how far items show in Find, whether the shop shows in Find, and pickup at the shop.
class StoreLocationScreen extends HookConsumerWidget {
  const StoreLocationScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(shopLocationProvider);
    final loaded = async.value;
    final area = useTextEditingController();
    final reach = useState<int?>(null);
    final pickup = useState(false);
    final inFind = useState(false);
    final busy = useState(false);
    final guest = ref.watch(guestModeProvider);
    useEffect(() {
      if (loaded != null) {
        area.text = loaded.area ?? '';
        reach.value = loaded.reachKm;
        pickup.value = loaded.offerPickup;
        inFind.value = loaded.inFind;
      }
      return null;
    }, [loaded]);

    void say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

    Future<bool> run(String action, Map<String, dynamic> payload) async {
      if (guest) return true;
      final r = await ref.read(storefrontRepositoryProvider).action(action, payload);
      return r.fold((_) => true, (f) {
        if (context.mounted) say(failureText(f));
        return false;
      });
    }

    // Showing the shop in Find shares the phone's approximate area (about 1 km); turning it off removes it.
    Future<void> setFind(bool on) async {
      busy.value = true;
      try {
        if (!on) {
          if (await run('setNearbyLocation', {'enabled': false})) inFind.value = false;
          return;
        }
        final position = guest ? const {'lat': 6.6, 'lng': 3.35} : await currentPosition();
        if (!context.mounted) return;
        if (position.isEmpty) return say(tr.nearbyLocationUnavailable);
        final ok = await run('setNearbyLocation', {
          'enabled': true,
          'latitude': double.parse((position['lat'] as num).toStringAsFixed(2)),
          'longitude': double.parse((position['lng'] as num).toStringAsFixed(2)),
        });
        if (ok) inFind.value = true;
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> save() async {
      busy.value = true;
      try {
        final ok = await run('update', {'city': area.text.trim(), 'reachKm': reach.value, 'offerPickup': pickup.value});
        if (!ok || !context.mounted) return;
        ref.invalidate(myStorefrontProvider);
        ref.invalidate(shopLocationProvider);
        say(tr.sellLocSaved);
        Navigator.of(context).maybePop();
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return FlowPage(
      title: tr.sellLocTitle,
      listenText: tr.sellLocSub,
      primaryKey: const Key('loc-save'),
      primaryLabel: tr.sellLocSave,
      onPrimary: loaded == null || busy.value ? null : save,
      children: [
        FlowHeading(tr.sellLocTitle, sub: tr.sellLocSub),
        if (async.isLoading && loaded == null)
          const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (async.hasError && loaded == null) RequestFailureView(error: async.error!, onRetry: () => ref.invalidate(shopLocationProvider)),
        if (loaded != null) ...[
          FlowLabel(tr.sellLocArea),
          TextField(key: const Key('loc-area'), controller: area, maxLength: 60, decoration: InputDecoration(hintText: tr.sellLocAreaHint, counterText: '')),
          const Gap(16),
          FlowLabel(tr.sellLocShowItems),
          KitSegments<int?>(
            key: const Key('loc-reach'),
            items: [(5, tr.sellLocWithin(5), null), (10, tr.sellLocWithin(10), null), (null, tr.sellLocAllCity, null)],
            value: reach.value,
            onChanged: (v) => reach.value = v,
          ),
          const Gap(6),
          Text(reach.value == null ? tr.sellLocAllCitySub : tr.sellLocWithinSub(reach.value!), style: Theme.of(context).textTheme.bodySmall),
          const Gap(16),
          KitCard(
            child: Column(children: [
              KitSwitchRow(key: const Key('loc-find'), title: tr.sellLocInFind, subtitle: tr.sellLocInFindSub, value: inFind.value, onChanged: busy.value ? null : setFind),
              const Divider(height: 20),
              KitSwitchRow(key: const Key('loc-pickup'), title: tr.sellLocPickup, subtitle: tr.sellLocPickupSub, value: pickup.value, onChanged: (v) => pickup.value = v),
            ]),
          ),
          const Gap(12),
          KitNote(text: tr.sellLocPrivate),
        ],
      ],
    );
  }
}
