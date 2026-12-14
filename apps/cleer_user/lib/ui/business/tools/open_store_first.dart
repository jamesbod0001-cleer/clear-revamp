import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/ui/core/localization/tr.dart';

const openStoreFirstTitle = 'Open your storefront first';
const openStoreFirstBody =
    'Products, pre-orders, stock, bookings and staff all live in your storefront. With a verified ID and a payout bank you can open it today.';

/// Says a tool needs a storefront, with the way to open one. Used inside a tool screen.
class OpenStoreFirstNote extends StatelessWidget {
  const OpenStoreFirstNote({super.key});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        const PNote(tone: PTone.amber, icon: PhosphorIconsFill.storefront, title: openStoreFirstTitle, body: openStoreFirstBody),
        const SizedBox(height: 10),
        PBtn('Open my storefront', expand: false, kind: PBtnKind.mint, onTap: () => StorefrontRoute().push(context)),
      ]);
}

class _OpenStoreFirstSheet extends StatelessWidget {
  const _OpenStoreFirstSheet();
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(openStoreFirstTitle, style: pt(20, w: w6, c: PC.navy)),
        const SizedBox(height: 8),
        Text(openStoreFirstBody, style: pt(14, c: PC.slate, h: 1.45)),
        const SizedBox(height: 18),
        PBtn('Open my storefront', expand: false, kind: PBtnKind.mint, onTap: () {
          final router = GoRouter.of(context);
          Navigator.of(context).pop();
          router.push(StorefrontRoute().location);
        }),
        const SizedBox(height: 8),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr.notNow)),
        const SizedBox(height: 8),
      ]);
}

/// Runs [go] when the signed-in seller has a storefront. Without one they are told to open it first and shown how.
/// If the shop can't be checked right now, [go] runs anyway: the storefront page shows its own error and retry.
Future<void> withStorefront(BuildContext context, VoidCallback go) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final sub = container.listen<Future<Storefront?>>(myStorefrontProvider.future, (_, _) {});
  Storefront? store;
  try {
    store = await sub.read();
  } catch (_) {
    if (context.mounted) go();
    return;
  } finally {
    sub.close();
  }
  if (!context.mounted) return;
  if (store != null) return go();
  await CustomBottomSheet.show<void>(context: context, child: const _OpenStoreFirstSheet());
}
