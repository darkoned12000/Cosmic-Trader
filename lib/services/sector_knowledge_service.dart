import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/services/game_clock.dart';

/// The live, per-player view of what the pilot knows about the galaxy.
///
/// One [ChangeNotifier] over [PlayerExplorationStorage] so every surface that
/// shows knowledge (Galaxy Map, Sector View, Port Report, Navigation Computer)
/// reads the same records and repaints from the same notification. Before this,
/// visited sectors were persisted but bookmarks and notes lived in a
/// session-only store that nothing ever saved.
///
/// Writes are in-memory first and persisted on a short debounce: typing a note
/// is one write per keystroke otherwise, and the file holds the whole player's
/// map. The debounce is deliberately the only timer here, and [persistNow]
/// exists so tests (and a clean exit) never leave one pending.
class SectorKnowledgeService extends ChangeNotifier {
  SectorKnowledgeService._();
  static final SectorKnowledgeService instance = SectorKnowledgeService._();

  static const Duration saveDebounce = Duration(milliseconds: 400);

  String _playerId = '';
  bool _ready = false;
  int _attachToken = 0;
  Future<void>? _loading;
  Timer? _saveTimer;

  /// Last sector recorded as visited in this tick, so several screens calling
  /// [recordVisit] for the same arrival count it once.
  int? _lastVisitSectorId;
  int _lastVisitTick = -1;
  bool _lastVisitHadIntel = false;

  String get playerId => _playerId;
  bool get isAttached => _ready;

  /// Scopes the store to [playerId] and loads their knowledge from disk.
  ///
  /// Safe to call from several screens; only the first call for a player does
  /// the work, and a later attach supersedes an earlier in-flight one (the
  /// token check), so logging out and in as someone else cannot adopt the
  /// previous pilot's map.
  Future<void> attach(String playerId) {
    if (playerId == _playerId && _ready) return Future.value();
    // Four screens can notice the same pilot at once. Coalescing means one
    // file read, not four parses racing to publish the same map.
    if (playerId == _playerId && _loading != null) return _loading!;
    final token = ++_attachToken;
    _playerId = playerId;
    _ready = false;
    PlayerExplorationStorage.instance.setActivePlayer(playerId);
    final future = _load(token);
    _loading = future;
    return future;
  }

  Future<void> _load(int token) async {
    await PlayerExplorationStorage.instance.load();
    if (token != _attachToken) return;
    _ready = true;
    _loading = null;
    notifyListeners();
  }

  /// The record for [sectorId], or null when nothing is known.
  SectorKnowledge? operator [](int sectorId) =>
      PlayerExplorationStorage.instance.knowledgeFor(sectorId);

  /// Every record the active player has, keyed by sector id.
  Map<int, SectorKnowledge> get all =>
      PlayerExplorationStorage.instance.allKnowledge;

  Iterable<SectorKnowledge> get entries => all.values;

  /// The record for [sectorId], creating an empty one if needed.
  SectorKnowledge entry(int sectorId) =>
      PlayerExplorationStorage.instance.ensureKnowledge(sectorId);

  bool isBookmarked(int sectorId) => this[sectorId]?.bookmarked ?? false;

  bool hasTag(int sectorId, SectorTag tag) =>
      this[sectorId]?.tags.contains(tag) ?? false;

  bool isMissionTarget(int sectorId) => hasTag(sectorId, SectorTag.mission);

  /// Every sector the player has marked as a mission target.
  Set<int> get missionTargets => {
        for (final k in entries)
          if (k.tags.contains(SectorTag.mission)) k.sectorId,
      };

  /// Every bookmarked sector.
  Set<int> get bookmarkedSectors => {
        for (final k in entries)
          if (k.bookmarked) k.sectorId,
      };

  /// Every sector the player has physically entered.
  Set<int> get visitedSectors => {
        for (final k in entries)
          if (k.visited) k.sectorId,
      };

  void toggleBookmark(int sectorId) {
    _update(sectorId, (k) => k.bookmarked = !k.bookmarked);
  }

