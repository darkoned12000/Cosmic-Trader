import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/shared/panel_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Deploy drones to hold the sector you are standing in.
///
/// **Pure: a [Sector] and a [Player] in, callbacks out.** The screen owns the
/// player and the write, so the transaction stays there — the same reason the
/// workforce steppers report through `onAdjust` rather than mutating, and the
/// same reason the control asks for a *size* rather than a delta.
///
/// **The number is entered, not nudged.** A `+`/`-` pair on a screen that runs to
/// tens of thousands means either an unusable step or a hundred taps, so the
/// count is a slider for the approximate case and a text box for the exact one.
/// They are two views of **one draft value**: typing and dragging cannot
/// disagree, because there is only one number.
class SectorScreenPanel extends StatefulWidget {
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
  /// **False when embedded in the Sector Actions dialog**, where the section
  /// header supplies the separation and a bordered card inside a bordered dialog
  /// reads as two separate things.
  final bool framed;

  final Sector sector;
  final Player player;

  /// Requests [count] drones be left here. The **screen** applies and persists.
  final ValueChanged<int>? onDeploy;

  /// Requests [count] drones be taken back aboard.
  final ValueChanged<int>? onRecall;

  /// Requests a new engagement rule. Null hides the stance control, which is how
  /// a read-only caller renders the panel.
  final ValueChanged<DroneStance>? onStanceChange;

  @override
  State<SectorScreenPanel> createState() => _SectorScreenPanelState();
}

class _SectorScreenPanelState extends State<SectorScreenPanel> {
  /// The number the pilot is asking for, before anything is committed.
  ///
  /// **A draft, deliberately.** Committing on every slider frame would write the
  /// sector and the player dozens of times per drag and fill the action log with
  /// one line per frame; committing only on release means a drag that ends where
  /// it started writes nothing at all. The screen still owns the write — this is
  /// an offer, not a transaction.
  int? _draft;

  /// Whether the count field currently has focus.
  ///
  /// **This is what makes the slider and the field one number rather than two.**
  /// The readout is driven by [_value], which follows the *typed* text only while
  /// the field has focus: committing on every keystroke would fight the typist --
  /// a lone `1` on the way to `1500` would rewrite the field under them -- but
  /// leaving the readout on the committed value means "In sector: 0" sits beside a
  /// field reading `1500`, which is precisely the two-copies drift this control is
  /// supposed to have removed.
  bool _editing = false;

  /// Owns its own controller and focus node, so they are disposed with the
  /// `State` rather than by whatever `await`ed the dialog that opened it.
  TextEditingController? _controller;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  /// Focus loss commits, because a field that silently reverts on blur is
  /// indistinguishable from one that ignored you.
  void _onFocusChanged() {
    if (_focus.hasFocus) {
      if (!_editing) setState(() => _editing = true);
    } else if (_editing) {
      _commitFromField();
    }
  }

  /// Whether a screen here belongs to someone else.
  bool get _foreign =>
      widget.sector.sectorDroneOwner != null &&
      widget.sector.sectorDroneOwner != widget.player.faction;

  /// Drones already here.
  ///
  /// **The raw count even when the screen is not ours.** This is a fact about the
  /// sector, not a thing the pilot owns, and it is the number they most need when
  /// the screen belongs to somebody else -- it is what tells them whether to pay a
  /// toll or run. Zeroing it for a foreign screen hid the toll note entirely,
  /// which is the one figure a rival's garrison exists to communicate.
  int get _held => widget.sector.sectorDrones;

  /// Whether this screen may be changed at all.
  ///
  /// **Ownership gates the controls, never the information.** The separation is
  /// the whole fix: `_foreign` used to zero the count, which silently removed the
  /// count, the ceiling, the toll price and the slider all at once.
  bool get _canEdit => !_foreign;

  /// The most drones that could be here: what is aboard plus what is already
  /// deployed.
  ///
  /// **The slider's ceiling is this, not the hold.** A slider that tops out at
  /// "drones aboard" cannot represent a screen you are *adding to*, and the
  /// common case is topping an existing screen up.
  int get _max => _canEdit ? widget.player.drones + _held : 0;

