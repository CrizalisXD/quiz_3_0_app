import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/storage_keys.dart';

class SecureSessionStore {
  final FlutterSecureStorage _secure;

  const SecureSessionStore({FlutterSecureStorage? secure})
      : _secure = secure ?? const FlutterSecureStorage();

  Future<String?> readSessionJson() async {
    final secureValue = await _secure.read(key: StorageKeys.sessionJson);
    if (secureValue != null && secureValue.isNotEmpty) {
      return secureValue;
    }

    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(StorageKeys.sessionJson);
    if (legacy != null && legacy.isNotEmpty) {
      await _secure.write(key: StorageKeys.sessionJson, value: legacy);
      await prefs.remove(StorageKeys.sessionJson);
      return legacy;
    }

    return null;
  }

  Future<void> writeSessionJson(String json) async {
    await _secure.write(key: StorageKeys.sessionJson, value: json);
  }

  Future<void> deleteSession() async {
    await _secure.delete(key: StorageKeys.sessionJson);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(StorageKeys.sessionJson);
  }
}
