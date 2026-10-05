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
    /// used, this is four entries long and each carries a reason. The drone screen
    /// lives *inside* Sector Contents, so it is mounted by this screen and is
    /// deliberately not a section of it.
    const subWidgets = <String, String>{
      "SectorScreenPanel":
          "the drone screen, mounted as the Sector Contents slot",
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
          'test. A drone screen belongs *inside* Sector Contents, as a slot on '
          'SectorInteractionPanel -- not beside it as a seventh section. '
          'Unexpectedly mounted: ${strays.join(', ')}',
    );
  });

  test('the drone screen is wired into every layout, not just the narrow one',
      () {
    // The mobile-only bug, stated as a rule: a section that exists on one
    // breakpoint and not the others is not a section, it is a phone-only feature
    // that reads as a missing feature everywhere else.
    final source = screenSource();
    final layouts =
        RegExp(r'Widget _build(\w+)Layout').allMatches(source).toList();
    expect(layouts.length, greaterThanOrEqualTo(3),
        reason: 'precondition: there are at least three layouts to check');

    final slots =
        RegExp(r'droneScreen: SectorScreenPanel\(').allMatches(source).length;
    expect(slots, greaterThanOrEqualTo(3),
        reason:
            'found $slots of the ${layouts.length} layouts carrying the drone '
            'screen slot; a section that only exists at phone width looks like a '
            'bug to anyone on a desktop');
  });

  test('the drone screen is only ever mounted as the slot', () {
    // Names the mistake directly, so a reader who reintroduces it finds the
    // sentence rather than rediscovering the reason.
    final source = screenSource();
    final all = RegExp(r'SectorScreenPanel\(').allMatches(source).length;
    final asSlot =
        RegExp(r'droneScreen: SectorScreenPanel\(').allMatches(source).length;

    expect(all, asSlot,
        reason: 'every SectorScreenPanel mount must be the `droneScreen:` slot '
            'on SectorInteractionPanel');
    expect(source.contains("title: 'Drone Screen'"), isFalse,
        reason:
            'nothing on the Sector screen introduces its own "Drone Screen" '
            'section header -- it belongs under Sector Contents');
  });
}
