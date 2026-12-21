import 'package:cleer_admin/ui/widgets/staff_mfa_gate.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/main.dart';
import 'package:cleer_admin/routing/admin_router.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter/material.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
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
        final width = MediaQuery.sizeOf(context).width;
        final wide = width >= 1000;
        if (width < 760) {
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
                drawer: Drawer(
                  backgroundColor: navy,
                  child: SafeArea(
                    child: Builder(
                      builder: (drawer) => AdminSideMenu(
                        items: items, location: location, session: s, expanded: true,
                        onGo: (path) { Navigator.of(drawer).pop(); context.go(path); },
                      ),
                    ),
                  ),
                ),
                body: SafeArea(child: _PreviewFrame(session: s, child: child)),
              ),
            ),
          );
        }
        return StaffMfaGate(
          child: _StaffDeviceRegistration(
            id: s.id,
            child: Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: wide ? 232 : 64,
                    child: AdminSideMenu(items: items, location: location, session: s, expanded: wide, onGo: (path) => context.go(path)),
                  ),
                  Expanded(child: _PreviewFrame(session: s, child: child)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The side menu: pages grouped under small headings, then who is signed in and the sign-out button.
/// [expanded] shows labels and headings; otherwise it is a narrow strip of icons with tooltips.
class AdminSideMenu extends StatelessWidget {
  const AdminSideMenu({super.key, required this.items, required this.location, required this.session, required this.expanded, required this.onGo});
  final List<NavItem> items;
  final String location;
  final StaffSession session;
  final bool expanded;
  final ValueChanged<String> onGo;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<NavItem>>{};
    for (final n in items) {
      groups.putIfAbsent(n.group, () => []).add(n);
    }
    final initials = session.name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    return Material(
      color: navy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(expanded ? 20 : 0, 18, expanded ? 20 : 0, 10),
            child: Text(
              expanded ? tr.cleerAdmin : 'C',
              textAlign: expanded ? TextAlign.left : TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          if (expanded) Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 8), child: _GlobalSearch(onGo: onGo))
          else IconButton(tooltip: 'Search', onPressed: () => onGo('/search'), icon: const Icon(Icons.search, color: Colors.white70)),
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 8, vertical: 4),
              children: [
                for (final (i, g) in groups.entries.indexed) ...[
                  if (expanded && g.key.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.fromLTRB(10, i == 0 ? 6 : 16, 10, 6),
                      child: Text(g.key.toUpperCase(), style: const TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.7)),
                    )
                  else if (i > 0)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 8, horizontal: 6), child: Divider(height: 1, color: Colors.white24)),
                  for (final n in g.value) _MenuLink(item: n, selected: location.startsWith(n.path), expanded: expanded, onTap: () => onGo(n.path)),
                ],
              ],
            ),
          ),
          if (expanded && (session.previewing || session.previewRoles.isNotEmpty)) _ViewAsRole(session: session),
          const Divider(height: 1, color: Colors.white24),
          Padding(
            padding: EdgeInsets.fromLTRB(expanded ? 14 : 8, 12, expanded ? 8 : 8, 12),
            child: expanded
                ? Row(children: [
                    CircleAvatar(radius: 17, backgroundColor: Colors.white24, child: Text(initials, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(tr.signedInAs, style: TextStyle(color: Colors.white54, fontSize: 11)),
                      Text(session.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                      Text(session.roleLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ])),
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 8)),
                      onPressed: () => Amplify.Auth.signOut(),
                      icon: const Icon(Icons.logout, size: 16),
                      label: Text(tr.signOut, style: const TextStyle(fontSize: 12.5)),
                    ),
                  ])
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    Tooltip(
                      message: '${session.name} · ${session.roleLabel}',
                      child: CircleAvatar(radius: 17, backgroundColor: Colors.white24, child: Text(initials, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
                    ),
                    const SizedBox(height: 4),
                    IconButton(tooltip: tr.signOut, onPressed: () => Amplify.Auth.signOut(), icon: const Icon(Icons.logout, color: Colors.white70, size: 20)),
                  ]),
          ),
        ],
      ),
    );
  }
}