  /// The number on screen: what is being typed while the field has focus, else
  /// the drag draft, else what is actually deployed.
  int get _value {
    if (_editing) {
      final typed = int.tryParse(_controller?.text ?? '');
      if (typed != null) return typed.clamp(0, _max);
    }
    return _draft ?? _held;
  }

  /// Commit whatever the field currently reads. An unparseable field is left
  /// alone rather than treated as zero.
  void _commitFromField() {
    final typed = int.tryParse(_controller?.text ?? '');
    if (_editing) setState(() => _editing = false);
    if (typed == null) {
      // **Restore the field rather than standing a screen down.** An empty or
      // half-typed box is not a request for zero drones; zero is what "Recall
      // all" is for, and conflating them means a stray backspace disarms a
      // sector the pilot still wants.
      _syncController(_held);
      return;
    }
    _commit(typed);
  }

  @override
  void didUpdateWidget(SectorScreenPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // **Drop the draft when the committed value moves under it.** Without this,
    // a screen changed from elsewhere — a tick, another tab — leaves the slider
    // showing a number the sector no longer holds.
    if (oldWidget.sector.sectorDrones != widget.sector.sectorDrones) {
      _draft = null;
      _syncController(_held);
    }
  }

  void _syncController(int value) {
    final text = '$value';
    if (_controller?.text != text) _controller?.text = text;
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  /// Rejects a typed count the pilot cannot possibly mean.
  ///
  /// **Clamped on commit rather than on keystroke.** Editing a field is not a
  /// transaction, so clamping while the cursor is still in it would fight the
  /// typist — a value like `1` on the way to `1500` would be rewritten under
  /// them. The slider *is* clamped continuously, because a drag has no caret.
  void _commit(int raw) {
    final target = raw.clamp(0, _max);
    setState(() {
      _draft = null;
      _editing = false;
    });
    _syncController(target);
    if (target == _held) return;
    if (target > _held) {
      widget.onDeploy?.call(target);
    } else {
      widget.onRecall?.call(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final canDeploy = widget.onDeploy != null && _canEdit;
    final canRecall = widget.onRecall != null && _canEdit;
    final canChangeStance = widget.onStanceChange != null && _canEdit;

    final body = <Widget>[
      if (_foreign)
        _foreignBanner(cs)
      else
        _deployControls(cs, canDeploy, canRecall),
      // **Hidden, not inert.** A stance on an empty screen is a claim about a
      // threat that is not there, so there is no control at all until drones
      // are. A control that accepts a tap the screen then refuses is the
      // Attack-button defect.
      if (canChangeStance && _held > 0) ...[
        const SizedBox(height: 10),
        _stanceRow(cs),
      ],
      // **The toll is information, not a control, so it is NOT gated on having a
      // stance handler.** A caller with no handlers -- an encounter card, another
      // faction's pilot reading what a screen charges -- still needs to know the
      // price, and that is precisely the reader for whom it matters. Hiding a
      // *fact* because you cannot change the setting is the same mistake as a
      // hidden stance on an empty screen, inverted.
      if (_held > 0 && widget.sector.droneTollCredits > 0) ...[
        const SizedBox(height: 6),
        _tollNote(cs),
      ],
    ];

    if (!widget.framed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: body,
        ),
      );
    }

    return PanelCard(
      title: 'Deploy Drones',
      icon: Icons.hexagon_outlined,
      children: body,
    );
  }

  Widget _foreignBanner(ColorScheme cs) {
    final owner = widget.sector.sectorDroneOwner!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              // **White, like the map marker and the contents row.** This was
              // `factionColor(owner)` and had the same Vinari-purple problem.
              child: Icon(Icons.shield_outlined, size: 16, color: Colors.white),
            ),
            const SizedBox(width: 6),
            // **Expanded, and the reason is defensive rather than demonstrated.**
            //
            // The original note here claimed this `Expanded` fixed a 43px
            // `Row` overflow at 430px. That was found by rendering, and the fix
            // worked -- but **re-injecting the fault does not reproduce it**:
            // `RenderFlex` only hands its non-flex children *unbounded* width
            // when the `Row` has a flex child at all, so deleting the `Expanded`
            // leaves the `Text` bounded and it simply wraps instead of
            // overflowing. Every test in the suite, including the 430px render
            // guard in `sector_actions_dialog_test.dart`, stays green either
            // way.
            //
            // So the honest reading: the original overflow had a *different*
            // cause that this change also removed, and the mechanism this
            // comment used to describe was never verified. The `Expanded` is
            // kept because a bounded child in a `Row` is the shape you want
            // regardless, but **do not trust this comment as the reason a fix
            // works** — the thing to check when a layout guard misbehaves is the
            // rendered width, not the `Row`'s flex children.
            Expanded(
              child: Text(
                '${compact(widget.sector.sectorDrones)} drones — '
                '${owner.displayName} drones',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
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

  /// The count, entered two ways.
  Widget _deployControls(ColorScheme cs, bool canDeploy, bool canRecall) {
    _controller ??= TextEditingController(text: '$_held');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'In sector: ${compact(_value)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 104,
              child: TextField(
                key: const Key('deploy-drone-count'),
                controller: _controller,
                enabled: canDeploy || canRecall,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13),
                inputFormatters: [
                  // **Digits only, at the input.** `int.tryParse` alone would
                  // accept "12abc" as null and silently do nothing, which is the
                  // "a control that accepts a tap then refuses it" shape.
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  border: const OutlineInputBorder(),
                  suffixText: 'drones',
                  suffixStyle:
                      TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
                focusNode: _focus,
                onSubmitted: (_) => _commitFromField(),
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                'Aboard: ${compact(widget.player.drones)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
            ),
            // **The control states its own bound.** A slider with no labelled
            // maximum is the "Max" defect: the pilot cannot tell whether the end
            // of the track is everything they have or an arbitrary cap.
            Text(
              'of ${compact(_max)} available',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 10),
            ),
          ],
        ),
        Slider(
          key: const Key('deploy-drone-slider'),
          value: _value.toDouble().clamp(0, _max.toDouble()),
          max: _max <= 0 ? 1 : _max.toDouble(),
          // **No `divisions`.** Dividing a 75,000-drone track into integer steps
          // makes the thumb unusable and buys nothing — the value is rounded once
          // on release, and the text box is the exact-input path.
          label: compact(_value),
          onChanged: (canDeploy || canRecall)
              ? (v) => setState(() {
                    _draft = v.round().clamp(0, _max);
                    _syncController(_draft!);
                  })
              : null,
          onChangeEnd: (v) => _commit(v.round()),
        ),
        // **A recall-all control, because a slider is for setting a number and
        // "take all of them back" is an action.** Without it, standing a screen
        // down means dragging to zero — the one value the pilot wants most often
        // and the one furthest from the thumb.
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const Key('deploy-drone-recall-all'),
            onPressed: canRecall && _value > 0 ? () => _commit(0) : null,
            icon: const Icon(Icons.undo_rounded, size: 14),
            label: const Text('Recall all', style: TextStyle(fontSize: 11)),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
          ),
        ),
      ],
    );
  }

  Widget _stanceRow(ColorScheme cs) {
    return SegmentedButton<DroneStance>(
      key: const Key('deploy-drone-stance'),
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 11)),
      ),
      segments: const [
        ButtonSegment(value: DroneStance.toll, label: Text('Toll')),
        ButtonSegment(value: DroneStance.defensive, label: Text('Defensive')),
        ButtonSegment(value: DroneStance.offensive, label: Text('Offensive')),
      ],
      selected: {widget.sector.droneStance},
      onSelectionChanged: (sel) => widget.onStanceChange!(sel.first),
    );
  }

  /// What a toll screen charges, and who decides.
  ///
  /// **The rate is shown, not just the total**, because the decision the pilot is
  /// making is "is the toll cheaper than a fight" and that comparison needs the
  /// per-drone figure to be checkable. The figure comes from
  /// [Sector.droneTollCredits], so the number here and the number a future
  /// transwarp prompt quotes cannot drift.
  Widget _tollNote(ColorScheme cs) {
    final toll = widget.sector.droneTollCredits;
    return Text(
      'Toll: ${compact(toll)} cr to pass  '
      '(${Sector.tollCreditsPerDrone} cr per drone). '
      'They choose: pay it, or fight and withdraw.',
      style: TextStyle(
        color: cs.onSurfaceVariant,
        fontSize: 11,
        fontStyle: FontStyle.italic,
      ),
    );
  }
}
