import 'package:freezed_annotation/freezed_annotation.dart';

part 'agreements_state.freezed.dart';

// NEW: sending / receiving (gap 08)
enum OngoingAgreementFilter { all, needsAction, awaitingOtherParty, sending, receiving, disputed }

@freezed
abstract class AgreementsState with _$AgreementsState {
  const factory AgreementsState({
    @Default(0) int selectedTabIndex,
    @Default(OngoingAgreementFilter.all) OngoingAgreementFilter ongoingFilter,
    @Default('') String searchQuery, // NEW (gap 08)
  }) = _AgreementsState;
}
