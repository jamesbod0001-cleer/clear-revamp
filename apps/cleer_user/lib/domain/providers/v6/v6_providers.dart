import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/utils/auth_identifier.dart';
import 'dart:convert';

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_auth_cognito/amplify_auth_cognito.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/data/countries.dart';
import 'package:cleer_core/data/nigerian_banks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// v6 providers. Plain Riverpod (no codegen) so nothing extra needs build_runner.

Map<String, dynamic> _map(dynamic v) =>
    v == null ? <String, dynamic>{} : Map<String, dynamic>.from(v as Map);

// ---------------- F5 banks ----------------
final banksProvider = FutureProvider<List<NgBank>>((ref) async {
  try {
    final r = _map(
      await runGrowth(ref.watch(growthRepositoryProvider), 'banks'),
    );
    final list = ((r['banks'] as List?) ?? const [])
        .map((b) => _map(b))
        .map(
          (b) => NgBank(
            _shortFor(b['name'] as String),
            b['name'] as String,
            b['type'] as String? ?? 'Commercial',
            b['code'] as String?,
          ),
        )
        .toList();
    return list.length > 20 ? list : fallbackNigerianBanks;
  } catch (_) {
    return fallbackNigerianBanks;
  }
});

String _shortFor(String name) {
  for (final b in fallbackNigerianBanks) {
    if (b.name.toLowerCase() == name.toLowerCase()) return b.short;
  }
  return name
      .replaceAll(
        RegExp(
          r'\s*(Microfinance Bank|Bank of Nigeria|Bank|Nigeria|Limited|Plc)\b',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
}

// ---------------- F4 sign-up from abroad ----------------
enum OtpChannel { sms, whatsapp, email }

class AbroadSignup {
  const AbroadSignup({
    this.countryIso = 'GB',
    this.phone = '',
    this.email = '',
    this.channel = OtpChannel.email,
    this.firstName = '',
    this.lastName = '',
  });
  final String firstName, lastName;
  final String countryIso, phone, email;
  final OtpChannel channel;
  Country get country => countryByIso(countryIso);
  String get e164 => loginPhoneWithCountry(phone, countryIso) ?? '';
  bool get isValid =>
      e164.isNotEmpty && RegExp(r'^\S+@\S+\.\S+$').hasMatch(email.trim());
  String get otpChannelValue => switch (channel) {
    OtpChannel.sms => 'SMS',
    OtpChannel.whatsapp => 'WHATSAPP',
    OtpChannel.email => 'EMAIL',
  };
  AbroadSignup copyWith({
    String? countryIso,
    String? phone,
    String? email,
    OtpChannel? channel,
    String? firstName,
    String? lastName,
  }) => AbroadSignup(
    countryIso: countryIso ?? this.countryIso,
    phone: phone ?? this.phone,
    email: email ?? this.email,
    channel: channel ?? this.channel,
    firstName: firstName ?? this.firstName,
    lastName: lastName ?? this.lastName,
  );

  /// Cognito attributes for signUp (see HANDOFF v6 F4).
  Map<CognitoUserAttributeKey, String> get cognitoAttributes => {
    CognitoUserAttributeKey.phoneNumber: e164,
    CognitoUserAttributeKey.email: email.trim(),
    const CognitoUserAttributeKey.custom('otp_channel'): otpChannelValue,
  };
}

class AbroadSignupNotifier extends Notifier<AbroadSignup?> {
  @override
  AbroadSignup? build() => null;
  void start() => state = const AbroadSignup();
  void cancel() => state = null;
  void update(AbroadSignup Function(AbroadSignup s) f) =>
      state = f(state ?? const AbroadSignup());
}

final abroadSignupProvider =
    NotifierProvider<AbroadSignupNotifier, AbroadSignup?>(
      AbroadSignupNotifier.new,
    );

class BankCheckStart {
  BankCheckStart(Map<String, dynamic> m)
    : id = m['id'] as String,
      reference = m['reference'] as String,
      amount = (m['amount'] as num).toInt(),
      accountNumber = _map(m['account'])['number'] as String? ?? '',
      accountBank = _map(m['account'])['bank'] as String? ?? '',
      accountName = _map(m['account'])['name'] as String? ?? 'Cleer Verify';
  final String id, reference, accountNumber, accountBank, accountName;
  final int amount;
}

/// Starts a bank check: the account to send to, the amount and the narration that finds the transfer. The server
/// reads the sender's bank from the transfer itself, so [bank] is only a note of what the person said they would use.
Future<BankCheckStart> startBankCheck(WidgetRef ref, {NgBank? bank}) async => BankCheckStart(
  _map(
    await runGrowth(ref.read(growthRepositoryProvider), 'bankCheckStart', {
      if (bank != null) ...{'bankCode': bank.code, 'bankName': bank.name},
    }),
  ),
);

/// Returns PENDING | MATCHED | MISMATCH | REVIEW | WRONG_AMOUNT | EXPIRED plus the outcome and sender details.
Future<Map<String, dynamic>> bankCheckStatus(WidgetRef ref, String id) async =>
    _map(
      await runGrowth(ref.read(growthRepositoryProvider), 'bankCheckStatus', {
        'id': id,
      }),
    );

/// Sends the uploaded proof of a new surname (marriage certificate, deed poll) for a person at Cleer to review.
Future<Map<String, dynamic>> sendBankCheckProof(WidgetRef ref, String id, String key) async =>
    _map(await runGrowth(ref.read(growthRepositoryProvider), 'bankCheckProof', {'id': id, 'key': key}));

// ---------------- F6 trusted person ----------------
class TrustedPersonInfo {
  TrustedPersonInfo(Map<String, dynamic> m)
    : id = m['id'] as String,
      name = m['name'] as String,
      phoneLast4 = m['phoneLast4'] as String? ?? '',
      relationship = m['relationship'] as String? ?? 'OTHER',
      canReport = m['canReport'] as bool? ?? true,
      canRelease = m['canRelease'] as bool? ?? false,
      status = m['status'] as String? ?? 'INVITED',
      reportReason = m['reportReason'] as String?;
  final String id, name, phoneLast4, relationship, status;
  final bool canReport, canRelease;
  final String? reportReason;
  String get firstName => name.split(' ').first;
}

final trustedPersonProvider = FutureProvider.family<TrustedPersonInfo?, String>(
  (ref, agreementId) async {
    rereadOnChange(ref, agreementId: agreementId);
    final r = _map(
      await runGrowth(
        ref.watch(growthRepositoryProvider),
        'trustedForAgreement',
        {'agreementId': agreementId},
      ),
    );
    return r['trustedPerson'] == null
        ? null
        : TrustedPersonInfo(_map(r['trustedPerson']));
  },
);

Future<void> saveTrustedPerson(
  WidgetRef ref, {
  required String agreementId,
  required String name,
  required String phone10,
  required String relationship,
  required bool canReport,
  required bool canRelease,
  bool update = false,
}) async {
  await runGrowth(
    ref.read(growthRepositoryProvider),
    update ? 'trustedUpdate' : 'trustedCreate',
    {
      'agreementId': agreementId,
      'name': name,
      'phone': phone10,
      'relationship': relationship,
      'canReport': canReport,
      'canRelease': canRelease,
    },
  );
  ref.invalidate(trustedPersonProvider(agreementId));
}

Future<void> revokeTrustedPerson(
  WidgetRef ref, {
  required String agreementId,
  required String trustedPersonId,
}) async {
  await runGrowth(ref.read(growthRepositoryProvider), 'trustedRevoke', {
    'trustedPersonId': trustedPersonId,
  });
  ref.invalidate(trustedPersonProvider(agreementId));
}

/// Public SMS-link API (API key auth, no sign-in). Used by TrustedLinkScreen (/t/:token).
class TrustedLinkApi {
  static const _doc =
      r'mutation T($token: String!, $action: String!, $payload: AWSJSON) { trustedLinkAction(token: $token, action: $action, payload: $payload) }';

  static Future<Map<String, dynamic>> call(
    String token,
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    final res = await Amplify.API
        .mutate(
          request: GraphQLRequest<String>(
            document: _doc,
            variables: {
              'token': token,
              'action': action,
              'payload': jsonEncode(payload),
            },
            authorizationMode: APIAuthorizationType.apiKey,
          ),
        )
        .response;
    if (res.hasErrors) {
      final msg = res.errors.first.message;
      throw TrustedLinkError(
        msg.contains('|') ? msg.split('|').last : msg,
        msg.contains('|') ? msg.split('|').first : 'ERROR',
      );
    }
    final data = jsonDecode(res.data!) as Map<String, dynamic>;
    final raw = data['trustedLinkAction'];
    return raw is String
        ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
        : _map(raw);
  }
}

class TrustedLinkError implements Exception {
  TrustedLinkError(this.message, this.code);
  final String message, code;
  @override
  String toString() => message;
}

// ---------------- F7 receipts + statements ----------------
// Money records belong to one account: they are dropped when the screen closes and reloaded when the signed-in user changes.
final receiptProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, agreementId) async {
      ref.watch(userProfileProvider.select((p) => p.value?.id));
      return _map(
        await runGrowth(ref.watch(growthRepositoryProvider), 'receipt', {
          'agreementId': agreementId,
        }),
      );
    });

