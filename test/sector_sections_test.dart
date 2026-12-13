import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Sector screen's section list.
///
/// **A source scan, for a structural fact.** "Which panels does this screen
/// mount" is not answerable by driving the screen: two of the six render nothing
/// under an empty galaxy, and one sits behind a layout breakpoint, so a
/// behavioural check passes happily on a screen that has lost half its sections.
/// Only the text knows.
///
/// This scan earns its place by naming a mistake that already happened: the drone
/// screen was first shipped as a standalone **"Drone Screen" panel** -- a seventh
/// section, and one mounted in the *mobile layout only*, so tablet and desktop
/// showed no way to raise a screen at all. A guard written before the mistake
/// catches it; a comment does not.
///
/// It has since been caught twice more: it was then folded *into* Sector Contents
/// as a slot, and then moved again -- behind a **Sector Actions** button, because
/// it took too much vertical space. Each move is a chance to mount it on one
/// breakpoint and call it done, so the "every layout" rule below is checked
/// against whatever the current mount is, not against the deployed drones
/// specifically.
///
/// **The stray check reads the filesystem, not a denylist.** The first attempt
/// enumerated every framework widget that is not a section -- `Text`, `Icon`,
/// `LayoutBuilder`, `SnackBar` and forty more, all of which belong in a tree and
/// none of which are sections. Such a list is a maintenance liability that fails
/// the first time Flutter adds a widget. Instead: every widget *this project*
/// defines under `lib/widgets/sector_view_widgets/` is either on the list or not
/// mounted, and that is derivable from the directory.
void main() {
  /// The six sections, and the widget each one is.
  ///
  /// **Named, not counted.** "There are six sections" passes if one is dropped and
  /// a seventh invented in the same change. The point is not the count but *which*.
  const expected = <String, String>{
    'Tactical Display': 'TacticalMap',
    'Warp Console': 'WarpConsole',
    'Sector Contents': 'SectorInteractionPanel',
    'Ship Inventory': 'ShipStatusSummary',
    'Action Log': 'ActionLogPanel',
    'Chat/Mail/Quest': 'CommunicationsPanel',
  };

  String screenSource() =>
      File('lib/screens/sector_view.dart').readAsLinesSync().join('\n');

  test('all six sections are mounted', () {
    final source = screenSource();
    for (final entry in expected.entries) {
      expect(
        RegExp('\\b${entry.value}\\(').hasMatch(source),
        isTrue,
        reason: 'the ${entry.key} section is missing from the Sector screen',
      );
    }
  });

  test('no seventh section exists', () {
    final source = screenSource();
    final sanctioned = expected.values.toSet();

    // Every public widget this project defines for the sector view.
    final defined = <String>{};
    for (final entity
        in Directory('lib/widgets/sector_view_widgets').listSync()) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final text = entity.readAsLinesSync().join('\n');
      for (final m in RegExp(r'^class\s+([A-Z][A-Za-z0-9_]*)', multiLine: true)
          .allMatches(text)) {
        defined.add(m.group(1)!);
      }
    }

    /// Project widgets that are mounted but are **not** sections.
    ///
    /// A short, named list -- unlike the framework denylist the first attempt
    /// used, this is five entries long and each carries a reason.
    ///
    /// `SectorActionsButton` is a **control**, not a panel: it is a button in the
    /// sector's own layout, in the position the Dock button has always occupied,
    /// and the thing it opens is a modal rather than a section of this screen. It
    /// is listed here because it is mounted, and a button that is not on the list
    /// would be indistinguishable from a seventh panel to this scan -- which is
    /// the distinction that actually matters.
    const subWidgets = <String, String>{
      "SectorActionsButton":
          "a control that opens the Sector Actions modal, not a section",
      "SectorActionsDialog":
          "the modal itself; built by SectorActionsButton, never mounted here",
      "SectorKnowledgeBar":
          "a one-line sector log (bookmark, tags, freshness, note), an "
              "annotation strip rather than a panel",
      'ActionLogProvider': 'a ChangeNotifier singleton, not a widget',
    };

    final strays = defined
        .where((w) => !sanctioned.contains(w))
        .where((w) => !subWidgets.containsKey(w))
        .where((w) => RegExp('\\b$w\\(').hasMatch(source))
        .toList()
      ..sort();

    expect(
      strays,
      isEmpty,
      reason: 'the Sector screen\'s sections are exactly the six named in this '
          'test. A deployed drones belongs behind the Sector Actions button, not '
          'beside the six as a seventh section. '
          'Unexpectedly mounted: ${strays.join(', ')}',
    );
  });

  test('the Sector Contents slot is gone, not merely unused', () {
    // The slot was the *right* answer once -- a deployed drones is sector content --
    // and it stopped being the right answer when it took more vertical space than
    // it earned. An unused slot is worse than no slot: it advertises a mounting
    // point that no longer has a reason to exist, and the next person adds a
    // seventh section straight into it.
    //
    // **Scoped to the field and the constructor parameter, not to the bare word.**
    // The first version asserted `contains('droneScreen')`, and it fired the
    // moment `droneScreen` became a legitimate `_EntryType` for the contents list
    // -- a substring scan cannot tell "this slot is gone" from "this identifier is
    // in use", and it reported a rename as a regression. A scan has to name the
    // *thing* that must not reappear, or it will eventually guard the wrong thing.
    final panel =
        File('lib/widgets/sector_view_widgets/sector_interaction_panel.dart')
            .readAsLinesSync()
            .join('\n');

    for (final remnant in [
      'final Widget? droneScreen',
      'this.droneScreen,',
      'widget.droneScreen!',
      'SectorScreenPanel',
    ]) {
      expect(panel.contains(remnant), isFalse,
          reason: 'SectorInteractionPanel must not still carry `$remnant`; '
              'the deployed drones panel is built by SectorActionsDialog. (The '
              '_EntryType named droneScreen is fine and expected -- that is the '
              'contents-list row, not a mount point.)');
    }
  });

  test(
      'the deployed drones is reachable in every layout, not just the narrow one',
      () {
    // The mobile-only bug, stated as a rule: a feature that exists on one
    // breakpoint and not the others is not a feature, it is a phone-only feature
    // that reads as a missing feature everywhere else.
    //
    // **Checked on the mount, not on the deployed drones by name**, because the
    // mount has now moved twice -- from a standalone panel, to a Sector Contents
    // slot, to a button over a modal -- and each move is an opportunity to wire it
    // into one layout and stop.
    final source = screenSource();
    final layouts =
        RegExp(r'Widget _build(\w+)Layout').allMatches(source).toList();
    expect(layouts.length, greaterThanOrEqualTo(3),
        reason: 'precondition: there are at least three layouts to check');

    final buttons = RegExp(r'_sectorActionsButton\(').allMatches(source).length;
    // One declaration plus one call per layout.
    expect(buttons, greaterThanOrEqualTo(layouts.length),
        reason: 'found $buttons references to _sectorActionsButton for '
            '${layouts.length} layouts; a control that only exists at phone '
            'width looks like a bug to anyone on a desktop');
  });

  test('the deployed drones is mounted only by the modal, never inline', () {
    // Names the mistake directly, so a reader who reintroduces it finds the
    // sentence rather than rediscovering the reason.
    final source = screenSource();
    expect(source.contains('SectorScreenPanel'), isFalse,
        reason: 'SectorView must not reference SectorScreenPanel at all -- the '
            'deployed drones is built by SectorActionsDialog. An inline mount is '
            'the layout this change was made to undo.');
    expect(source.contains("title: 'Drone Screen'"), isFalse,
        reason:
            'nothing on the Sector screen introduces its own "Drone Screen" '
            'section header');
  });
}
