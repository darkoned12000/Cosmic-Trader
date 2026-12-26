import 'package:flutter/material.dart';

import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/services/invasion_service.dart';
import 'package:cosmic_trader/services/world_defense_service.dart';
import 'package:cosmic_trader/widgets/shared/stat_bar.dart';

/// Shows the invasion plan with a drone-commitment slider and asks for
/// confirmation. Returns the number of drones to commit, or null on Cancel.
Future<int?> showPlanetInvasionPreview(
  BuildContext context, {
  required Planet planet,
  required Player player,
  required WorldDefenseStats world,
  required int garrison,
}) {
  return showDialog<int>(
    context: context,
    builder: (ctx) => PlanetInvasionPreviewDialog(
      planet: planet,
      player: player,
      world: world,
      garrison: garrison,
    ),
  );
}

/// Shows the result of an invasion with an animated battle readout.
Future<void> showPlanetInvasionResult(
  BuildContext context, {
  required Planet planet,
  required InvasionPlan plan,
  required WorldDefenseStats worldBefore,
  required int garrisonBefore,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => PlanetInvasionResultDialog(
      planet: planet,
      plan: plan,
      worldBefore: worldBefore,
      garrisonBefore: garrisonBefore,
    ),
  );
}

class PlanetInvasionPreviewDialog extends StatefulWidget {
  const PlanetInvasionPreviewDialog({
    super.key,
    required this.planet,
    required this.player,
    required this.world,
    required this.garrison,
  });

  final Planet planet;
  final Player player;
  final WorldDefenseStats world;
  final int garrison;

  @override
  State<PlanetInvasionPreviewDialog> createState() =>
      _PlanetInvasionPreviewDialogState();
}

