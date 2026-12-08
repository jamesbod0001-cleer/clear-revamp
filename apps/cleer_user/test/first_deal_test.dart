import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/first_deal/first_deal_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/harness.dart';

/// From "what is Cleer?" to starting a first deal. These pages promise only what the app does today, and every
/// time limit on them is the one in the shared rules.

class _SignedInUser extends GuestMode {
  @override
  bool build() => false;
}

final _signedIn = [guestModeProvider.overrideWith(_SignedInUser.new)];

/// The pages the buttons lead to, each standing in for the real one.
final _pages = [
  for (final (path, label) in [
    ('/agreements/create_agreement/:type', 'new deal page'),
    ('/abroad', 'buying from abroad page'),
    ('/profile/help_support', 'support page'),
    ('/home', 'home page'),
  ])
    GoRoute(path: path, builder: (_, state) => Scaffold(body: Text('$label ${state.pathParameters['type'] ?? ''} ${state.uri.queryParameters['abroad'] ?? ''}'.trim()))),
];

void main() {
  group('how it works', () {
    testWidgets('the four steps and where to read more, as designed', (tester) async {
      await pumpScreen(tester, const HowItWorksScreen(), size: const Size(390, 1400));
      expect(find.text('How it works'), findsOneWidget);
      for (final party in ['Buyer', 'Cleer holds it', 'Seller']) {
        expect(find.text(party), findsOneWidget, reason: party);
      }
      expect(find.text('Cleer holds the money in the middle until the buyer says the item is right.'), findsOneWidget);
      expect(find.text('Every deal, in four steps'), findsOneWidget);
      final steps = [
        ('Agree the deal', 'The item, the price and the delivery date. Both of you see the same thing.'),
        ('The buyer pays into Cleer', 'The seller sees it is paid, but can’t touch it yet.'),
        ('The seller delivers', 'By rider, courier, bus park or in person.'),
        ('The buyer checks, then releases', 'Only then is the seller paid.'),
      ];
      for (final (i, (title, body)) in steps.indexed) {
        final step = find.byKey(Key('how-step-${i + 1}'));
        expect(find.descendant(of: step, matching: find.text(title)), findsOneWidget, reason: title);
        expect(find.descendant(of: step, matching: find.text(body)), findsOneWidget, reason: body);
      }
      for (final row in ['Cleer guarantee', 'Fees & deadlines', 'Your first deal, step by step', 'Cleer in numbers']) {
        expect(find.text(row), findsOneWidget, reason: row);
      }
      expect(find.text('Start a deal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Start a deal" opens "What are you doing?", and the first-deal row opens the welcome', (tester) async {
      await pumpScreen(tester, const HowItWorksScreen(), size: const Size(390, 1400), overrides: _signedIn);
      await tester.tap(find.byKey(const Key('how-first-deal')));
      await settle(tester);
      expect(find.text('Welcome. Let’s do your first deal together'), findsOneWidget);
      await tester.tap(find.byKey(const Key('first-start')));
      await settle(tester);
      expect(find.text('What are you doing?'), findsOneWidget);
    });
  });

  group('first deal welcome', () {
    testWidgets('greets the person by name and says what will happen', (tester) async {
      await pumpScreen(tester, const FirstDealWelcomeScreen(firstName: 'Tunde'), size: const Size(390, 1200), extraRoutes: _pages);
      expect(find.text('Welcome, Tunde. Let’s do your first deal together'), findsOneWidget);
      expect(find.text('It takes about 3 minutes to set up. We’ll show you each step as it happens.'), findsOneWidget);
      final steps = [
        ('Tell us what you’re buying or selling', 'Or just say it to Ava.'),
        ('The buyer pays into Cleer', 'Nobody is paid yet. Both of you can see it.'),
        ('It’s delivered, checked, then paid', 'You confirm, and the seller gets the money.'),
      ];
      for (final (i, (title, body)) in steps.indexed) {
        final step = find.byKey(Key('first-step-${i + 1}'));
        expect(find.descendant(of: step, matching: find.text(title)), findsOneWidget, reason: title);
        expect(find.descendant(of: step, matching: find.text(body)), findsOneWidget, reason: body);
      }
      // The time is the rule's, not a figure typed into the page.
      expect(find.text('If it goes wrong, a person decides within ${CleerRules.disputeDecision.inHours} hours.'), findsOneWidget);
      expect(find.text('Start my first deal'), findsOneWidget);
      expect(find.text('Look around first'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Your first deal is covered" opens what is covered', (tester) async {
      await pumpScreen(tester, const FirstDealWelcomeScreen(), size: const Size(390, 1400));
      await tester.tap(find.byKey(const Key('first-covered')));
      await settle(tester);
      expect(find.byKey(const Key('covered-yes')), findsOneWidget);
    });
  });

  group('what is covered', () {
    testWidgets('says what Cleer does today, with no cover amount and no promise it cannot keep', (tester) async {
      await pumpScreen(tester, const FirstDealCoveredScreen(), size: const Size(390, 1600));
      expect(find.text('If your first deal goes wrong, a person decides within 72 hours'), findsOneWidget);
      final yes = find.byKey(const Key('covered-yes')), no = find.byKey(const Key('covered-no'));
      for (final line in [
        'It never arrives: you are refunded',
        'It’s not what was agreed: money stays held while a person decides',
        'The seller stops replying: Cleer decides without them',
      ]) {
        expect(find.descendant(of: yes, matching: find.text(line)), findsOneWidget, reason: line);
      }
      for (final line in [
        'Money you paid outside Cleer',
        'A problem reported after the money was released',
        'You gave your delivery code before checking the item',
      ]) {
        expect(find.descendant(of: no, matching: find.text(line)), findsOneWidget, reason: line);
      }
      final third = find.byKey(const Key('covered-step-3'));
      expect(find.descendant(of: third, matching: find.text('A person decides within ${CleerRules.disputeDecision.inHours} hours')), findsOneWidget);
      expect(find.descendant(of: third, matching: find.text('The seller has ${CleerRules.disputeResponse.inHours} hours to answer first.')), findsOneWidget);
      // Nothing from the design's example promise: no first-deal amount, no fix "within 48 hours", no "you can call them".
      for (final gone in ['₦100,000', 'within 48 hours', 'call them', 'in full']) {
        expect(find.textContaining(gone), findsNothing, reason: gone);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('what are you doing?', () {
    testWidgets('lists the seven kinds of deal with what each sets up', (tester) async {
      await pumpScreen(tester, const StartDealScreen(), size: const Size(390, 1500), overrides: _signedIn);
      expect(find.text('What are you doing?'), findsOneWidget);
      expect(find.text('Pick the one closest to it. Cleer sets up the right protection for you.'), findsOneWidget);
      final kinds = {
        'item': ('Buying or selling an item', 'Held until it arrives and is checked'),
        'service': ('Booking a service', 'Haircut, make-up, repairs · small deposit, paid when done'),
        'made': ('Ordering something made for me', 'Cake, clothes, furniture · deposit now, balance on collection'),
        'event': ('A party or event', 'Owambe food, DJ, hall, canopy · paid in parts with clear cancel dates'),
        'stages': ('A job in stages', 'Building, design, repairs · each stage paid when approved'),
        'abroad': ('Buying from abroad', 'Shipped to you, or checked by family in Nigeria'),
        'receiver': ('Someone else will receive it', 'They check it; you keep control of the money'),
      };
      for (final MapEntry(key: id, value: (title, subtitle)) in kinds.entries) {
        final row = find.byKey(Key('kind-$id'));
        expect(find.descendant(of: row, matching: find.text(title)), findsOneWidget, reason: title);
        expect(find.descendant(of: row, matching: find.text(subtitle)), findsOneWidget, reason: subtitle);
      }
      expect(find.text('Not sure? Tell Ava what you’re doing and she picks for you.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an item asks which side you are on, and each answer opens that deal', (tester) async {
      await pumpScreen(tester, const StartDealScreen(), size: const Size(390, 1500), overrides: _signedIn, extraRoutes: _pages);
      await tester.tap(find.byKey(const Key('kind-item')));
      await settle(tester);
      expect(find.byKey(const Key('kind-item-buy')), findsOneWidget);
      expect(find.byKey(const Key('kind-item-sell')), findsOneWidget);
      await tester.tap(find.byKey(const Key('kind-item-sell')));
      await settle(tester);
      expect(find.text('new deal page request'), findsOneWidget);
    });

    testWidgets('someone abroad buying for family at home starts a deal with the receiver in Nigeria', (tester) async {
      await pumpScreen(tester, const StartDealScreen(), size: const Size(390, 1500), overrides: _signedIn, extraRoutes: _pages);
      await tester.tap(find.byKey(const Key('kind-receiver')));
      await settle(tester);
      expect(find.text('new deal page send true'), findsOneWidget);
    });
  });
}
