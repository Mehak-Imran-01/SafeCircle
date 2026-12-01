/// Possible status values of a SafeCircle Safe Journey.
enum JourneyStatus {
  active,
  completed,
  cancelled,
  overdue;

  static JourneyStatus fromString(String value) {
    switch (value.toUpperCase()) {
      case 'ACTIVE':
        return JourneyStatus.active;
      case 'COMPLETED':
        return JourneyStatus.completed;
      case 'CANCELLED':
        return JourneyStatus.cancelled;
      case 'OVERDUE':
        return JourneyStatus.overdue;
      default:
        return JourneyStatus.active;
    }
  }

  String toBackendString() {
    switch (this) {
      case JourneyStatus.active:
        return 'ACTIVE';
      case JourneyStatus.completed:
        return 'COMPLETED';
      case JourneyStatus.cancelled:
        return 'CANCELLED';
      case JourneyStatus.overdue:
        return 'OVERDUE';
    }
  }
}

/// Model representing a Safe Journey matching the backend JourneyResponse schema.
class Journey {
  final String id;
  final String userId;
  final String destination;
  final double? destinationLatitude;
  final double? destinationLongitude;
  final DateTime expectedArrivalTime;
  final DateTime startedAt;
  final DateTime? completedAt;
  final JourneyStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? senderName;

  const Journey({
    required this.id,
    required this.userId,
    required this.destination,
    this.destinationLatitude,
    this.destinationLongitude,
    required this.expectedArrivalTime,
    required this.startedAt,
    this.completedAt,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.senderName,
  });

  factory Journey.fromJson(Map<String, dynamic> json) {
    return Journey(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      destination: json['destination'] as String,
      destinationLatitude: (json['destination_latitude'] as num?)?.toDouble(),
      destinationLongitude: (json['destination_longitude'] as num?)?.toDouble(),
      expectedArrivalTime:
          DateTime.parse(json['expected_arrival_time'] as String).toUtc(),
      startedAt: DateTime.parse(json['started_at'] as String).toUtc(),
      completedAt: json['completed_at'] != null
          ? DateTime.parse(json['completed_at'] as String).toUtc()
          : null,
      status: JourneyStatus.fromString(json['status'] as String),
      createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(json['updated_at'] as String).toUtc(),
      senderName: json['sender_name'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'destination': destination,
      'destination_latitude': destinationLatitude,
      'destination_longitude': destinationLongitude,
      'expected_arrival_time': expectedArrivalTime.toUtc().toIso8601String(),
      'started_at': startedAt.toUtc().toIso8601String(),
      'completed_at': completedAt?.toUtc().toIso8601String(),
      'status': status.toBackendString(),
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      if (senderName != null) 'sender_name': senderName,
    };
  }

  bool get isActive => status == JourneyStatus.active;
  bool get isOverdue => status == JourneyStatus.overdue;
  bool get isOngoing =>
      status == JourneyStatus.active || status == JourneyStatus.overdue;

  @override
  String toString() =>
      'Journey(id: $id, destination: $destination, status: ${status.name})';
}
