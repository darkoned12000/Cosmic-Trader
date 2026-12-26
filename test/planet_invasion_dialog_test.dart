import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/port_defense_config.dart';
import 'package:cosmic_trader/services/invasion_service.dart';
import 'package:cosmic_trader/services/world_defense_service.dart';
import 'package:cosmic_trader/widgets/planet/planet_invasion_dialog.dart';

Planet _planet({
  int level = 1,
  int defenseLevel = 1,
  int storedDrones = 27,
  double shield = 0,
  double hull = 3000,
}) =>
    Planet(
      id: 'w1',
      name: 'Rynara Beta V',
      planetType: 'Terran',
      level: level,
      defenseLevel: defenseLevel,
      storedDrones: storedDrones,
      shield: shield,
      maxShield: shield,
      hull: hull,
      maxHull: hull,
    );

Player _player({
  int drones = 100,
  int hull = 1000,
  int shields = 500,
}) =>
    Player(
      name: 'Tester',
      currentSectorId: 1,
      hull: hull,
      maxHull: hull,
      shields: shields,
      maxShields: shields,
      cargoUsed: 0,
      maxCargo: 50,
      cargoSize: 50,
      credits: 10000,
      researchPoints: 0,
      faction: FactionClass.trader,
      drones: drones,
      maxDrones: drones,
    );

Future<void> _pumpPreview(
  WidgetTester tester, {
  required Planet planet,
  required Player player,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: PlanetInvasionPreviewDialog(
        planet: planet,
        player: player,
        world: WorldDefenseStats.forWorld(planet),
        garrison: planet.activeGarrison,
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('the preview explains stored drones that are not a garrison',
      (tester) async {
    final planet = _planet();
    expect(planet.activeGarrison, 0,
        reason: 'precondition: tier 1 cannot garrison');

    await _pumpPreview(tester, planet: planet, player: _player());

    expect(find.text('Invade Rynara Beta V?'), findsOneWidget);
    expect(find.text('0 drones'), findsOneWidget);
    expect(find.text('CITADEL WILL HOLD'), findsOneWidget);
    expect(
        find.textContaining(
            '27 drones are stored here, but Citadel tier 2 (Combat Computer) '
            'is needed before they can garrison and defend.'),
        findsOneWidget);
    expect(find.textContaining('Citadel firepower'), findsOneWidget);
    expect(find.textContaining('60 × 1 volley'), findsOneWidget);
    expect(find.text('Garrison: none engaged'), findsOneWidget);
    expect(
        find.textContaining('Drones and damage are committed'), findsOneWidget);
    expect(find.text('Send Drones'), findsOneWidget);
  });

  testWidgets('the preview warns when a tier-2 world has ungarrisoned drones',
      (tester) async {
    final planet = _planet(level: 2, storedDrones: 1000);

    await _pumpPreview(tester, planet: planet, player: _player());

    expect(
        find.textContaining(
            '1.0K drones are stored here but not garrisoned, so they will not '
            'defend.'),
        findsOneWidget);
  });

  testWidgets('with no drones the assault cannot be sent', (tester) async {
    final planet = _planet();
    await _pumpPreview(tester, planet: planet, player: _player(drones: 0));

    expect(find.text('No drones available to commit.'), findsOneWidget);
    final send = tester.widget<FilledButton>(
      find
          .ancestor(
            of: find.text('Send Drones'),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          )
          .first,
    );
    expect(send.onPressed, isNull,
        reason: 'a zero-drone assault has nothing to send');
  });

  testWidgets('the drone slider re-plans and returns the chosen amount',
      (tester) async {
    final planet = _planet(
      level: 2,
      storedDrones: 0,
      shield: 5000,
      hull: 10000,
    );
    final player = _player(drones: 1000);
    int? selected;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              selected = await showPlanetInvasionPreview(
                context,
                planet: planet,
                player: player,
                world: WorldDefenseStats.forWorld(planet),
                garrison: planet.activeGarrison,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Default is all available drones.
    expect(find.byKey(const ValueKey('invasion-drone-slider')), findsOneWidget);
    expect(find.text('1.0K drones'), findsOneWidget);

    // The quick preset re-plans: 1,000 drones deal 10,000 damage, while 100
    // deal 1,000, so the projected shield pool differs.
    await tester.tap(find.text('100'));
    await tester.pump();
    expect(find.text('100 drones'), findsOneWidget);
    expect(find.text('4.0K / 5.0K'), findsOneWidget);

    await tester.tap(find.text('Send Drones'));
    await tester.pumpAndSettle();
    expect(selected, 100,
        reason: 'the dialog returns the chosen drone commitment');
  });

  testWidgets('a killed ship reports the committed drones as lost',
      (tester) async {
    final planet = _planet(
      defenseLevel: 4,
      storedDrones: 0,
      hull: 20000,
    );
    // 300 firepower against 70 shields + 100 hull kills the ship before the
    // (empty) garrison engages.
    final player = _player(drones: 100, hull: 100, shields: 70);

    await _pumpPreview(tester, planet: planet, player: player);

    expect(find.text('INVASION WILL BE REPELLED'), findsOneWidget);
    expect(find.text('0 / 100'), findsOneWidget,
        reason: 'all committed drones are lost with the ship');
    expect(find.text('100'), findsOneWidget,
        reason: 'estimated drones lost equals the committed amount');
    expect(
        find.textContaining('The Citadel\'s opening volley destroys your ship'),
        findsOneWidget);
  });

  testWidgets('the result dialog animates drones and citadel damage',
      (tester) async {
    final planet = _planet(level: 3, storedDrones: 1000);
    const plan = InvasionPlan(
      outcome: InvasionOutcome.structureHeld,
      drones: null,
      attackerDronesLost: 40,
      attackerDronesRemaining: 60,
      attackerShieldsDamage: 25,
      attackerHullDamage: 0,
      worldDronesLost: 200,
      worldDronesRemaining: 800,
      garrisonFought: true,
      worldShieldsDamage: 1500,
      worldHullDamage: 500,
      worldShieldsRemaining: 500,
      worldHullRemaining: 2500,
      worldVolleys: 2,
    );
    const worldBefore = WorldDefenseStats(
      defenseLevel: 2,
      shields: 2000,
      maxShields: 2000,
      hull: 3000,
      maxHull: 3000,
      firepower: 120,
      specialAbility: PortSpecialAbility.none,
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PlanetInvasionResultDialog(
          planet: planet,
          plan: plan,
          worldBefore: worldBefore,
          garrisonBefore: 1000,
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Citadel held'), findsOneWidget);
    expect(find.text('100 / 100'), findsOneWidget);
    expect(find.text('1000 / 1000'), findsOneWidget);
    expect(find.text('2000 / 2000'), findsOneWidget);
    expect(find.text('3000 / 3000'), findsOneWidget);
    expect(find.text('Drones lost: 40 (of 100 committed)'), findsOneWidget);
    expect(find.text('Citadel volleys fired: 2'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200));

    expect(find.text('60 / 100'), findsOneWidget);
    expect(find.text('800 / 1000'), findsOneWidget);
    expect(find.text('500 / 2000'), findsOneWidget);
    expect(find.text('2500 / 3000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
