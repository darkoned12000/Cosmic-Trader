import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/planet_classes.dart';

void main() {
  tearDown(PlanetEconomy.resetForTest);

  Planet terranAtOptimum() => Planet(
        name: 'Terra',
        planetType: 'Terran',
        population: 45000,
      )
        ..colonistsMinerals = 15000
        ..colonistsOrganics = 15000
        ..colonistsIndustrial = 15000;

  test('the default multiplier is the stock TW2002 table', () {
    final planet = terranAtOptimum();
    expect(PlanetEconomy.productionMultiplier, 1.0);
    expect(planet.outputPerDayFor('minerals'), 5000);
    expect(planet.outputPerDayFor('organics'), 2142);
    expect(planet.outputPerDayFor('industrial'), 1153);
    expect(planet.maxDailyOutputFor('minerals'), 5000);
    expect(planet.achievableMaxPerDayFor('minerals'), 5000);
  });

  test('the production multiplier scales output and the class ceiling', () {
    final planet = terranAtOptimum();
    PlanetEconomy.apply(productionMultiplier: 2.0, persistentWorldMode: false);

    expect(planet.outputPerDayFor('minerals'), 10000);
    expect(planet.outputPerDayFor('organics'), 4284);
    expect(planet.outputPerDayFor('industrial'), 2306);
    expect(planet.maxDailyOutputFor('minerals'), 10000);
    expect(planet.achievableMaxPerDayFor('minerals'), 10000);
    expect(planet.achievableMaxPerDayFor('organics'), 4284);
  });

  test('a scaled world still clamps to the scaled class ceiling', () {
    final planet = Planet(
      name: 'Terra',
      planetType: 'Terran',
      productionEfficiency: 1.2,
    )
      ..colonistsMinerals = 15000
      ..colonistsOrganics = 15000
      ..colonistsIndustrial = 15000;
    expect(planet.outputPerDayFor('minerals'), 5000,
        reason: 'clamped to the 1.0x class ceiling');

    PlanetEconomy.apply(productionMultiplier: 3.0, persistentWorldMode: false);
    expect(planet.outputPerDayFor('minerals'), 15000,
        reason: '5000 x 1.2 x 3.0 = 18,000, clamped to the 3.0x ceiling');
    expect(planet.outputPerDayFor('minerals'),
        planet.maxDailyOutputFor('minerals'));
  });

  test('persistent world mode uses day-scale Citadel times and ignores presets',
      () {
    expect(Planet.persistentLevelConstructionTicks.keys.toList(),
        [1, 2, 3, 4, 5, 6]);
    expect(Planet.persistentLevelConstructionTicks[1],
        4 * PlanetClock.ticksPerDay);
    expect(
        Planet.persistentLevelConstructionTicks.values.reduce((a, b) => a + b),
        43 * PlanetClock.ticksPerDay,
        reason: 'the stock TW2002 Class M Citadel total is 43 days');

    PlanetEconomy.apply(productionMultiplier: 1.0, persistentWorldMode: true);
    expect(Planet.constructionLengthFor(1),
        Planet.persistentLevelConstructionTicks[1]);
    expect(Planet.constructionLengthFor(1, timeScale: 0.5),
        Planet.persistentLevelConstructionTicks[1],
        reason: 'a local Fast preset must not shorten a persistent universe');

    final cost = Planet.levelUpCosts.first;
    final world = Planet(
      name: 'Persistent',
      planetType: 'Terran',
      population: cost.requiredColonists,
      storedMinerals: cost.requiredMinerals,
      storedOrganics: cost.requiredOrganics,
      storedIndustrial: cost.requiredIndustrial,
    );
    expect(world.startConstruction(timeScale: 0.5), isTrue);
    expect(world.constructionTotalTicks,
        Planet.persistentLevelConstructionTicks[1]);
    expect(world.constructionTicksRemaining,
        Planet.persistentLevelConstructionTicks[1]);
  });

  test('turning persistent mode off restores the sandbox timetable', () {
    PlanetEconomy.apply(productionMultiplier: 1.0, persistentWorldMode: true);
    expect(Planet.constructionLengthFor(1),
        Planet.persistentLevelConstructionTicks[1]);

    PlanetEconomy.apply(productionMultiplier: 1.0, persistentWorldMode: false);
    expect(Planet.constructionLengthFor(1), Planet.levelConstructionTicks[1]);
  });

  test('the multiplier is clamped to a supported range', () {
    PlanetEconomy.apply(productionMultiplier: 0, persistentWorldMode: false);
    expect(PlanetEconomy.productionMultiplier, 1.0);
    PlanetEconomy.apply(productionMultiplier: 999, persistentWorldMode: false);
    expect(PlanetEconomy.productionMultiplier,
        PlanetEconomy.maxProductionMultiplier);
  });
}
