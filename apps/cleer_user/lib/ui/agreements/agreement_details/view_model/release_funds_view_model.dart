import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'dart:convert';
import 'package:cleer_api/cleer_api.dart' show amplifyAPIProvider;
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'release_funds_view_model.g.dart';

@riverpod
class ReleaseFundsViewModel extends _$ReleaseFundsViewModel {
  final _log = AmplifyLogger(tr.releasefundsviewmodel);

  @override
  FutureOr<void> build(String agreementId) {}

  Future<void> releaseFunds({required String password, String? totp}) async {
    _log.info('Attempting to release funds for agreement: $agreementId');

    // Prevent premature disposal when the parent widget unmounts this card
    final keepAliveLink = ref.keepAlive();
    state = const AsyncValue.loading();

    try {
      final agreementResult = await ref
          .read(agreementUseCaseProvider.notifier)
          .getAgreement(agreementId);

      if (agreementResult.isError()) {
        _log.error('Error getting agreement $agreementId');
        state = AsyncValue.error(
          agreementResult.exceptionOrNull()!,
          StackTrace.current,
        );
        return;
      }

      final agreement = agreementResult.getOrNull()!;
      _log.info('Successfully retrieved agreement $agreementId');

      final isMilestone =
          agreement.disbursementType == DisbursementType.milestones;
      final activeMilestoneId = agreement.activeMilestoneId;

      if (isMilestone && activeMilestoneId == null) throw StateError('No active milestone');
      final request = GraphQLRequest<String>(
        document: r'mutation W($action: String!, $input: AWSJSON!) { clientWrite(action: $action, input: $input) }',
        variables: {'action': 'releaseFunds', 'input': jsonEncode({'agreementId': agreementId, 'password': password,
          if (totp != null && totp.isNotEmpty) 'totp': totp, if (isMilestone) 'milestoneId': activeMilestoneId})},
        authorizationMode: APIAuthorizationType.userPools,
      );
      final response = await ref.read(amplifyAPIProvider).mutate(request: request).response;
      if (response.hasErrors || response.data == null) throw Exception(response.errors.firstOrNull?.message ?? 'Release failed');
      ref.invalidate(agreementDetailsProvider(agreementId));
      state = const AsyncValue.data(null);
    } catch (e, stack) {
      _log.error('Unexpected crash in release funds flow', e);
      state = AsyncValue.error(e, stack);
    } finally {
      // Safely release the provider lock so Riverpod can clean it up
      keepAliveLink.close();
    }
  }
}
