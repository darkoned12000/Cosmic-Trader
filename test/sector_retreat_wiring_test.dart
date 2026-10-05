import 'dart:io';

import 'package:cosmic_trader/data/models/player.dart';
import 'package:flutter_test/flutter_test.dart';

/// Retreat's wiring.
///
/// **A source scan, for a structural fact.** "Does anything move the player
/// without recording where they came from" is not answerable by calling code --
/// it is a question about which call sites exist, and the only thing that can see
/// every one of them is the text. That is the documented exception to "a source
/// scan is answered by prose": it is used here for the shape of the call graph and
/// for nothing about behaviour.
///
/// It already earned itself. I converted the three warp sites I knew about by
/// hand, wrote this scan, and it immediately found a fourth -- `combat_screen.dart`
/// moving the player when it flees a fight -- which is the case where Retreat
/// matters most. Every one of those four would have left `previousSectorId` null
/// and the button would have silently done the wrong thing rather than failing.
void main() {
  group('every player warp records an origin', () {
    test('no call site sets currentSectorId directly on a player', () {
      final offenders = <String>[];

      // **Whitespace including newlines between the receiver and the dot.** The
      // first version scanned line by line and passed with the fault injected,
      // because `dart format` wraps a call as
      //
      //     return player
      //         .copyWith(currentSectorId: targetSectorId);
      //
      // putting the receiver on the *previous* line. A guard that cannot see the
      // common formatting is a guard that reports the code is clean, which is the
      // most expensive kind of wrong.
      // The receiver may be a **chained call** -- `player.spendEnergy(cost)
      // .copyWith(currentSectorId: ...)` is a real warp site, and a pattern that
      // only accepts a bare identifier skips it silently. That was the third
      // version of this guard to pass against an injected fault, which is the
      // argument for never trusting a scan until it has been watched failing.
      final pattern = RegExp(
        r'([A-Za-z_][A-Za-z0-9_.]*|\))\s*\.copyWith\(\s*currentSectorId',
        multiLine: true,
      );

      for (final entry in Directory('lib').listSync(recursive: true)) {
        if (entry is! File || !entry.path.endsWith('.dart')) continue;

        // Comments are stripped first, because the rule is named in prose in more
        // than one place and a doc comment is not a call site.
        final source = entry
            .readAsLinesSync()
            .map((l) => l.trimLeft().startsWith('//')
                ? ''
                : l.replaceFirst(RegExp(r'//.*$'), ''))
            .join('\n');

        for (final m in pattern.allMatches(source)) {
          final captured = m.group(1)!;

          // When the receiver is `)` the call is chained -- `player.spendEnergy(cost)
          // .copyWith(...)`. The root of the chain is what says whose it is, so
          // walk back to the start of the statement and read the first identifier
          // there. Guessing "probably an NPC" on the case it cannot read is how a
          // scan ends up reporting the code is clean.
          var receiver = captured.split('.').last;
          if (captured == ')') {
            // Back to the last *statement* boundary only. Splitting on `(` too
            // lands inside the call and reads the root as its last argument --
            // `npc.something(cost)` came back as `cost`, which is neither an NPC
            // nor a player and so flagged two correct lines.
            final head = source.substring(0, m.start);
            final statement = head.split(RegExp(r'[;{}]')).last;
            // Skip keywords: `return npc.spendEnergy(cost).copyWith(...)` reads as
            // `return` otherwise, which is neither an NPC nor a player and so
            // flags a correct line.
            const keywords = {
              'return',
              'await',
              'final',
              'var',
              'const',
              'let',
              'yield',
              'if',
              'else',
              'for',
              'while',
              'switch',
              'case',
            };
            receiver = 'unreadable';
            for (final m
                in RegExp(r'[A-Za-z_][A-Za-z0-9_]*').allMatches(statement)) {
              if (!keywords.contains(m.group(0))) {
                receiver = m.group(0)!;
                break;
              }
            }
          }

          // An NPC moving is a different type and a different question --
          // `NpcShip` has no origin to retreat to. The allowance is by *receiver
          // name*, so a renamed NPC variable stops being excused silently and the
          // scan asks again rather than passing on a name it no longer knows.
          const npcReceivers = {'_npc', 'effectiveOwner', 'npc', 'updated'};
          if (npcReceivers.contains(receiver)) continue;

          // **A call that says what happens to the origin is not an offender.**
          // Two legitimate sites bypass `warpTo` deliberately: a universe regen
          // clears the origin, and a tow sets it explicitly. Reading only the
          // receiver would flag both and train the next reader to ignore this
          // scan -- a guard that cries wolf on correct code stops being read.
          final body = _callBody(source, m.end - 1);
          final handlesOrigin = body.contains('previousSectorId') ||
              body.contains('clearPreviousSector');
          if (handlesOrigin) continue;

          final line = source.substring(0, m.start).split('\n').length;
          offenders.add(
              '${entry.path}:$line  $receiver.copyWith(currentSectorId: ...) '
              'and nothing says what happens to previousSectorId');
        }
      }

      expect(offenders, isEmpty,
          reason: 'move the player with `player.warpTo(id)`, which records '
              'previousSectorId. Setting the field by hand leaves Retreat with '
              'nothing to return to.\n${offenders.join('\n')}');
    });

    test('warpTo is the only writer, and it is reachable', () {
      // Behavioural half, because a scan proves the shape and not the rule.
      final p = Player(
        name: 'Tester',
        currentSectorId: 4,
        hull: 1,
        maxHull: 1,
        shields: 0,
        maxShields: 0,
        cargoUsed: 0,
        maxCargo: 1,
        cargoSize: 1,
        credits: 0,
        researchPoints: 0,
      );
      expect(p.previousSectorId, isNull);

      final moved = p.warpTo(9);
      expect(moved.currentSectorId, 9);
      expect(moved.previousSectorId, 4,
          reason: 'Retreat has to know where "back" is');

      final again = moved.warpTo(11);
      expect(again.previousSectorId, 9);
    });

    test('warping to where you already are is not a move', () {
      // Otherwise Retreat sends you to the sector you are standing in, which is
      // not a retreat and looks like the button is broken.
      final p = Player(
        name: 'Tester',
        currentSectorId: 4,
        previousSectorId: 2,
        hull: 1,
        maxHull: 1,
        shields: 0,
        maxShields: 0,
        cargoUsed: 0,
        maxCargo: 1,
        cargoSize: 1,
        credits: 0,
        researchPoints: 0,
      );
      expect(p.warpTo(4).previousSectorId, 2,
          reason: 'the origin must survive a no-op warp');
    });

    test('the origin survives a JSON round trip', () {
      // A carried counter that is not persisted is a counter the next load throws
      // away, and `previousSectorId` decides where a pilot is sent when they give
      // up a fight. Decoding the map rather than calling `copyWith` is the point:
      // this asserts durability, not assignment.
      final p = Player(
        name: 'Tester',
        currentSectorId: 9,
        previousSectorId: 4,
        hull: 1,
        maxHull: 1,
        shields: 0,
        maxShields: 0,
        cargoUsed: 0,
        maxCargo: 1,
        cargoSize: 1,
        credits: 0,
        researchPoints: 0,
      ).toJson();

      expect(p.containsKey('previousSectorId'), isTrue,
          reason: 'a field nobody persists is a field a reload loses');

      final back = Player.fromJson(p);
      expect(back.previousSectorId, 4);
      expect(back.currentSectorId, 9);
    });

    test('a save from before Retreat existed reads as no origin, not as zero',
        () {
      // `0` is a real sector id. Defaulting to it would send a pilot retreating
      // to sector 0 — a valid-looking destination that is not where they came
      // from. The absence has to be null.
      final back = Player.fromJson({
        'name': 'Tester',
        'currentSectorId': 9,
        'hull': 1,
        'maxHull': 1,
        'shields': 0,
        'maxShields': 0,
        'cargoUsed': 0,
        'maxCargo': 1,
        'cargoSize': 1,
        'credits': 0,
        'researchPoints': 0,
      });
      expect(back.previousSectorId, isNull);
    });
  });
}

/// The text of the call whose opening paren is at [open].
///
/// Depth-counted rather than regex-matched to the first `)`, because a call may
/// contain nested calls or a closure -- and `game_shell`'s regen passes
/// `settings.initEnergy`, which is exactly the case a naive match truncates.
String _callBody(String source, int open) {
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    final c = source[i];
    if (c == '(') depth++;
    if (c == ')') {
      depth--;
      if (depth == 0) return source.substring(open, i + 1);
    }
  }
  return source.substring(open);
}
