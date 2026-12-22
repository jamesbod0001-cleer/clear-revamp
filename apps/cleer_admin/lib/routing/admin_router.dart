import 'package:cleer_admin/ui/pages/vendor_ai_page.dart';
import 'package:cleer_admin/ui/pages/search_page.dart';
import 'package:cleer_admin/ui/pages/stores_page.dart';
import 'package:cleer_admin/ui/pages/whatsapp_sales_page.dart';
import 'package:cleer_admin/ui/pages/whatsapp_exceptions_page.dart';
import 'package:cleer_admin/ui/pages/notices_page.dart';
import 'package:cleer_admin/ui/pages/pay_codes_page.dart';
import 'package:cleer_admin/ui/pages/customers_page.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/data/staff_rules.dart';
import 'package:cleer_admin/ui/pages/cancellations_page.dart';
import 'package:cleer_admin/ui/pages/access_security_page.dart';
import 'package:cleer_admin/ui/pages/deliveries_page.dart';
import 'package:cleer_admin/ui/pages/disputes_page.dart';
import 'package:cleer_admin/ui/pages/exceptions_page.dart';
import 'package:cleer_admin/ui/pages/overview_page.dart';
import 'package:cleer_admin/ui/pages/risk_page.dart';
import 'package:cleer_admin/ui/pages/support_page.dart';
import 'package:cleer_admin/ui/pages/team_page.dart';
import 'package:cleer_admin/ui/pages/transactions_page.dart';
import 'package:cleer_admin/ui/pages/verification_page.dart';
import 'package:cleer_admin/ui/pages/integrity_page.dart';
import 'package:cleer_admin/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Nav item → path → permission needed to see it. Server enforces the same permissions on every call.
/// [group] is the small heading the item sits under in the side menu.
class NavItem {
  NavItem(this.path, this.label, this.icon, this.permission, {this.group = ''});
  final String path, label, group;
  final IconData icon;
  final String? permission; // null = every staff member

  bool visibleTo(StaffSession session) => switch (path) {
    '/disputes' => ['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'].any(session.can),
    '/deliveries' => ['delivery.manage', 'risk.manage'].any(session.can),
    '/vendor-ai' => session.role == 'SUPER_ADMIN' && session.can('team.manage'),
    '/team' => ['team.manage', 'audit.read'].any(session.can),
    '/stores' => ['customers.read', 'account.actions', 'risk.manage'].any(session.can),
    // The case list is open to all staff; the emergency switches page only to those who manage the team.
    '/whatsapp-exceptions' => true,
    _ => permission == null || session.can(permission!),
  };
}

/// The side menu, in the order it is shown. Items with the same [NavItem.group] sit under one heading.
final navItems = [
  NavItem('/overview', 'Overview', Icons.space_dashboard_outlined, null, group: 'Today'),
  NavItem('/notices', 'Service notices', Icons.campaign_outlined, null, group: 'Today'),
  NavItem('/customers', 'Customers', Icons.people_outline, 'customers.read', group: 'Customers'),
  NavItem('/support', 'Support', Icons.support_agent, 'support.reply', group: 'Customers'),
  NavItem('/disputes', 'Disputes', Icons.gavel_outlined, 'support.reply', group: 'Customers'),
  NavItem('/stores', 'Sellers & stores', Icons.storefront_outlined, 'customers.read', group: 'Customers'),
  NavItem('/transactions', 'Transactions', Icons.swap_horiz, null, group: 'Money & deals'),
  NavItem('/cancellations', 'Cancellations', Icons.undo, 'refund.issue', group: 'Money & deals'),
  NavItem('/whatsapp-sales', 'WhatsApp sales', Icons.chat_outlined, null, group: 'Money & deals'),
  NavItem('/verification', 'ID & business checks', Icons.badge_outlined, 'kyc.review', group: 'Checks & deliveries'),
  NavItem('/integrity', 'Identity integrity', Icons.phonelink_lock_outlined, 'kyc.review', group: 'Checks & deliveries'),
  NavItem('/deliveries', 'Deliveries', Icons.local_shipping_outlined, 'delivery.manage', group: 'Checks & deliveries'),
  NavItem('/risk', 'Risk & links', Icons.shield_outlined, 'risk.manage', group: 'Risk'),
  NavItem('/pay-codes', 'Pay codes', Icons.qr_code_2, 'risk.manage', group: 'Risk'),
  NavItem('/exceptions', 'Problems to fix', Icons.report_gmailerrorred, null, group: 'Risk'),
  NavItem('/whatsapp-exceptions', '↳ WhatsApp sales cases', Icons.chat_bubble_outline, null, group: 'Risk'),
  if (const bool.fromEnvironment('CLEER_VENDOR_AI', defaultValue: false)) NavItem('/vendor-ai', 'Vendor AI', Icons.auto_awesome, 'team.manage', group: 'Admin'),
  NavItem('/team', 'Team', Icons.groups_outlined, 'team.manage', group: 'Admin'),
  NavItem('/access', 'My access & security', Icons.admin_panel_settings_outlined, null, group: 'Admin'),
];

