import 'package:flutter/material.dart';

import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/planet_classes.dart';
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

/// The garrison row, with the controls that set it.
///
/// Two buttons rather than a slider, matching the workforce rows: the card is
/// dense and already carries a bar and three figures, and a slider needs a track, a
/// thumb and a label saying what it is. The step scales, so ten taps commits
/// everything.
///
/// **[onChange] is the screen's.** It receives the size being *asked for*, not a
/// delta, so the model clamps in one place and the screen never has to know the
/// bounds.
Widget _garrisonRow(Planet planet, {required ValueChanged<int>? onChange}) {
  final step = PlanetDefenseCard.garrisonStep(planet);
  final held = planet.activeGarrison;
  final free = planet.availableDrones;

  // **Both bounds argued for.** The emporium's `(held + sign).clamp(0, held)` is
  // in this project's notes because a single clamp answers "is the floor right?"
  // and quietly leaves the ceiling wrong: a `+` on a fully-garrisoned world would
  // look live and change nothing.
  final canAdd = onChange != null && free > 0;
  final canRemove = onChange != null && held > 0;

  return Row(
    children: [
      Expanded(
        child: PlanetInfoRow(
          'Garrison',
          compact(held),
          info: _garrisonTooltip(planet),
        ),
      ),
      if (onChange != null) ...[
        IconButton(
          icon: const Icon(Icons.remove, size: 16),
          onPressed: canRemove ? () => onChange(held - step) : null,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tooltip: canRemove ? 'Release $step drones' : 'Nothing is garrisoned',
        ),
        IconButton(
          icon: const Icon(Icons.add, size: 16),
          onPressed: canAdd ? () => onChange(held + step) : null,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tooltip: canAdd
              ? 'Hold back $step more'
              : 'Every drone on this world is already garrisoned',
        ),
      ],
    ],
  );
}

/// Why a garrison costs the player their fighter capacity.
///
/// The drones in a garrison are **not** extra drones. They are drones the world
/// is holding rather than handing to a ship, so a garrison of 400 out of 1,000
/// leaves 600 to take with you -- and the Transfers panel reads the available
/// count, so it moves as soon as this does.
///
/// The garrison is what an invading player or NPC meets in waves, and its
/// losses are permanent.
String _garrisonTooltip(Planet planet) {
  final out = planet.activeGarrison;
  final free = planet.availableDrones;
  return 'Combat Computer -- the drones this world holds back to defend it.\n\n'
      'Garrisoned $out, available to load $free, of '
      '${planet.storedDrones} on the world.\n\n'
      'They are the same drones either way: a garrison is an allocation, not '
      'extra production, so every drone you leave behind is one fewer you can '
      'carry.\n\n'
      'An invading faction meets the garrison in waves. The garrison is '
      'permanently lost in an invasion, and drones cannot be re-stripped '
      'immediately after a change.';
}

/// The Defense card: level, drones, garrison, shield and armour.
///
/// Extracted from `PlanetScreen` as a pure widget — a [Planet] in, nothing out.
///
/// **The one exception is the garrison**, which now reports upward: it is the
/// first thing on a planet screen a player *sets* rather than reads, and a model
/// method with no control is a rule with no caller — the garrison existed for a
/// commit with nothing that could reach it.
///
/// The transaction stays on the screen — bounds check, persist, repaint — because
/// the screen owns the player and the write, the same reason the workforce steppers
/// report through `onAdjust` rather than mutating.
class PlanetDefenseCard extends StatelessWidget {
  const PlanetDefenseCard({
    super.key,
    required this.planet,
    required this.cs,
    this.onGarrisonChange,
    this.onRepair,
  });

  /// Requests a new garrison size. The **screen** applies it and persists.
  ///
  /// Null hides the controls, which is how a read-only caller renders the card.
  /// The model clamps either way: a control that trusted its caller not to ask for
  /// more drones than exist would be one edit away from a negative hold.
  final ValueChanged<int>? onGarrisonChange;

  /// Requests a citadel repair. The **screen** checks credits, applies the
  /// repair and persists it; null hides the Repair control (read-only callers,
  /// or a world that has taken no damage / is not the player's).
  final VoidCallback? onRepair;

  /// Drones moved per tap.
  ///
  /// Scales with the stock, for the reason the workforce steppers do: a garrison
  /// runs to thousands, so a step of one would make it unreachable, while a fixed
  /// step would overshoot a small world entirely. A tenth of what is available
  /// means ten taps commits everything and none of them are wasted.
  static int garrisonStep(Planet planet) {
    final step = (planet.availableDrones / 10).round();
    return step < 1 ? 1 : step;
  }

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
            if (citadelTierAbilities[planet.level] case final ability?)
              PlanetInfoRow(
                'Tier system',
                '${ability.name} ${ability.status.label}',
              ),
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
              _garrisonRow(planet, onChange: onGarrisonChange),
              if (onGarrisonChange != null && planet.availableDrones > 0)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => onGarrisonChange!(planet.storedDrones),
                    icon: const Icon(Icons.shield_outlined, size: 15),
                    label: Text(
                      'Garrison all (${compact(planet.storedDrones)})',
                      style: const TextStyle(fontSize: 11),
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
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
            if (planet.storedDrones > 0 && planet.activeGarrison == 0)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 2),
                child: Text(
                  planet.canGarrison
                      ? '${compact(planet.storedDrones)} stored drones are not '
                          'garrisoned and will not defend.'
                      : '${compact(planet.storedDrones)} stored drones will not '
                          'defend until Citadel tier 2.',
                  style: TextStyle(fontSize: 10, color: Colors.amber.shade400),
                ),
              ),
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
            if (planet.needsDefenseRepair && onRepair != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onRepair,
                  icon: const Icon(Icons.build_rounded, size: 16),
                  label: Text(
                    'Repair citadel (${compact(planet.defenseRepairCost)} cr)',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
