import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_common.dart';
import 'package:cleer/ui/service/service_deposit_screens.dart';
import 'package:cleer/ui/service/service_staged_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];
const _tall = Size(390, 2200);

void main() {
  testWidgets('Biz-Quote in preview: materials and labour make the stages; Stage-Edit adds one; a wrong sum stops the send', (tester) async {
    await pumpScreen(tester, const SvcQuoteScreen(), overrides: _guest, size: _tall);
    expect(find.text(tr.svcNewQuote), findsWidgets);
    expect(find.text(naira(300000)), findsWidgets);
    expect(find.text(tr.svcQuoteMaterials), findsOneWidget);
    expect(find.text(tr.svcReleasedWhenStart), findsOneWidget);
    expect(find.text(tr.svcQuoteNote(naira(300000))), findsOneWidget);

    await tester.tap(find.byKey(const Key('svc-add-stage')));
    await settle(tester);
    expect(find.text(tr.svcEditStage), findsOneWidget);
    await tester.enterText(find.byKey(const Key('svc-stage-name')), 'Extra coat');
    await tester.enterText(find.byKey(const Key('svc-stage-amount')), '20000');
    await tester.tap(find.byKey(Key('svc-trigger-${StageTrigger.onDate.id}')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('svc-stage-save')));
    await settle(tester);

    expect(find.text('Extra coat'), findsOneWidget);
    expect(find.byKey(const Key('svc-q-problem')), findsOneWidget);
    expect(find.text(tr.svcProblemSum(naira(320000), naira(300000))), findsOneWidget);
    // Sending is off until the stages add up: a tap stays on the quote.
    await tester.tap(find.byKey(const Key('svc-quote-send')));
    await settle(tester);
    expect(find.byType(SvcQuoteScreen), findsOneWidget);
    expect(find.byType(StagedJobScreen), findsNothing);
  });

  testWidgets('Biz-Quote → the job: sending in preview opens the unpaid sample job with its pay link', (tester) async {
    await pumpScreen(tester, const SvcQuoteScreen(), overrides: _guest, size: _tall);
    await tester.tap(find.byKey(const Key('svc-quote-send')));
    await settle(tester);
    expect(find.text(tr.svcSharePayLink), findsOneWidget);
    expect(find.text(tr.svcMaterials), findsOneWidget);
    expect(find.text(naira(140000)), findsWidgets);
  });

  testWidgets('Svc-7 tailor in preview: stages split by the rules, then the fitting is marked done', (tester) async {
    await pumpScreen(tester, const SvcQuoteScreen(kind: OrderKind.asoEbi), overrides: _guest, size: _tall);
    final split = splitByPercents(25000, CleerRules.tailorStagePercents);
    for (final amount in split) {
      expect(find.text(naira(amount)), findsWidgets);
    }
    expect(find.text(tr.svcTailorFitting), findsOneWidget);
    expect(find.text(tr.svcBust), findsOneWidget);

    await tester.tap(find.byKey(const Key('svc-quote-send')));
    await settle(tester);
    // The sample dress: measurements, the style, and the fitting as the open stage.
    expect(find.text('Off-shoulder mermaid gown'), findsOneWidget);
    expect(find.text('36'), findsOneWidget);
    expect(find.text(tr.svcStageDoneAsk('Fitting', 'Ngozi')), findsOneWidget);
    // The board's ready date and what Cleer does about it.
    expect(find.byKey(const Key('svc-ready-by')), findsOneWidget);
    expect(find.text(tr.svcReadyByRemind(CleerRules.jobReminderDaysBefore, 'Ngozi')), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-job-primary')));
    await settle(tester);
    expect(find.byKey(const Key('svc-job-asked')), findsOneWidget);
    expect(find.text(tr.svcStageAsked('Ngozi', CleerRules.milestoneSilence.inHours)), findsOneWidget);
  });

  testWidgets('Dep-5 owambe in preview: three dated parts and the cancel terms come from the event plan', (tester) async {
    await pumpScreen(tester, const SvcQuoteScreen(kind: OrderKind.owambeFood), overrides: _guest, size: _tall);
    final today = svcToday();
    final plan = EventPlan(total: 850000, eventDay: today.add(const Duration(days: 18)), paidDay: today);
    for (final p in plan.parts) {
      expect(find.text(naira(p.amount)), findsWidgets);
    }
    expect(find.byKey(const Key('svc-event-terms')), findsOneWidget);
    expect(find.text(tr.svcAllBackExcept(naira(plan.earlyCancelKeep))), findsOneWidget);
    expect(find.text(tr.svcYouKeep(naira(plan.deposit + plan.shopping))), findsOneWidget);

    await tester.tap(find.byKey(const Key('svc-quote-send')));
    await settle(tester);
    // The sample event: the deposit part is released on a date, so it can't be marked done before then.
    final sample = SvcSamples.deals().firstWhere((d) => d.agreement.id == SvcSamples.eventId);
    expect(find.byKey(const Key('svc-event-terms')), findsOneWidget);
    expect(find.text(tr.svcStageFrom(svcDay(sample.milestones.first.expectedReleaseDate))), findsOneWidget);
  });

  testWidgets('Dep-1 lists the kinds paid in parts and opens the staged set-up for them', (tester) async {
    await pumpScreen(tester, const DepKindScreen(), overrides: _guest, size: _tall);
    expect(find.text(tr.svcInParts(CleerRules.eventPartPercents.length)), findsWidgets);
    await tester.tap(find.byKey(const Key('svc-kind-owambeFood')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('svc-kind-next')));
    await settle(tester);
    expect(find.byType(SvcQuoteScreen), findsOneWidget);
  });

  testWidgets('Signed in, the quote starts empty: no sample customer, price or stages', (tester) async {
    await pumpScreen(tester, const SvcQuoteScreen(kind: OrderKind.asoEbi), overrides: [guestModeProvider.overrideWith(_GuestOff.new)], size: _tall);
    expect(find.text('Ngozi'), findsNothing);
    expect(find.text('Off-shoulder mermaid gown'), findsNothing);
    expect(find.text(tr.svcTailorFitting), findsNothing);
    expect(find.text(tr.svcReadyBy), findsOneWidget);
  });
}
