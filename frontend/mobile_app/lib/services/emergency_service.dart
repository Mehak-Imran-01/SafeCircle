import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/emergency.dart';
import 'auth_service.dart';

/// Service handling emergency creation, active status check, and cancellation.
class EmergencyService {
  final String baseUrl;
  final http.Client _client;

  EmergencyService({
    this.baseUrl = 'http://127.0.0.1:8000/api/v1',
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> _headers(String token) {
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  /// Triggers a new SOS emergency event with GPS coordinates and optional note.
  /// Matches POST /api/v1/emergencies/
  Future<Emergency> triggerSOS({
    required String token,
    required double latitude,
    required double longitude,
    double? locationAccuracy,
    String? emergencyMessage,
  }) async {
    final uri = Uri.parse('$baseUrl/emergencies');
    final body = jsonEncode({
      'latitude': latitude,
      'longitude': longitude,
      if (locationAccuracy != null && locationAccuracy > 0)
        'location_accuracy': locationAccuracy,
      if (emergencyMessage != null && emergencyMessage.trim().isNotEmpty)
        'emergency_message': emergencyMessage.trim(),
    });

    try {
      final response = await _client
          .post(uri, headers: _headers(token), body: body)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Emergency.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to trigger SOS. Check internet connection.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while sending SOS alert. Please retry immediately.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error during SOS dispatch: ${e.message}',
      );
    }
  }

  /// Checks if the authenticated user has an ongoing active emergency.
  /// Returns null if no active emergency is currently found (HTTP 404).
  /// Matches GET /api/v1/emergencies/active
  Future<Emergency?> getActiveEmergency(String token) async {
    final uri = Uri.parse('$baseUrl/emergencies/active');

    try {
      final response = await _client
          .get(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Emergency.fromJson(data);
      } else if (response.statusCode == 404) {
        return null;
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to check emergency status.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while checking emergency status.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error checking emergency status: ${e.message}',
      );
    }
  }

  /// Retrieves the authenticated user's emergency history.
  /// Matches GET /api/v1/emergencies/
  Future<List<Emergency>> listEmergencies(
    String token, {
    int limit = 20,
    int offset = 0,
  }) async {
    final uri = Uri.parse('$baseUrl/emergencies?limit=$limit&offset=$offset');

    try {
      final response = await _client
          .get(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as List<dynamic>;
        return decoded
            .map((item) => Emergency.fromJson(item as Map<String, dynamic>))
            .toList();
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to load emergency history.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while loading emergency history.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error loading emergency history: ${e.message}',
      );
    }
  }

  /// Cancels an active emergency belonging to the current user.
  /// Matches PATCH /api/v1/emergencies/{emergency_id}/cancel
  Future<Emergency> cancelEmergency({
    required String token,
    required String emergencyId,
  }) async {
    final uri = Uri.parse('$baseUrl/emergencies/$emergencyId/cancel');

    try {
      final response = await _client
          .patch(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Emergency.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to cancel emergency.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while cancelling emergency.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error cancelling emergency: ${e.message}',
      );
    }
  }

  /// Retrieves emergency details by ID using the authenticated user's JWT.
  /// Allowed for the emergency sender and authorized trusted contacts.
  /// Matches GET /api/v1/emergencies/{emergency_id}
  Future<Emergency> getEmergencyDetails({
    required String token,
    required String emergencyId,
  }) async {
    final uri = Uri.parse('$baseUrl/emergencies/$emergencyId');

    try {
      final response = await _client
          .get(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Emergency.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to view emergency details.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while fetching emergency details.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error fetching emergency details: ${e.message}',
      );
    }
  }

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
      }
    } catch (_) {
      // Fallback
    }

    if (response.statusCode == 401) {
      return ApiException('Session expired. Please log in again.', statusCode: 401);
    }
    if (response.statusCode == 409) {
      return ApiException(
        'An active emergency is already in progress. Please cancel or resolve it first.',
        statusCode: 409,
      );
    }
    if (response.statusCode == 404) {
      return ApiException('Emergency record not found.', statusCode: 404);
    }
    return ApiException(
      'Server error (${response.statusCode}). Please try again.',
      statusCode: response.statusCode,
    );
  }
}
