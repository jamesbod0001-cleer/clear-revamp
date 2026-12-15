import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/storefront/widgets/listing_questions.dart';
import 'package:cleer/ui/support/widgets/support_chat_screen.dart' show avaFindLocation;
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Shop extends Fake implements StorefrontRepository {
  _Shop(this.draft);
  final String? draft;
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success({'answer': draft});
  }
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _Profile extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

void main() {
  final overrides = [
    guestModeProvider.overrideWith(_GuestOff.new),
    userProfileProvider.overrideWith(_Profile.new),
    publicQuestionsProvider('l1').overrideWith((ref) async => [(question: 'Is it the 256GB model?', answer: 'Yes, 256GB.', askedBy: 'Ada')]),
    sellerQuestionsProvider(null).overrideWith((ref) async => [(id: 'q2', listingId: 'l1', listingTitle: 'iPhone 13', question: 'Any scratches?', answer: null)]),
  ];

  testWidgets('a buyer sees answered questions and can ask one', (tester) async {
    await pumpScreen(tester, const Scaffold(body: ListingQuestionsSheet(listingId: 'l1', title: 'iPhone 13', ownerId: 'someone-else')), overrides: overrides);
    expect(find.text('Is it the 256GB model?'), findsOneWidget);
    expect(find.text('Asked by Ada'), findsOneWidget);
    expect(find.text('Ask the seller a question'), findsOneWidget);
    expect(find.text('Any scratches?'), findsNothing, reason: 'unanswered questions are the seller’s only');
  });

  testWidgets('the shop owner answers instead of asking', (tester) async {
    await pumpScreen(tester, Scaffold(body: ListingQuestionsSheet(listingId: 'l1', title: 'iPhone 13', ownerId: SampleData.guestUser.id)), overrides: overrides);
    expect(find.text('Any scratches?'), findsOneWidget);
    expect(find.text('Answer'), findsOneWidget);
    expect(find.text('Ask the seller a question'), findsNothing);
  });

  testWidgets('Suggest an answer puts Ava’s draft in the box and posts nothing until the seller taps Answer', (tester) async {
    final shop = _Shop('Yes, it comes with a wig cap.');
    await pumpScreen(tester, Scaffold(body: ListingQuestionsSheet(listingId: 'l1', title: 'iPhone 13', ownerId: SampleData.guestUser.id)),
        overrides: [...overrides, storefrontRepositoryProvider.overrideWithValue(shop)]);
    await tester.tap(find.byKey(const ValueKey('qa-suggest')));
    await tester.pumpAndSettle();
    expect(find.text('Yes, it comes with a wig cap.'), findsOneWidget);
    expect(find.text('Ava’s draft, from your listing. Check it, then tap Answer.'), findsOneWidget);
    expect(shop.calls.map((c) => c.$1), ['suggestAnswer'], reason: 'the draft is not posted for the seller');
    expect(shop.calls.single.$2['id'], 'q2');
    await tester.tap(find.text('Answer'));
    await tester.pumpAndSettle();
    expect(shop.calls.last.$1, 'answerQuestion');
    expect(shop.calls.last.$2['answer'], 'Yes, it comes with a wig cap.');
  });

  testWidgets('when the listing does not say, the box stays empty and the seller is told to answer themselves', (tester) async {
    final shop = _Shop(null);
    await pumpScreen(tester, Scaffold(body: ListingQuestionsSheet(listingId: 'l1', title: 'iPhone 13', ownerId: SampleData.guestUser.id)),
        overrides: [...overrides, storefrontRepositoryProvider.overrideWithValue(shop)]);
    await tester.tap(find.byKey(const ValueKey('qa-suggest')));
    await tester.pumpAndSettle();
    expect(find.text('Your listing doesn’t say. Answer this one in your own words.'), findsOneWidget);
    expect(find.byKey(const Key('qa-answer-problem')), findsOneWidget, reason: 'said inside the sheet, not in a snackbar behind it');
    expect(find.text('Ava’s draft, from your listing. Check it, then tap Answer.'), findsNothing);
    expect(shop.calls.length, 1);
  });

  testWidgets('Answer with an empty box says so in the sheet and posts nothing', (tester) async {
    final shop = _Shop(null);
    await pumpScreen(tester, Scaffold(body: ListingQuestionsSheet(listingId: 'l1', title: 'iPhone 13', ownerId: SampleData.guestUser.id)),
        overrides: [...overrides, storefrontRepositoryProvider.overrideWithValue(shop)]);
    await tester.tap(find.text('Answer'));
    await tester.pumpAndSettle();
    expect(find.text('Type your answer first.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing, reason: 'a snackbar sits behind the sheet, unseen');
    expect(shop.calls, isEmpty);
  });

  test('only Ava’s product search opens Find a product, with the item and area filled in', () {
    expect(avaFindLocation('find:iPhone%2013:Ikeja'), '/nearby?q=iPhone+13&area=Ikeja');
    expect(avaFindLocation('find:wig:'), '/nearby?q=wig');
    expect(avaFindLocation('find::Ikeja'), isNull);
    expect(avaFindLocation('find:a:b:c'), isNull);
    expect(avaFindLocation('agreements'), isNull);
    expect(avaFindLocation('find:%E0%A4%A:x'), isNull);
  });
}
