import 'dart:math' as math;

import 'package:cosmic_trader/core/ui_scale.dart';
import 'package:cosmic_trader/data/models/commodity.dart';

/// Configuration for universe generation and game economy.
class GameSettings {
  // --- Universe generation ---
  final int totalSectors;
  final int seed;

  /// Raw text the user typed (preserved so the seed field shows the original string instead of the hashed integer after regeneration).
  final String rawSeed;
  final double portDensity;
  final double planetDensity;

  /// Most worlds one sector may hold, 1-5.
  ///
  /// **A universe-generation setting, deliberately not changeable afterwards**,
  /// so every sector in a given universe obeys the same physics. Letting a player
  /// raise the cap mid-game would make collision odds depend on when they
  /// started playing, which is not a difficulty setting.
  ///
  /// Three is the default because the complementarity loop needs it: an Ocean
  /// feeding organics to a Lava, an Earth feeding industrial to both, all within
  /// one warp. At 1 the harsh-type design has no answer except buying from a
  /// port, which makes half the world types a chore.
  final int planetsPerSector;
  final double traderDensity;
  final double duranDensity;
  final double vinariDensity;
  final double pirateDensity;
  final int npcStartingCredits;
  final double anomalyDensity;
  final double hardwareEmporiumDensity;

  // --- FedSpace ---
  final int fedSpaceEnd;

  // --- Warp distribution (must sum to 1.0) ---
  final double pct1Warp;
  final double pct2Warp;
  final double pct3Warp;
  final double pct4Warp;
  final double pct5Warp;
  final double pct6Warp;
  final double pct7Warp;

  // --- Clustering / bubbles ---
  final double bubbleChance;
  final int maxBubbleSize;

  // --- Content lists ---

  final List<String> anomalyTypes;

  // --- Economy (data-driven commodity configs) ---
  final Map<String, CommodityConfig> commodityConfigs;

  // --- Player initial values ---
  final int initEnergy;
  final int initCredits;
  final int initHolds;
  final int initDrones;

  // --- Dead ends ---

  /// When true, regenerating the universe resets all players to sector 1.
  final bool resetPlayersOnRegen;

  /// When true, regenerating the universe deletes all player accounts (full wipe for testing).
  final bool deleteAllPlayersOnRegen;

  /// When false, only the default ship is selectable on account creation (others locked behind milestones).
  final bool unlockAllShips;

  /// When true, owned worlds show Buy/Sell market orders in Transfers.
  ///
  /// A feature gate rather than equipment: gates in this codebase are plain
  /// bools on [GameSettings] (`unlockAllShips`, `uiScaleAuto`), while
  /// `installedModules` is per-ship equipment. Lives behind a toggle in the
  /// Settings → Modules panel.
  final bool planetTradingEnabled;

  /// Animation speed multiplier for tactical display effects (ping ripple, data scroll).
  final double tacticalDisplaySpeed;

  /// Whether uncharted sectors are hidden on the galaxy map.
  ///
  /// On by default: the galaxy map has always withheld the contents of
  /// unvisited sectors, so an off switch is a view option, not a reveal. When
  /// off, the galaxy map and its detail panels show every sector as visited
  /// without rewriting the pilot log. Other knowledge-gated surfaces
  /// (Navigation Computer, Port Report, trade finders) keep reading the pilot
  /// log: this toggle is a display option for the map, not a global reveal.
  final bool fogOfWar;

  /// Multiplier on planet construction times. 1.0 is the designed pace, 0.5
  /// halves every build, and 0 makes levelling instant for players who would
  /// rather not wait at all.
  ///
  /// Applied when a build **starts**, not when it finishes, so changing the
  /// setting mid-build does not retroactively shorten work already paid for.
  /// This is a gameplay preference rather than a universe parameter, but it
  /// lives here because [GameSettings] is the one persisted settings object.
  final double constructionTimeScale;

  /// Multiplier applied to every planet's goods and drone output.
  ///
  /// 1.0 keeps the stock TradeWars 2002 figures. This is one rule with two
  /// possible authorities: single-player reads it from this local settings
  /// object, and a future multiplayer server owns it for the whole universe.
  final double planetProductionMultiplier;

