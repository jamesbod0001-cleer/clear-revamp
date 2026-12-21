import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/business/tools/real_tools.dart';
import 'package:cleer/ui/bring/bring_screens.dart';
import 'package:cleer/ui/get_paid/get_paid_screens.dart';
import 'package:cleer/ui/business/tools/real_delivery_prices.dart';
import 'package:cleer/ui/business/tools/real_deal_picker.dart';
import 'package:cleer/ui/business/tools/real_promote.dart';
import 'package:cleer/ui/business/tools/open_store_first.dart';
import 'package:cleer/ui/common/page_note.dart';
import 'package:cleer/ui/support/widgets/ava_button.dart' show pushOverAppActions;
import 'package:cleer/ui/storefront/import/import_products_screen.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_links/widgets/create_payment_link_sheet.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/business/tools/biz_mode.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/business/tools/tool_screens_a.dart';
import 'package:cleer/ui/business/tools/tool_screens_b.dart';
import 'package:cleer/ui/business/tools/tools_data.dart';
import 'package:cleer/config/assets.gen.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/on_mint.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cleer/ui/business/tools/staff_tools.dart';
import 'package:cleer/ui/service/service_setup_screens.dart';
import 'package:cleer/ui/service/service_tools.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

export 'package:cleer/ui/business/tools/biz_mode.dart';

/// Tool pages have their own button along the bottom, so the floating Ava button is hidden while one is open
/// (it sat on top of Check, Send invite, See courier prices and the rest).
void _openTool(BuildContext context, Route<void> route) => pushOverAppActions(Navigator.of(context), route);

/// Opens a Business tools screen by its prototype key. The storefront lives here too.
void openBusinessTool(BuildContext context, String key) {
  if (key == 'store') {
    StorefrontRoute().push(context);
    return;
  }
  // Service sellers' bookings, orders and quotes run on the same screens in preview and for real.
  final container = ProviderScope.containerOf(context, listen: false);
  final service = serviceToolScreen(key, container.read(bizModeProvider));
  if (service != null) {
    _openTool(context, MaterialPageRoute<void>(builder: (_) => service));
    return;
  }
  // Signed-in sellers get the real tools; the prototype demos are for preview mode only.
  if (!container.read(guestModeProvider)) {
    _openRealTool(context, key);
    return;
  }
  final Widget screen = switch (key) {
    'auto' => const AutopilotToolScreen(),
    'paid' => const PaidWhenScreen(),
    'bring' => const BringRewardsScreen(),
    'today' => const TodayToolScreen(open: openBusinessTool),
    'customers' => const CustomersToolScreen(),
    'promote' => const PromoteToolScreen(),
    'supplier' => const SupplierToolScreen(),
    'pre' => const PreOrderToolScreen(),
    'voice' => const VoiceListingToolScreen(),
    'warn' => const BuyerWarningsToolScreen(),
    'stock' => const StockToolScreen(),
    'books' => const BooksToolScreen(),
    'statement' => const StatementToolScreen(),
    'staff' => const StaffToolScreen(),
    'booking' => const BookingToolScreen(),
    'quote' => const QuoteToolScreen(),
    'job' => const JobToolScreen(),
    'deliver' => const DeliverToolScreen(),
    'crypto' => const CryptoToolScreen(),
    'split' => const SplitToolScreen(),
    'plans' => const PlansToolScreen(),
    'delivery' => const DeliveryPricesToolScreen(),
    'track' => const TrackToolScreen(),
    _ => const SizedBox.shrink(),
  };
  _openTool(context, MaterialPageRoute<void>(builder: (_) => screen));
}

/// Tools that run on real data for signed-in sellers, in the hub's order. USDT isn't built yet,
/// so signed-in sellers don't see it.
const realToolKeys = {'import', 'store', 'today', 'paid', 'customers', 'bring', 'staff', 'voice', 'promote', 'supplier', 'pre', 'warn', 'stock', 'delivery', 'track', 'split', 'books', 'statement', 'booking', 'plans', 'quote', 'job', 'deliver'};

