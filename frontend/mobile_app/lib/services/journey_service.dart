import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/journey.dart';
import 'auth_service.dart';

/// Service handling Safe Journey creation, retrieval, completion, and cancellation.
class JourneyService {
  final String baseUrl;
  final http.Client _client;

  JourneyService({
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

  /// Starts a new Safe Journey.
  /// Matches POST /api/v1/journeys/
  Future<Journey> startJourney({
    required String token,
    required String destination,
    required DateTime expectedArrivalTime,
    double? destinationLatitude,
    double? destinationLongitude,
  }) async {
    final uri = Uri.parse('$baseUrl/journeys');
    final body = jsonEncode({
      'destination': destination.trim(),
      'expected_arrival_time': expectedArrivalTime.toUtc().toIso8601String(),
      if (destinationLatitude != null && destinationLongitude != null) ...{
        'destination_latitude': destinationLatitude,
        'destination_longitude': destinationLongitude,
      },
    });

    try {
      final response = await _client
          .post(uri, headers: _headers(token), body: body)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Journey.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to start journey. Check your internet connection.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while starting your safe journey.',
      );
    } on http.ClientException catch (e) {
      throw ApiException('Network error starting journey: ${e.message}');
    }
  }

  /// Retrieves the user's current ongoing journey (ACTIVE or OVERDUE).
  /// Returns null when HTTP 404 is returned.
  /// Matches GET /api/v1/journeys/active
  Future<Journey?> getActiveJourney(String token) async {
    final uri = Uri.parse('$baseUrl/journeys/active');

    try {
      final response = await _client
          .get(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Journey.fromJson(data);
      } else if (response.statusCode == 404) {
        return null;
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to check active journey.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while checking active journey.',
      );
    } on http.ClientException catch (e) {
      throw ApiException('Network error checking active journey: ${e.message}');
    }
  }

  /// Lists the authenticated user's journey history.
  /// Matches GET /api/v1/journeys/
  Future<List<Journey>> listJourneys(
    String token, {
    int limit = 20,
    int offset = 0,
  }) async {
    final uri = Uri.parse('$baseUrl/journeys?limit=$limit&offset=$offset');

    try {
      final response = await _client
          .get(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        return list
            .map((item) => Journey.fromJson(item as Map<String, dynamic>))
            .toList();
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to fetch journey history.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while fetching journey history.',
      );
    } on http.ClientException catch (e) {
      throw ApiException('Network error fetching journey history: ${e.message}');
    }
  }

  /// Retrieves details for a specific journey (owner or trusted contact).
  /// Matches GET /api/v1/journeys/{journey_id}
  Future<Journey> getJourneyDetails({
    required String token,
    required String journeyId,
  }) async {
    final uri = Uri.parse('$baseUrl/journeys/$journeyId');

    try {
      final response = await _client
          .get(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Journey.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to view journey details.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while fetching journey details.',
      );
    } on http.ClientException catch (e) {
      throw ApiException('Network error fetching journey details: ${e.message}');
    }
  }

  /// Confirms safe arrival for an active or overdue journey.
  /// Matches PATCH /api/v1/journeys/{journey_id}/complete
  Future<Journey> completeJourney({
    required String token,
    required String journeyId,
  }) async {
    final uri = Uri.parse('$baseUrl/journeys/$journeyId/complete');

    try {
      final response = await _client
          .patch(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Journey.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to confirm safe arrival.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while confirming safe arrival.',
      );
    } on http.ClientException catch (e) {
      throw ApiException('Network error confirming safe arrival: ${e.message}');
    }
  }

  /// Cancels an active or overdue journey.
  /// Matches PATCH /api/v1/journeys/{journey_id}/cancel
  Future<Journey> cancelJourney({
    required String token,
    required String journeyId,
  }) async {
    final uri = Uri.parse('$baseUrl/journeys/$journeyId/cancel');

    try {
      final response = await _client
          .patch(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Journey.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server to cancel journey.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while cancelling journey.',
      );
    } on http.ClientException catch (e) {
      throw ApiException('Network error cancelling journey: ${e.message}');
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
            return ApiException(first['msg'].toString(),
                statusCode: response.statusCode);
          }
        }
      }
    } catch (_) {
      // Fallback
    }

    if (response.statusCode == 401) {
      return ApiException('Session expired. Please log in again.',
          statusCode: 401);
    }
    if (response.statusCode == 409) {
      return ApiException(
        'An active or overdue journey is already in progress.',
        statusCode: 409,
      );
    }
    return ApiException(
      'Server error (${response.statusCode}). Please try again.',
      statusCode: response.statusCode,
    );
  }
}
