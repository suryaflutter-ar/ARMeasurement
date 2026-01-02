// Model for API response
class RoomPlanApiItem {
  final int id;
  final String usdzUrl;
  final String jsonUrl;
  final int usdzSize;
  final int jsonSize;
  final String projectName;

  RoomPlanApiItem({
    required this.id,
    required this.usdzUrl,
    required this.jsonUrl,
    required this.usdzSize,
    required this.jsonSize,
    required this.projectName,
  });

  factory RoomPlanApiItem.fromJson(Map<String, dynamic> json) {
    // Helper function to safely convert to int (handles both int and string)
    int safeInt(dynamic value, int defaultValue) {
      if (value == null) return defaultValue;
      if (value is int) return value;
      if (value is String) {
        return int.tryParse(value) ?? defaultValue;
      }
      if (value is num) return value.toInt();
      return defaultValue;
    }

    return RoomPlanApiItem(
      id: safeInt(json['id'], 0),
      usdzUrl: json['usdzUrl']?.toString() ?? '',
      jsonUrl: json['jsonUrl']?.toString() ?? '',
      usdzSize: safeInt(json['usdzSize'], 0),
      jsonSize: safeInt(json['jsonSize'], 0),
      projectName: json['projectName']?.toString() ?? 'Room Plan',
    );
  }
}

