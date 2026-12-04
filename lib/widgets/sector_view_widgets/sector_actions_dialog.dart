import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_screen_panel.dart';
import 'package:flutter/material.dart';

/// What the Sector Actions button says underneath its label.
///
/// **A pure function, so the summary is testable without a button.** The one
/// obligation it has is that it cannot be silent about a screen: the deployed drones
/// moved *behind* this button, so a rival's garrison is no longer painted on the
/// Sector screen at all. That is a real loss of information, and the only thing
/// offsetting it is that the button says so before it is opened.
///
/// Reads [Sector.hasDroneScreen] rather than `sectorDrones > 0` on purpose: the
/// derived predicate is the one that rejects drones with no owner, and a summary
/// reporting a phantom screen would be the exact defect the predicate exists to
/// prevent.
String sectorActionsSummary(Sector sector, Player player) {
  if (!sector.hasDroneScreen) return 'No deployed drones';

  final owner = sector.sectorDroneOwner!;
  final count = '${compact(sector.sectorDrones)} drones';

  // **A toll screen is quoted with its price, not its stance.** "5K drones, toll"
  // tells a pilot nothing they can act on; "5K drones, 2.5K cr toll" is the number
  // they weigh against a fight -- and paying is supposed to be the *attractive*
  // option, so a toll screen that does not say its price is not advertising.
  // Every other stance is named plainly, because nothing is attached to them.
  final stance = sector.droneTollCredits > 0
      ? '${compact(sector.droneTollCredits)} cr toll'
      : sector.droneStance.name;

  // Yours and theirs are different claims, and the difference is the whole reason
  // the count is on the button. "12K drones" reads as a neutral fact about the
  // sector; "Pirates deployed drones - 12K" is a warning.
  if (owner == player.faction) {
    return 'Your deployed drones - $count - $stance';
  }
  return '${owner.displayName} deployed drones - $count - $stance';
}

/// The sector's action surface: what you can *do* to the sector you are in.
///
/// **Pure: a [Sector], a [Player] and a roster in, callbacks out.** Every write
/// stays on `SectorView`, which is why this is a `StatefulWidget` -- there is no
/// draft state here for the screen and this to disagree about. The same rule the
/// drone panel follows, and the same reason the workforce steppers report through
/// `onAdjust` rather than mutating.
///
/// **Scoped to sector-wide actions on purpose.** An earlier version also carried a
/// roster of what is in the sector and a row per world to land on. Both were
/// removed: the roster restated Sector Contents, which already lists and counts
/// what is present, and the landing rows had no way to name *which* world they
/// meant -- the existing verb takes no argument, because the planet screen does
/// its own selection. Two half-copies of a list is worse than one.
///
/// **The per-contact interactions are not here either**, and the footer says so.
/// `SCAN`/`HAIL`/`TRADE`/`ATTACK`/`LAND` live in private methods on
/// `_SectorInteractionPanelState`, behind select-then-act. Rendering them here as
/// well would be a second implementation of a control set that must agree with the
/// first in every future change -- the "a helper copied N times drifts" failure
/// this project has paid for three times.
class SectorActionsDialog extends StatefulWidget {
  const SectorActionsDialog({
    super.key,
    required this.sector,
    required this.readPlayer,
    this.onDeploy,
    this.onRecall,
    this.onStanceChange,
    this.onDock,
    this.onCollectToll,
    this.npcs = const [],
    this.fedSpaceEnd = 0,
  });

  final Sector sector;

  /// The last sector of the Federation border. Anything at or below it is a
  /// **safe zone**: no deployed drones, by anyone, for any reason.
  ///
  /// **Passed in rather than read from a static** so the same rule is the same
  /// value the screen and the tick are using. `NpcAiService.safeZoneEnd` exists
  /// for the AI, but a modal reading a service singleton is a modal that can
  /// disagree with the handler underneath it.
  final int fedSpaceEnd;

