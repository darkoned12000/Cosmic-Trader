import 'package:flutter/material.dart';

import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/widgets/planet/planet_info_row.dart';
import 'package:cosmic_trader/widgets/shared/stat_bar.dart';

/// One capability bar: `value / max` with the figure printed as integers.
///
/// Distinct from the Resources card's bar, which shows a **stored commodity**
/// with two decimals so a slow production track is visibly moving. A shield or
/// hull figure is a capability, not an accumulating stock, so it is shown whole.
class PlanetDefenseBar extends StatelessWidget {
  const PlanetDefenseBar({
    super.key,
    required this.label,
    required this.value,
    required this.max,
    required this.color,
  });

  final String label;
  final double value;
  final double max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return StatBar(
      layout: StatBarLayout.stacked,
      label: label,
      value: '${value.toInt()} / ${max.toInt()}',
      percent: max > 0 ? (value / max).clamp(0.0, 1.0) : 0.0,
      color: color,
    );
  }
}

/// Why a garrison costs the player their fighter capacity.
///
/// The drones in a garrison are **not** extra drones. They are drones the world
/// is holding rather than handing to a ship, so a garrison of 400 out of 1,000
/// leaves 600 to take with you -- and the Transfers panel reads the available
/// count, so it moves as soon as this does.
///
/// Nothing attacks a world yet, so a garrison cannot fire. What it costs is real
/// today, and that is the whole reason this is buildable before invasion combat
/// exists rather than a control that does nothing.
String _garrisonTooltip(Planet planet) {
  final out = planet.activeGarrison;
  final free = planet.availableDrones;
  return 'Combat Computer -- the drones this world holds back to defend it.\n\n'
      'Garrisoned $out, available to load $free, of '
      '${planet.storedDrones} on the world.\n\n'
      'They are the same drones either way: a garrison is an allocation, not '
      'extra production, so every drone you leave behind is one fewer you can '
      'carry.\n\n'
      'Nothing attacks a world yet, so a garrison cannot fire. What it costs you '
      'is real now.';
}

/// The Defense card: level, drones, shield and armour.
///
/// Extracted from `PlanetScreen` as a pure widget — a [Planet] in, nothing out.
class PlanetDefenseCard extends StatelessWidget {
  const PlanetDefenseCard({
    super.key,
    required this.planet,
    required this.cs,
  });

  final Planet planet;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Defense',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            PlanetInfoRow('Defense Level', '${planet.defenseLevel} / 4'),
            // No two-decimal fraction here: that exists on the Resources card to
            // make a slow production track visibly move, and a drone stock is
            // read as a capability rather than watched tick by tick. The figures
            // are still **compacted**, because this row shares the Resources
            // builder and a raw seven-digit drone count would wrap the card.
            StatBar(
              layout: StatBarLayout.stacked,
              label: 'Drones',
              value: planet.maxDrones > 0
                  ? '${compact(planet.storedDrones)}/${compact(planet.maxDrones)}'
                  : compact(planet.storedDrones),
              percent: planet.maxDrones > 0
                  ? (planet.storedDrones / planet.maxDrones).clamp(0.0, 1.0)
                  : 0.0,
              color: Colors.red,
            ),
            // **The garrison, named separately from the stock.**
            //
            // `storedFor('drones')` now returns the *available* count, so the
            // Transfers panel and the Load button already show a smaller number
            // than this one. Left unexplained that is two panels disagreeing about
            // what "drones" means -- the same failure as "the same minerals had
            // three invented values in one screen". So the split is spelled out
            // here, in the vocabulary both panels then use.
            if (planet.canGarrison) ...[
              const SizedBox(height: 4),
              PlanetInfoRow(
                'Garrison',
                compact(planet.activeGarrison),
                info: _garrisonTooltip(planet),
              ),
              PlanetInfoRow(
                  'Available to load', compact(planet.availableDrones)),
            ] else ...[
              // Below the Combat Computer there is no garrison to show, but saying
              // so is better than showing nothing: a player with drones on a
              // level-1 world would otherwise wonder why they cannot load them.
              const SizedBox(height: 4),
              const PlanetInfoRow(
                  'Garrison', 'Needs Citadel tier 2 (Combat Computer)'),
            ],
            const SizedBox(height: 4),
            PlanetDefenseBar(
                label: 'Shield',
                value: planet.shield,
                max: planet.maxShield,
                color: Colors.cyan),
            PlanetDefenseBar(
                label: 'Armor',
                value: planet.hull,
                max: planet.maxHull,
                color: Colors.green),
          ],
        ),
      ),
    );
  }
}