  /// When true, Citadel upgrades use the persistent-world day-scale timetable
  /// and ignore the local single-player construction speed presets.
  final bool persistentWorldMode;

  // --- Video ---
  final bool fullscreen;
  final double windowScale;
  final int resolutionWidth;
  final int resolutionHeight;

  // --- UI scale ---
  /// Magnification of the whole interface (>= 1.0). The font-size setting
  /// scales text on top of this.
  final double uiScale;

  /// When true, [uiScale] is auto-detected from the primary display on launch.
  final bool uiScaleAuto;

  /// Layout density (compact / normal / cozy). Independent of [uiScale] —
  /// this only adjusts spacing tokens, so Compact fits more content on screen
  /// at any scale while Cozy adds breathing room.
  final UiDensity uiDensity;

  // --- Font ---
  final String fontFamily;
  final double fontSize;

  // --- The clock ---

  /// The persisted game-tick counter. See `GameClock`.
  ///
  /// Lives here rather than in a file of its own because it is one integer
  /// with a natural home already being read at startup and written on change.
  /// It is **world state, not a preference** — it must not be reset by the
  /// "regenerate universe" path, which is why it is not part of the
  /// generation config it sits beside.
  final int worldTick;

  // --- Audio ---
  final double musicVolume;
  final double sfxVolume;
  final String musicFolderPath;

  const GameSettings({
    required this.totalSectors,
    this.worldTick = 0,
    this.seed = 0,
    this.rawSeed = '',
    required this.portDensity,
    required this.planetDensity,
    this.planetsPerSector = 3,
    required this.traderDensity,
    required this.duranDensity,
    required this.vinariDensity,
    required this.anomalyDensity,
    this.hardwareEmporiumDensity = 0.05,
    required this.fedSpaceEnd,
    required this.bubbleChance,
    required this.maxBubbleSize,
    required this.anomalyTypes,
    this.commodityConfigs = CommodityRegistry.defaultsMap,
    this.pct1Warp = 0.10,
    this.pct2Warp = 0.30,
    this.pct3Warp = 0.28,
    this.pct4Warp = 0.15,
    this.pct5Warp = 0.10,
    this.pct6Warp = 0.05,
    this.pct7Warp = 0.02,
    this.initEnergy = 1000,
    this.initCredits = 1000000,
    this.initHolds = 50,
    this.initDrones = 100,
    this.resetPlayersOnRegen = true,
    this.deleteAllPlayersOnRegen = false,
    this.unlockAllShips = true,
    this.planetTradingEnabled = false,
    this.pirateDensity = 0.05,
    this.npcStartingCredits = 10000,
    this.tacticalDisplaySpeed = 0.5,
    this.fogOfWar = true,
    this.constructionTimeScale = 1.0,
    this.planetProductionMultiplier = 1.0,
    this.persistentWorldMode = false,
    this.fullscreen = false,
    this.windowScale = 0.75,
    this.resolutionWidth = 1280,
    this.resolutionHeight = 720,
    this.uiScale = 1.0,
    this.uiScaleAuto = true,
    this.uiDensity = UiDensity.normal,
    this.fontFamily = '',
    this.fontSize = 14,
    this.musicVolume = 0.5,
    this.sfxVolume = 0.7,
    this.musicFolderPath = 'assets/music',
  });

