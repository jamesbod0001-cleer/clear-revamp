import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:cleer_admin/l10n/tr.dart';

/// A name staff may save: letters, spaces, hyphens and apostrophes, 2 to 40 characters. The server checks again.
final _namePart = RegExp(r"^[\p{L}\p{M}][\p{L}\p{M}' -]{0,38}[\p{L}\p{M}]$", unicode: true);
bool isUsableNamePart(String value) => _namePart.hasMatch(value.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll('’', "'"));

/// Asks for the customer's corrected first and last name. Returns null when staff cancel.
Future<({String firstName, String lastName})?> askCustomerName(BuildContext context, {required String currentName, required bool verified}) {
  return showDialog<({String firstName, String lastName})>(context: context, builder: (_) => _ChangeNameDialog(currentName: currentName, verified: verified));
}

class _ChangeNameDialog extends StatefulWidget {
  const _ChangeNameDialog({required this.currentName, required this.verified});
  final String currentName;
  final bool verified;
  @override
  State<_ChangeNameDialog> createState() => _ChangeNameDialogState();
}

class _ChangeNameDialogState extends State<_ChangeNameDialog> {
  final _first = TextEditingController(), _last = TextEditingController();
  bool _tried = false;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  String? _error(TextEditingController c) => !_tried || isUsableNamePart(c.text) ? null : 'Letters only, 2 to 40 characters';

  void _submit() {
    setState(() => _tried = true);
    if (!isUsableNamePart(_first.text) || !isUsableNamePart(_last.text)) return;
    Navigator.pop(context, (firstName: _first.text.trim(), lastName: _last.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr.changeName),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.nameNow('${widget.currentName}')),
            const SizedBox(height: 6),
            Text(
              widget.verified
                  ? 'This name came from their ID check and decides which bank accounts they can be paid to. A second admin must approve the change.'
                  : 'Confirm who they are first. The change is saved to the audit log.',
              style: const TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
            const SizedBox(height: 14),
            TextField(key: const Key('changeNameFirst'), controller: _first, autofocus: true, textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'First name', border: const OutlineInputBorder(), errorText: _error(_first))),
            const SizedBox(height: 12),
            TextField(key: const Key('changeNameLast'), controller: _last, textCapitalization: TextCapitalization.words, onSubmitted: (_) => _submit(),
                decoration: InputDecoration(labelText: 'Last name', border: const OutlineInputBorder(), errorText: _error(_last))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.cancel)),
          FilledButton(onPressed: _submit, child: Text(tr.continue2e026)),
        ],
      );
}
