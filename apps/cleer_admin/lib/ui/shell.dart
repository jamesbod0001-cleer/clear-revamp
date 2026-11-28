import 'package:cleer_admin/ui/widgets/staff_mfa_gate.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/main.dart';
import 'package:cleer_admin/routing/admin_router.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return session.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 12),
              Text(
                e is AdminError && e.code == 'FORBIDDEN'
                    ? tr.thisAccountDoesnTHaveStaff
                    : tr.couldnTLoadYourStaffProfile('${e}'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Amplify.Auth.signOut(),
                child: Text(tr.signOut),
              ),
            ],
          ),
        ),
      ),
      data: (s) {
        final items = navItems.where((n) => n.visibleTo(s)).toList();
        final idx = items.indexWhere((n) => location.startsWith(n.path));
        final wide = MediaQuery.sizeOf(context).width >= 1000;
        if (MediaQuery.sizeOf(context).width < 760) {
          return StaffMfaGate(
            child: _StaffDeviceRegistration(
              id: s.id,
              child: Scaffold(
                appBar: AppBar(
                  title: Text(tr.cleerAdmin),
                  actions: [
                    IconButton(
                      tooltip: tr.signOut,
                      onPressed: () => Amplify.Auth.signOut(),
                      icon: const Icon(Icons.logout),
                    ),
                  ],
                ),
                drawer: Drawer(child: SafeArea(child: ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('${s.name}\n${s.roleLabel}'),
                    ),
                    for (final n in items)
                      ListTile(
                        leading: Icon(n.icon),
                        title: Text(n.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                        selected: location.startsWith(n.path),
                        onTap: () { Navigator.of(context).pop(); context.go(n.path); },
                      ),
                  ]))),
                body: SafeArea(child: child),
              ),
            ),
          );
        }
        final rail = NavigationRail(
          scrollable: true,
          trailingAtBottom: true,
          extended: wide,
          backgroundColor: navy,
          selectedIndex: idx < 0 ? 0 : idx,
          onDestinationSelected: (i) => context.go(items[i].path),
          indicatorColor: green,
          selectedIconTheme: const IconThemeData(color: navy),
          unselectedIconTheme: const IconThemeData(color: Colors.white70),
          selectedLabelTextStyle: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelTextStyle: const TextStyle(color: Colors.white70),
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              wide ? tr.cleerAdmin : 'C',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          trailing: Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (wide)
                      Text(
                        '${s.name}\n${s.roleLabel}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    IconButton(
                      tooltip: tr.signOut,
                      onPressed: () => Amplify.Auth.signOut(),
                      icon: const Icon(Icons.logout, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),
          ),
          destinations: [
            for (final n in items)
              NavigationRailDestination(
                icon: Icon(n.icon),
                label: Text(n.label),
              ),
          ],
        );
        return StaffMfaGate(
          child: _StaffDeviceRegistration(
            id: s.id,
            child: Scaffold(
              body: Row(
                children: [
                  rail,
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StaffDeviceRegistration extends ConsumerWidget {
  const _StaffDeviceRegistration({required this.id, required this.child});
  final String id;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(staffDeviceRegistrationProvider(id));
    return child;
  }
}
