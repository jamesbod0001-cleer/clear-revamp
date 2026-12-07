import 'dart:async';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/awaiting_response_card.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';
void main() {
 testWidgets('failed reminder remains retryable and never shows success', (tester) async {
  var calls=0;
  await pumpScreen(tester,Scaffold(body:AwaitingResponseCard(
   agreement:SampleData.ongoingAgreements.first,counterpartyName:'Buyer',
   onSendReminder:()async{calls++;throw const DataFailure.unknown(message:'Please try again.');},
  )));
  await tester.tap(find.byKey(const ValueKey('send-reminder')));await tester.pumpAndSettle();
  expect(calls,1);
  expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('send-reminder'))).onPressed,isNotNull);
  await tester.tap(find.byKey(const ValueKey('send-reminder')));await tester.pumpAndSettle();expect(calls,2);
 });
 testWidgets('in-flight and successful reminders cannot be sent twice', (tester) async {
  var calls=0;final pending=Completer<void>();
  await pumpScreen(tester,Scaffold(body:AwaitingResponseCard(
   agreement:SampleData.ongoingAgreements.first,counterpartyName:'Buyer',
   onSendReminder:(){calls++;return pending.future;},
  )));
  await tester.tap(find.byKey(const ValueKey('send-reminder')));await tester.pump();
  expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('send-reminder'))).onPressed,isNull);
  pending.complete();await tester.pumpAndSettle();
  expect(calls,1);expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('send-reminder'))).onPressed,isNull);
 });
}
