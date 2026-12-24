import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/port_pair_finder.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_intel_summary.dart';

Sector _sector() => Sector(
      id: 7,
      name: 'Duran Gate',
      x: 0,
      y: 0,
      warpRoutes: const [8],
      hasPort: true,
      port: const Port(
        name: 'Hegemony Exchange',
        portClass: PortClass.free,
        owner: 'Duran Hegemony',
        ownerFaction: FactionClass.duran,
        buyPrices: {'ore': 40.0},
        sellPrices: {'minerals': 20.0},
        supply: {'minerals': 50},
        demand: {'ore': 50},
      ),
    );

Player _player(int standing) => Player(
      name: 'Tester',
      currentSectorId: 7,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: 50,
      cargoSize: 50,
      credits: 1000,
      researchPoints: 0,
      factionStandings: {'duran': standing},
    );

SectorKnowledge _knowledge(Sector sector) {
  final snapshot = SectorIntel.fromSector(sector, tick: 10, fedSpaceEnd: 9);
  return SectorKnowledge.unknown(sector.id)
    ..visit(tick: 10)
    ..intel = snapshot
    ..lastSeenTick = 10;
}

Future<void> _pump(
  WidgetTester tester, {
  required SectorKnowledge knowledge,
  Player? player,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SectorIntelSummary(knowledge: knowledge, player: player),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  setUp(() => GameClock.resetForTest(10));

  testWidgets('shows stored neutral-standing prices when no player is given',
      (tester) async {
    final sector = _sector();
    await _pump(tester, knowledge: _knowledge(sector));

    expect(find.text('20 cr'), findsOneWidget); // port sells (red)
    expect(find.text('40 cr'), findsOneWidget); // port buys (green)
  });

  testWidgets(
      'a pilot\'s standing re-prices intel exactly like the Trade Finder',
      (tester) async {
    final sector = _sector();
    final knowledge = _knowledge(sector);
    final player = _player(100);

    final quote = PortQuote.intel(
      sector,
      knowledge.intel!,
      standing: player.standingAt(sector.port!),
    );
    // Trade Finder: +100 Duran -> ask 20 * 0.8 = 16, bid 40 * 1.2 = 48.
    expect(quote.askFor('minerals'), closeTo(16, 1e-9));
    expect(quote.bidFor('ore'), closeTo(48, 1e-9));

    await _pump(tester, knowledge: knowledge, player: player);
    expect(find.text('16 cr'), findsOneWidget);
    expect(find.text('48 cr'), findsOneWidget);
  });
}
