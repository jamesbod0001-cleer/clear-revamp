import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// What the server does when the respondent accepts. An unanswered cancel request is agreed and refunded whichever
/// side accepts; any other claim follows the respondent's side.
enum DisputeAcceptOutcome { agreeCancel, refundBuyer, releaseToSeller }

const cancelNotAnsweredReason = 'CANCEL_NOT_ANSWERED';

DisputeAcceptOutcome disputeAcceptOutcome({required String reason, required bool iAmSeller}) => reason == cancelNotAnsweredReason
    ? DisputeAcceptOutcome.agreeCancel
    : iAmSeller ? DisputeAcceptOutcome.refundBuyer : DisputeAcceptOutcome.releaseToSeller;

/// Whether I am the seller on the deal, or null while that cannot be told (the deal or my profile has not loaded, or
/// I am neither side). Accepting is not offered on null: its wording and its result depend on the side.
bool? disputeIAmSeller({required String? myId, required String? sellerId, required String? buyerId}) =>
    myId == null ? null : myId == sellerId ? true : myId == buyerId ? false : null;

/// Asks before a step that moves money. Returns null unless the person taps [cta]; then the note they typed ('' if none).
Future<String?> confirmDisputeStep(BuildContext context, {required String title, required String body, required String cta, required String dismiss, bool withNote = false}) =>
    showDialog<String>(context: context, builder: (_) => _ConfirmDisputeStep(title: title, body: body, cta: cta, dismiss: dismiss, withNote: withNote));

class _ConfirmDisputeStep extends StatefulWidget {
  const _ConfirmDisputeStep({required this.title, required this.body, required this.cta, required this.dismiss, required this.withNote});
  final String title, body, cta, dismiss;
  final bool withNote;

  @override
  State<_ConfirmDisputeStep> createState() => _ConfirmDisputeStepState();
}

class _ConfirmDisputeStepState extends State<_ConfirmDisputeStep> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.body),
          if (widget.withNote) ...[const Gap(12), TextField(controller: _note, maxLines: 2, decoration: InputDecoration(hintText: tr.anythingToAddOptional))],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.dismiss)),
          FilledButton(onPressed: () => Navigator.pop(context, _note.text.trim()), child: Text(widget.cta)),
        ],
      );
}