class _PlanetInvasionPreviewDialogState
    extends State<PlanetInvasionPreviewDialog> {
  late int _maxDrones;
  late int _drones;

  @override
  void initState() {
    super.initState();
    _maxDrones = widget.player.drones < 0 ? 0 : widget.player.drones;
    _drones = _maxDrones;
  }

  InvasionPlan _planFor(int drones) => InvasionService.plan(
        world: widget.world,
        garrison: widget.garrison,
        garrisonPerAttack: InvasionService.defaultGarrisonWave,
        attackerDrones: drones,
        attackerOdds: widget.player.offensiveOdds,
        attackerMaxDronesPerAttack: widget.player.maxDronesPerAttack,
        attackerHull: widget.player.hull,
        attackerMaxHull: widget.player.maxHull,
        attackerShields: widget.player.shields,
        attackerMaxShields: widget.player.maxShields,
      );

  void _setDrones(int value) {
    final clamped = value.clamp(0, _maxDrones);
    if (clamped == _drones) return;
    setState(() => _drones = clamped);
  }

  List<int> _dronePresets() {
    final values = <int>{
      if (_maxDrones >= 100) 100,
      if (_maxDrones >= 1000) 1000,
      if (_maxDrones > 1) (_maxDrones / 2).round(),
      _maxDrones,
    }.where((v) => v > 0 && v <= _maxDrones).toList()
      ..sort();
    return values;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final plan = _planFor(_drones);
    final (outcomeLabel, outcomeColor, outcomeIcon) = plan.breached
        ? ('WORLD WILL FALL', Colors.green.shade400, Icons.flag_rounded)
        : plan.structureHeld
            ? ('CITADEL WILL HOLD', Colors.amber.shade400, Icons.shield_rounded)
            : (
                'INVASION WILL BE REPELLED',
                Colors.redAccent,
                Icons.gpp_bad_rounded
              );

    final activeGarrison = widget.garrison;
    final stored = widget.planet.storedDrones;
    final dronesLeft = (_drones - plan.attackerDronesLost).clamp(0, _drones);
    final half = (_maxDrones / 2).round();

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.public_rounded, size: 22, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(child: Text('Invade ${widget.planet.name}?')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionLabel(cs, 'WORLD DEFENSE'),
            _statRow(
              cs,
              Icons.shield_moon_rounded,
              'Garrison',
              '$activeGarrison drones',
            ),
            if (activeGarrison == 0 && stored > 0)
              _warningText(
                widget.planet.canGarrison
                    ? '${compact(stored)} drones are stored here but not '
                        'garrisoned, so they will not defend.'
                    : '${compact(stored)} drones are stored here, but Citadel '
                        'tier 2 (Combat Computer) is needed before they can '
                        'garrison and defend.',
              )
            else if (activeGarrison == 0)
              _warningText(
                  'No garrison is assigned, so no drones will meet yours.'),
            _statRow(cs, Icons.security_rounded, 'Citadel shields',
                '${widget.world.shields}'),
            _statRow(cs, Icons.shield_outlined, 'Citadel armour',
                '${widget.world.hull}'),
            _statRow(
                cs,
                Icons.flash_on_rounded,
                'Citadel firepower',
                widget.world.firepower > 0
                    ? '${widget.world.firepower} × ${plan.worldVolleys} volley(s)'
                    : 'none'),
            const SizedBox(height: 10),
            _sectionLabel(cs, 'YOUR ASSAULT'),
            if (_maxDrones > 0) ...[
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      key: const ValueKey('invasion-drone-slider'),
                      min: 0,
                      max: _maxDrones.toDouble(),
                      value: _drones.toDouble(),
                      onChanged: (v) => _setDrones(v.round()),
                    ),
                  ),
                  SizedBox(
                    width: 72,
                    child: Text(
                      '${compact(_drones)} drones',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final preset in _dronePresets())
                    ChoiceChip(
                      label: Text(
                        preset == _maxDrones
                            ? 'Max ${compact(preset)}'
                            : preset == half
                                ? 'Half ${compact(preset)}'
                                : compact(preset),
                        style: const TextStyle(fontSize: 10),
                      ),
                      selected: _drones == preset,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _setDrones(preset),
                    ),
                ],
              ),
            ] else
              _warningText('No drones available to commit.'),
            const SizedBox(height: 10),
            _sectionLabel(cs, 'PROJECTED OUTCOME'),
            _AnimatedStatBar(
              label: 'Your drones',
              value: dronesLeft,
              max: _drones,
              color: Colors.cyanAccent,
            ),
            if (activeGarrison > 0)
              _AnimatedStatBar(
                label: 'Garrison',
                value: plan.worldDronesRemaining,
                max: activeGarrison,
                color: Colors.redAccent,
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  'Garrison: none engaged',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ),
            _AnimatedStatBar(
              label: 'Citadel shields',
              value: plan.worldShieldsRemaining,
              max: widget.world.shields > 0
                  ? widget.world.shields
                  : plan.worldShieldsRemaining,
              color: Colors.cyan,
            ),
            _AnimatedStatBar(
              label: 'Citadel armour',
              value: plan.worldHullRemaining,
              max: widget.world.hull > 0
                  ? widget.world.hull
                  : plan.worldHullRemaining,
              color: Colors.green,
            ),
            const SizedBox(height: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: outcomeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: outcomeColor.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      outcomeIcon,
                      key: ValueKey(outcomeIcon),
                      size: 18,
                      color: outcomeColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Text(
                        outcomeLabel,
                        key: ValueKey(outcomeLabel),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: outcomeColor,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _costRow('Estimated drones lost', '${plan.attackerDronesLost}'),
            if (plan.shipDestroyed)
              _warningText(
                'The Citadel\'s opening volley destroys your ship — all drones '
                'committed are lost.',
              ),
            if (plan.worldDronesLost > 0)
              _costRow(
                  'Estimated garrison destroyed', '${plan.worldDronesLost}'),
            if (plan.worldShieldsDamage + plan.worldHullDamage > 0)
              _costRow(
                'Estimated citadel damage',
                '${plan.worldShieldsDamage + plan.worldHullDamage}',
              ),
            if (plan.attackerShieldsDamage > 0)
              _costRow('Estimated ship shields lost',
                  '${plan.attackerShieldsDamage}'),
            if (plan.attackerHullDamage > 0)
              _costRow(
                  'Estimated ship hull lost', '${plan.attackerHullDamage}'),
            const SizedBox(height: 8),
            Text(
              'Drones and damage are committed whether or not the world is '
              'taken.',
              style: TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: cs.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _drones > 0 ? () => Navigator.pop(context, _drones) : null,
          icon: const Icon(Icons.rocket_launch_rounded, size: 16),
          label: const Text('Send Drones'),
        ),
      ],
    );
  }
}

class PlanetInvasionResultDialog extends StatelessWidget {
  const PlanetInvasionResultDialog({
    super.key,
    required this.planet,
    required this.plan,
    required this.worldBefore,
    required this.garrisonBefore,
  });

  final Planet planet;
  final InvasionPlan plan;
  final WorldDefenseStats worldBefore;
  final int garrisonBefore;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (title, color, icon) = plan.breached
        ? ('World taken', Colors.green.shade400, Icons.flag_rounded)
        : plan.structureHeld
            ? ('Citadel held', Colors.amber.shade400, Icons.shield_rounded)
            : ('Invasion repelled', Colors.redAccent, Icons.gpp_bad_rounded);

    final committed = plan.attackerDronesLost + plan.attackerDronesRemaining;
    final shieldsBefore = plan.worldShieldsDamage + plan.worldShieldsRemaining;
    final hullBefore = plan.worldHullDamage + plan.worldHullRemaining;
    final maxShields =
        worldBefore.maxShields > 0 ? worldBefore.maxShields : shieldsBefore;
    final maxHull = worldBefore.maxHull > 0 ? worldBefore.maxHull : hullBefore;

