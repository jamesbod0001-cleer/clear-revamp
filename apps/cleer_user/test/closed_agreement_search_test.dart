import 'dart:async';

import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/agreements/widgets/completed_agreements_view.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => SampleData.guestUser;
}

/// Two pages of closed deals; counts every page read.
class _Repo implements AgreementRepository {
  int reads = 0;
  final _deals = SampleData.completedAgreements;
  @override
  Future<ResultDart<PaginatedList<Agreement>, DataFailure>> getUserCompletedAgreements({dynamic nextRequest}) async {
    reads++;
    final half = _deals.length ~/ 2;
    return nextRequest == null
        ? Success(PaginatedList(items: _deals.take(half).toList(), hasNextPage: true, nextRequest: 'page-2'))
        : Success(PaginatedList(items: _deals.skip(half).toList(), hasNextPage: false));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('closed-deal search reads the pages once, not again for each word typed', () async {
    final repo = _Repo();
    final container = ProviderContainer(overrides: [
      userProfileProvider.overrideWith(_Profile.new),
      agreementRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);
    await container.read(userProfileProvider.future);

    // As the search box does: the screen moves from one query to the next while typing.
    final first = container.listen(closedAgreementSearchProvider('lo'), (_, _) {});
    await container.read(closedAgreementSearchProvider('lo').future);
    final second = container.listen(closedAgreementSearchProvider('logo'), (_, _) {});
    first.close();
    final found = await container.read(closedAgreementSearchProvider('logo').future);
    second.close();

    expect(repo.reads, 2, reason: 'two pages, read once');
    final all = SampleData.completedAgreements;
    expect(found.map((a) => a.id).toSet(), {
      for (final a in all)
        if (a.description.toLowerCase().contains('logo') || a.shortCode.toLowerCase().contains('logo') || a.counterpartyName(SampleData.guestUser).toLowerCase().contains('logo')) a.id,
    });
  });
}