void _openRealTool(BuildContext context, String key) {
  // These tools live inside another page. The hint says where, and stays until it is read and closed
  // (or 12 seconds), in the seller's language.
  void hint(String text, VoidCallback go) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 12), showCloseIcon: true));
    go();
  }

  Widget? screen;
  switch (key) {
    case 'import':
      // Products go into the shop, so a seller without one is told to open it first.
      withStorefront(context, () => openImportProducts(context));
    case 'auto':
      screen = const RealAutopilotScreen();
    case 'today':
      screen = const RealTodayScreen();
    case 'paid':
      screen = const PaidWhenScreen();
    case 'bring':
      screen = const BringRewardsScreen();
    case 'customers':
      screen = const RealCustomersScreen();
    case 'staff':
      withStorefront(context, () => _openTool(context, MaterialPageRoute<void>(builder: (_) => const RealStaffScreen())));
    case 'warn':
      screen = const RealCheckBuyerScreen();
    case 'promote':
      screen = const RealPromoteScreen();
    case 'supplier':
      // Send funds holds the money until the buyer confirms the stock arrived. Paying in stages is for services only.
      hint(tr.bizHintSupplierEscrow, () => CreateAgreementRoute(type: AgreementType.send).push(context));
    case 'voice' || 'pre' || 'stock' || 'booking':
      // These live in the storefront. A seller without one is told to open it first, not sent to a locked page.
      final text = switch (key) {
        'voice' => tr.bizHintVoiceListing,
        'pre' => tr.bizHintPreOrderListing,
        'booking' => tr.bizHintBookingListing,
        _ => tr.bizHintStockListing,
      };
      // Voice, pre-orders and bookings open the new-listing form already set up; stock is changed on each product.
      withStorefront(context, () => key == 'stock' ? hint(text, () => StorefrontRoute().push(context)) : context.push('${StorefrontRoute().location}?add=$key'));
    case 'delivery':
      screen = const RealDeliveryPricesScreen();
    case 'track' || 'split' || 'job' || 'deliver':
      screen = RealDealPickerScreen(toolKey: key);
    case 'books':
      const BusinessBooksRoute().push(context);
    case 'statement':
      const StatementsRoute().push(context);
    case 'plans':
      CreatePaymentLinkSheet.show(context, startAsMonthlyRetainer: true);
    case 'quote':
      CreateAgreementRoute(type: AgreementType.request).push(context);
  }
  if (screen != null) _openTool(context, MaterialPageRoute<void>(builder: (_) => screen!));
}

/// Profile → Business tools. Laid out like the prototype's hub: greeting, business type, Autopilot, then the three
/// everyday tools for the business type and More tools, which opens the rest in the same grid.
class BusinessToolsScreen extends HookConsumerWidget {
  const BusinessToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allTools = useState(false);
    final mode = ref.watch(bizModeProvider);
    final def = modeDefs[mode]!;
    final flow = autoFlows[mode]!;
    final user = ref.watch(userProfileProvider).value;
    final first = (user?.firstName ?? '').trim(),
        last = (user?.lastName ?? '').trim();
    final initials = [
      first,
      last,
    ].where((s) => s.isNotEmpty).map((s) => s[0].toUpperCase()).join();
    final hour = DateTime.now().hour;
    final part = hour < 12 ? 'morning' : (hour < 17 ? 'afternoon' : 'evening');
    final guest = ref.watch(guestModeProvider);
    final shown = [
      ...def.$2.split(' ').where((k) => guest || realToolKeys.contains(k)),
      // Bringing products in from other apps is for signed-in sellers of goods.
      if (!guest && mode == BizMode.products) 'import',
    ];
    // Prototype v2: three tools, then More tools; opened, every tool and Show fewer.
    const firstTools = 3;
    final folded = !allTools.value && shown.length > firstTools + 1;
    final cards = <Widget>[
      for (final k in folded ? shown.take(firstTools) : shown) _ToolCard(toolKey: k, guest: guest),
      if (folded)
        _MoreCard(key: const ValueKey('tools-more'), title: tr.toolsMore, sub: tr.toolsMoreSub(shown.length - firstTools), icon: PhosphorIconsBold.dotsThreeCircle, onTap: () => allTools.value = true)
      else if (shown.length > firstTools + 1)
        _MoreCard(key: const ValueKey('tools-fewer'), title: tr.toolsFewer, sub: '', icon: PhosphorIconsBold.caretUp, onTap: () => allTools.value = false),
    ];
    final rules = [
      if (!guest)
        for (final rule in realRules()) ref.watch(realRuleProvider(rule.$1)),
    ];
    final rulesOn = guest ? 3 : rules.where((rule) => rule.value == true).length;
    final checkingRules = !guest && rules.any((rule) => !rule.hasValue || rule.hasError);
    final autoOn = rulesOn > 0;
    final autoHead = guest ? flow.head : realAutoHeadline(mode);
    final autoSub = guest ? flow.sub : checkingRules ? 'Open Autopilot to check your rules.' : tr.bizAutoRulesOn(rulesOn);