  /// Default settings matching original TW2052 behavior.
  factory GameSettings.defaults() {
    return const GameSettings(
      totalSectors: 50,
      seed: 0,
      portDensity: 0.35,
      // 0.5, raised from 0.25 alongside multi-planet sectors. Measured over 50
      // sectors at the old 0.25: 41 empty / 5 single / 1 double / 3 triple —
      // only **8%** of the galaxy held more than one world, so the
      // complementarity loop, the hauler and the Genesis Torpedo all had almost
      // nowhere to exist. At 0.5 it measures 22/12/9/7: a third of sectors hold
      // multiple worlds and 44% are still empty, which is the scarcity the
      // torpedo needs. Existing saves keep whatever they were generated with.
      planetDensity: 0.5,
      planetsPerSector: 3,
      traderDensity: 0.12,
      duranDensity: 0.10,
      vinariDensity: 0.08,
      anomalyDensity: 0.1,
      hardwareEmporiumDensity: 0.05,
      fedSpaceEnd: 9,
      bubbleChance: 0.15,
      maxBubbleSize: 6,
      anomalyTypes: [
        'Asteroid Field',
        'Nebula',
        'Debris Field',
        'Gravity Well',
        'Radiation Storm',
        'Dark Matter Cloud',
      ],
      pirateDensity: 0.05,
      npcStartingCredits: 10000,
      tacticalDisplaySpeed: 0.5,
      constructionTimeScale: 1.0,
      planetProductionMultiplier: 1.0,
      persistentWorldMode: false,
      fullscreen: false,
      windowScale: 0.75,
      resolutionWidth: 1280,
      resolutionHeight: 720,
      uiScale: 1.0,
      uiScaleAuto: true,
      uiDensity: UiDensity.normal,
      fontFamily: '',
      fontSize: 14,
      musicVolume: 0.5,
      sfxVolume: 0.7,
      musicFolderPath: 'assets/music',
    );
  }

  /// Seeded random generator. Seed 0 uses a time-based seed.
  math.Random getRng() {
    return seed == 0 ? math.Random() : math.Random(seed);
  }

