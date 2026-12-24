import 'package:flutter/material.dart';

import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/explore_service.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_knowledge_style.dart';

/// The Explore console: autopilot policy, guardrails, preview and the last
/// run's report.
///
/// The run itself lives in the shell, not here, so switching tabs does not
/// stop it and this screen stays a pure view of its state.
class ExploreScreen extends StatelessWidget {
  const ExploreScreen({
    super.key,
    required this.player,
    required this.sectors,
    required this.running,
    required this.summary,
    required this.policy,
    required this.rules,
    required this.settings,
    required this.onStart,
    required this.onStop,
    required this.onPolicyChanged,
    required this.onRulesChanged,
    required this.onSettingsChanged,
  });

  final Player player;
  final List<Sector> sectors;
  final bool running;
  final ExploreSummary? summary;
  final ExplorePolicy policy;
  final ExploreRules rules;
  final GameSettings settings;
  final void Function(ExplorePolicy policy, ExploreRules rules) onStart;
  final VoidCallback onStop;
  final ValueChanged<ExplorePolicy> onPolicyChanged;
  final ValueChanged<ExploreRules> onRulesChanged;
  final ValueChanged<GameSettings> onSettingsChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          Row(
            children: [
              Icon(Icons.explore_rounded, size: 20, color: cs.primary),
              const SizedBox(width: 8),
              Text('EXPLORE',
                  style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold, letterSpacing: 1.2)),
              const Spacer(),
              _statusPill(cs),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Autopilot charts the frontier one sector at a time, under the '
            'guardrails below. It never attacks or deploys.',
            style: TextStyle(
                fontSize: 11, color: cs.onSurface.withValues(alpha: 0.55)),
          ),
          const SizedBox(height: 10),
          _runCard(cs, theme),
          if (summary != null) ...[
            const SizedBox(height: 10),
            _summaryCard(cs, theme, summary!),
          ],
          const SizedBox(height: 10),
          _policyCard(cs),
          const SizedBox(height: 10),
          _rulesCard(cs),
          const SizedBox(height: 10),
          _refuelCard(cs),
          const SizedBox(height: 10),
          _avoidCard(cs),
          const SizedBox(height: 10),
          _previewCard(cs, theme),
          const SizedBox(height: 10),
          _fogCard(cs),
        ],
      ),
    );
  }

  Widget _statusPill(ColorScheme cs) {
    final color = running ? Colors.green : cs.onSurface.withValues(alpha: 0.5);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        running ? 'RUNNING' : 'IDLE',
        style:
            TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Widget _runCard(ColorScheme cs, ThemeData theme) {
    return _card(
      cs,
      title: 'Autopilot',
      icon: Icons.smart_toy_rounded,
      children: [
        Row(
          children: [
            Expanded(child: _runStatus(cs)),
            const SizedBox(width: 8),
            running
                ? OutlinedButton.icon(
                    onPressed: onStop,
                    icon: const Icon(Icons.stop_rounded, size: 16),
                    label: const Text('Stop'),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent),
                  )
                : FilledButton.icon(
                    onPressed: _canStart ? () => onStart(policy, rules) : null,
                    icon: const Icon(Icons.play_arrow_rounded, size: 16),
                    label: const Text('Start'),
                  ),
          ],
        ),
        if (!_canStart && !running) ...[
          const SizedBox(height: 4),
          Text(
            'No unexplored sector is reachable from here.',
            style: TextStyle(
                fontSize: 11, color: cs.onSurface.withValues(alpha: 0.55)),
          ),
        ],
      ],
    );
  }

  /// Start is available whenever idle.
  ///
  /// It used to require a reachable unexplored sector, which made the console
  /// refuse to run in a fully charted galaxy -- exactly where refreshing stale
  /// intel or trading is the point. The run now decides for itself and stops
  /// with a reason if there is genuinely nothing to do.
  /// What Start would do right now.
  ///
  /// A run can end before it moves -- a tripped guardrail, or a galaxy with no
  /// frontier and no stale intel -- and that used to be indistinguishable from
  /// a dead button. Saying it up front is cheaper than a report afterwards.
  Widget _runStatus(ColorScheme cs) {
    if (running) {
      return Text(
        'Charted ${summary?.steps ?? 0} sector(s) this run.',
        style: const TextStyle(fontSize: 12),
      );
    }
    final immediate =
        ExploreService.stopReason(player: player, rules: rules, steps: 0);
    if (immediate != null) {
      return Text(
        'Would stop at once: ${immediate.message}',
        style: TextStyle(fontSize: 11, color: Colors.amber.shade400),
      );
    }
    final next = ExploreService.nextTarget(
      sectors: sectors,
      knowledge: SectorKnowledgeService.instance.all,
      currentSectorId: player.currentSectorId,
      policy: policy,
      avoidSectors: rules.avoidSectors,
      nowTick: GameClock.tick,
    );
    if (next == null) {
      return Text(
        rules.autoTrade
            ? 'No frontier or stale intel - will work known trades instead.'
            : 'Nothing to explore: no unexplored sector and no stale intel.',
        style: TextStyle(fontSize: 11, color: Colors.amber.shade400),
      );
    }
    return Text(
      'Next: Sector #${next.sectorId} · ${next.hops} '
      'hop${next.hops == 1 ? '' : 's'} · ${next.reason.toLowerCase()}',
      style: const TextStyle(fontSize: 11),
    );
  }

  bool get _canStart => !running;

  Widget _policyCard(ColorScheme cs) {
    return _card(
      cs,
      title: 'Policy',
      icon: Icons.alt_route_rounded,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in ExplorePolicy.values)
              ChoiceChip(
                selected: policy == p,
                label: Text(p.label, style: const TextStyle(fontSize: 12)),
                onSelected: running ? null : (_) => onPolicyChanged(p),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          switch (policy) {
            ExplorePolicy.coverage =>
              'Nearest unexplored sector first: fastest map coverage.',
            ExplorePolicy.safest =>
              'Prefers sectors that open the fewest new unknowns.',
            ExplorePolicy.profit =>
              'Charts around known ports first, where pairs are likelier.',
            ExplorePolicy.avoidHazards =>
              'Nearest first, but never toward a known hazard.',
          },
          style: TextStyle(
              fontSize: 11, color: cs.onSurface.withValues(alpha: 0.55)),
        ),
      ],
    );
  }

  Widget _rulesCard(ColorScheme cs) {
    return _card(
      cs,
      title: 'Guardrails',
      icon: Icons.shield_outlined,
      children: [
        _stepper(cs, 'Energy reserve', rules.energyFloor, '', 50, 0, 500,
            (v) => onRulesChanged(rules.copyWith(energyFloor: v))),
        _note('Kept back for the trip home. Auto-refuel breaks off before this '
            'is spent, so set the reserve below the refuel trigger.'),
        _stepper(cs, 'Hull floor', rules.hullFloorPercent, '%', 10, 0, 90,
            (v) => onRulesChanged(rules.copyWith(hullFloorPercent: v))),
        _note('The run stops at or below this hull - repairing is cheaper '
            'than losing the ship.'),
        _stepper(cs, 'Shield floor', rules.shieldFloorPercent, '%', 10, 0, 90,
            (v) => onRulesChanged(rules.copyWith(shieldFloorPercent: v))),
        _note('The run waits until your shields regenerate past this.'),
        const SizedBox(height: 4),
        _stepper(
            cs,
            'Stop after',
            rules.maxSteps,
            rules.maxSteps == 0 ? ' (no limit)' : ' sectors',
            10,
            0,
            200,
            (v) => onRulesChanged(rules.copyWith(maxSteps: v))),
        // Always shown, not only at 0: the note is what explains the control's
        // scale, and hiding it until the value is already 0 makes it
        // undiscoverable exactly when it would matter.
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 4),
          child: Text(
            '0 = unlimited · the run continues until you stop it',
            style: TextStyle(fontSize: 10, color: Colors.amber.shade400),
          ),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Stop at credits target',
              style: TextStyle(fontSize: 13)),
          value: rules.creditsTarget != null,
          onChanged: running
              ? null
              : (v) => onRulesChanged(v
                  ? rules.copyWith(creditsTarget: 100000)
                  : rules.copyWith(clearCreditsTarget: true)),
        ),
        if (rules.creditsTarget != null)
          _stepper(
              cs,
              'Credits target',
              rules.creditsTarget!,
              ' cr',
              10000,
              10000,
              1000000,
              (v) => onRulesChanged(rules.copyWith(creditsTarget: v))),
        const SizedBox(height: 4),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Stop on hostile pilot',
              style: TextStyle(fontSize: 13)),
          value: rules.stopOnHostile,
          onChanged: running
              ? null
              : (v) => onRulesChanged(rules.copyWith(stopOnHostile: v)),
        ),
        if (rules.stopOnHostile) ...[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('If engaged:',
                  style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurface.withValues(alpha: 0.6))),
              for (final response in EngageResponse.values)
                ChoiceChip(
                  selected: rules.engageResponse == response,
                  label: Text(response.label,
                      style: const TextStyle(fontSize: 11)),
                  onSelected: running
                      ? null
                      : (_) => onRulesChanged(
                          rules.copyWith(engageResponse: response)),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          if (rules.engageResponse == EngageResponse.relocate) ...[
            const SizedBox(height: 4),
            if (rules.relocationSectorId != null)
              Wrap(
                spacing: 4,
                children: [
                  InputChip(
                    label: Text('#${rules.relocationSectorId}',
                        style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onDeleted: running
                        ? null
                        : () => onRulesChanged(
                            rules.copyWith(clearRelocationSector: true)),
                  ),
                ],
              ),
            const SizedBox(height: 4),
            _SectorNumberField(
              labelText: 'Fallback sector #',
              enabled: !running,
              onSubmit: (id) =>
                  onRulesChanged(rules.copyWith(relocationSectorId: id)),
            ),
          ],
          const SizedBox(height: 4),
        ],
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Stop when cargo is full',
              style: TextStyle(fontSize: 13)),
          subtitle: rules.autoTrade
              ? const Text('Ignored while auto-trading',
                  style: TextStyle(fontSize: 10))
              : null,
          value: rules.stopWhenCargoFull,
          onChanged: running
              ? null
              : (v) => onRulesChanged(rules.copyWith(stopWhenCargoFull: v)),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Trade while exploring',
              style: TextStyle(fontSize: 13)),
          subtitle: Text(
            'Sells cargo where it is wanted, buys only toward a known buyer',
            style: TextStyle(fontSize: 10, color: Colors.amber.shade400),
          ),
          value: rules.autoTrade,
          onChanged: running
              ? null
              : (v) => onRulesChanged(rules.copyWith(autoTrade: v)),
        ),
        if (rules.autoTrade)
          _stepper(cs, 'Min trade margin', rules.minTradeMargin, ' cr/unit', 5,
              1, 100, (v) => onRulesChanged(rules.copyWith(minTradeMargin: v))),
      ],
    );
  }

  Sector? _sectorAt(int id) {
    for (final sector in sectors) {
      if (sector.id == id) return sector;
    }
    return null;
  }

  /// Hardware emporiums the pilot has charted (plus the one they are in).
  ///
  /// The computer knows where every emporium is; the pilot does not, so this
  /// is built from the log only. That is also why the dropdown can be empty
  /// on a new game -- finding one is the point.
  List<int> _knownEmporiums() {
    final knowledge = SectorKnowledgeService.instance;
    final ids = <int>{
      for (final k in knowledge.entries)
        if (k.intel?.hardwareEmporium == true) k.sectorId,
      if (_sectorAt(player.currentSectorId)?.port?.isHardwareEmporium == true)
        player.currentSectorId,
    };
    return ids.toList()..sort();
  }

  Widget _refuelCard(ColorScheme cs) {
    final emporiums = _knownEmporiums();
    final canRefuel = emporiums.isNotEmpty;
    return _card(
      cs,
      title: 'Fuel',
      icon: Icons.local_gas_station_rounded,
      children: [
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto-refuel', style: TextStyle(fontSize: 13)),
          subtitle: Text(
            canRefuel
                ? 'Break off and buy fuel when the tank runs low'
                : 'No hardware emporium charted yet - explore to find one',
            style: TextStyle(
                fontSize: 10, color: canRefuel ? null : Colors.amber.shade400),
          ),
          value: rules.autoRefuel && canRefuel,
          onChanged: !canRefuel || running
              ? null
              : (v) => onRulesChanged(rules.copyWith(
                    autoRefuel: v,
                    // Keep a valid selection when switching on.
                    refuelEmporiumId:
                        v ? (rules.refuelEmporiumId ?? emporiums.first) : null,
                  )),
        ),
        if (rules.autoRefuel && canRefuel) ...[
          DropdownButtonFormField<int>(
            initialValue: emporiums.contains(rules.refuelEmporiumId)
                ? rules.refuelEmporiumId
                : emporiums.first,
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Refuel at emporium',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final id in emporiums)
                DropdownMenuItem(
                  value: id,
                  child:
                      Text('Sector #$id', style: const TextStyle(fontSize: 12)),
                ),
            ],
            onChanged: running
                ? null
                : (id) => onRulesChanged(rules.copyWith(refuelEmporiumId: id)),
          ),
          const SizedBox(height: 4),
          _stepper(
              cs,
              'Refuel below',
              rules.refuelBelowPercent,
              '% of tank',
              10,
              10,
              90,
              (v) => onRulesChanged(rules.copyWith(refuelBelowPercent: v))),
        ],
      ],
    );
  }

  Widget _avoidCard(ColorScheme cs) {
    final knowledge = SectorKnowledgeService.instance;
    final danger = <int>{
      for (final k in knowledge.entries)
        if (k.tags.contains(SectorTag.danger)) k.sectorId,
    };
    final homeworlds = ExploreService.knownHomeworlds(
      sectors: sectors,
      knowledge: knowledge.all,
    );
    final avoid = rules.avoidSectors.toList()..sort();

    return _card(
      cs,
      title: 'Sectors to avoid',
      icon: Icons.block_rounded,
      children: [
        if (avoid.isEmpty)
          Text(
            'Nothing avoided. Every sector on the route is fair game.',
            style: TextStyle(
                fontSize: 11, color: cs.onSurface.withValues(alpha: 0.55)),
          )
        else
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final id in avoid)
                InputChip(
                  label: Text('#$id', style: const TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                  onDeleted: running
                      ? null
                      : () => onRulesChanged(rules.copyWith(
                          avoidSectors: {...rules.avoidSectors}..remove(id))),
                ),
            ],
          ),
        const SizedBox(height: 6),
        _SectorNumberField(
          labelText: 'Sector # to avoid',
          enabled: !running,
          onSubmit: (id) => onRulesChanged(
              rules.copyWith(avoidSectors: {...rules.avoidSectors, id})),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            if (danger.isNotEmpty)
              ActionChip(
                avatar: Icon(SectorTag.danger.icon, size: 14),
                label: Text('Danger-marked (${danger.length})',
                    style: const TextStyle(fontSize: 11)),
                onPressed: running
                    ? null
                    : () => onRulesChanged(rules.copyWith(
                        avoidSectors: {...rules.avoidSectors, ...danger})),
              ),
            if (homeworlds.isNotEmpty)
              ActionChip(
                avatar: const Icon(Icons.castle_rounded, size: 14),
                label: Text('Homeworlds (${homeworlds.length})',
                    style: const TextStyle(fontSize: 11)),
                onPressed: running
                    ? null
                    : () => onRulesChanged(rules.copyWith(
                        avoidSectors: {...rules.avoidSectors, ...homeworlds})),
              ),
            if (avoid.isNotEmpty)
              ActionChip(
                avatar: const Icon(Icons.clear_all_rounded, size: 14),
                label: const Text('Clear', style: TextStyle(fontSize: 11)),
                onPressed: running
                    ? null
                    : () =>
                        onRulesChanged(rules.copyWith(avoidSectors: <int>{})),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Homeworlds are only offered for sectors you have visited. Faction '
          'ports are not avoided, and drone screens must be discovered first.',
          style: TextStyle(
              fontSize: 10, color: cs.onSurface.withValues(alpha: 0.45)),
        ),
      ],
    );
  }

  /// A small amber explanation. Amber is the screen's one "read this before
  /// you set the number" colour, matching the unlimited note.
  Widget _note(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 4),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, color: Colors.amber.shade400),
      ),
    );
  }

  Widget _stepper(ColorScheme cs, String label, int value, String suffix,
      int step, int min, int max, ValueChanged<int> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove_rounded, size: 16),
            onPressed: running || value <= min
                ? null
                : () => onChanged((value - step).clamp(min, max)),
          ),
          SizedBox(
            width: 64,
            child: Text(
              '$value$suffix',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add_rounded, size: 16),
            onPressed: running || value >= max
                ? null
                : () => onChanged((value + step).clamp(min, max)),
          ),
        ],
      ),
    );
  }

  Widget _previewCard(ColorScheme cs, ThemeData theme) {
    final plan = running
        ? const <ExploreTarget>[]
        : ExploreService.preview(
            sectors: sectors,
            knowledge: SectorKnowledgeService.instance.all,
            currentSectorId: player.currentSectorId,
            policy: policy,
            limit: 12,
            avoidSectors: rules.avoidSectors,
            nowTick: GameClock.tick,
          );
    return _card(
      cs,
      title: 'Plan preview',
      icon: Icons.route_rounded,
      children: [
        if (plan.isEmpty)
          Text(
            'Nothing to preview: no unexplored sector is reachable.',
            style: TextStyle(
                fontSize: 12, color: cs.onSurface.withValues(alpha: 0.55)),
          )
        else ...[
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < plan.length; i++) ...[
                if (i > 0)
                  Icon(Icons.chevron_right_rounded,
                      size: 14, color: cs.onSurface.withValues(alpha: 0.4)),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                    border:
                        Border.all(color: cs.primary.withValues(alpha: 0.3)),
                  ),
                  child: Text('#${plan[i].sectorId}',
                      style: TextStyle(fontSize: 11, color: cs.primary)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${plan.length} sector${plan.length == 1 ? '' : 's'} queued · '
            'first is ${plan.first.hops} hop${plan.first.hops == 1 ? '' : 's'} away · '
            '${plan.first.reason.toLowerCase()}',
            style: TextStyle(
                fontSize: 11, color: cs.onSurface.withValues(alpha: 0.55)),
          ),
        ],
      ],
    );
  }

  Widget _fogCard(ColorScheme cs) {
    return _card(
      cs,
      title: 'Chart display',
      icon: Icons.visibility_outlined,
      children: [
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Fog of war', style: TextStyle(fontSize: 13)),
          subtitle: const Text(
              'Galaxy Map display only: uncharted sectors are shown as visited '
              'when off. Your pilot log is not changed',
              style: TextStyle(fontSize: 10)),
          value: settings.fogOfWar,
          onChanged: (v) => onSettingsChanged(settings.copyWith(fogOfWar: v)),
        ),
      ],
    );
  }

  Widget _summaryCard(ColorScheme cs, ThemeData theme, ExploreSummary run) {
    final stop = run.stop;
    return _card(
      cs,
      title: stop == null ? 'Run in progress' : 'Last run report',
      icon: Icons.assessment_outlined,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _stat(cs, 'Sectors charted', '${run.steps}'),
            _stat(cs, 'Ports found', '${run.portsFound.length}'),
            _stat(cs, 'Hazards', '${run.hazardsFound.length}'),
            _stat(cs, 'Credits', _signed(run.creditsDelta),
                valueColor: run.creditsDelta >= 0
                    ? Colors.green.shade400
                    : Colors.redAccent),
            _stat(cs, 'Damage', '${run.damageTaken}'),
            _stat(cs, 'Energy spent', '${run.energySpent}'),
            if (run.worldsFound > 0) _stat(cs, 'Worlds', '${run.worldsFound}'),
            if (run.homeworldsFound.isNotEmpty)
              _stat(cs, 'Homeworlds', '${run.homeworldsFound.length}',
                  valueColor: Colors.amber.shade400),
            if (run.emporiumsFound.isNotEmpty)
              _stat(cs, 'Emporiums', '${run.emporiumsFound.length}',
                  valueColor: Colors.deepPurpleAccent),
            if (run.droneScreensFound.isNotEmpty)
              _stat(cs, 'Drone screens', '${run.droneScreensFound.length}',
                  valueColor: Colors.white),
          ],
        ),
        if (run.charted.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Charted: ${(run.charted.toList()..sort()).map((id) => '#$id').join(' ')}',
            style: TextStyle(
                fontSize: 11, color: cs.onSurface.withValues(alpha: 0.6)),
          ),
        ],
        if (stop != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                stop.isFailure
                    ? Icons.error_outline_rounded
                    : Icons.stop_circle_outlined,
                size: 14,
                color: stop.isFailure ? Colors.redAccent : cs.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(stop.message, style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ],
    );
  }

  static String _signed(int value) =>
      '${value >= 0 ? '+' : ''}${value.toString()} cr';

  Widget _stat(ColorScheme cs, String label, String value,
      {Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 10, color: cs.onSurface.withValues(alpha: 0.5))),
        Text(value,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600, color: valueColor)),
      ],
    );
  }

  Widget _card(
    ColorScheme cs, {
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: cs.outline.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: cs.primary),
                const SizedBox(width: 6),
                Text(title.toUpperCase(),
                    style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.bold,
                        color: cs.primary)),
              ],
            ),
            const Divider(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A "sector #" entry field. Stateful only because a text field needs a
/// controller that outlives a rebuild, and the screen is otherwise stateless.
class _SectorNumberField extends StatefulWidget {
  const _SectorNumberField({
    required this.labelText,
    required this.enabled,
    required this.onSubmit,
  });

  final String labelText;
  final bool enabled;
  final ValueChanged<int> onSubmit;

  @override
  State<_SectorNumberField> createState() => _SectorNumberFieldState();
}

class _SectorNumberFieldState extends State<_SectorNumberField> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final id = int.tryParse(_controller.text.trim());
    if (id == null || id <= 0) {
      setState(() => _error = 'Enter a sector number');
      return;
    }
    widget.onSubmit(id);
    _controller.clear();
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            enabled: widget.enabled,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              isDense: true,
              labelText: widget.labelText,
              errorText: _error,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Add sector',
          icon: const Icon(Icons.add_circle_outline_rounded),
          onPressed: widget.enabled ? _submit : null,
        ),
      ],
    );
  }
}
