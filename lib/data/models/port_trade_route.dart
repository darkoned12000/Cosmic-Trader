class PortTradeRoute {
  final int fromSectorId;
  final int toSectorId;
  final List<String> commodities;
  final bool enabled;

  const PortTradeRoute({
    required this.fromSectorId,
    required this.toSectorId,
    required this.commodities,
    this.enabled = true,
  });

  PortTradeRoute copyWith({
    int? fromSectorId,
    int? toSectorId,
    List<String>? commodities,
    bool? enabled,
  }) {
    return PortTradeRoute(
      fromSectorId: fromSectorId ?? this.fromSectorId,
      toSectorId: toSectorId ?? this.toSectorId,
      commodities: commodities ?? List<String>.from(this.commodities),
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'fromSectorId': fromSectorId,
        'toSectorId': toSectorId,
        'commodities': commodities,
        'enabled': enabled,
      };

  factory PortTradeRoute.fromJson(Map<String, dynamic> json) {
    return PortTradeRoute(
      fromSectorId: json['fromSectorId'] as int? ?? 0,
      toSectorId: json['toSectorId'] as int? ?? 0,
      commodities:
          (json['commodities'] as List?)?.cast<String>() ?? const <String>[],
      enabled: json['enabled'] as bool? ?? true,
    );
  }

  String get key => '$fromSectorId-$toSectorId';
}
