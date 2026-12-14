import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/screens/bubble_finder_screen.dart';

Player _player(int sectorId) => Player(
      id: 'p1',
      name: 'Tester',
      currentSectorId: sectorId,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: 100,
      cargoSize: 5,
      credits: 1000,
      researchPoints: 0,
    );

Sector _sector(int id, List<int> warps, {Port? port}) => Sector(
      id: id,
      name: 'S$id',
      x: id.toDouble(),
      y: 0,
      warpRoutes: warps,
      hasPort: port != null,
      port: port,
    );

Port _port() => const Port(
      name: 'Depot',
      portClass: PortClass.free,
      buyPrices: {'ore': 10},
      sellPrices: {'minerals': 8},
    );

/// 40 is the gate; 49-50-51 is a one-door pocket behind it. 30 is a single
/// dead end behind the same gate. 35 leads to 60, uncharted in these tests
/// until 35 is visited.
List<Sector> _galaxy() => [
      _sector(30, [40]),
      _sector(35, [40, 60]),
      _sector(40, [30, 35, 49]),
      _sector(49, [40, 50, 51], port: _port()),
      _sector(50, [49, 51]),
      _sector(51, [49, 50]),
      _sector(60, [35]),
    ];

Future<void> _pump(
  WidgetTester tester,
  List<Sector> sectors, {
  int currentSectorId = 40,
  void Function(int)? onTravelTo,
  void Function(int)? onOpenPortReport,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: BubbleFinderScreen(
      player: _player(currentSectorId),
      sectors: sectors,
      onBack: () {},
      onTravelTo: onTravelTo,
      onOpenPortReport: onOpenPortReport,
    ),
  ));
  await tester.pumpAndSettle();
}

/// Scopes a finder to the card that mentions [marker], since several bubbles
/// can share a gate and therefore a button label.
Finder _inCardWith(String marker, Finder target) => find.descendant(
      of: find.ancestor(
          of: find.textContaining(marker), matching: find.byType(Card)),
      matching: target,
    );

void main() {
  setUp(() {
    PlayerExplorationStorage.skipDiskIOForTest = true;
    PlayerExplorationStorage.resetForTest();
    PlayerExplorationStorage.instance.setActivePlayer('p1');
  });

  tearDown(() {
    PlayerExplorationStorage.skipDiskIOForTest = false;
    PlayerExplorationStorage.resetForTest();
  });

  testWidgets('an empty chart says how to earn one', (tester) async {
    await _pump(tester, _galaxy());
    expect(find.text('No bubbles charted yet.'), findsOneWidget);
    expect(find.textContaining('Fly to a sector'), findsOneWidget);
  });

  testWidgets('a visited gate charts the bubble and names it', (tester) async {
    PlayerExplorationStorage.instance.ensureKnowledge(40).visit(tick: 1);
    await _pump(tester, _galaxy());

    expect(find.text('ONE DOOR'), findsOneWidget);
    expect(find.textContaining('#40 GATE'), findsWidgets);
    expect(find.textContaining('#49'), findsWidgets);
    expect(find.textContaining('#50'), findsWidgets);
    // Unvisited sectors are ids only, never names.
    expect(find.textContaining('S50'), findsNothing);
    // 30 is a one-sector dead end behind the same gate.
    expect(find.text('DEAD END'), findsOneWidget);
    // The dead end behind the unvisited 35 is absent.
    expect(find.textContaining('#60'), findsNothing);
  });

  testWidgets('a multi-door pocket lists its doors', (tester) async {
    // A square with a tail off two corners: one component, two exits.
    final sectors = [
      _sector(1, [2, 4, 5]),
      _sector(2, [1, 3, 6]),
      _sector(3, [2, 4]),
      _sector(4, [3, 1]),
      _sector(5, [1]),
      _sector(6, [2]),
    ];
    PlayerExplorationStorage.instance.ensureKnowledge(1).visit(tick: 1);
    await _pump(tester, sectors);

    expect(find.text('2 DOORS'), findsOneWidget);
    // The doors row is the only place #6 appears: the dead end behind 2 is
    // not charted, because 2 was never visited.
    expect(find.text('#6 ?'), findsOneWidget);
  });

  testWidgets('travel and port actions report upward', (tester) async {
    PlayerExplorationStorage.instance
      ..ensureKnowledge(40).visit(tick: 1)
      ..ensureKnowledge(49).visit(tick: 1);
    var travelled = -1;
    var opened = -1;
    await _pump(
      tester,
      _galaxy(),
      onTravelTo: (id) => travelled = id,
      onOpenPortReport: (id) => opened = id,
    );

    await tester.tap(_inCardWith('#49', find.text('Travel to gate')));
    expect(travelled, 40);

    await tester.tap(find.text('Port #49'));
    expect(opened, 49);
  });

  testWidgets('the path dialog quotes hops and energy', (tester) async {
    PlayerExplorationStorage.instance.ensureKnowledge(50).visit(tick: 1);
    await _pump(tester, _galaxy(), currentSectorId: 50);

    await tester.tap(_inCardWith('#49', find.text('Path')));
    await tester.pumpAndSettle();

    expect(find.text('Path to Sector #40'), findsOneWidget);
    // Scoped to the dialog: the card header also says "2 hops away".
    final dialog = find.byType(AlertDialog);
    expect(find.descendant(of: dialog, matching: find.textContaining('2 hops')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.textContaining('energy')),
        findsOneWidget);
  });
}
