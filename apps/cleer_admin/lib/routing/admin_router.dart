import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/pages/cancellations_page.dart';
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
  const NavItem(this.path, this.label, this.icon, this.permission);
  final String path, label;
  final IconData icon;
  final String? permission; // null = every staff member
}

const navItems = [
  NavItem('/overview', 'Overview', Icons.space_dashboard_outlined, null),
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
        if (item?.permission != null && !s.can(item!.permission!) && !(item.path == '/team' && s.can('audit.read'))) return '/overview';
        return null;
      },
      routes: [
        ShellRoute(
          builder: (context, state, child) => AdminShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/overview', builder: (_, __) => const OverviewPage()),
            GoRoute(path: '/transactions', builder: (_, __) => const TransactionsPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => TransactionDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/disputes', builder: (_, __) => const DisputesPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => DisputeDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/cancellations', builder: (_, __) => const CancellationsPage()),
            GoRoute(path: '/verification', builder: (_, __) => const VerificationPage()),
            GoRoute(path: '/support', builder: (_, __) => const SupportPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => SupportThreadPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/deliveries', builder: (_, __) => const DeliveriesPage(), routes: [
              GoRoute(path: ':id', builder: (_, s) => ShipmentDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/risk', builder: (_, __) => const RiskPage(), routes: [
              GoRoute(path: 'user/:id', builder: (_, s) => UserDetailPage(id: s.pathParameters['id']!)),
            ]),
            GoRoute(path: '/exceptions', builder: (_, __) => const ExceptionsPage()),
            GoRoute(path: '/team', builder: (_, __) => const TeamPage()),
          ],
        ),
      ],
    ));
