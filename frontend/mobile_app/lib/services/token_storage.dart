import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Service responsible for secure local persistence of JWT access tokens.
/// Does not store passwords or plaintext credentials.
class TokenStorage {
  static const String _tokenKey = 'safecircle_jwt_access_token';
  final FlutterSecureStorage _storage;

  const TokenStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  /// Saves the access token securely.
  Future<void> saveToken(String token) async {
    await _storage.write(key: _tokenKey, value: token);
  }

  /// Retrieves the stored access token, or null if none exists.
  Future<String?> getToken() async {
    return await _storage.read(key: _tokenKey);
  }

  /// Deletes the stored access token upon logout.
  Future<void> deleteToken() async {
    await _storage.delete(key: _tokenKey);
  }

  /// Checks if a valid token is currently stored.
  Future<bool> hasToken() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }
}
