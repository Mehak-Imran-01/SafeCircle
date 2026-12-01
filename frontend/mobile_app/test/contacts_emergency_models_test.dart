import 'package:flutter_test/flutter_test.dart';
import 'package:safecircle/models/emergency.dart';
import 'package:safecircle/models/trusted_contact.dart';

void main() {
  group('TrustedContact Model Tests', () {
    test('fromJson & toJson serialization', () {
      final json = {
        'id': 'contact-uuid-1',
        'user_id': 'user-uuid-1',
        'name': 'Sarah Connor',
        'phone_number': '+12025550199',
        'relationship': 'Mother',
        'created_at': '2026-11-30T10:00:00.000Z',
      };

      final contact = TrustedContact.fromJson(json);
      expect(contact.id, 'contact-uuid-1');
      expect(contact.userId, 'user-uuid-1');
      expect(contact.name, 'Sarah Connor');
      expect(contact.phoneNumber, '+12025550199');
      expect(contact.relationship, 'Mother');
      expect(contact.createdAt, DateTime.parse('2026-11-30T10:00:00.000Z'));

      final encoded = contact.toJson();
      expect(encoded['id'], 'contact-uuid-1');
      expect(encoded['name'], 'Sarah Connor');
      expect(encoded['relationship'], 'Mother');
    });

    test('copyWith updates properties properly', () {
      final contact = TrustedContact(
        id: '1',
        userId: 'u1',
        name: 'Jane',
        phoneNumber: '123',
        createdAt: DateTime.now(),
      );

      final updated = contact.copyWith(name: 'Jane Smith', relationship: 'Sister');
      expect(updated.name, 'Jane Smith');
      expect(updated.relationship, 'Sister');
      expect(updated.phoneNumber, '123');
      expect(updated.id, '1');
    });
  });

  group('Emergency Model Tests', () {
    test('fromJson parses ACTIVE status accurately', () {
      final json = {
        'id': 'emergency-uuid-1',
        'user_id': 'user-uuid-1',
        'latitude': 37.774929,
        'longitude': -122.419416,
        'location_accuracy': 6.5,
        'status': 'ACTIVE',
        'emergency_message': 'Distress alert!',
        'created_at': '2026-11-30T10:00:00.000Z',
        'updated_at': '2026-11-30T10:00:00.000Z',
        'sender_name': 'Alice Smith',
      };

      final emergency = Emergency.fromJson(json);
      expect(emergency.id, 'emergency-uuid-1');
      expect(emergency.latitude, 37.774929);
      expect(emergency.longitude, -122.419416);
      expect(emergency.locationAccuracy, 6.5);
      expect(emergency.status, EmergencyStatus.active);
      expect(emergency.isActive, isTrue);
      expect(emergency.emergencyMessage, 'Distress alert!');
      expect(emergency.senderName, 'Alice Smith');

      final encoded = emergency.toJson();
      expect(encoded['status'], 'ACTIVE');
      expect(encoded['latitude'], 37.774929);
      expect(encoded['sender_name'], 'Alice Smith');
    });

    test('EmergencyStatus parsing handles CANCELLED and RESOLVED', () {
      expect(EmergencyStatus.fromString('CANCELLED'), EmergencyStatus.cancelled);
      expect(EmergencyStatus.fromString('RESOLVED'), EmergencyStatus.resolved);
      expect(EmergencyStatus.fromString('UNKNOWN'), EmergencyStatus.active);
      expect(EmergencyStatus.cancelled.toBackendString(), 'CANCELLED');
    });
  });
}
