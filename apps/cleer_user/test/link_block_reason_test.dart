import 'package:cleer/ui/agreements/accept_agreement/widgets/link_locked_view.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('a link reserved for another account is distinguished from an accepted link', () {
    expect(linkBlockReasonFrom(StateError('LINK_ASSIGNED_TO_OTHER_ACCOUNT|Use the assigned account')), LinkBlockReason.otherAccount);
    expect(linkBlockReasonFrom(StateError('LINK_ALREADY_USED|Accepted')), LinkBlockReason.used);
    expect(linkBlockReasonFrom(StateError('JOIN_RETRY_REQUIRED|Refresh')), isNull);
  });
}