  GameSettings copyWith({
    int? totalSectors,
    int? worldTick,
    int? seed,
    String? rawSeed,
    double? portDensity,
    double? planetDensity,
    int? planetsPerSector,
    double? traderDensity,
    double? duranDensity,
    double? vinariDensity,
    double? anomalyDensity,
    double? hardwareEmporiumDensity,
    int? fedSpaceEnd,
    double? bubbleChance,
    int? maxBubbleSize,
    List<String>? anomalyTypes,
    Map<String, CommodityConfig>? commodityConfigs,
    int? initEnergy,
    int? initCredits,
    int? initHolds,
    int? initDrones,
    double? pct1Warp,
    double? pct2Warp,
    double? pct3Warp,
    double? pct4Warp,
    double? pct5Warp,
    double? pct6Warp,
    double? pct7Warp,
    bool? resetPlayersOnRegen,
    bool? deleteAllPlayersOnRegen,
    bool? unlockAllShips,
    bool? planetTradingEnabled,
    double? pirateDensity,
    int? npcStartingCredits,
    double? tacticalDisplaySpeed,
    bool? fogOfWar,
    double? constructionTimeScale,
    double? planetProductionMultiplier,
    bool? persistentWorldMode,
    bool? fullscreen,
    double? windowScale,
    int? resolutionWidth,
    int? resolutionHeight,
    double? uiScale,
    bool? uiScaleAuto,
    UiDensity? uiDensity,
    String? fontFamily,
    double? fontSize,
    double? musicVolume,
    double? sfxVolume,
    String? musicFolderPath,
  }) {
    return GameSettings(
      totalSectors: totalSectors ?? this.totalSectors,
      worldTick: worldTick ?? this.worldTick,
      seed: seed ?? this.seed,
      rawSeed: rawSeed ?? this.rawSeed,
      portDensity: portDensity ?? this.portDensity,
      planetDensity: planetDensity ?? this.planetDensity,
      planetsPerSector: planetsPerSector ?? this.planetsPerSector,
      traderDensity: traderDensity ?? this.traderDensity,
      duranDensity: duranDensity ?? this.duranDensity,
      vinariDensity: vinariDensity ?? this.vinariDensity,
      anomalyDensity: anomalyDensity ?? this.anomalyDensity,
      hardwareEmporiumDensity:
          hardwareEmporiumDensity ?? this.hardwareEmporiumDensity,
      fedSpaceEnd: fedSpaceEnd ?? this.fedSpaceEnd,
      bubbleChance: bubbleChance ?? this.bubbleChance,
      maxBubbleSize: maxBubbleSize ?? this.maxBubbleSize,
      anomalyTypes: anomalyTypes ?? this.anomalyTypes,
      commodityConfigs: commodityConfigs ?? this.commodityConfigs,
      pct1Warp: pct1Warp ?? this.pct1Warp,
      pct2Warp: pct2Warp ?? this.pct2Warp,
      pct3Warp: pct3Warp ?? this.pct3Warp,
      pct4Warp: pct4Warp ?? this.pct4Warp,
      pct5Warp: pct5Warp ?? this.pct5Warp,
      pct6Warp: pct6Warp ?? this.pct6Warp,
      pct7Warp: pct7Warp ?? this.pct7Warp,
      initEnergy: initEnergy ?? this.initEnergy,
      initCredits: initCredits ?? this.initCredits,
      initHolds: initHolds ?? this.initHolds,
      initDrones: initDrones ?? this.initDrones,
      pirateDensity: pirateDensity ?? this.pirateDensity,
      npcStartingCredits: npcStartingCredits ?? this.npcStartingCredits,
      resetPlayersOnRegen: resetPlayersOnRegen ?? this.resetPlayersOnRegen,
      deleteAllPlayersOnRegen:
          deleteAllPlayersOnRegen ?? this.deleteAllPlayersOnRegen,
      unlockAllShips: unlockAllShips ?? this.unlockAllShips,
      planetTradingEnabled: planetTradingEnabled ?? this.planetTradingEnabled,
      tacticalDisplaySpeed: tacticalDisplaySpeed ?? this.tacticalDisplaySpeed,
      fogOfWar: fogOfWar ?? this.fogOfWar,
      constructionTimeScale:
          constructionTimeScale ?? this.constructionTimeScale,
      planetProductionMultiplier:
          planetProductionMultiplier ?? this.planetProductionMultiplier,
      persistentWorldMode: persistentWorldMode ?? this.persistentWorldMode,
      fullscreen: fullscreen ?? this.fullscreen,
      windowScale: windowScale ?? this.windowScale,
      resolutionWidth: resolutionWidth ?? this.resolutionWidth,
      resolutionHeight: resolutionHeight ?? this.resolutionHeight,
      uiScale: uiScale ?? this.uiScale,
      uiScaleAuto: uiScaleAuto ?? this.uiScaleAuto,
      uiDensity: uiDensity ?? this.uiDensity,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      musicVolume: musicVolume ?? this.musicVolume,
      sfxVolume: sfxVolume ?? this.sfxVolume,
      musicFolderPath: musicFolderPath ?? this.musicFolderPath,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'totalSectors': totalSectors,
      'worldTick': worldTick,
      'seed': seed,
      'rawSeed': rawSeed,
      'portDensity': portDensity,
      'planetDensity': planetDensity,
      'traderDensity': traderDensity,
      'duranDensity': duranDensity,
      'vinariDensity': vinariDensity,
      'anomalyDensity': anomalyDensity,
      'hardwareEmporiumDensity': hardwareEmporiumDensity,
      'fedSpaceEnd': fedSpaceEnd,
      'bubbleChance': bubbleChance,
      'maxBubbleSize': maxBubbleSize,
      'pct1Warp': pct1Warp,
      'pct2Warp': pct2Warp,
      'pct3Warp': pct3Warp,
      'pct4Warp': pct4Warp,
      'pct5Warp': pct5Warp,
      'pct6Warp': pct6Warp,
      'pct7Warp': pct7Warp,
      'resetPlayersOnRegen': resetPlayersOnRegen,
      'deleteAllPlayersOnRegen': deleteAllPlayersOnRegen,
      'unlockAllShips': unlockAllShips,
      'planetTradingEnabled': planetTradingEnabled,
      'anomalyTypes': anomalyTypes,
      'commodityConfigs':
          commodityConfigs.map((k, v) => MapEntry(k, v.toJson())),
      'initEnergy': initEnergy,
      'initCredits': initCredits,
      'initHolds': initHolds,
      'initDrones': initDrones,
      'pirateDensity': pirateDensity,
      'npcStartingCredits': npcStartingCredits,
      'tacticalDisplaySpeed': tacticalDisplaySpeed,
      'fogOfWar': fogOfWar,
      'constructionTimeScale': constructionTimeScale,
      'planetProductionMultiplier': planetProductionMultiplier,
      'persistentWorldMode': persistentWorldMode,
      'fullscreen': fullscreen,
      'windowScale': windowScale,
      'resolutionWidth': resolutionWidth,
      'resolutionHeight': resolutionHeight,
      'uiScale': uiScale,
      'uiScaleAuto': uiScaleAuto,
      'uiDensity': uiDensity.name,
      'fontFamily': fontFamily,
      'fontSize': fontSize,
      'musicVolume': musicVolume,
      'sfxVolume': sfxVolume,
      'musicFolderPath': musicFolderPath,
    };
  }