  /// Reads the **current** player, every build.
  ///
  /// **A getter rather than a value, and this is load-bearing.** `showDialog`
  /// builds its content in the Navigator's overlay, so `SectorView`'s own
  /// `setState` does not rebuild it -- a `Player` captured at open time goes
  /// stale the moment a drone is deployed, and the panel inside keeps showing
  /// "0 in sector" with the stance control still hidden. That was a live bug, not
  /// a hypothetical: deploying through the modal changed storage and changed
  /// nothing on screen.
  ///
  /// `Player` is immutable, so there is no shared object to read through -- the
  /// screen holds the only current copy, and this is how the dialog reaches it.
  final Player Function() readPlayer;

  final List<NpcShip> npcs;

  /// Requests [count] drones be left here. The **screen** applies and persists.
  final ValueChanged<int>? onDeploy;

  /// Requests [count] drones be taken back aboard.
  final ValueChanged<int>? onRecall;

  /// Requests a new engagement rule.
  final ValueChanged<DroneStance>? onStanceChange;

  /// Dock at this sector's port. Null when there is none, or no handler.
  final VoidCallback? onDock;

  /// Collects uncollected toll revenue. Null when there is none to collect
  /// or no handler — the button then reads as unavailable rather than absent,
  /// because "you cannot collect here" and "collecting is not offered" are
  /// different answers.
  final VoidCallback? onCollectToll;

  @override
  State<SectorActionsDialog> createState() => _SectorActionsDialogState();
}

class _SectorActionsDialogState extends State<SectorActionsDialog> {
  /// Every write this dialog requests leaves through one of these, and each one
  /// has to **re-read** afterwards.
  ///
  /// **The re-read is the whole reason this is a `StatefulWidget`.** The write
  /// itself lands -- `SectorView` mutates the shared `Sector` and pushes a new
  /// `Player` -- but a modal is built in the overlay, so nothing tells it to
  /// rebuild. Without a `setState` here the control would emit the right number,
  /// persist it correctly, and leave the panel showing the old one, which is the
  /// "a control that takes an action and shows no sign it did" defect wearing the
  /// costume of a working feature.
  ///
  /// `setState` before the request's `await` completes is deliberate and mirrors
  /// `_applyScreen`: the in-memory change is already visible, and `saveSectors`
  /// has silent exits, so a UI that waits on the disk before acknowledging a
  /// change shows a button that appears not to work.
  void _requestAndRefresh(VoidCallback request) {
    request();
    if (mounted) setState(() {});
  }

  Sector get sector => widget.sector;

  Player get player => widget.readPlayer();

  /// Whether this sector sits inside the Federation border, where drones may not
  /// be deployed.
  bool get _inSafeZone =>
      widget.fedSpaceEnd > 0 && sector.id <= widget.fedSpaceEnd;

