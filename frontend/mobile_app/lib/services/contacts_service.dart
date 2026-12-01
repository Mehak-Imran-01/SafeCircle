import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/trusted_contact.dart';
import 'auth_service.dart';

/// Service handling trusted contacts CRUD API operations with the SafeCircle backend.
class ContactsService {
  final String baseUrl;
  final http.Client _client;

  ContactsService({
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

  /// Retrieves the list of trusted contacts for the authenticated user.
  /// Matches GET /api/v1/contacts/
  Future<List<TrustedContact>> listContacts(String token) async {
    final uri = Uri.parse('$baseUrl/contacts');

    try {
      final response = await _client
          .get(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as List<dynamic>;
        return decoded
            .map((item) => TrustedContact.fromJson(item as Map<String, dynamic>))
            .toList();
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server. Please check your connection.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while fetching trusted contacts.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error: ${e.message}. Please check your connection.',
      );
    }
  }

  /// Adds a new trusted contact for the authenticated user.
  /// Matches POST /api/v1/contacts/
  Future<TrustedContact> createContact({
    required String token,
    required String name,
    required String phoneNumber,
    String? relationship,
  }) async {
    final uri = Uri.parse('$baseUrl/contacts');
    final body = jsonEncode({
      'name': name.trim(),
      'phone_number': phoneNumber.trim(),
      if (relationship != null && relationship.trim().isNotEmpty)
        'relationship': relationship.trim(),
    });

    try {
      final response = await _client
          .post(uri, headers: _headers(token), body: body)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return TrustedContact.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server. Please check your connection.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while adding trusted contact.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error: ${e.message}. Please check your connection.',
      );
    }
  }

  /// Updates an existing trusted contact.
  /// Matches PATCH /api/v1/contacts/{contact_id}
  Future<TrustedContact> updateContact({
    required String token,
    required String contactId,
    String? name,
    String? phoneNumber,
    String? relationship,
  }) async {
    final uri = Uri.parse('$baseUrl/contacts/$contactId');
    final updatePayload = <String, dynamic>{};
    if (name != null) updatePayload['name'] = name.trim();
    if (phoneNumber != null) updatePayload['phone_number'] = phoneNumber.trim();
    if (relationship != null) {
      updatePayload['relationship'] =
          relationship.trim().isEmpty ? null : relationship.trim();
    }

    final body = jsonEncode(updatePayload);

    try {
      final response = await _client
          .patch(uri, headers: _headers(token), body: body)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return TrustedContact.fromJson(data);
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server. Please check your connection.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while updating trusted contact.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error: ${e.message}. Please check your connection.',
      );
    }
  }

  /// Deletes a trusted contact by ID.
  /// Matches DELETE /api/v1/contacts/{contact_id}
  Future<void> deleteContact({
    required String token,
    required String contactId,
  }) async {
    final uri = Uri.parse('$baseUrl/contacts/$contactId');

    try {
      final response = await _client
          .delete(uri, headers: _headers(token))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 204 || response.statusCode == 200) {
        return;
      } else {
        throw _parseError(response);
      }
    } on SocketException catch (_) {
      throw const ApiException(
        'Cannot connect to SafeCircle server. Please check your connection.',
      );
    } on TimeoutException catch (_) {
      throw const ApiException(
        'Connection timed out while deleting trusted contact.',
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        'Network error: ${e.message}. Please check your connection.',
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
    if (response.statusCode == 404) {
      return ApiException('Trusted contact not found.', statusCode: 404);
    }
    return ApiException(
      'Server error (${response.statusCode}). Please try again.',
      statusCode: response.statusCode,
    );
  }
}
