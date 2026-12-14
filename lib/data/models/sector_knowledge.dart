import 'dart:convert';

import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';

/// Player-applied labels for a sector.
///
/// Lives in the data layer, with no colour or icon: those are presentation and
/// belong to the widget that renders them (`NoteTag`-style metadata was moved
/// out of the model for exactly that reason). The persisted value is the enum
/// [name], so a label can be renamed in the UI without touching saved games.
enum SectorTag {
  trade('Trade'),
  danger('Danger'),
  fuel('Fuel'),
  home('Home'),
  mission('Mission'),
  todo('To do');

  const SectorTag(this.label);
  final String label;

  /// A mission marker is a tag, not a quest system.
  ///
  /// There is no quest model in the game yet, so this is the integration point
  /// a future one plugs into: the map already draws it, the filters already
  /// find it, and a real mission would only have to write the tag.
  bool get isMission => this == SectorTag.mission;

  static SectorTag? byName(String? name) {
    for (final t in values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// How much to trust the stored intel for a sector.
///
/// Derived from the age of the snapshot in **game ticks**, never wall-clock.
/// The game only changes while it is running, so a week away changes nothing
/// and must not make the intel look older than it is. The thresholds are
/// fractions of one game day (2,880 ticks), which is also the port refill
/// period: two hours is a quarter of a refresh, twelve is half of one.
enum IntelFreshness {
  /// Never recorded, or migrated from a save that had no tick stamp.
  unknown,

  /// Seen within the last 2 game hours.
  fresh,

  /// Seen within the last 12 game hours.
  recent,

  /// Older than half a day of play.
  stale;

  String get label => switch (this) {
        IntelFreshness.unknown => 'Unknown',
        IntelFreshness.fresh => 'Fresh',
        IntelFreshness.recent => 'Recent',
        IntelFreshness.stale => 'Stale',
      };
}

/// A point-in-time snapshot of what a sector held when the player last saw it.
///
/// Deliberately a *copy*, not a reference: the live [Sector] keeps changing
/// while the player is elsewhere, and intel that silently updated itself would
/// never be stale and would make the freshness indicator meaningless.
class SectorIntel {
  /// Game tick the snapshot was taken on.
  final int capturedTick;

  final bool hasPort;
  final String? portName;
  final String? portClass;
  final String? portOwner;
  final String? portOwnerFaction;
  final int portDefenseLevel;
  final bool hardwareEmporium;
  final bool ownedPort;

  /// What the port paid when last seen, per commodity (the player's sell side).
  final Map<String, int> buyPrices;

  /// What the port charged when last seen, per commodity (the player's buy side).
  final Map<String, int> sellPrices;

  /// Units on the shelf when last seen, per commodity. Absent means the
  /// snapshot predates quantities, which the finder reads as unbounded rather
  /// than as zero.
  final Map<String, int> supply;

  /// The port's remaining appetite when last seen, per commodity.
  final Map<String, int> demand;

  final int npcCount;
  final int pirateCount;
  final bool navHaz;
  final String? anomaly;
  final int planetCount;
  final bool fedSpace;
  final int drones;
  final String? droneOwner;
  final String? droneStance;

  const SectorIntel({
    required this.capturedTick,
    this.hasPort = false,
    this.portName,
    this.portClass,
    this.portOwner,
    this.portOwnerFaction,
    this.portDefenseLevel = 0,
    this.hardwareEmporium = false,
    this.ownedPort = false,
    this.buyPrices = const {},
    this.sellPrices = const {},
    this.supply = const {},
    this.demand = const {},
    this.npcCount = 0,
    this.pirateCount = 0,
    this.navHaz = false,
    this.anomaly,
    this.planetCount = 0,
    this.fedSpace = false,
    this.drones = 0,
    this.droneOwner,
    this.droneStance,
  });

  /// Snapshots [sector] as the player would see it standing there.
  factory SectorIntel.fromSector(
    Sector sector, {
    required int tick,
    required int fedSpaceEnd,
  }) {
    final port = sector.port;
    final buyPrices = <String, int>{};
    final sellPrices = <String, int>{};
    final supply = <String, int>{};
    final demand = <String, int>{};
    if (port != null) {
      for (final c in port.buyPrices.keys) {
        buyPrices[c] = port.getEffectiveBuyPriceFor(c).round();
        demand[c] = port.getDemand(c);
      }
      for (final c in port.sellPrices.keys) {
        sellPrices[c] = port.getEffectiveSellPriceFor(c).round();
        supply[c] = port.getSupply(c);
      }
    }
    return SectorIntel(
      capturedTick: tick,
      hasPort: sector.hasPort,
      portName: port?.name,
      portClass: port?.portClass.name,
      portOwner: port?.owner,
      portOwnerFaction: port?.ownerFaction?.name,
      portDefenseLevel: port?.defenseLevel ?? 0,
      hardwareEmporium: port?.isHardwareEmporium ?? false,
      ownedPort: port?.isOwned ?? false,
      buyPrices: buyPrices,
      sellPrices: sellPrices,
      supply: supply,
      demand: demand,
      npcCount: sector.traderCount +
          sector.duranCount +
          sector.vinariCount +
          sector.pirateCount,
      pirateCount: sector.pirateCount,
      navHaz: sector.navHaz,
      anomaly: sector.anomaly,
      planetCount: sector.livingPlanets.length,
      fedSpace: fedSpaceEnd > 0 && sector.id <= fedSpaceEnd,
      drones: sector.sectorDrones,
      droneOwner: sector.sectorDroneOwner?.name,
      droneStance: sector.hasDroneScreen ? sector.droneStance.name : null,
    );
  }

  /// The port class as an enum, or null for an unknown/removed class name.
  PortClass? get portClassValue {
    final name = portClass;
    if (name == null) return null;
    for (final c in PortClass.values) {
      if (c.name == name) return c;
    }
    return null;
  }

  bool get hasHazard => navHaz || anomaly != null;

  Map<String, dynamic> toJson() => {
        'tick': capturedTick,
        if (hasPort) 'hasPort': true,
        if (portName != null) 'portName': portName,
        if (portClass != null) 'portClass': portClass,
        if (portOwner != null) 'portOwner': portOwner,
        if (portOwnerFaction != null) 'portFaction': portOwnerFaction,
        if (portDefenseLevel != 0) 'portDefense': portDefenseLevel,
        if (hardwareEmporium) 'emporium': true,
        if (ownedPort) 'ownedPort': true,
        if (buyPrices.isNotEmpty) 'buy': buyPrices,
        if (sellPrices.isNotEmpty) 'sell': sellPrices,
        if (supply.isNotEmpty) 'supply': supply,
        if (demand.isNotEmpty) 'demand': demand,
        if (npcCount != 0) 'npcs': npcCount,
        if (pirateCount != 0) 'pirates': pirateCount,
        if (navHaz) 'navHaz': true,
        if (anomaly != null) 'anomaly': anomaly,
        if (planetCount != 0) 'planets': planetCount,
        if (fedSpace) 'fed': true,
        if (drones != 0) 'drones': drones,
        if (droneOwner != null) 'droneOwner': droneOwner,
        if (droneStance != null) 'droneStance': droneStance,
      };

  factory SectorIntel.fromJson(Map<String, dynamic> json) {
    Map<String, int> ints(String key) {
      final raw = json[key];
      if (raw is! Map) return const {};
      return raw.map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
    }

    return SectorIntel(
      capturedTick: (json['tick'] as num?)?.toInt() ?? 0,
      hasPort: json['hasPort'] as bool? ?? false,
      portName: json['portName'] as String?,
      portClass: json['portClass'] as String?,
      portOwner: json['portOwner'] as String?,
      portOwnerFaction: json['portFaction'] as String?,
      portDefenseLevel: (json['portDefense'] as num?)?.toInt() ?? 0,
      hardwareEmporium: json['emporium'] as bool? ?? false,
      ownedPort: json['ownedPort'] as bool? ?? false,
      buyPrices: ints('buy'),
      sellPrices: ints('sell'),
      supply: ints('supply'),
      demand: ints('demand'),
      npcCount: (json['npcs'] as num?)?.toInt() ?? 0,
      pirateCount: (json['pirates'] as num?)?.toInt() ?? 0,
      navHaz: json['navHaz'] as bool? ?? false,
      anomaly: json['anomaly'] as String?,
      planetCount: (json['planets'] as num?)?.toInt() ?? 0,
      fedSpace: json['fed'] as bool? ?? false,
      drones: (json['drones'] as num?)?.toInt() ?? 0,
      droneOwner: json['droneOwner'] as String?,
      droneStance: json['droneStance'] as String?,
    );
  }
}

/// Everything the player knows about one sector.
///
/// This is the Navigation Computer's memory and the single per-sector record
/// the game persists. It replaces the earlier split where `SectorKnowledge`
/// existed but was unused while bookmarks and notes lived in a session-only
/// `SectorNotesStore` that was never wired to storage.
///
/// ## Migration
///
/// [fromJson] is total and forward-compatible:
/// - Fields added since a save was written default (see the constructor), so a
///   v1 record loads unchanged.
/// - A legacy `'tag'` string is read as a one-element tag set.
/// - `sectorId` may come from the enclosing map key when absent.
/// - Unknown keys are ignored rather than fatal.
///
/// The storage layer owns the file-level migrations (flat `lastVisited`,
/// `visited` list, per-player `lastVisited`, then per-player knowledge).
class SectorKnowledge {
  final int sectorId;

  /// Player has seen this sector on the map.
  bool discovered;

  /// Player has actually entered this sector.
  bool visited;

  /// Number of times the player has entered.
  int visitCount;

  /// Player has marked this sector.
  bool bookmarked;

  /// Optional player notes.
  String notes;

  /// Player-applied labels. A set, because a sector can be a danger *and* a
  /// mission target, and a single tag forced the player to choose.
  Set<SectorTag> tags;

  /// When first discovered.
  DateTime? firstDiscovered;

  /// Last time entered (wall clock, kept for "visited 3 days ago" display and
  /// for the pre-clock saves this migrated from).
  DateTime? lastVisited;

  /// Game tick the last intel snapshot was taken on. Null for migrated visits
  /// that predate the clock, which reads as [IntelFreshness.unknown] rather
  /// than inventing an age.
  int? lastSeenTick;

  /// Game tick of the last deliberate intel scan.
  int? scannedTick;

  /// Last known contents of the sector.
  SectorIntel? intel;

  /// Seen within the last 2 game hours.
  static const int freshWithinTicks = 240;

  /// Seen within the last 12 game hours.
  static const int recentWithinTicks = 1440;

  SectorKnowledge({
    required this.sectorId,
    this.discovered = false,
    this.visited = false,
    this.visitCount = 0,
    this.bookmarked = false,
    this.notes = '',
    Set<SectorTag>? tags,
    this.firstDiscovered,
    this.lastVisited,
    this.lastSeenTick,
    this.scannedTick,
    this.intel,
  }) : tags = tags ?? <SectorTag>{};

  factory SectorKnowledge.unknown(int id) => SectorKnowledge(sectorId: id);

  /// True when the player has any reason to recognise this sector.
  bool get known => discovered || visited || intel != null;

  /// Tags in enum order, for deterministic JSON and stable UI ordering.
  List<SectorTag> get orderedTags =>
      tags.toList()..sort((a, b) => a.index.compareTo(b.index));

  /// True when there is detailed intel to show.
  bool get hasIntel => intel != null;

  /// Age of the intel in game ticks, or null when it has no tick stamp.
  int? intelAgeAt(int nowTick) {
    final seen = lastSeenTick;
    if (seen == null) return null;
    final age = nowTick - seen;
    return age < 0 ? 0 : age;
  }

  /// Freshness of the intel at [nowTick], derived rather than stored so it can
  /// never disagree with the timestamp it describes.
  IntelFreshness freshnessAt(int nowTick) {
    final age = intelAgeAt(nowTick);
    if (age == null) return IntelFreshness.unknown;
    if (age <= freshWithinTicks) return IntelFreshness.fresh;
    if (age <= recentWithinTicks) return IntelFreshness.recent;
    return IntelFreshness.stale;
  }

  void discover([DateTime? at]) {
    if (!discovered) {
      discovered = true;
      firstDiscovered ??= at ?? DateTime.now().toUtc();
    }
  }

  /// Records an entry into this sector.
  void visit({DateTime? at, int? tick}) {
    discover(at);
    visited = true;
    visitCount++;
    lastVisited = at ?? DateTime.now().toUtc();
    if (tick != null) lastSeenTick = tick;
  }

  /// Refreshes the intel snapshot from a live [sector].
  void captureIntel(
    Sector sector, {
    required int tick,
    required int fedSpaceEnd,
  }) {
    intel = SectorIntel.fromSector(
      sector,
      tick: tick,
      fedSpaceEnd: fedSpaceEnd,
    );
    lastSeenTick = tick;
    discover();
  }

  /// A deliberate scan: captures intel and records that it was scanned.
  void scan(Sector sector, {required int tick, required int fedSpaceEnd}) {
    captureIntel(sector, tick: tick, fedSpaceEnd: fedSpaceEnd);
    scannedTick = tick;
  }

  static DateTime? _date(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  Map<String, dynamic> toJson() {
    return {
      'sectorId': sectorId,
      'discovered': discovered,
      'visited': visited,
      'visitCount': visitCount,
      'bookmarked': bookmarked,
      'notes': notes,
      if (tags.isNotEmpty) 'tags': [for (final t in orderedTags) t.name],
      'firstDiscovered': firstDiscovered?.toIso8601String(),
      'lastVisited': lastVisited?.toIso8601String(),
      if (lastSeenTick != null) 'lastSeenTick': lastSeenTick,
      if (scannedTick != null) 'scannedTick': scannedTick,
      if (intel != null) 'intel': intel!.toJson(),
    };
  }

  factory SectorKnowledge.fromJson(Map<String, dynamic> json,
      {int? fallbackId}) {
    final tags = <SectorTag>{};
    final rawTags = json['tags'];
    if (rawTags is List) {
      for (final raw in rawTags) {
        final tag = SectorTag.byName(raw?.toString());
        if (tag != null) tags.add(tag);
      }
    } else {
      // Legacy singular field.
      final tag = SectorTag.byName(json['tag']?.toString());
      if (tag != null) tags.add(tag);
    }

    return SectorKnowledge(
      sectorId: fallbackId ?? (json['sectorId'] as num?)?.toInt() ?? 0,
      discovered: json['discovered'] as bool? ?? false,
      visited: json['visited'] as bool? ?? false,
      visitCount: (json['visitCount'] as num?)?.toInt() ?? 0,
      bookmarked: json['bookmarked'] as bool? ?? json['bm'] as bool? ?? false,
      notes: json['notes'] as String? ?? json['text'] as String? ?? '',
      tags: tags,
      firstDiscovered: _date(json['firstDiscovered']),
      lastVisited: _date(json['lastVisited']),
      lastSeenTick: (json['lastSeenTick'] as num?)?.toInt(),
      scannedTick: (json['scannedTick'] as num?)?.toInt(),
      intel: json['intel'] is Map
          ? SectorIntel.fromJson(
              Map<String, dynamic>.from(json['intel'] as Map))
          : null,
    );
  }

  String encode() => jsonEncode(toJson());

  static SectorKnowledge decode(String json) =>
      SectorKnowledge.fromJson(jsonDecode(json) as Map<String, dynamic>);
}