    return Scaffold(
      backgroundColor: PC.page,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 34),
              children: [
                Row(
                  children: [
                    InkResponse(
                      onTap: () => Navigator.of(context).maybePop(),
                      radius: 22,
                      child: const PhosphorIcon(
                        PhosphorIconsRegular.arrowLeft,
                        size: 22,
                        color: PC.ink,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Assets.icons.cleerPrimaryLogo.svg(height: 22),
                    const Spacer(),
                    const PageNoteHelpButton(id: 'tools'),
                    // Sample names are for preview only. A signed-in seller sees their own initials, or a plain icon.
                    if (guest || initials.isNotEmpty)
                      PAvatar(
                        initials.isEmpty ? def.$4 : initials,
                        bg: PC.brandTint,
                        size: 36,
                      )
                    else
                      Container(
                        width: 36,
                        height: 36,
                        decoration: const BoxDecoration(color: PC.brandTint, shape: BoxShape.circle),
                        child: const Center(child: PhosphorIcon(PhosphorIconsBold.user, size: 18, color: PC.brand)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  first.isNotEmpty ? 'Good $part, $first' : guest ? 'Good $part, ${def.$3}' : 'Good $part',
                  style: pt(14, c: PC.slate),
                ),
                const SizedBox(height: 4),
                Text(
                  tr.businessToolsTitle,
                  style: pt(26, w: w6, c: PC.navy, ls: -.02),
                ),
                const SizedBox(height: 12),
                PageNote(id: 'tools', text: tr.noteTools, bottomGap: 4),
                const SizedBox(height: 4),
                if (!guest) const StaffShopsCard(),
                PPills(
                  labels: [for (final m in BizMode.values) modeDefs[m]!.$1],
                  index: mode.index,
                  onPick: (i) {
                    allTools.value = false;
                    ref.read(bizModeProvider.notifier).choose(BizMode.values[i]);
                  },
                ),
                const SizedBox(height: 16),
                if (mode == BizMode.services || mode == BizMode.contractors) const ServiceSetupCard(),
                DecoratedBox(decoration: HeroCard.decoration(radius: 20), child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => openBusinessTool(context, 'auto'),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: OnMint(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: autoOn ? AppColors.primary : AppColors.onHeroDisabled,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                autoOn ? 'Autopilot is on' : checkingRules ? 'Check Autopilot' : 'Autopilot is off',
                                style: pt(13, w: w6, c: autoOn ? AppColors.onHero : PC.navySub),
                              ),
                              const Spacer(),
                              const PhosphorIcon(
                                PhosphorIconsBold.caretRight,
                                size: 16,
                                color: PC.navySub,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            autoHead,
                            style: pt(20, w: w6, c: AppColors.onHero, ls: -.01, h: 1.25),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            autoSub,
                            style: pt(13, c: PC.navyText, h: 1.45),
                          ),
                        ],
                      )),
                    ),
                  ),
                )),
                const SizedBox(height: 16),
                for (var i = 0; i < cards.length; i += 2)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: cards[i]),
                          const SizedBox(width: 10),
                          Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox.shrink()),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What a tile promises a signed-in seller where the preview's wording describes more than the app does.
const realToolSubtitles = {
  'supplier': 'Pay when the stock arrives',
  'books': 'Sales, expenses, profit',
};

/// More tools / Show fewer: a tile like the tools, without a tool behind it.
class _MoreCard extends StatelessWidget {
  const _MoreCard({super.key, required this.title, required this.sub, required this.icon, required this.onTap});
  final String title, sub;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: PC.line)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 118),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: PC.brandTint, borderRadius: BorderRadius.circular(11)),
              child: Center(child: PhosphorIcon(icon, size: 21, color: PC.brand)),
            ),
            const SizedBox(height: 10),
            Text(title, style: pt(14, w: w6, c: PC.navy, h: 1.25)),
            if (sub.isNotEmpty) ...[const SizedBox(height: 10), Text(sub, style: pt(12, c: PC.slate, h: 1.35))],
          ]),
        ),
      ),
    ),
  );
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.toolKey, required this.guest});
  final String toolKey;
  final bool guest;
  @override
  Widget build(BuildContext context) {
    final d = toolDefs[toolKey]!;
    // Tools added after the prototype carry their words in the app's languages.
    final t = switch (toolKey) {
      'paid' => (tr.sellPaidTitle, tr.sellPaidHubSub, d.$3),
      'bring' => (tr.sellBringTitle, tr.sellBringHubSub, d.$3),
      'import' => (tr.toolImportTitle, tr.toolImportSub, d.$3),
      _ => (d.$1, guest ? d.$2 : realToolSubtitles[toolKey] ?? d.$2, d.$3),
    };
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: PC.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openBusinessTool(context, toolKey),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 118),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: PC.brandTint,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Center(
                    child: PhosphorIcon(t.$3, size: 21, color: PC.brand),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  t.$1,
                  style: pt(14, w: w6, c: PC.navy, h: 1.25),
                ),
                const SizedBox(height: 10),
                Text(t.$2, style: pt(12, c: PC.slate, h: 1.35)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
