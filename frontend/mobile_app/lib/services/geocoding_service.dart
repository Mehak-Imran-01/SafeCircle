import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Represents a geocoded place or address returned by [GeocodingService].
class GeocodedPlace {
  final String displayName;
  final String shortName;
  final double latitude;
  final double longitude;

  const GeocodedPlace({
    required this.displayName,
    required this.shortName,
    required this.latitude,
    required this.longitude,
  });

  @override
  String toString() =>
      'GeocodedPlace(shortName: $shortName, lat: $latitude, lon: $longitude)';
}

/// Exception thrown when geocoding search or reverse lookup fails.
class GeocodingException implements Exception {
  final String message;
  const GeocodingException(this.message);

  @override
  String toString() => message;
}

/// Replaceable interface for forward place search and reverse geocoding.
abstract class GeocodingService {
  Future<List<GeocodedPlace>> searchPlaces(String query);

  Future<String?> reverseGeocode(double latitude, double longitude);
}

/// OpenStreetMap Nominatim implementation respecting usage policy:
/// - Explicit SafeCircle User-Agent header
/// - In-memory caching for repeated queries and coordinate lookups
/// - Bounded result count and request timeout
class NominatimGeocodingService implements GeocodingService {
  static const String defaultBaseUrl = 'https://nominatim.openstreetmap.org';
  static const String userAgent = 'SafeCircleApp/1.0 (com.safecircle.app)';

  final String baseUrl;
  final http.Client _client;

  final Map<String, List<GeocodedPlace>> _searchCache = {};
  final Map<String, String> _reverseCache = {};

  NominatimGeocodingService({
    this.baseUrl = defaultBaseUrl,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> get _headers => const {
        'Accept': 'application/json',
        'User-Agent': userAgent,
      };

  @override
  Future<List<GeocodedPlace>> searchPlaces(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const [];

    final cacheKey = trimmed.toLowerCase();
    final cached = _searchCache[cacheKey];
    if (cached != null) return cached;

    final uri = Uri.parse('$baseUrl/search').replace(
      queryParameters: {
        'q': trimmed,
        'format': 'jsonv2',
        'limit': '6',
        'addressdetails': '1',
      },
    );

    try {
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        final places = <GeocodedPlace>[];
        for (final item in list) {
          if (item is! Map<String, dynamic>) continue;
          final lat = double.tryParse(item['lat']?.toString() ?? '');
          final lon = double.tryParse(item['lon']?.toString() ?? '');
          final display = item['display_name']?.toString().trim() ?? '';
          if (lat == null || lon == null || display.isEmpty) continue;

          final namePart = item['name']?.toString().trim();
          final shortName = (namePart != null && namePart.isNotEmpty)
              ? namePart
              : _shortenDisplayName(display);

          places.add(
            GeocodedPlace(
              displayName: display,
              shortName: shortName,
              latitude: lat,
              longitude: lon,
            ),
          );
        }
        _searchCache[cacheKey] = places;
        return places;
      }

      if (response.statusCode == 429) {
        throw const GeocodingException(
          'Location search is temporarily busy. Please wait a moment and try again.',
        );
      }
      throw GeocodingException(
        'Location search failed (HTTP ${response.statusCode}).',
      );
    } on SocketException {
      throw const GeocodingException(
        'Unable to search locations. Please check your internet connection.',
      );
    } on TimeoutException {
      throw const GeocodingException(
        'Location search timed out. Please try again.',
      );
    } on GeocodingException {
      rethrow;
    } catch (e) {
      throw GeocodingException('Failed to search places: $e');
    }
  }

  @override
  Future<String?> reverseGeocode(double latitude, double longitude) async {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }

    // Round to 5 decimals (~1.1m) for polite cache hits on nearby taps
    final key =
        '${latitude.toStringAsFixed(5)},${longitude.toStringAsFixed(5)}';
    final cached = _reverseCache[key];
    if (cached != null) return cached;

    final uri = Uri.parse('$baseUrl/reverse').replace(
      queryParameters: {
        'lat': latitude.toString(),
        'lon': longitude.toString(),
        'format': 'jsonv2',
        'addressdetails': '1',
      },
    );

    try {
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final formatted = _formatReverseResult(decoded);
          if (formatted != null && formatted.isNotEmpty) {
            _reverseCache[key] = formatted;
            return formatted;
          }
        }
      }
    } catch (_) {
      // Reverse geocoding is best-effort; callers provide graceful fallback
    }
    return null;
  }

  String _shortenDisplayName(String displayName) {
    final parts = displayName.split(',').map((e) => e.trim()).toList();
    if (parts.length <= 2) return displayName;
    return '${parts[0]}, ${parts[1]}';
  }

  String? _firstNonEmpty(List<dynamic> candidates) {
    for (final candidate in candidates) {
      final value = candidate?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  String? _formatReverseResult(Map<String, dynamic> json) {
    final address = json['address'];
    if (address is Map<String, dynamic>) {
      final parts = <String>[];
      final primary = _firstNonEmpty([
        json['name'],
        address['road'],
        address['neighbourhood'],
        address['suburb'],
      ]);
      final area = _firstNonEmpty([
        address['suburb'],
        address['city_district'],
        address['town'],
        address['city'],
      ]);
      final city = _firstNonEmpty([
        address['city'],
        address['state'],
      ]);

      if (primary != null) parts.add(primary);
      if (area != null && !parts.contains(area)) {
        parts.add(area);
      }
      if (city != null && !parts.contains(city)) {
        parts.add(city);
      }
      if (parts.isNotEmpty) return parts.join(', ');
    }

    final displayName = json['display_name']?.toString().trim();
    if (displayName != null && displayName.isNotEmpty) {
      return _shortenDisplayName(displayName);
    }
    return null;
  }
}
