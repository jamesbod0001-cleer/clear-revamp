import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer_core/models/user/user.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'recipient_resolution.freezed.dart';

@freezed
abstract class RecipientResolution with _$RecipientResolution {
  const factory RecipientResolution({
    required String accountName,
    required String accountNumber,
    required String bankCode,
    User? recipient,
    int? trustScore,
    DateTime? recipientJoinedAt,
    required bool isRegisteredUser,
    PayoutDestination? payoutDestination,
  }) = _RecipientResolution;
}
