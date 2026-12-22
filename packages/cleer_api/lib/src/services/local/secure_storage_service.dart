import 'dart:convert';
import 'dart:math';

import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'secure_storage_service.g.dart';

@Riverpod(keepAlive: true)
SecureStorageService secureStorageService(Ref ref) {
  return SecureStorageService(const FlutterSecureStorage());
}

class SecureStorageService {
  final FlutterSecureStorage _storage;
  SecureStorageService(this._storage);

  Future<String> installationId() async {
    const key = 'cleer.installation.id.v1';
    final existing = await _storage.read(key: key);
    if (existing != null && RegExp(r'^[a-f0-9]{64}$').hasMatch(existing))
      return existing;
    final random = Random.secure();
    final value = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _storage.write(key: key, value: value);
    return value;
  }

  // Constants for Key Management
  static const String _flwTokenKey = "FLW_ACCESS_TOKEN";
  static const String _tempPassPrefix = "TEMP_PASS_";
  static const String _hiddenUsernamePrefix = "HIDDEN_USER_";
  static const String _lastNudgeKey = "LAST_NOTIFICATION_NUDGE_TIME";
  static const String _passportKey = "USER_PASSPORT";

  // --- Passport Methods ---
  /// Small non-secret caches (e.g. the bank list) kept between visits to save customers data.
  Future<String?> readCache(String key) => _storage.read(key: 'cache.$key');
  Future<void> writeCache(String key, String value) => _storage.write(key: 'cache.$key', value: value);

  Future<void> savePassport(AuthIdentity identity) async {
    final jsonString = jsonEncode(identity.toJson());
    await _storage.write(key: _passportKey, value: jsonString);
  }

  Future<AuthIdentity?> getCachedPassport() async {
    final jsonString = await _storage.read(key: _passportKey);
    if (jsonString == null) return null;
    try {
      final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
      return AuthIdentity.fromJson(jsonMap);
    } catch (e) {
      return null;
    }
  }

  Future<void> clearPassport() async {
    await _storage.delete(key: _passportKey);
  }

  // --- Flutterwave OAuth Methods ---
  Future<void> saveFlutterwaveToken(String token) async {
    await _storage.write(key: _flwTokenKey, value: token);
  }

  Future<String?> getFlutterwaveToken() async =>
      await _storage.read(key: _flwTokenKey);

  Future<void> clearFlutterwaveToken() async =>
      await _storage.delete(key: _flwTokenKey);

  // --- Temporary Password Methods ---
  Future<void> saveTempPassword(String phoneNumber, String password) async {
    await _storage.write(key: "$_tempPassPrefix$phoneNumber", value: password);
  }

  Future<String?> getTempPassword(String phoneNumber) async {
    return await _storage.read(key: "$_tempPassPrefix$phoneNumber");
  }

  Future<void> deleteTempPassword(String phoneNumber) async {
    await _storage.delete(key: "$_tempPassPrefix$phoneNumber");
  }

  // --- Hidden Username (UUID) Methods ---
  Future<void> saveHiddenUsername(String phoneNumber, String username) async {
    await _storage.write(
      key: "$_hiddenUsernamePrefix$phoneNumber",
      value: username,
    );
  }

  Future<String?> getHiddenUsername(String phoneNumber) async {
    return await _storage.read(key: "$_hiddenUsernamePrefix$phoneNumber");
  }

  Future<void> deleteHiddenUsername(String phoneNumber) async {
    await _storage.delete(key: "$_hiddenUsernamePrefix$phoneNumber");
  }

  // --- Notification Nudge Methods ---
  Future<void> saveLastNotificationNudgeTime(DateTime time) async {
    await _storage.write(key: _lastNudgeKey, value: time.toIso8601String());
  }

  Future<DateTime?> getLastNotificationNudgeTime() async {
    final value = await _storage.read(key: _lastNudgeKey);
    return value != null ? DateTime.tryParse(value) : null;
  }

  /// Profile → Notifications asks for the phone's permission once (prototype v2).
  Future<void> saveProfileNotificationAsked() => _storage.write(key: 'PROFILE_NOTIFICATION_ASKED', value: '1');
  Future<bool> getProfileNotificationAsked() async => await _storage.read(key: 'PROFILE_NOTIFICATION_ASKED') == '1';

  Future<void> saveVerifiedSignupUserId(String phone, String userId) =>
      _storage.write(key: 'VERIFIED_SIGNUP_USER_$phone', value: userId);
  Future<String?> getVerifiedSignupUserId(String phone) =>
      _storage.read(key: 'VERIFIED_SIGNUP_USER_$phone');

  Future<void> saveSignupChannel(String phone, String channel) =>
      _storage.write(key: 'SIGNUP_CHANNEL_$phone', value: channel);
  Future<String?> getSignupChannel(String phone) =>
      _storage.read(key: 'SIGNUP_CHANNEL_$phone');
  Future<Map<String, dynamic>?> getEmailSignupSession(String phone) async {
    final value = await _storage.read(key: 'EMAIL_SIGNUP_$phone');
    return value == null
        ? null
        : Map<String, dynamic>.from(jsonDecode(value) as Map);
  }

  Future<void> saveEmailSignupSession(
    String phone,
    Map<String, dynamic> session,
  ) => _storage.write(key: 'EMAIL_SIGNUP_$phone', value: jsonEncode(session));
  Future<void> clearSignupDelivery(String phone) async {
    await _storage.delete(key: 'VERIFIED_SIGNUP_USER_$phone');
    await _storage.delete(key: 'EMAIL_SIGNUP_$phone');
    await _storage.delete(key: 'SIGNUP_CHANNEL_$phone');
  }
}