    final summary = <String>[
      if (!plan.garrisonFought)
        '${planet.name}\'s guns destroyed your ship before its garrison '
            'fired.'
      else if (plan.breached)
        '${planet.name} is taken. Its garrison and citadel are broken.'
      else if (plan.structureHeld)
        '${planet.name}\'s garrison is broken, but its citadel still stands.'
      else
        'Repelled. ${planet.name}\'s garrison held.',
      '',
      'Drones lost: ${plan.attackerDronesLost} (of $committed committed)',
      'Garrison drones destroyed: ${plan.worldDronesLost}',
      if (plan.worldDronesRemaining > 0)
        'Garrison remaining: ${plan.worldDronesRemaining}',
      if (plan.attackerShieldsDamage > 0)
        'Shields: -${plan.attackerShieldsDamage}',
      if (plan.attackerHullDamage > 0) 'Hull: -${plan.attackerHullDamage}',
      if (plan.worldShieldsDamage > 0)
        'Citadel shields: -${plan.worldShieldsDamage} '
            '(${plan.worldShieldsRemaining} left)',
      if (plan.worldHullDamage > 0)
        'Citadel armour: -${plan.worldHullDamage} '
            '(${plan.worldHullRemaining} left)',
      'Citadel volleys fired: ${plan.worldVolleys}',
    ];

    return AlertDialog(
      title: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text(title)),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1100),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) {
                int at(int from, int to) => (from + (to - from) * t).round();
                final dronesLeft = at(committed, plan.attackerDronesRemaining);
                final garrisonLeft =
                    at(garrisonBefore, plan.worldDronesRemaining);
                final shieldsLeft =
                    at(worldBefore.shields, plan.worldShieldsRemaining);
                final hullLeft = at(worldBefore.hull, plan.worldHullRemaining);
                final waves = plan.drones?.waves.length ?? 0;
                final waveShown =
                    waves == 0 ? 0 : (t * waves).ceil().clamp(1, waves);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color:
                            cs.surfaceContainerHighest.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: cs.outline.withValues(alpha: 0.2)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.rocket_launch_rounded,
                                  size: 16, color: Colors.cyanAccent),
                              const SizedBox(width: 6),
                              const Expanded(
                                child: Text('YOUR ASSAULT',
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 1.0)),
                              ),
                              if (waves > 0)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Text(
                                    'Wave $waveShown/$waves',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color:
                                          cs.onSurface.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ),
                              Transform.scale(
                                scale: 0.85 + 0.35 * t,
                                child: Icon(Icons.flash_on_rounded,
                                    size: 18,
                                    color: color.withValues(alpha: 0.9)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          StatBar(
                            layout: StatBarLayout.stacked,
                            label: 'Your drones',
                            value: '$dronesLeft / $committed',
                            percent: committed > 0 ? dronesLeft / committed : 0,
                            color: Colors.cyanAccent,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(Icons.public_rounded,
                                  size: 16, color: color),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text('PLANET DEFENSE',
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 1.0,
                                        color: color)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          if (garrisonBefore > 0)
                            StatBar(
                              layout: StatBarLayout.stacked,
                              label: 'Garrison',
                              value: '$garrisonLeft / $garrisonBefore',
                              percent: garrisonBefore > 0
                                  ? garrisonLeft / garrisonBefore
                                  : 0,
                              color: Colors.redAccent,
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text(
                                'Garrison: none engaged',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurface.withValues(alpha: 0.6),
                                ),
                              ),
                            ),
                          StatBar(
                            layout: StatBarLayout.stacked,
                            label: 'Citadel shields',
                            value: '$shieldsLeft / $maxShields',
                            percent:
                                maxShields > 0 ? shieldsLeft / maxShields : 0,
                            color: Colors.cyan,
                          ),
                          StatBar(
                            layout: StatBarLayout.stacked,
                            label: 'Citadel armour',
                            value: '$hullLeft / $maxHull',
                            percent: maxHull > 0 ? hullLeft / maxHull : 0,
                            color: Colors.green,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            for (final line in summary)
              Text(
                line,
                style: const TextStyle(fontSize: 12),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _AnimatedStatBar extends StatelessWidget {
  const _AnimatedStatBar({
    required this.label,
    required this.value,
    required this.max,
    required this.color,
  });

  final String label;
  final int value;
  final int max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final target = max > 0 ? (value / max).clamp(0.0, 1.0) : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: target),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      builder: (context, percent, _) => StatBar(
        layout: StatBarLayout.stacked,
        label: label,
        value: '${compact(value.clamp(0, max))} / ${compact(max)}',
        percent: percent,
        color: color,
      ),
    );
  }
}

Widget _sectionLabel(ColorScheme cs, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.0,
          color: cs.primary,
        ),
      ),
    );

Widget _statRow(
  ColorScheme cs,
  IconData icon,
  String label,
  String value,
) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 15, color: cs.onSurface.withValues(alpha: 0.55)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 12, color: cs.onSurface.withValues(alpha: 0.75))),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );

Widget _warningText(String text) => Padding(
      padding: const EdgeInsets.only(left: 21, bottom: 4),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, color: Colors.amber.shade400),
      ),
    );

Widget _costRow(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 11, color: Colors.white.withValues(alpha: 0.7))),
          ),
          Text(value,
              style:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
