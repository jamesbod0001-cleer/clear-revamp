import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/l10n/tr.dart';

const _suspendReasons = ['Fraud suspicion', 'AML flag', 'Repeated disputes', 'User request', 'Other'];

/// What staff read for each reason. The value sent to the server stays as it is in [_suspendReasons].
const _reasonWords = {
  'Fraud suspicion': 'Suspected fraud',
  'AML flag': 'Suspected money laundering',
  'Repeated disputes': 'Too many disputes',
  'User request': 'The customer asked',
  'Other': 'Something else',
};
const _statusWords = {'ACTIVE': 'Active', 'FROZEN': 'Frozen', 'SUSPENDED': 'Suspended'};

/// Suspend a customer in three steps: 1 check what will happen, 2 say why, 3 confirm it is you.
/// The server checks the reason, the details and the password and authenticator code again.
Future<bool> showSuspendAccountDialog(BuildContext context, WidgetRef ref, {required String userId, required String name, required String accountStatus}) async {
  final done = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SuspendAccountDialog(userId: userId, name: name, accountStatus: accountStatus),
  );
  return done == true;
}

class _SuspendAccountDialog extends ConsumerStatefulWidget {
  const _SuspendAccountDialog({required this.userId, required this.name, required this.accountStatus});

  final String userId, name, accountStatus;

  @override
  ConsumerState<_SuspendAccountDialog> createState() => _SuspendAccountDialogState();
}

class _SuspendAccountDialogState extends ConsumerState<_SuspendAccountDialog> {
  int _step = 1;
  String? _category;
  final _details = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final why = _details.text.trim();
    try {
      final r = await ref.read(adminApiProvider).action(
        'user.suspend',
        {'userId': widget.userId, 'category': _category, 'why': why, 'password': _password.text, 'totp': _code.text.trim()},
        reason: '${_category ?? ''}: $why',
      );
      if (r.ok) adminActionDone();
      if (!mounted) return;
      if (r.ok) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.message)));
        return;
      }
      setState(() {
        _busy = false;
        _error = r.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(child: switch (_step) {
          1 => _confirmStep(theme),
          2 => _reasonStep(theme),
          _ => _authStep(theme),
        }),
      ),
    );
  }

  Widget _confirmStep(ThemeData theme) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _stepLabel('Step 1 of 3 · Check what will happen'),
        const SizedBox(height: 8),
        Text(tr.suspend83f3f('${widget.name}'), style: _title),
        const SizedBox(height: 16),
        const KitBanner('While suspended, the customer cannot sign in or use Cleer.', tone: PillTone.warn),
        const SizedBox(height: 12),
        _row('Account now', _statusWords[widget.accountStatus] ?? codeWords(widget.accountStatus)),
        _row('How long', '30 days. It then ends by itself, unless someone suspends again with a new reason.'),
        _row('Customer is told', 'Yes, as soon as the suspension starts.'),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr.cancel)),
          FilledButton(onPressed: () => setState(() => _step = 2), child: Text(tr.continue2e026)),
        ]),
      ]);

  Widget _reasonStep(ThemeData theme) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _stepLabel('Step 2 of 3 · Say why'),
        const SizedBox(height: 8),
        Text(tr.whyAreYouSuspending('${widget.name}'), style: _title),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in _suspendReasons)
            ChoiceChip(label: Text(_reasonWords[c] ?? c), selected: _category == c, onSelected: (_) => setState(() => _category = c)),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _details,
          maxLines: 4,
          maxLength: 500,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'What happened? (at least 10 characters)', helperText: 'Be specific. This is saved with the suspension.', alignLabelWithHint: true, border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => setState(() => _step = 1), child: Text(tr.back)),
          FilledButton(
            onPressed: _category != null && _details.text.trim().length >= 10 ? () => setState(() => _step = 3) : null,
            child: Text(tr.nextConfirmItsYou),
          ),
        ]),
      ]);

  Widget _authStep(ThemeData theme) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _stepLabel('Step 3 of 3 · Confirm it’s you'),
        const SizedBox(height: 8),
        Text(tr.confirmItsYou, style: _title),
        const SizedBox(height: 4),
        Text(tr.suspendingAnAccountIsASerious, style: TextStyle(fontSize: 13, color: kitMuted, height: 1.35)),
        const SizedBox(height: 16),
        TextField(controller: _password, obscureText: true, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Your password', border: OutlineInputBorder(), isDense: true)),
        const SizedBox(height: 12),
        TextField(controller: _code, keyboardType: TextInputType.number, maxLength: 6, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: '6-digit code from your authenticator app', counterText: '', border: OutlineInputBorder(), isDense: true)),
        const SizedBox(height: 12),
        _row('Reason', '${_reasonWords[_category] ?? _category ?? ''}: ${_details.text.trim()}'),
        if (_error != null) ...[
          const SizedBox(height: 8),
          KitBanner(_error!, tone: PillTone.bad),
        ],
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: _busy ? null : () => setState(() => _step = 2), child: Text(tr.back)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: !_busy && _password.text.isNotEmpty && RegExp(r'^\d{6}$').hasMatch(_code.text.trim()) ? _submit : null,
            child: Text(_busy ? '…' : 'Suspend account'),
          ),
        ]),
      ]);

  static const _title = TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: kitInk);

  Widget _stepLabel(String text) => Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kitMuted));

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(k, style: const TextStyle(fontSize: 13, color: kitMuted))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: kitInk))),
        ]),
      );
}
