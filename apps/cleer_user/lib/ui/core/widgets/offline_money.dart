import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Nothing that moves money happens offline (Edge-Offline): releasing, accepting a deal or paying.
enum OfflineMoney { release, accept, pay }

String offlineMoneyText(OfflineMoney kind) => switch (kind) {
      OfflineMoney.release => tr.xtraOfflineRelease,
      OfflineMoney.accept => tr.xtraOfflineAccept,
      OfflineMoney.pay => tr.xtraOfflinePay,
    };

/// The notice above a money button while the phone is offline. Shows nothing when online.
class OfflineMoneyNotice extends ConsumerWidget {
  const OfflineMoneyNotice(this.kind, {super.key});
  final OfflineMoney kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(isOfflineProvider)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KitBanner(
        key: ValueKey('offline-money-${kind.name}'),
        tone: KitTone.warn,
        title: tr.xtraOfflineTitle,
        text: offlineMoneyText(kind),
      ),
    );
  }
}

/// True (and says why) when the phone is offline, so the caller stops before anything moves money.
bool blockedOffline(BuildContext context, WidgetRef ref, OfflineMoney kind) {
  if (!ref.read(isOfflineProvider)) return false;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(offlineMoneyText(kind))));
  return true;
}