  factory GameSettings.fromJson(Map<String, dynamic> json) {
    return GameSettings(
      totalSectors: json['totalSectors'] as int? ?? 50,
      // Absent in every pre-clock save, and 0 is the correct reading: a save
      // that predates the clock has no cooldown progress to preserve.
      worldTick: (json['worldTick'] as num?)?.toInt() ?? 0,
      seed: json['seed'] as int? ?? 0,
      rawSeed: json['rawSeed'] as String? ?? '',
      portDensity: (json['portDensity'] as num?)?.toDouble() ?? 0.35,
      planetDensity: (json['planetDensity'] as num?)?.toDouble() ?? 0.5,
      planetsPerSector: (json['planetsPerSector'] as int?) ?? 3,
      traderDensity: (json['traderDensity'] as num?)?.toDouble() ?? 0.12,
      duranDensity: (json['duranDensity'] as num?)?.toDouble() ?? 0.10,
      vinariDensity: (json['vinariDensity'] as num?)?.toDouble() ?? 0.08,
      anomalyDensity: (json['anomalyDensity'] as num?)?.toDouble() ?? 0.1,
      hardwareEmporiumDensity:
          (json['hardwareEmporiumDensity'] as num?)?.toDouble() ?? 0.05,
      fedSpaceEnd: json['fedSpaceEnd'] as int? ?? 9,
      bubbleChance: (json['bubbleChance'] as num?)?.toDouble() ?? 0.15,
      maxBubbleSize: json['maxBubbleSize'] as int? ?? 6,
      pct1Warp: (json['pct1Warp'] as num?)?.toDouble() ?? 0.10,
      pct2Warp: (json['pct2Warp'] as num?)?.toDouble() ?? 0.30,
      pct3Warp: (json['pct3Warp'] as num?)?.toDouble() ?? 0.28,
      pct4Warp: (json['pct4Warp'] as num?)?.toDouble() ?? 0.15,
      pct5Warp: (json['pct5Warp'] as num?)?.toDouble() ?? 0.10,
      pct6Warp: (json['pct6Warp'] as num?)?.toDouble() ?? 0.05,
      pct7Warp: (json['pct7Warp'] as num?)?.toDouble() ?? 0.02,
      resetPlayersOnRegen: json['resetPlayersOnRegen'] as bool? ?? true,
      deleteAllPlayersOnRegen:
          json['deleteAllPlayersOnRegen'] as bool? ?? false,
      unlockAllShips: json['unlockAllShips'] as bool? ?? true,
      planetTradingEnabled: json['planetTradingEnabled'] as bool? ?? false,
      anomalyTypes: (json['anomalyTypes'] as List?)?.cast<String>() ??
          [
            'Asteroid Field',
            'Nebula',
            'Debris Field',
            'Gravity Well',
            'Radiation Storm',
            'Dark Matter Cloud'
          ],
      commodityConfigs: _readCommodityConfigs(json),
      // Pre-energy migration: legacy 'initTurns' seeds initial energy.
      initEnergy:
          json['initEnergy'] as int? ?? json['initTurns'] as int? ?? 1000,
      initCredits: json['initCredits'] as int? ?? 1000000,
      initHolds: json['initHolds'] as int? ?? 50,
      initDrones: json['initDrones'] as int? ?? 100,
      pirateDensity: (json['pirateDensity'] as num?)?.toDouble() ?? 0.05,
      npcStartingCredits: json['npcStartingCredits'] as int? ?? 10000,
      tacticalDisplaySpeed:
          (json['tacticalDisplaySpeed'] as num?)?.toDouble() ?? 0.5,
      // Absent in every pre-toggle save. True is the historical behaviour, so
      // old saves look exactly as they did.
      fogOfWar: json['fogOfWar'] as bool? ?? true,
      // Absent in every save before it was persisted: a build-speed
      // preference that reset to Standard on every launch.
      constructionTimeScale:
          (json['constructionTimeScale'] as num?)?.toDouble() ?? 1.0,
      planetProductionMultiplier:
          (json['planetProductionMultiplier'] as num?)?.toDouble() ?? 1.0,
      persistentWorldMode: json['persistentWorldMode'] as bool? ?? false,
      fullscreen: json['fullscreen'] as bool? ?? false,
      windowScale: (json['windowScale'] as num?)?.toDouble() ?? 0.75,
      resolutionWidth: json['resolutionWidth'] as int? ?? 1280,
      resolutionHeight: json['resolutionHeight'] as int? ?? 720,
      uiScale: (json['uiScale'] as num?)?.toDouble() ?? 1.0,
      uiScaleAuto: json['uiScaleAuto'] as bool? ?? true,
      uiDensity: UiDensity.values.asNameMap()[json['uiDensity'] as String?] ??
          UiDensity.normal,
      fontFamily: json['fontFamily'] as String? ?? '',
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 14,
      musicVolume: (json['musicVolume'] as num?)?.toDouble() ?? 0.5,
      sfxVolume: (json['sfxVolume'] as num?)?.toDouble() ?? 0.7,
      musicFolderPath: json['musicFolderPath'] as String? ?? 'assets/music',
    );
  }

