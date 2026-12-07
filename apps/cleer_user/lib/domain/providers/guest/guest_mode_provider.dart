import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'guest_mode_provider.g.dart';

/// Preview mode: browse with sample data, no account.
/// Router: allow shell routes when guestMode is true (see HANDOFF → router.dart).
/// Domain providers (userOngoingAgreementsProvider, userActivitiesProvider, userProfileProvider)
/// should return SampleData.* when guestMode is true instead of calling Amplify.
@Riverpod(keepAlive: true)
class GuestMode extends _$GuestMode {
  @override
  bool build() => false;
  void enter() => state = true;
  void exit() => state = false;
}
