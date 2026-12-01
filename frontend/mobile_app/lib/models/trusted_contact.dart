/// Model representing a trusted contact matching the SafeCircle backend
/// TrustedContactResponse schema.
class TrustedContact {
  final String id;
  final String userId;
  final String name;
  final String phoneNumber;
  final String? relationship;
  final DateTime createdAt;

  const TrustedContact({
    required this.id,
    required this.userId,
    required this.name,
    required this.phoneNumber,
    this.relationship,
    required this.createdAt,
  });

  factory TrustedContact.fromJson(Map<String, dynamic> json) {
    return TrustedContact(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      name: json['name'] as String,
      phoneNumber: json['phone_number'] as String,
      relationship: json['relationship'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'name': name,
      'phone_number': phoneNumber,
      'relationship': relationship,
      'created_at': createdAt.toIso8601String(),
    };
  }

  TrustedContact copyWith({
    String? id,
    String? userId,
    String? name,
    String? phoneNumber,
    String? relationship,
    DateTime? createdAt,
  }) {
    return TrustedContact(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      relationship: relationship ?? this.relationship,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  String toString() =>
      'TrustedContact(id: $id, name: $name, phone: $phoneNumber, relation: $relationship)';
}
