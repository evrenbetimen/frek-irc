/// SASL passwords live in the macOS keychain, not in the archive.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class SecretStore {
  Future<String?> readPassword(String networkId);

  Future<void> writePassword(String networkId, String password);

  Future<void> deletePassword(String networkId);

  bool get available;
}

/// Keychain backed store. When the keychain refuses access (for example an
/// unsigned debug build) the store reports [available] false and the app keeps
/// the password for the session only.
class KeychainSecretStore implements SecretStore {
  KeychainSecretStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            );

  final FlutterSecureStorage _storage;
  final Map<String, String> _sessionCache = <String, String>{};
  bool _available = true;

  @override
  bool get available => _available;

  String _key(String networkId) => 'frek.sasl.$networkId';

  @override
  Future<String?> readPassword(String networkId) async {
    if (!_available) return _sessionCache[networkId];
    try {
      final value = await _storage.read(key: _key(networkId));
      if (value != null) _sessionCache[networkId] = value;
      return value;
    } catch (error) {
      _available = false;
      debugPrint('keychain unavailable: $error');
      return _sessionCache[networkId];
    }
  }

  @override
  Future<void> writePassword(String networkId, String password) async {
    _sessionCache[networkId] = password;
    if (!_available) return;
    try {
      await _storage.write(key: _key(networkId), value: password);
    } catch (error) {
      _available = false;
      debugPrint('keychain write failed: $error');
    }
  }

  @override
  Future<void> deletePassword(String networkId) async {
    _sessionCache.remove(networkId);
    if (!_available) return;
    try {
      await _storage.delete(key: _key(networkId));
    } catch (_) {
      // Deleting a missing item is not an error worth surfacing.
    }
  }
}

class MemorySecretStore implements SecretStore {
  final Map<String, String> _values = <String, String>{};

  @override
  bool get available => true;

  @override
  Future<String?> readPassword(String networkId) async => _values[networkId];

  @override
  Future<void> writePassword(String networkId, String password) async {
    _values[networkId] = password;
  }

  @override
  Future<void> deletePassword(String networkId) async {
    _values.remove(networkId);
  }
}