  void toggleTag(int sectorId, SectorTag tag) {
    _update(sectorId, (k) {
      if (!k.tags.remove(tag)) k.tags.add(tag);
    });
  }

  void setNotes(int sectorId, String notes) {
    _update(sectorId, (k) => k.notes = notes);
  }

  /// Records entering [sectorId], refreshing the intel snapshot when the live
  /// sector is supplied.
  ///
  /// Idempotent within one tick: the shell, the galaxy map and the sector view
  /// can all notice the same arrival, and three visit counts for one warp would
  /// be a lie the player reads on the Navigation Computer.
  void recordVisit(
    int sectorId, {
    Sector? sector,
    int fedSpaceEnd = 0,
  }) {
    final tick = GameClock.tick;
    final sameArrival =
        _lastVisitSectorId == sectorId && _lastVisitTick == tick;
    // A second call in the same tick is only worth doing if the first had no
    // live sector to snapshot. It must then refresh the intel *without*
    // counting the arrival again.
    if (sameArrival && (sector == null || _lastVisitHadIntel)) return;
    _lastVisitSectorId = sectorId;
    _lastVisitTick = tick;
    _lastVisitHadIntel = sector != null;

    PlayerExplorationStorage.instance.updateKnowledge(sectorId, (k) {
      if (!sameArrival) k.visit(tick: tick);
      if (sector != null) {
        k.captureIntel(sector, tick: tick, fedSpaceEnd: fedSpaceEnd);
      }
    });
    // Standing here shows you which sectors are adjacent, so they are
    // *discovered* without being visited: you know they exist and where they
    // connect, and nothing else about them. This is what makes "discovered"
    // a state distinct from "visited" rather than a synonym.
    if (sector != null) {
      for (final neighbour in sector.warpRoutes) {
        PlayerExplorationStorage.instance
            .updateKnowledge(neighbour, (k) => k.discover());
      }
    }
    _changed();
  }

  /// A deliberate intel scan of the sector the player is standing in.
  ///
  /// It costs nothing because the sector screen already shows all of it; the
  /// scan is the act of committing the current reading to the pilot's records
  /// (prices drift while you trade, so an arrival snapshot ages within one
  /// visit). A future deep scan that reveals something *new* would be a
  /// different verb with its own cost.
  void recordScan(Sector sector, {int fedSpaceEnd = 0}) {
    PlayerExplorationStorage.instance.updateKnowledge(sector.id, (k) {
      k.scan(sector, tick: GameClock.tick, fedSpaceEnd: fedSpaceEnd);
    });
    _changed();
  }

  /// Notes the player has left on any sector, for search.
  List<SectorKnowledge> withNotes() =>
      entries.where((k) => k.notes.trim().isNotEmpty).toList();

  void _update(int sectorId, void Function(SectorKnowledge) change) {
    PlayerExplorationStorage.instance.updateKnowledge(sectorId, change);
    _changed();
  }

  void _changed() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDebounce, () {
      _saveTimer = null;
      PlayerExplorationStorage.instance.persist();
    });
  }

  /// Forgets the per-tick arrival dedupe.
  ///
  /// Called when the universe is replaced: sector 1 in a new galaxy is not the
  /// sector 1 already recorded, and the storage it was recorded in has just
  /// been cleared. Without this, a regeneration in the same tick as an arrival
  /// would write nothing at all.
  void forgetArrival() {
    _lastVisitSectorId = null;
    _lastVisitTick = -1;
    _lastVisitHadIntel = false;
  }

  /// Writes pending changes now. Called on clean exit and by tests, which must
  /// not end with a debounce timer still pending.
  Future<void> persistNow() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await PlayerExplorationStorage.instance.persist();
  }

  /// Test seam: forget the attached player and pending write. Storage is reset
  /// separately by [PlayerExplorationStorage.resetForTest].
  @visibleForTesting
  void resetForTest() {
    _attachToken++;
    _saveTimer?.cancel();
    _saveTimer = null;
    _loading = null;
    _playerId = '';
    _ready = false;
    forgetArrival();
  }
}