class _MenuLink extends StatelessWidget {
  const _MenuLink({required this.item, required this.selected, required this.expanded, required this.onTap});
  final NavItem item;
  final bool selected, expanded;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final ink = selected ? navy : Colors.white.withValues(alpha: 0.86);
    final link = Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? green : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: Colors.white10,
          child: Semantics(
            selected: selected,
            button: true,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 0, vertical: 9),
              child: expanded
                  ? Row(children: [
                      Icon(item.icon, size: 20, color: ink),
                      const SizedBox(width: 12),
                      Expanded(child: Text(item.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 14, fontWeight: selected ? FontWeight.w700 : FontWeight.w500))),
                    ])
                  : Center(child: Icon(item.icon, size: 22, color: ink)),
            ),
          ),
        ),
      ),
    );
    return expanded ? link : Tooltip(message: item.label, child: link);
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

/// One search box for the whole console: a deal code, a customer's name or phone, or a store. Opens the results page.
class _GlobalSearch extends HookWidget {
  const _GlobalSearch({required this.onGo});
  final ValueChanged<String> onGo;
  @override
  Widget build(BuildContext context) {
    final c = useTextEditingController();
    return TextField(
      key: const Key('global-search'),
      controller: c,
      style: const TextStyle(color: Colors.white, fontSize: 13.5),
      cursorColor: Colors.white,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        isDense: true, filled: true, fillColor: Colors.white10,
        prefixIcon: const Icon(Icons.search, size: 18, color: Colors.white70),
        hintText: 'Code, customer or phone', hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
      ),
      onSubmitted: (v) { if (v.trim().isNotEmpty) onGo('/search?q=${Uri.encodeQueryComponent(v.trim())}'); },
    );
  }
}

const _roleNames = {'SUPERVISOR': 'Supervisor', 'SUPPORT_AGENT': 'Support agent', 'RISK_ANALYST': 'Risk analyst', 'FINANCE_OPS': 'Finance ops'};

/// Super admin only: see the menu and pages as another role would, read-only. The server still answers as the real
/// person (never showing more than they may see) and refuses every change while a preview is on.
class _ViewAsRole extends ConsumerWidget {
  const _ViewAsRole({required this.session});
  final StaffSession session;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(previewRoleProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('VIEW AS ROLE', style: TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.7)),
        const SizedBox(height: 6),
        DropdownButton<String?>(
          key: const Key('view-as-role'),
          value: current, isExpanded: true, isDense: true, dropdownColor: navy, underline: const SizedBox.shrink(),
          iconEnabledColor: Colors.white70, style: const TextStyle(color: Colors.white, fontSize: 13.5),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Super admin (you)')),
            for (final r in session.previewRoles.keys) DropdownMenuItem<String?>(value: r, child: Text(_roleNames[r] ?? r)),
          ],
          onChanged: (r) { ref.read(previewRoleProvider.notifier).set(r); context.go('/overview'); },
        ),
      ]),
    );
  }
}

/// While previewing, a strip above every page says so and offers to stop.
class _PreviewFrame extends ConsumerWidget {
  const _PreviewFrame({required this.session, required this.child});
  final StaffSession session;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!session.previewing) return child;
    return Column(children: [
      Material(
        key: const Key('preview-banner'),
        color: AppColors.amberTint,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Row(children: [
          const Icon(Icons.visibility_outlined, size: 18, color: AppColors.amberText),
          const SizedBox(width: 8),
          Expanded(child: Text('Previewing as ${session.roleLabel}. Read-only: nothing can be changed.', style: const TextStyle(color: AppColors.amberText, fontWeight: FontWeight.w600))),
          TextButton(onPressed: () => ref.read(previewRoleProvider.notifier).set(null), child: const Text('Stop preview')),
        ])),
      ),
      Expanded(child: child),
    ]);
  }
}
