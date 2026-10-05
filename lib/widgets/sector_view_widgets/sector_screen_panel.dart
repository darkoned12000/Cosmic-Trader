import 'package:cosmic_trader/core/faction_colors.dart';
import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/shared/panel_card.dart';
import 'package:flutter/material.dart';

/// The drone screen held in the sector you are standing in.
///
/// **Pure: a [Sector] and a [Player] in, three callbacks out.** The screen owns the
/// player and the write, so the transaction stays there — the same reason the
/// workforce steppers report through `onAdjust` rather than mutating, and the same
/// reason the garrison control asks for a *size* rather than a delta.
///
/// **It will not lie about being inert.** A screen here does nothing yet: there is
/// no encounter card and nothing reads these drones. That is a deliberate order of
/// work, not an accident, and the panel says so on its face rather than letting a
/// pilot believe a deployed screen is already protecting them.
class SectorScreenPanel extends StatelessWidget {
  const SectorScreenPanel({
    super.key,
    required this.sector,
    required this.player,
    this.onDeploy,
    this.onRecall,
    this.onStanceChange,
    this.framed = true,
  });

  /// Whether to draw a titled card around this block.
  ///
  /// **False when embedded in Sector Contents**, which is already a `Card`. A
  /// bordered card inside a bordered card reads as two separate sections, which is
  /// the exact thing this block was folded in to avoid.
  final bool framed;

  final Sector sector;
  final Player player;

  /// Requests [count] drones be left here. The **screen** applies and persists.
  final ValueChanged<int>? onDeploy;

  /// Requests [count] drones be taken back aboard.
  final ValueChanged<int>? onRecall;

  /// Requests a new engagement rule. Null means the stance control is hidden,
  /// which is how a read-only caller renders the panel.
  final ValueChanged<DroneStance>? onStanceChange;

  /// Drones moved per tap.
  ///
  /// A tenth of what is available, for the reason the garrison control does the
  /// same: fighter counts run into the tens of thousands and a step of one would
  /// make a screen unreachable, while a fixed step would overshoot a small escort
  /// entirely. Ten taps commits everything, at any size.
  static int step({required int available}) {
    final s = (available / 10).round();
    return s < 1 ? 1 : s;
  }

  /// Whether a screen here belongs to someone else.
  bool get _foreign =>
      sector.sectorDroneOwner != null &&
      sector.sectorDroneOwner != player.faction;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final held = _foreign ? 0 : sector.sectorDrones;
    final available = player.drones;
    final canDeploy = onDeploy != null && !_foreign && available > 0;
    final canRecall = onRecall != null && !_foreign && held > 0;
    final stepSize = SectorScreenPanel.step(
      available: _foreign ? 0 : (available > held ? available : held),
    );

    final body = <Widget>[
      if (_foreign)
        _foreignBanner(cs)
      else
        _ownRow(cs, held, available, stepSize, canDeploy, canRecall),
      // **Hidden, not inert.** The stance control used to render whenever a
      // handler existed, so on an empty sector it appeared, accepted a tap, and
      // the screen refused it -- a control that silently does nothing, which is
      // the same defect as the Attack button that logged an attack. A stance on
      // an empty screen is also a claim about a threat that is not there, so the
      // honest rendering is no control at all.
      if (onStanceChange != null && !_foreign && held > 0) ...[
        const SizedBox(height: 10),
        _stanceRow(cs),
      ],
      const SizedBox(height: 8),
      _honestyNote(cs),
    ];

    if (!framed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: body,
        ),
      );
    }

    return PanelCard(
      title: 'Drone Screen',
      icon: Icons.hexagon_outlined,
      children: body,
    );
  }

  Widget _foreignBanner(ColorScheme cs) {
    final owner = sector.sectorDroneOwner!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.shield_outlined, size: 16, color: factionColor(owner)),
            const SizedBox(width: 6),
            Text(
              '${compact(sector.sectorDrones)} drones — '
              '${owner.displayName} screen',
              style: TextStyle(
                color: factionColor(owner),
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Not yours. You cannot add to it or change its stance.',
          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
        ),
      ],
    );
  }

  Widget _ownRow(
    ColorScheme cs,
    int held,
    int available,
    int stepSize,
    bool canDeploy,
    bool canRecall,
  ) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'In sector: ${compact(held)}',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              Text(
                'Aboard: ${compact(available)}',
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
        IconButton(
          icon: const Icon(Icons.remove, size: 18),
          onPressed: canRecall ? () => onRecall!(held - stepSize) : null,
          visualDensity: VisualDensity.compact,
          tooltip: canRecall
              ? 'Recall $stepSize drones'
              : 'Nothing deployed here to recall',
        ),
        IconButton(
          icon: const Icon(Icons.add, size: 18),
          onPressed: canDeploy ? () => onDeploy!(held + stepSize) : null,
          visualDensity: VisualDensity.compact,
          tooltip: canDeploy
              ? 'Leave $stepSize drones here'
              : 'No drones aboard to leave here',
        ),
      ],
    );
  }

  Widget _stanceRow(ColorScheme cs) {
    return Row(
      children: [
        Expanded(
          child: Text('Stance',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
        ),
        SegmentedButton<DroneStance>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11)),
          ),
          segments: const [
            ButtonSegment(value: DroneStance.none, label: Text('Stand down')),
            ButtonSegment(
                value: DroneStance.defensive, label: Text('Defensive')),
            ButtonSegment(
                value: DroneStance.offensive, label: Text('Offensive')),
          ],
          selected: {sector.droneStance},
          onSelectionChanged: (sel) => onStanceChange!(sel.first),
        ),
      ],
    );
  }

  /// The note, on the panel's face rather than in a bubble nobody opens.
  ///
  /// A control that takes drones away from your ship and gives you nothing *yet*
  /// is the same defect as the Attack button that logged an attack and did
  /// nothing. The difference here is that the incompleteness is a known, stated
  /// order of work — so it gets said out loud rather than discovered.
  Widget _honestyNote(ColorScheme cs) {
    return Text(
      'A screen holds this sector against anyone who enters. It is not in '
      'combat yet — nothing reads these drones — so right now deploying costs '
      'you fighters aboard and buys you nothing else.',
      style: TextStyle(
        color: cs.onSurfaceVariant,
        fontSize: 11,
        fontStyle: FontStyle.italic,
      ),
    );
  }
}
