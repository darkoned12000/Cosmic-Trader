import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/port_trade_route.dart';

void main() {
  group('PortTradeRoute', () {
    test('toJson/fromJson round-trip', () {
      const route = PortTradeRoute(
        fromSectorId: 10,
        toSectorId: 20,
        commodities: ['minerals', 'organics'],
        enabled: false,
      );

      final json = route.toJson();
      final restored = PortTradeRoute.fromJson(json);

      expect(restored.fromSectorId, 10);
      expect(restored.toSectorId, 20);
      expect(restored.commodities, ['minerals', 'organics']);
      expect(restored.enabled, isFalse);
      expect(restored.key, '10-20');
    });

    test('fromJson applies defaults for missing fields', () {
      final route = PortTradeRoute.fromJson(const {});

      expect(route.fromSectorId, 0);
      expect(route.toSectorId, 0);
      expect(route.commodities, isEmpty);
      expect(route.enabled, isTrue);
    });

    test('copyWith updates selected fields', () {
      const route = PortTradeRoute(
        fromSectorId: 1,
        toSectorId: 2,
        commodities: ['minerals'],
      );

      final updated = route.copyWith(
        toSectorId: 3,
        commodities: ['industrial'],
        enabled: false,
      );

      expect(updated.fromSectorId, 1);
      expect(updated.toSectorId, 3);
      expect(updated.commodities, ['industrial']);
      expect(updated.enabled, isFalse);
      // original unchanged
      expect(route.toSectorId, 2);
      expect(route.enabled, isTrue);
    });
  });
}
