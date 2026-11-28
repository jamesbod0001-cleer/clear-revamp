import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/storefront/widgets/listing_questions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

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
    await pumpScreen(tester, Scaffold(body: ListingQuestionsSheet(listingId: 'l1', title: 'iPhone 13', ownerId: SampleData.guestUser.id!)), overrides: overrides);
    expect(find.text('Any scratches?'), findsOneWidget);
    expect(find.text('Answer'), findsOneWidget);
    expect(find.text('Ask the seller a question'), findsNothing);
  });
}
