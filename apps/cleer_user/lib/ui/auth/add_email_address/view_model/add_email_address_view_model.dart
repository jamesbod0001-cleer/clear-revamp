import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/models/update_user_attribute_result/update_user_attribute_result.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/auth/verify_email_address/view_model/verify_email_address_view_model.dart' show lastEmailCodeProvider;
import 'package:cleer_core/models/code_delivery_details/code_delivery_details.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'add_email_address_view_model.g.dart';

@riverpod
class AddEmailAddressViewModel extends _$AddEmailAddressViewModel {
  final _log = AmplifyLogger(tr.addemailaddressviewmodel);

  @override
  FutureOr<UpdateUserAttributeDomainResult?> build() {
    return null;
  }

  Future<void> addEmailAddress(String email) async {
    _log.info('Attempting to add email address');
    state = AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final result = await ref
          .read(authUseCaseProvider.notifier)
          .updateEmail(email);
      return result.fold(
        (result) {
          _log.info('Successfully added email address');
          // Adding the address has just emailed a code: the next page uses it and does not send a second one.
          result.whenOrNull(confirmationRequired: (destination, deliveryMedium) {
            ref.read(lastEmailCodeProvider.notifier).state = (
              at: DateTime.now(),
              owner: ref.read(userProfileProvider).value?.id ?? '',
              details: CodeDeliveryDetails(destination: destination, deliveryMedium: deliveryMedium),
            );
          });
          return result;
        },
        (failure) {
          _log.error('Error adding email address', failure);
          throw failure;
        },
      );
    });
  }
}