/// month = 'YYYY-MM'
final statementProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, month) async {
      ref.watch(userProfileProvider.select((p) => p.value?.id));
      return _map(
        await runGrowth(ref.watch(growthRepositoryProvider), 'statement', {
          'month': month,
        }),
      );
    });

/// Monthly statement email (on by default). { enabled, email, verified }
final statementEmailProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
      ref.watch(userProfileProvider.select((p) => p.value?.id));
      return _map(
        await runGrowth(
          ref.watch(growthRepositoryProvider),
          'statementEmailGet',
        ),
      );
    });

Future<void> setStatementEmail(WidgetRef ref, bool enabled) async {
  await runGrowth(ref.read(growthRepositoryProvider), 'statementEmailSet', {
    'enabled': enabled,
  });
  ref.invalidate(statementEmailProvider);
}

/// Sends one month's statement PDF to the user's email now. Returns the address it went to.
Future<String> emailStatementNow(WidgetRef ref, String month) async =>
    _map(
          await runGrowth(
            ref.read(growthRepositoryProvider),
            'statementEmailSendNow',
            {'month': month},
          ),
        )['email']
        as String? ??
    'your email';

// ---------------- F8 privacy ----------------
final privacyPrefsProvider = FutureProvider<Map<String, dynamic>>(
  (ref) async =>
      _map(await runGrowth(ref.watch(growthRepositoryProvider), 'privacyGet')),
);

Future<void> setPrivacyPref(WidgetRef ref, String key, bool value) async {
  await runGrowth(ref.read(growthRepositoryProvider), 'privacySet', {
    key: value,
  });
  ref.invalidate(privacyPrefsProvider);
}

Future<Map<String, dynamic>> requestDataExport(WidgetRef ref) async =>
    _map(await runGrowth(ref.read(growthRepositoryProvider), 'dataExport'));