final adminRouterProvider = Provider<GoRouter>((ref) => GoRouter(
      initialLocation: '/overview',
      redirect: (context, state) {
        final s = ref.read(sessionProvider).value;
        if (s == null) return null;
        final item = navItems.where((n) => state.uri.path.startsWith(n.path)).firstOrNull;
        return redirectFor(s, state.uri.path, menuAllows: item?.visibleTo(s));
      },
      routes: [
        ShellRoute(
          builder: (context, state, child) => AdminShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/overview', builder: (_, __) => OverviewPage()),
            GoRoute(path: '/customers', builder: (_, __) => const CustomersPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => CustomerJourneyPage(id: s.pathParameters['id']!)),
            ]),
            if (const bool.fromEnvironment('CLEER_VENDOR_AI', defaultValue: false)) GoRoute(path: '/vendor-ai', builder: (_, __) => const VendorAiPage()),
            GoRoute(path: '/access', builder: (_, __) => const AccessSecurityPage()),
            GoRoute(path: '/transactions', builder: (_, __) => TransactionsPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => TransactionDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/disputes', builder: (_, __) => DisputesPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => DisputeDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/cancellations', builder: (_, __) => CancellationsPage()),
            GoRoute(path: '/whatsapp-sales', builder: (_, __) => const WhatsAppSalesPage()),
            GoRoute(path: '/stores', builder: (_, __) => const StoresPage()),
            GoRoute(path: '/search', builder: (_, s) => SearchPage(query: s.uri.queryParameters['q'] ?? '')),
            GoRoute(path: '/verification', builder: (_, __) => VerificationPage()),
            GoRoute(path: '/integrity', builder: (_, __) => const IntegrityPage()),
            GoRoute(path: '/support', builder: (_, __) => SupportPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => SupportThreadPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/deliveries', builder: (_, __) => DeliveriesPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => ShipmentDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/risk', builder: (_, __) => RiskPage(), routes: [
              GoRoute(path: 'user/:id', builder: (_, s) => UserDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/exceptions', builder: (_, __) => ExceptionsPage()),
            GoRoute(path: '/whatsapp-exceptions', builder: (_, __) => const WhatsAppExceptionsPage(), routes: [
              GoRoute(path: 'switches', redirect: (context, state) => ref.read(sessionProvider).value?.can('team.manage') == false ? '/whatsapp-exceptions' : null, builder: (_, __) => const EmergencySwitchesPage()),
              GoRoute(path: ':id', builder: (_, s) => WhatsAppCasePage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/pay-codes', builder: (_, __) => const PayCodesPage()),
            GoRoute(path: '/notices', builder: (_, __) => const NoticesPage()),
            GoRoute(path: '/team', builder: (_, __) => TeamPage()),
          ],
        ),
      ],
    ));
