import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_booking_screens.dart';
import 'package:cleer/ui/service/service_help_screens.dart';
import 'package:cleer/ui/service/service_staged_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];
const _tall = Size(390, 2000);

void main() {
  test('A voice note becomes a job: name, work, price and the next ready day', () {
    final thursday = DateTime.utc(2026, 12, 10);
    final d = jobFromSpeech('Ngozi, dress, twenty-five thousand, ready Saturday', title: 'Dress', price: 25000, today: thursday);
    expect(d.name, 'Ngozi');
    expect(d.job, 'Dress');
    expect(d.price, 25000);
    expect(d.day, DateTime.utc(2026, 12, 12));

    final same = jobFromSpeech('Chidi, agbada, ready Thursday', price: null, today: thursday);
    expect(same.job, 'agbada');
    expect(same.day, DateTime.utc(2026, 12, 17));

    final noName = jobFromSpeech('Kids haircut, one thousand five hundred, tomorrow', title: 'Kids haircut', price: 1500, today: thursday);
    expect(noName.name, isNull);
    expect(noName.day, DateTime.utc(2026, 12, 11));
  });

  testWidgets('Svc-9 in preview: say it, check what was heard, then the job opens filled in', (tester) async {
    await pumpScreen(tester, const SvcVoiceNoteScreen(), overrides: _guest, size: _tall);
    expect(find.text(tr.svcVoiceNoteHeading), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-voice')));
    await settle(tester);
    expect(find.byKey(const Key('svc-heard-job')), findsOneWidget);
    expect(find.textContaining('Ngozi · Dress · ${naira(25000)}'), findsOneWidget);
    expect(find.text(tr.svcIsThatRight), findsOneWidget);

    // "Say it again" clears what was heard.
    await tester.tap(find.text(tr.svcHeardAgain));
    await settle(tester);
    expect(find.byKey(const Key('svc-heard-job')), findsNothing);

    await tester.tap(find.byKey(const Key('svc-voice')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('svc-heard-yes')));
    await settle(tester);
    expect(find.byType(SvcQuoteScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Ngozi'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Dress'), findsOneWidget);
  });

  testWidgets('Svc-10 in preview: call-back request, set-up help, and the PIN warning', (tester) async {
    await pumpScreen(tester, const SvcHelpScreen(), overrides: _guest, size: _tall);
    expect(find.text(tr.svcTalkToPerson), findsOneWidget);
    expect(find.text(tr.svcSetUpForYouSub), findsOneWidget);
    expect(find.text(tr.svcNeverAskPin), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-help-call-me')));
    await settle(tester);
    expect(find.text(tr.svcWeWillCall), findsOneWidget);

    await tester.tap(find.byKey(const Key('svc-help-voice')));
    await settle(tester);
    expect(find.byType(SvcVoiceNoteScreen), findsOneWidget);
  });

  testWidgets('Today links to help from a person', (tester) async {
    await pumpScreen(tester, const SvcTodayScreen(), overrides: _guest, size: _tall);
    expect(find.text(tr.svcOrVoiceNote), findsOneWidget);
    await tester.tap(find.byKey(const Key('svc-today-help')));
    await settle(tester);
    expect(find.byType(SvcHelpScreen), findsOneWidget);
  });
}
