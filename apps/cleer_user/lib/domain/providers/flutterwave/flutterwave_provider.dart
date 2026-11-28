import 'dart:convert';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/payment_method/payment_method.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:collection/collection.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'flutterwave_provider.g.dart';

@Riverpod(keepAlive: true)
Future<List<Bank>> getBanks(Ref ref, CountryCode countryCode) async {
  final repository = ref.watch(flutterwaveRepositoryProvider);
  final storage = ref.watch(secureStorageServiceProvider);
  // The list (~700 banks) rarely changes: reuse it for a week instead of downloading it every visit.
  final key = 'banks.v1.${countryCode.name}';
  try {
    final cached = await storage.readCache(key);
    if (cached != null) {
      final map = jsonDecode(cached) as Map<String, dynamic>;
      final age = DateTime.now().difference(DateTime.parse(map['at'] as String));
      final rows = (map['banks'] as List).cast<Map<String, dynamic>>();
      if (age < const Duration(days: 7) && rows.isNotEmpty) {
        return organiseBanks([for (final b in rows) Bank(id: b['id'] as String, code: b['code'] as String, name: b['name'] as String)]);
      }
    }
  } catch (_) {/* A damaged cache is ignored and replaced. */}
  final result = await repository.getBanks(countryCode);
  final banks = result.fold((banks) => banks, (failure) => throw failure);
  if (banks.isNotEmpty) {
    try {
      await storage.writeCache(key, jsonEncode({
        'at': DateTime.now().toIso8601String(),
        'banks': [for (final b in banks) {'id': b.id, 'code': b.code, 'name': b.name}],
      }));
    } catch (_) {/* Caching is best effort. */}
  }
  return organiseBanks(banks);
}

/// Banks most Nigerians use, shown first so nobody scrolls through ~700 entries to find them.
const _popularBanks = ['opay', 'moniepoint', 'palmpay', 'kuda', 'access bank', 'guaranty trust', 'zenith', 'first bank',
  'united bank for africa', 'fidelity', 'wema', 'first city monument', 'union bank', 'sterling', 'stanbic', 'ecobank'];

/// Trims stray spaces (one name started with a space and sorted first), removes duplicates and puts popular banks first.
List<Bank> organiseBanks(List<Bank> banks) {
  final seen = <String>{};
  final clean = [
    for (final b in banks)
      if (b.name.trim().isNotEmpty && seen.add(b.code)) b.copyWith(name: b.name.trim().replaceAll(RegExp(r'\s+'), ' ')),
  ];
  int rank(Bank b) {
    final n = b.name.toLowerCase();
    final i = _popularBanks.indexWhere((p) => n.startsWith(p));
    return i < 0 ? _popularBanks.length : i;
  }
  clean.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return clean;
}

@Riverpod(keepAlive: true)
Future<List<PaymentMethod>> flutterwaveSavedPaymentMethods(Ref ref) async {
  final repository = ref.watch(flutterwaveRepositoryProvider);
  final user = ref.watch(userProfileProvider.select((value) {
    final user = value.value;
    return user == null ? null : (user.id, jsonEncode(user.flutterwavePaymentMethodIds));
  }));
  if (user == null) return [];

  final ids = (jsonDecode(user.$2) as List).cast<String>();
  if (ids.isEmpty) return [];

  final results = await Future.wait(
    ids.map((id) => repository.getPaymentMethod(id)),
  );

  // A failed lookup is not evidence that a saved method does not exist.
  return results.map((result) => result.getOrThrow()).toList();
}

@riverpod
bool hasOpayMethod(Ref ref) {
  final savedMethods =
      ref.watch(flutterwaveSavedPaymentMethodsProvider).value ?? [];

  return savedMethods.any((m) => m.type == PaymentMethodType.opay);
}

@riverpod
PaymentMethod? opayMethod(Ref ref) {
  return ref
      .watch(flutterwaveSavedPaymentMethodsProvider)
      .value
      ?.firstWhereOrNull((m) => m.type == PaymentMethodType.opay);
}

@riverpod
bool hasBankUSSDMethod(Ref ref, String bankCode) {
  final savedMethods =
      ref.watch(flutterwaveSavedPaymentMethodsProvider).value ?? [];

  return savedMethods.any(
    (m) =>
        m.type == PaymentMethodType.ussd &&
        m.ussdDetails?.accountBankCode == bankCode,
  );
}

@riverpod
PaymentMethod? bankUSSDMethod(Ref ref, String bankCode) {
  return ref
      .watch(flutterwaveSavedPaymentMethodsProvider)
      .value
      ?.firstWhereOrNull(
        (m) =>
            m.type == PaymentMethodType.ussd &&
            m.ussdDetails?.accountBankCode == bankCode,
      );
}


