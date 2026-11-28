import 'package:cleer_admin/ui/pages/customers_page.dart';
import 'package:cleer_admin/data/admin_api.dart';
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
import 'package:cleer_admin/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Nav item → path → permission needed to see it. Server enforces the same permissions on every call.
class NavItem {
  NavItem(this.path, this.label, this.icon, this.permission);
  final String path, label;
  final IconData icon;
  final String? permission; // null = every staff member

  bool visibleTo(StaffSession session) => switch (path) {
    '/disputes' => ['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'].any(session.can),
    '/deliveries' => ['delivery.manage', 'risk.manage'].any(session.can),
    '/team' => ['team.manage', 'audit.read'].any(session.can),
    _ => permission == null || session.can(permission!),
  };
}

final navItems = [
  NavItem('/overview', 'Overview', Icons.space_dashboard_outlined, null),
  NavItem('/access', 'Access & security', Icons.admin_panel_settings_outlined, null),
  NavItem('/customers', 'Customers', Icons.people_outline, 'customers.read'),
  NavItem('/transactions', 'Transactions', Icons.swap_horiz, null),
  NavItem('/disputes', 'Disputes', Icons.gavel_outlined, 'support.reply'),
  NavItem('/cancellations', 'Cancellations', Icons.undo, 'refund.issue'),
  NavItem('/verification', 'ID & CAC', Icons.badge_outlined, 'kyc.review'),
  NavItem('/support', 'Support', Icons.support_agent, 'support.reply'),
  NavItem('/deliveries', 'Deliveries', Icons.local_shipping_outlined, 'delivery.manage'),
  NavItem('/risk', 'Risk & links', Icons.shield_outlined, 'risk.manage'),
  NavItem('/exceptions', 'Exceptions', Icons.report_gmailerrorred, null),
  NavItem('/team', 'Team', Icons.groups_outlined, 'team.manage'),
];

final adminRouterProvider = Provider<GoRouter>((ref) => GoRouter(
      initialLocation: '/overview',
      redirect: (context, state) {
        final s = ref.read(sessionProvider).value;
        if (s == null) return null;
        final item = navItems.where((n) => state.uri.path.startsWith(n.path)).firstOrNull;
        if (item != null && !item.visibleTo(s)) return '/overview';
        return null;
      },
      routes: [
        ShellRoute(
          builder: (context, state, child) => AdminShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/overview', builder: (_, __) => OverviewPage()),
            GoRoute(path: '/customers', builder: (_, __) => const CustomersPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => CustomerJourneyPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/access', builder: (_, __) => const AccessSecurityPage()),
            GoRoute(path: '/transactions', builder: (_, __) => TransactionsPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => TransactionDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/disputes', builder: (_, __) => DisputesPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => DisputeDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/cancellations', builder: (_, __) => CancellationsPage()),
            GoRoute(path: '/verification', builder: (_, __) => VerificationPage()),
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
            GoRoute(path: '/team', builder: (_, __) => TeamPage()),
          ],
        ),
      ],
    ));