  static Map<String, CommodityConfig> _readCommodityConfigs(
      Map<String, dynamic> json) {
    final raw = json['commodityConfigs'];
    if (raw is Map) {
      final stored = raw.map((k, v) => MapEntry(
          k as String, CommodityConfig.fromJson(v as Map<String, dynamic>)));
      // Merge registry additions (new commodities) into old settings files,
      // keeping the player's edited ranges for existing goods.
      for (final entry in CommodityRegistry.defaultsMap.entries) {
        stored.putIfAbsent(entry.key, () => entry.value);
      }
      return stored;
    }
    // Legacy: individual fields (pre-commodity-registry).
    return _legacyConfigs(json);
  }

  static Map<String, CommodityConfig> _legacyConfigs(
      Map<String, dynamic> json) {
    final configs = <String, CommodityConfig>{};
    if (json.containsKey('mineralPriceMin')) {
      configs['minerals'] = CommodityConfig(
        name: 'minerals',
        displayName: 'Minerals',
        priceMin: (json['mineralPriceMin'] as num?)?.toDouble() ?? 5,
        priceMax: (json['mineralPriceMax'] as num?)?.toDouble() ?? 25,
        qtyMin: json['mineralQtyMin'] as int? ?? 10000,
        qtyMax: json['mineralQtyMax'] as int? ?? 50000,
      );
    }
    if (json.containsKey('organicsPriceMin')) {
      configs['organics'] = CommodityConfig(
        name: 'organics',
        displayName: 'Organics',
        priceMin: (json['organicsPriceMin'] as num?)?.toDouble() ?? 10,
        priceMax: (json['organicsPriceMax'] as num?)?.toDouble() ?? 50,
        qtyMin: json['organicsQtyMin'] as int? ?? 5000,
        qtyMax: json['organicsQtyMax'] as int? ?? 40000,
      );
    }
    if (json.containsKey('industrialPriceMin')) {
      configs['industrial'] = CommodityConfig(
        name: 'industrial',
        displayName: 'Industrial',
        priceMin: (json['industrialPriceMin'] as num?)?.toDouble() ?? 20,
        priceMax: (json['industrialPriceMax'] as num?)?.toDouble() ?? 100,
        qtyMin: json['industrialQtyMin'] as int? ?? 3000,
        qtyMax: json['industrialQtyMax'] as int? ?? 30000,
      );
    }
    return configs.isNotEmpty ? configs : CommodityRegistry.freshDefaults();
  }
}
