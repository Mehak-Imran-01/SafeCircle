import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/models/auth_token.dart';
import 'package:safecircle/models/user.dart';
import 'package:safecircle/services/auth_service.dart';

void main() {
  group('Auth Models & Serialization', () {
    test('User.fromJson deserializes backend response accurately', () {
      final json = {
        'id': 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
        'email': 'user@safecircle.app',
        'full_name': 'Test User',
        'phone_number': '+12025550199',
        'is_active': true,
        'created_at': '2026-11-28T12:00:00.000Z',
        'updated_at': '2026-11-28T12:00:00.000Z',
      };

      final user = User.fromJson(json);

      expect(user.id, 'a1b2c3d4-e5f6-7890-abcd-ef1234567890');
      expect(user.email, 'user@safecircle.app');
      expect(user.fullName, 'Test User');
      expect(user.phoneNumber, '+12025550199');
      expect(user.isActive, isTrue);
    });

    test('AuthToken.fromJson deserializes JWT response', () {
      final json = {
        'access_token': 'eyJh...jwt_token',
        'token_type': 'bearer',
      };

      final token = AuthToken.fromJson(json);

      expect(token.accessToken, 'eyJh...jwt_token');
      expect(token.tokenType, 'bearer');
    });

    test('ApiException stores message and statusCode', () {
      const exception = ApiException('Invalid email or password.', statusCode: 401);
      expect(exception.message, 'Invalid email or password.');
      expect(exception.statusCode, 401);
      expect(exception.toString(), 'Invalid email or password.');
    });
  });
}
