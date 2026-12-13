// lib/data/storage/player_exploration_storage.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'file_safe.dart';

/// Persists what each player knows about each sector across sessions.
///
/// Per-player isolation (storage review H2): the old single global map let two
/// accounts share and overwrite each other's visited sets despite the name,
/// docs, and AGENTS.md all claiming per-player. Schema v2 nested maps by
/// player id; **schema v3** nests a full [SectorKnowledge] record per sector,
/// so visited stamps, bookmarks, tags, notes and intel snapshots are one
/// durable record rather than several drifting ones.
///
/// ## Schema history and migration
///
/// | shape | read as |
/// |---|---|
/// | `{"visited": [1, 2]}` | visited, no timestamp |
/// | `{"lastVisited": {"7": ms}}` | visited, timestamped |
/// | `{"players": {"id": {"lastVisited": {...}}}}` | per-player, timestamped |
/// | `{"version": 3, "players": {"id": {"knowledge": {...}}}}` | full records |
///
/// A legacy flat payload is adopted by the first player to log in (the
/// single-account reality makes that always correct), and the v2 per-player
/// maps migrate in place on load. Every migration keeps the timestamp it had;
/// none invents a game-tick stamp for a save written before the clock, so
/// pre-migration intel reads as [IntelFreshness.unknown] rather than "stale".
class PlayerExplorationStorage {
  PlayerExplorationStorage._();
  static final PlayerExplorationStorage instance = PlayerExplorationStorage._();

  /// Current on-disk schema. Only the shape is consulted when loading, so a
  /// missing or future version still reads by structure.
  static const int schemaVersion = 3;

  static const String _fileName = 'player_exploration.json';

  // playerId -> sectorId -> knowledge.
  Map<String, Map<int, SectorKnowledge>> _byPlayer = {};

  /// Flat legacy payload awaiting adoption by the first player to log in
  /// after migration. A null time means "visited, exact time unknown".
  Map<int, DateTime?>? _legacyFlat;
  bool _loaded = false;

  /// Currently scoped player. Empty means "unscoped" (tests, early startup):
  /// reads/writes hit a throwaway bucket, never the file's player maps and
  /// never each other's.
  String _activePlayerId = '';

  /// Test seam for widget tests, where real file I/O inside the fake-async
  /// zone never completes. Plain `test()`s leave it false and point
  /// path_provider at a temp directory, so the real serialisation runs; only
  /// `testWidgets` needs to opt out.
  @visibleForTesting
  static bool skipDiskIOForTest = false;

  /// Scope all subsequent reads/writes to [playerId], adopting any legacy
  /// flat payload on first call.
  void setActivePlayer(String playerId) {
    _activePlayerId = playerId;
    final legacy = _legacyFlat;
    if (legacy != null && !_byPlayer.containsKey(playerId)) {
      _byPlayer[playerId] = {
        for (final e in legacy.entries)
          e.key: SectorKnowledge(
            sectorId: e.key,
            discovered: true,
            visited: true,
            visitCount: 1,
            lastVisited: e.value,
          ),
      };
      _legacyFlat = null;
      _persist();
    }
  }

  String get activePlayerId => _activePlayerId;

  Map<int, SectorKnowledge> get _active =>
      _byPlayer.putIfAbsent(_activePlayerId, () => {});

  /// Returns an unmodifiable view of the active player's visited sector ids.
  /// Call [load] first.
  Set<int> get visited => Set.unmodifiable(
        _active.values.where((k) => k.visited).map((k) => k.sectorId),
      );

  /// The last time [sectorId] was visited, or null if never visited.
  DateTime? lastVisitedAt(int sectorId) => _active[sectorId]?.lastVisited;

  /// The active player's record for [sectorId], or null if they know nothing.
  SectorKnowledge? knowledgeFor(int sectorId) => _active[sectorId];

  /// All of the active player's records, keyed by sector id.
  ///
  /// The records themselves stay mutable (the storage is the live owner); the
  /// map is a copy so iterating while writing cannot throw.
  Map<int, SectorKnowledge> get allKnowledge => Map.of(_active);

  /// The record for [sectorId], creating an empty one if absent.
  SectorKnowledge ensureKnowledge(int sectorId) =>
      _active.putIfAbsent(sectorId, () => SectorKnowledge.unknown(sectorId));

  /// Mutates one record. Returns the record so a caller can use the result.
  SectorKnowledge updateKnowledge(
      int sectorId, void Function(SectorKnowledge) change) {
    final k = ensureKnowledge(sectorId);
    change(k);
    return k;
  }

  /// Writes the active player's knowledge to disk now.
  Future<void> persist() => _persist();

