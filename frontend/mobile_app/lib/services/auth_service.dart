import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/auth_token.dart';
import '../models/user.dart';

/// Exception thrown for any SafeCircle API errors.
class ApiException implements Exception {
  final String message;
  final int? statusCode;

  const ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Service handling authentication endpoints: register, login, and current user profile.
class AuthService {
  final String baseUrl;
  final http.Client _client;

  AuthService({
    this.baseUrl = 'http://127.0.0.1:8000/api/v1',
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> _headers({String? token}) {
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// Registers a new user with the SafeCircle backend.
  /// Matches POST /api/v1/auth/register schema.
  Future<User> register({
    required String fullName,
    required String email,
    required String phoneNumber,
    required String password,
  }) async {
    final uri = Uri.parse('$baseUrl/auth/register');
    final body = jsonEncode({
      'full_name': fullName.trim(),
      'email': email.trim().toLowerCase(),
      'phone_number': phoneNumber.trim(),
      'password': password,
    });

    try {
      final response = await _client
          .post(uri, headers: _headers(), body: body)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return User.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server. Please check your connection or verify the backend is running.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out. SafeCircle server did not respond in time.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error: ${e.message}. Please check your connection.',
      );
    }
  }

  /// Authenticates a user with email and password.
  /// Matches POST /api/v1/auth/login schema.
  Future<AuthToken> login({
    required String email,
    required String password,
  }) async {
    final uri = Uri.parse('$baseUrl/auth/login');
    final body = jsonEncode({
      'email': email.trim().toLowerCase(),
      'password': password,
    });

    try {
      final response = await _client
          .post(uri, headers: _headers(), body: body)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return AuthToken.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server. Please check your connection or verify the backend is running.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out. SafeCircle server did not respond in time.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error: ${e.message}. Please check your connection.',
      );
    }
  }

  /// Retrieves current authenticated user profile using Bearer JWT token.
  /// Matches GET /api/v1/auth/me schema.
  Future<User> getCurrentUser(String token) async {
    final uri = Uri.parse('$baseUrl/auth/me');

    try {
      final response = await _client
          .get(uri, headers: _headers(token: token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return User.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server. Please check your connection or verify the backend is running.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out. SafeCircle server did not respond in time.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error: ${e.message}. Please check your connection.',
      );
    }
  }

  /// Registers an FCM device token with the SafeCircle backend.
  /// Matches POST /api/v1/devices/register schema.
  Future<Map<String, dynamic>> registerDeviceToken({
    required String fcmToken,
    required String jwtToken,
    String platform = 'android',
  }) async {
    final uri = Uri.parse('$baseUrl/devices/register');
    final body = jsonEncode({
      'token': fcmToken.trim(),
      'platform': platform.trim().toLowerCase(),
    });

    try {
      final response = await _client
          .post(uri, headers: _headers(token: jwtToken), body: body)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data;
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to register device token.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while registering device token.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error while registering device token: ${e.message}',
      );
    }
  }

  /// Deactivates an FCM device token on the SafeCircle backend.
  /// Matches POST /api/v1/devices/unregister schema.
  Future<Map<String, dynamic>> unregisterDeviceToken({
    required String fcmToken,
    required String jwtToken,
  }) async {
    final uri = Uri.parse('$baseUrl/devices/unregister');
    final body = jsonEncode({
      'token': fcmToken.trim(),
    });

    try {
      final response = await _client
          .post(uri, headers: _headers(token: jwtToken), body: body)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data;
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to unregister device token.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while unregistering device token.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error while unregistering device token: ${e.message}',
      );
    }
  }

  /// Parses error responses from FastAPI backend into human-readable messages.
  ApiException _parseError(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is String) {
          return ApiException(detail, statusCode: response.statusCode);
        } else if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map && first.containsKey('msg')) {
            return ApiException(first['msg'].toString(), statusCode: response.statusCode);
          }
        }
        if (decoded.containsKey('message')) {
          return ApiException(decoded['message'].toString(), statusCode: response.statusCode);
        }
      }
    } catch (_) {
      // Fallback if response body is not JSON
    }

    if (response.statusCode == 401) {
      return ApiException('Invalid credentials or session expired.', statusCode: 401);
    }
    if (response.statusCode == 409) {
      return ApiException('A user with this email already exists.', statusCode: 409);
    }
    return ApiException(
      'Server returned error (${response.statusCode}). Please try again.',
      statusCode: response.statusCode,
    );
  }
}