  Widget _safeZoneNote(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        'Sectors 1–${widget.fedSpaceEnd} are a safe zone: no drones may be '
        'deployed here. Drones already in the sector can still be withdrawn.',
        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Dialog(
      // The `_MailDialog` shape, which is the one precedent inside the sector
      // view: a bounded, scrollable custom `Dialog` rather than an
      // `AlertDialog`. `AlertDialog` measures its content with `IntrinsicWidth`,
      // which is exactly wrong for content whose rows are flexible.
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context, cs),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionTitle(
                        'DEPLOYMENT OF DRONES', Icons.hexagon_outlined),
                    const SizedBox(height: 4),
                    // **The safe zone is a stated rule, not a dead control.**
                    // The handler refuses a deployment here, and a refusal the
                    // pilot cannot see is the "a control that takes an action
                    // and shows no sign it did" defect — except that this one
                    // would never act at all. So the note is the reason, and the
                    // panel still renders underneath when there is something to
                    // read: an existing deployment from an older save is
                    // information even when the owner may not change it. This is
                    // the ownership-gates-information rule pointed the other way.
                    if (_inSafeZone) _safeZoneNote(cs),
                    SectorScreenPanel(
                      sector: sector,
                      player: player,
                      onDeploy: widget.onDeploy == null || _inSafeZone
                          ? null
                          : (n) =>
                              _requestAndRefresh(() => widget.onDeploy!(n)),
                      // **Recall is not gated by the safe zone.** The rule is
                      // that drones may not be *deployed* inside the border;
                      // taking them home is the opposite of a contract to
                      // murder, and a pilot whose own drones are sitting in a
                      // sector the rules no longer permit must be able to get
                      // them back aboard.
                      onRecall: widget.onRecall == null
                          ? null
                          : (n) =>
                              _requestAndRefresh(() => widget.onRecall!(n)),
                      onStanceChange:
                          widget.onStanceChange == null || _inSafeZone
                              ? null
                              : (s) => _requestAndRefresh(
                                  () => widget.onStanceChange!(s)),
                      framed: false,
                    ),
                    if (sector.hasPort) ...[
                      const SizedBox(height: 12),
                      _dockSection(cs),
                    ],
                    // **Revenue is information; collecting is the control.**
                    // The row shows whenever money is waiting, whoever you are
                    // — a rival's uncollected tolls are worth knowing about.
                    // The button is live only for the owning faction.
                    if (sector.tollRevenue > 0) ...[
                      const SizedBox(height: 12),
                      _tollRevenueSection(cs),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            _footer(context),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Icon(Icons.tune_rounded, size: 20, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'SECTOR ACTIONS',
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    letterSpacing: 1.1,
                  ),
                ),
                Text(
                  sector.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () => Navigator.of(context).pop(),
            visualDensity: VisualDensity.compact,
            tooltip: 'Close',
          ),
        ],
      ),
    );
  }

  /// The heading for a block in this dialog.
  ///
  /// **The panel cannot supply its own.** It is rendered `framed: false`, because
  /// a bordered card inside a bordered dialog reads as two separate things -- so
  /// the separation has to come from here, and a heading is the honest way to do
  /// it. It also means the title lives in one place: the panel's own
  /// `PanelCard` title is "Deploy Drones", which is what a contents list would
  /// show, and having two spellings of one section is how a reader ends up not
  /// knowing which is current.
  Widget _sectionTitle(String title, IconData icon) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 14, color: cs.onSurfaceVariant),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            color: cs.onSurfaceVariant,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.9,
          ),
        ),
      ],
    );
  }

  Widget _dockSection(ColorScheme cs) {
    final port = sector.port;
    final isEmporium = port?.isHardwareEmporium == true;
    final canDock = widget.onDock != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(
            'PORT', isEmporium ? Icons.build_rounded : Icons.store_rounded),
        const SizedBox(height: 6),
        Text(
          port?.name ?? 'Unnamed port',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        Text(
          port == null
              ? 'No port data'
              : 'Defence level ${port.defenseLevel}'
                  '${isEmporium ? '   Hardware Emporium' : ''}',
          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            // **Named rather than hidden when there is no handler**, because
            // "you cannot dock here" and "docking is not offered" are different
            // answers, and a control that vanishes gives the pilot neither.
            onPressed: widget.onDock,
            icon: Icon(
              isEmporium ? Icons.build_rounded : Icons.store_rounded,
              size: 16,
            ),
            label: Text(
              !canDock
                  ? 'Docking unavailable'
                  : isEmporium
                      ? 'Dock - Hardware Emporium'
                      : 'Dock here',
            ),
          ),
        ),
      ],
    );
  }

  Widget _tollRevenueSection(ColorScheme cs) {
    final mine = sector.sectorDroneOwner != null &&
        sector.sectorDroneOwner == player.faction;
    final canCollect = mine && widget.onCollectToll != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle('TOLL REVENUE', Icons.savings_outlined),
        const SizedBox(height: 6),
        Text(
          '${compact(sector.tollRevenue)} cr uncollected'
          '${mine ? '' : ' — ${sector.sectorDroneOwner?.displayName ?? 'unknown'} toll booth'}',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: canCollect
                ? () => _requestAndRefresh(widget.onCollectToll!)
                : null,
            icon: const Icon(Icons.savings_outlined, size: 16),
            label: Text(
              !mine
                  ? 'Collect — owner only'
                  : widget.onCollectToll == null
                      ? 'Collect unavailable'
                      : 'Collect ${compact(sector.tollRevenue)} cr',
            ),
          ),
        ),
      ],
    );
  }

  Widget _footer(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'To hail, trade or attack a contact, use Sector Contents.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 10,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
