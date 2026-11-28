import 'package:freezed_annotation/freezed_annotation.dart';

part 'sign_up_params.freezed.dart';

@freezed
abstract class SignUpParams with _$SignUpParams {
  const factory SignUpParams({
    required String firstName,
    required String lastName,
    required String phoneNumber,
    String? email,
    /// SMS for phone verification. Email verification uses its own Cognito flow.
    String? otpChannel,
    @Default('') String username,
    @Default('') String password,
  }) = _SignUpParams;
}