  Future<void> load() async {
    if (_loaded) return;
    if (skipDiskIOForTest) {
      _loaded = true;
      return;
    }
    try {
      // NOTE: must match the directory used in _persist(), or saves from a
      // previous session will never be found on the next launch.
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/$_fileName');
      if (await file.exists()) {
        final content = await file.readAsString();
        final data = json.decode(content) as Map<String, dynamic>;
        if (data['players'] is Map) {
          _readPlayers((data['players'] as Map).cast<String, dynamic>());
        } else if (data['lastVisited'] is Map) {
          // Legacy flat format: adopt on first setActivePlayer.
          _legacyFlat = _readLegacyTimes(data['lastVisited'] as Map);
        } else if (data['visited'] is List) {
          // Older legacy: {"visited": [1, 2, 3]}. Exact times are unknown.
          _legacyFlat = {
            for (final id in (data['visited'] as List).whereType<num>())
              id.toInt(): null,
          };
        }
      }
      _loaded = true;
    } catch (e) {
      // Never lock in failure (storage review H3): the old code set
      // _loaded = true in the failure path, so the store never retried
      // and the next markVisited clobbered the good file with emptiness.
      debugPrint('Exploration load failed, will retry: $e');
    }
  }

  /// Reads a `players` object, supporting both the v3 `knowledge` records and
  /// the v2 `lastVisited` maps per player.
  void _readPlayers(Map<String, dynamic> players) {
    _byPlayer = {};
    for (final entry in players.entries) {
      final inner = (entry.value as Map?)?.cast<String, dynamic>() ?? {};
      final rawKnowledge = inner['knowledge'];
      if (rawKnowledge is Map) {
        final records = <int, SectorKnowledge>{};
        for (final e in rawKnowledge.entries) {
          final id = int.tryParse(e.key.toString());
          if (id == null || e.value is! Map) continue;
          try {
            records[id] = SectorKnowledge.fromJson(
              Map<String, dynamic>.from(e.value as Map),
              fallbackId: id,
            );
          } catch (error) {
            // One corrupt record must not cost the player the rest of their
            // map. Skipping it loses that sector's knowledge, which is the
            // bounded failure; throwing would lose everything.
            debugPrint('Skipping corrupt sector knowledge $id: $error');
          }
        }
        _byPlayer[entry.key] = records;
      } else if (inner['lastVisited'] is Map) {
        final times = _readLegacyTimes(inner['lastVisited'] as Map);
        _byPlayer[entry.key] = {
          for (final e in times.entries) e.key: _fromLegacy(e.key, e.value),
        };
      }
    }
  }

  static Map<int, DateTime?> _readLegacyTimes(Map raw) {
    final out = <int, DateTime?>{};
    for (final e in raw.entries) {
      final id = int.tryParse(e.key.toString());
      if (id == null) continue;
      final ms = e.value;
      out[id] = ms is num
          ? DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true)
          : null;
    }
    return out;
  }

  static SectorKnowledge _fromLegacy(int id, DateTime? at) => SectorKnowledge(
        sectorId: id,
        discovered: true,
        visited: true,
        visitCount: 1,
        lastVisited: at,
      );

  /// Mark a sector visited (or revisited), stamping it with the current time.
  /// Ensures a load first so a racing call can't persist a partial map over
  /// the good file (storage review H3).
  Future<void> markVisited(int sectorId) async {
    await load();
    final now = DateTime.now().toUtc();
    ensureKnowledge(sectorId)
      ..discover(now)
      ..visited = true
      ..visitCount += 1
      ..lastVisited = now;
    await _persist();
  }

  /// Mark multiple sectors visited/revisited in one write, all stamped with
  /// the same timestamp.
  Future<void> markVisitedBatch(Set<int> sectorIds) async {
    if (sectorIds.isEmpty) return;
    await load();
    final now = DateTime.now().toUtc();
    for (final id in sectorIds) {
      ensureKnowledge(id)
        ..discover(now)
        ..visited = true
        ..visitCount += 1
        ..lastVisited = now;
    }
    await _persist();
  }

  /// Clear exploration data for one player (or everything when [playerId] is
  /// null, e.g. universe regen).
  Future<void> reset({String? playerId}) async {
    final target = playerId ?? _activePlayerId;
    if (playerId == null && target.isEmpty) {
      _byPlayer.clear();
      _legacyFlat = null;
    } else {
      _byPlayer.remove(target);
    }
    await _persist();
  }

  /// Test seam: clear all in-memory state (file untouched).
  @visibleForTesting
  static void resetForTest() {
    instance._byPlayer.clear();
    instance._legacyFlat = null;
    instance._loaded = false;
    instance._activePlayerId = '';
  }

  // The 'player_exploration.json' file should be located in the following directories:
  // Windows: C:\Users\<You>\AppData\Roaming\com.cosmictrader.app\
  // Mac: ~/Library/Application Support/com.cosmictrader.app/
  // Linux: ~/.local/share/com.cosmictrader.app/
  Future<void> _persist() async {
    if (skipDiskIOForTest) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/$_fileName');
      await FileSafe.writeString(
        file,
        json.encode({
          'version': schemaVersion,
          'players': {
            for (final p in _byPlayer.entries)
              if (p.value.isNotEmpty)
                p.key: {
                  'knowledge': {
                    for (final k in p.value.values)
                      k.sectorId.toString(): k.toJson(),
                  },
                },
          },
        }),
      );
    } catch (e) {
      debugPrint('Exploration save failed: $e');
    }
  }
}
