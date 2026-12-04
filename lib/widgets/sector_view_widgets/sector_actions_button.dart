import 'package:cosmic_trader/core/ui_scale.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_actions_dialog.dart';
import 'package:flutter/material.dart';

/// Opens the [SectorActionsDialog].
///
/// **A free function, because opening a modal is not a widget.** It takes the
/// context it needs rather than reaching for a global navigator, so any of the
/// three layouts can call it without repeating the `showDialog` and its
/// callbacks.
///
/// **Docking pops the dialog first.** It changes what the pilot is looking at, and
/// leaving the modal up on top of that is a screen stacked on a dialog. The order
/// is pop-then-navigate rather than the reverse, for the same
/// reason `settleKill` reads the bounty board before settling it: the rule is
/// about *when*, and getting it backwards is invisible rather than loud.
Future<void> showSectorActions(
  BuildContext context, {
  required Sector sector,
  required Player Function() readPlayer,
  required List<NpcShip> npcs,
  ValueChanged<int>? onDeploy,
  ValueChanged<int>? onRecall,
  ValueChanged<DroneStance>? onStanceChange,
  VoidCallback? onDock,
  VoidCallback? onCollectToll,
  int fedSpaceEnd = 0,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => SectorActionsDialog(
      sector: sector,
      readPlayer: readPlayer,
      npcs: npcs,
      fedSpaceEnd: fedSpaceEnd,
      onDeploy: onDeploy,
      onRecall: onRecall,
      onStanceChange: onStanceChange,
      onDock: onDock == null
          ? null
          : () {
              Navigator.of(ctx).pop();
              onDock();
            },
      // Collecting does NOT pop: the revenue zeroes and the dialog re-reads,
      // so the pilot watches the section empty itself. Popping would hide the
      // acknowledgement of the one transaction this dialog owns outright.
      onCollectToll: onCollectToll,
    ),
  );
}

/// The button that opens [SectorActionsDialog].
///
/// **It carries the deployed drones's state on its face.** The panel used to be
/// painted into Sector Contents unconditionally, so a rival's garrison was
/// visible on arrival. Moving it behind a button removes that, and a count only
/// a pilot has to go looking for is the same discoverability wall the warp chips
/// had with Hardware Emporiums -- which was solved by marking the chip, not by
/// trusting the pilot to check. [sectorActionsSummary] is that marking.
///
/// **This is not a section.** It is a control inside the sector's own layout, in
/// the position the Dock button has occupied since before the deployed drones
/// existed, which is why `test/sector_sections_test.dart` treats it as a
/// sub-widget rather than a seventh panel.
class SectorActionsButton extends StatelessWidget {
  const SectorActionsButton({
    super.key,
    required this.sector,
    required this.readPlayer,
    required this.npcs,
    this.onDeploy,
    this.onRecall,
    this.onStanceChange,
    this.onDock,
    this.onCollectToll,
    this.width,
    this.fedSpaceEnd = 0,
  });

  final Sector sector;

  /// Reads the current player on each build, for the same reason the dialog
  /// takes a getter: the modal lives in the overlay, so a captured `Player` goes
  /// stale the moment a drone moves. See [SectorActionsDialog.readPlayer].
  final Player Function() readPlayer;

  final List<NpcShip> npcs;

  final ValueChanged<int>? onDeploy;
  final ValueChanged<int>? onRecall;
  final ValueChanged<DroneStance>? onStanceChange;
  final VoidCallback? onDock;
  final VoidCallback? onCollectToll;

  /// Full-width when the layout can afford it. Null lets the button size itself,
  /// which is what a `Column` of stacked controls wants.
  final double? width;

  /// The last sector of the Federation border. Forwarded to the dialog so the
  /// deploy controls and the rule that forbids them cannot disagree.
  final int fedSpaceEnd;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    // **The presence of someone else's screen is what turns this button from
    // chrome into a warning**, so the colour follows the screen, not the theme.
    // Derived from `hasDroneScreen` rather than `sectorDrones > 0` so an
    // ownerless count never paints a threat that is not there.
    final player = readPlayer();
    final foreign =
        sector.hasDroneScreen && sector.sectorDroneOwner != player.faction;
    final accent = foreign ? cs.error : cs.primary;

    final button = OutlinedButton.icon(
      onPressed: () => showSectorActions(
        context,
        sector: sector,
        readPlayer: readPlayer,
        npcs: npcs,
        fedSpaceEnd: fedSpaceEnd,
        onDeploy: onDeploy,
        onRecall: onRecall,
        onStanceChange: onStanceChange,
        onDock: onDock,
        onCollectToll: onCollectToll,
      ),
      icon: Icon(
        foreign ? Icons.shield_rounded : Icons.tune_rounded,
        size: 18,
        color: accent,
      ),
      label: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'SECTOR ACTIONS',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: accent,
            ),
          ),
          Text(
            sectorActionsSummary(sector, player),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.normal,
              color: foreign ? cs.error : cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.symmetric(
          horizontal: UiScale.spacing(12),
          vertical: UiScale.spacing(8),
        ),
        alignment: Alignment.centerLeft,
        side: BorderSide(color: foreign ? cs.error : cs.outlineVariant),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );

    if (width == null) return button;
    return SizedBox(width: width, child: button);
  }
}
