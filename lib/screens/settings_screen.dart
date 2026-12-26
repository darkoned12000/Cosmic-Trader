import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cosmic_trader/core/theme_service.dart';
import 'package:cosmic_trader/core/ui_scale.dart';
import 'package:cosmic_trader/data/models/commodity.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/services/audio_service.dart';
import 'package:cosmic_trader/widgets/audio_settings_widget.dart';
import 'package:cosmic_trader/widgets/automation_console_widget.dart';
import 'package:cosmic_trader/widgets/system_resources_widget.dart';
import 'package:cosmic_trader/widgets/font_settings_widget.dart';
import 'package:cosmic_trader/widgets/video_settings_widget.dart';
import 'package:cosmic_trader/widgets/ui_scale_settings_widget.dart';

class SettingsScreen extends StatefulWidget {
  final GameSettings currentSettings;
  final ValueChanged<GameSettings> onRegenerate;
  final ValueChanged<GameSettings>? onSettingsChanged;

  // ── Automation dev controls (F2, optional — hidden when unset) ──
  final int? automationTickIntervalSeconds;
  final bool automationTickPaused;
  final ValueChanged<int>? onAutomationTickIntervalChanged;
  final ValueChanged<bool>? onAutomationTickPausedChanged;
  final int? automationPlayerCredits;
  final int? automationPlayerScrapMetal;
  final int? automationPlayerScrapTech;
  final int? automationPlayerEnergy;
  final int? automationPlayerMaxEnergy;
  final VoidCallback? onAutomationGrantCredits;
  final VoidCallback? onAutomationGrantScrapMetal;
  final VoidCallback? onAutomationGrantScrapTech;
  final VoidCallback? onAutomationDrainPlayerEnergy;
  final VoidCallback? onAutomationDrainNpcEnergy;
  final VoidCallback? onAutomationDumpDiagnostics;

  const SettingsScreen({
    super.key,
    required this.currentSettings,
    required this.onRegenerate,
    this.onSettingsChanged,
    this.automationTickIntervalSeconds,
    this.automationTickPaused = false,
    this.onAutomationTickIntervalChanged,
    this.onAutomationTickPausedChanged,
    this.automationPlayerCredits,
    this.automationPlayerScrapMetal,
    this.automationPlayerScrapTech,
    this.automationPlayerEnergy,
    this.automationPlayerMaxEnergy,
    this.onAutomationGrantCredits,
    this.onAutomationGrantScrapMetal,
    this.onAutomationGrantScrapTech,
    this.onAutomationDrainPlayerEnergy,
    this.onAutomationDrainNpcEnergy,
    this.onAutomationDumpDiagnostics,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _CommodityControllers {
  final TextEditingController priceMin;
  final TextEditingController priceMax;
  final TextEditingController qtyMin;
  final TextEditingController qtyMax;

  _CommodityControllers({
    required this.priceMin,
    required this.priceMax,
    required this.qtyMin,
    required this.qtyMax,
  });

  void dispose() {
    priceMin.dispose();
    priceMax.dispose();
    qtyMin.dispose();
    qtyMax.dispose();
  }
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _seedController;
  late TextEditingController _sectorCountController;
  late TextEditingController _portDensityController;
  late TextEditingController _planetDensityController;
  late TextEditingController _anomalyDensityController;
  late TextEditingController _hardwareEmporiumDensityController;
  late TextEditingController _traderDensityController;
  late TextEditingController _duranDensityController;
  late TextEditingController _vinariDensityController;
  late TextEditingController _pirateDensityController;
  late Map<String, _CommodityControllers> _commodityControllers;
  late TextEditingController _initEnergyController;
  late TextEditingController _initCreditsController;
  late TextEditingController _initHoldsController;
  late TextEditingController _initDronesController;
  late TextEditingController _warp1PctController;
  late TextEditingController _warp2PctController;
  late TextEditingController _warp3PctController;
  late TextEditingController _warp4PctController;
  late TextEditingController _warp5PctController;
  late TextEditingController _warp6PctController;
  late TextEditingController _warp7PctController;
  late bool _resetOnRegen;
  late bool _deleteAllPlayers;
  late bool _unlockAllShips;
  late bool _planetTradingEnabled;
  double _musicVolume = 0.5;
  double _sfxVolume = 0.7;
  bool _fullscreen = false;
  int _resolutionWidth = 1280;
  int _resolutionHeight = 720;
  double _animationSpeed = 0.5;
  double _constructionTimeScale = 1.0;
  double _planetProductionMultiplier = 1.0;
  bool _persistentWorldMode = false;
  String _fontFamily = '';
  double _fontSize = 14;
  double _uiScale = 1.0;
  bool _uiScaleAuto = true;
  UiDensity _uiDensity = UiDensity.normal;

  @override
  void initState() {
    super.initState();
    final s = widget.currentSettings;
    _seedController = TextEditingController(
        text: s.rawSeed.isNotEmpty ? s.rawSeed : s.seed.toString());
    _sectorCountController =
        TextEditingController(text: s.totalSectors.toString());
    _portDensityController =
        TextEditingController(text: (s.portDensity * 100).toStringAsFixed(0));
    _planetDensityController =
        TextEditingController(text: (s.planetDensity * 100).toStringAsFixed(0));
    _anomalyDensityController = TextEditingController(
        text: (s.anomalyDensity * 100).toStringAsFixed(0));
    _hardwareEmporiumDensityController = TextEditingController(
        text: (s.hardwareEmporiumDensity * 100).toStringAsFixed(0));
    _traderDensityController =
        TextEditingController(text: (s.traderDensity * 100).toStringAsFixed(0));
    _duranDensityController =
        TextEditingController(text: (s.duranDensity * 100).toStringAsFixed(0));
    _vinariDensityController =
        TextEditingController(text: (s.vinariDensity * 100).toStringAsFixed(0));
    _pirateDensityController =
        TextEditingController(text: (s.pirateDensity * 100).toStringAsFixed(0));
    _commodityControllers = {};
    for (final entry in s.commodityConfigs.entries) {
      _commodityControllers[entry.key] = _CommodityControllers(
        priceMin: TextEditingController(
            text: entry.value.priceMin.toStringAsFixed(0)),
        priceMax: TextEditingController(
            text: entry.value.priceMax.toStringAsFixed(0)),
        qtyMin: TextEditingController(text: entry.value.qtyMin.toString()),
        qtyMax: TextEditingController(text: entry.value.qtyMax.toString()),
      );
    }
    _initEnergyController =
        TextEditingController(text: s.initEnergy.toString());
    _initCreditsController =
        TextEditingController(text: s.initCredits.toString());
    _initHoldsController = TextEditingController(text: s.initHolds.toString());
    _initDronesController =
        TextEditingController(text: s.initDrones.toString());
    _warp1PctController =
        TextEditingController(text: (s.pct1Warp * 100).toStringAsFixed(0));
    _warp2PctController =
        TextEditingController(text: (s.pct2Warp * 100).toStringAsFixed(0));
    _warp3PctController =
        TextEditingController(text: (s.pct3Warp * 100).toStringAsFixed(0));
    _warp4PctController =
        TextEditingController(text: (s.pct4Warp * 100).toStringAsFixed(0));
    _warp5PctController =
        TextEditingController(text: (s.pct5Warp * 100).toStringAsFixed(0));
    _warp6PctController =
        TextEditingController(text: (s.pct6Warp * 100).toStringAsFixed(0));
    _warp7PctController =
        TextEditingController(text: (s.pct7Warp * 100).toStringAsFixed(0));
    _resetOnRegen = s.resetPlayersOnRegen;
    _deleteAllPlayers = s.deleteAllPlayersOnRegen;
    _unlockAllShips = s.unlockAllShips;
    _planetTradingEnabled = s.planetTradingEnabled;
    _musicVolume = s.musicVolume;
    _sfxVolume = s.sfxVolume;
    _fullscreen = s.fullscreen;
    _resolutionWidth = s.resolutionWidth;
    _resolutionHeight = s.resolutionHeight;
    _animationSpeed = s.tacticalDisplaySpeed;
    _constructionTimeScale = s.constructionTimeScale;
    _planetProductionMultiplier = s.planetProductionMultiplier;
    _persistentWorldMode = s.persistentWorldMode;
    _fontFamily = s.fontFamily;
    _fontSize = s.fontSize;
    _uiScale = s.uiScale;
    _uiScaleAuto = s.uiScaleAuto;
    _uiDensity = s.uiDensity;

    for (final c in [
      _warp1PctController,
      _warp2PctController,
      _warp3PctController,
      _warp4PctController,
      _warp5PctController,
      _warp6PctController,
      _warp7PctController,
    ]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _seedController.dispose();
    _sectorCountController.dispose();
    _portDensityController.dispose();
    _planetDensityController.dispose();
    _anomalyDensityController.dispose();
    _hardwareEmporiumDensityController.dispose();
    _traderDensityController.dispose();
    _duranDensityController.dispose();
    _vinariDensityController.dispose();
    _pirateDensityController.dispose();
    for (final c in _commodityControllers.values) {
      c.dispose();
    }
    _initEnergyController.dispose();
    _initCreditsController.dispose();
    _initHoldsController.dispose();
    _initDronesController.dispose();
    _warp1PctController.dispose();
    _warp2PctController.dispose();
    _warp3PctController.dispose();
    _warp4PctController.dispose();
    _warp5PctController.dispose();
    _warp6PctController.dispose();
    _warp7PctController.dispose();
    super.dispose();
  }

  int _parseSeed(String text) {
    final parsed = int.tryParse(text);
    if (parsed != null) return parsed;
    return text.hashCode;
  }

  GameSettings _buildSettings() {
    return GameSettings(
      totalSectors: int.tryParse(_sectorCountController.text) ?? 50,
      seed: _parseSeed(_seedController.text),
      rawSeed: _seedController.text,
      portDensity: (double.tryParse(_portDensityController.text) ?? 35) / 100,
      planetDensity:
          (double.tryParse(_planetDensityController.text) ?? 25) / 100,
      anomalyDensity:
          (double.tryParse(_anomalyDensityController.text) ?? 10) / 100,
      hardwareEmporiumDensity:
          (double.tryParse(_hardwareEmporiumDensityController.text) ?? 5) / 100,
      traderDensity:
          (double.tryParse(_traderDensityController.text) ?? 12) / 100,
      duranDensity: (double.tryParse(_duranDensityController.text) ?? 10) / 100,
      vinariDensity:
          (double.tryParse(_vinariDensityController.text) ?? 8) / 100,
      pirateDensity:
          (double.tryParse(_pirateDensityController.text) ?? 5) / 100,
      fedSpaceEnd: 9,
      bubbleChance: 0.15,
      maxBubbleSize: 6,
      pct1Warp: (double.tryParse(_warp1PctController.text) ?? 10) / 100,
      pct2Warp: (double.tryParse(_warp2PctController.text) ?? 30) / 100,
      pct3Warp: (double.tryParse(_warp3PctController.text) ?? 28) / 100,
      pct4Warp: (double.tryParse(_warp4PctController.text) ?? 15) / 100,
      pct5Warp: (double.tryParse(_warp5PctController.text) ?? 10) / 100,
      pct6Warp: (double.tryParse(_warp6PctController.text) ?? 5) / 100,
      pct7Warp: (double.tryParse(_warp7PctController.text) ?? 2) / 100,
      resetPlayersOnRegen: _resetOnRegen,
      deleteAllPlayersOnRegen: _deleteAllPlayers,
      unlockAllShips: _unlockAllShips,
      planetTradingEnabled: _planetTradingEnabled,
      anomalyTypes: widget.currentSettings.anomalyTypes,
      commodityConfigs: _buildCommodityConfigs(),
      initEnergy: int.tryParse(_initEnergyController.text) ?? 1000,
      initCredits: int.tryParse(_initCreditsController.text) ?? 1000000,
      initHolds: int.tryParse(_initHoldsController.text) ?? 50,
      initDrones: int.tryParse(_initDronesController.text) ?? 100,
      tacticalDisplaySpeed: _animationSpeed,
      constructionTimeScale: _constructionTimeScale,
      planetProductionMultiplier: _planetProductionMultiplier,
      persistentWorldMode: _persistentWorldMode,
      fullscreen: _fullscreen,
      windowScale: 0.75,
      resolutionWidth: _resolutionWidth,
      resolutionHeight: _resolutionHeight,
      fontFamily: _fontFamily,
      fontSize: _fontSize,
      uiScale: _uiScale,
      uiScaleAuto: _uiScaleAuto,
      uiDensity: _uiDensity,
      musicVolume: _musicVolume,
      sfxVolume: _sfxVolume,
      musicFolderPath: AudioService.musicFolderPath.value,
    );
  }

  /// Re-runs display auto-detection and applies the suggested scale,
  /// switching the mode back to "auto".
  Future<void> _reDetectUiScale() async {
    final suggested = await UiScale.detectSuggestedScale();
    if (!mounted) return;
    if (suggested == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not query the display. Use the manual slider.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() {
      _uiScale = suggested;
      _uiScaleAuto = true;
    });
    UiScale.scaleNotifier.value = suggested;
    UiScale.autoNotifier.value = true;
    widget.onSettingsChanged?.call(_buildSettings());
  }

  Map<String, CommodityConfig> _buildCommodityConfigs() {
    final configs = <String, CommodityConfig>{};
    for (final entry in _commodityControllers.entries) {
      final c = entry.value;
      configs[entry.key] = CommodityConfig(
        name: entry.key,
        displayName: entry.key,
        priceMin: double.tryParse(c.priceMin.text) ?? 5,
        priceMax: double.tryParse(c.priceMax.text) ?? 25,
        qtyMin: int.tryParse(c.qtyMin.text) ?? 10000,
        qtyMax: int.tryParse(c.qtyMax.text) ?? 50000,
      );
    }
    return configs;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Settings',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24)),
          const SizedBox(height: 16),

          // ==================== GAME THEME ====================
          Card(
            elevation: 0,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: false,
                leading: const Icon(Icons.palette_rounded),
                title: Text('Game Theme',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
                children: [
                  _themePicker(cs, theme),
                  _brightnessToggle(cs, theme),
                  const SizedBox(height: 8),
                  FontSettingsWidget(
                    fontFamily: _fontFamily,
                    fontSize: _fontSize,
                    onFontFamilyChanged: (v) {
                      setState(() => _fontFamily = v);
                      ThemeService.fontFamilyNotifier.value = v;
                    },
                    onFontSizeChanged: (v) {
                      setState(() => _fontSize = v);
                      ThemeService.fontSizeNotifier.value = v;
                    },
                    buildSettings: _buildSettings,
                    onSaveSettings: widget.onSettingsChanged,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ==================== UNIVERSE GENERATION ====================
          Card(
            elevation: 0,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: false,
                leading: const Icon(Icons.public_rounded),
                title: Text('Universe Generation',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Size & Seed',
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        _intField(
                            'Total Sectors', _sectorCountController, 10, 500),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: TextField(
                            controller: _seedController,
                            decoration: InputDecoration(
                              labelText: 'Seed',
                              hintText: '0 / 12345 / "my universe"',
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              isDense: true,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Text(
                            '0 = random (You can use any value like: "my universe"). '
                            'Current numerical seed value is: ${widget.currentSettings.seed}',
                            style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface.withValues(alpha: 0.6)),
                          ),
                        ),

                        Text('Densities (percent)',
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        _pctField('Ports', _portDensityController),
                        _pctField('Planets', _planetDensityController),
                        _pctField('Anomalies', _anomalyDensityController),
                        _pctField(
                            'Hardware', _hardwareEmporiumDensityController),
                        _pctField('Trader NPCs', _traderDensityController),
                        _pctField('Duran NPCs', _duranDensityController),
                        _pctField('Vinari NPCs', _vinariDensityController),
                        _pctField('Pirate NPCs', _pirateDensityController),

                        const SizedBox(height: 24),

                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                  'Warp Distribution (must sum to 100%)',
                                  style: theme.textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.bold)),
                            ),
                            TextButton.icon(
                              onPressed: _randomizeWarpDistribution,
                              icon: const Icon(Icons.shuffle_rounded, size: 16),
                              label: const Text('Randomize',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _warpDistributionIndicator(),
                        const SizedBox(height: 8),
                        _pctField('1 Connection', _warp1PctController),
                        _pctField('2 Connections', _warp2PctController),
                        _pctField('3 Connections', _warp3PctController),
                        _pctField('4 Connections', _warp4PctController),
                        _pctField('5 Connections', _warp5PctController),
                        _pctField('6 Connections', _warp6PctController),
                        _pctField('7 Connections', _warp7PctController),

                        const SizedBox(height: 24),

                        Text('Economy (price ranges)',
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        ..._commodityControllers.entries.map((e) => _rangeField(
                            '${e.key} (price)',
                            e.value.priceMin,
                            e.value.priceMax)),

                        const SizedBox(height: 16),
                        Text('Economy (quantity ranges)',
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        ..._commodityControllers.entries.map((e) => _rangeField(
                            '${e.key} (qty)', e.value.qtyMin, e.value.qtyMax,
                            isInt: true)),

                        const SizedBox(height: 24),

                        Text('Player Initial Values',
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        _intField(
                            'Initial Energy', _initEnergyController, 1, 99999),
                        _intField(
                            'Credits', _initCreditsController, 0, 999999999),
                        _intField('Cargo Holds', _initHoldsController, 1, 999),
                        _intField('Drones', _initDronesController, 0, 9999),

                        const SizedBox(height: 24),

                        // ==================== ADVANCED OPTIONS ====================
                        Theme(
                          data:
                              theme.copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            initiallyExpanded: false,
                            title: Text('Advanced Options',
                                style: theme.textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.bold)),
                            children: [
                              CheckboxListTile(
                                value: _resetOnRegen,
                                onChanged: (v) =>
                                    setState(() => _resetOnRegen = v ?? true),
                                title: const Text(
                                    'Reset players to sector 1 on regen'),
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                              ),
                              CheckboxListTile(
                                value: _unlockAllShips,
                                onChanged: (v) =>
                                    setState(() => _unlockAllShips = v ?? true),
                                title: const Text(
                                    'Unlock all ships on account creation'),
                                subtitle: const Text(
                                  'When off, only the default ship is selectable. '
                                  'Other ships are locked behind milestones.',
                                  style: TextStyle(fontSize: 11),
                                ),
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                              ),
                              CheckboxListTile(
                                value: _deleteAllPlayers,
                                onChanged: (v) => setState(
                                    () => _deleteAllPlayers = v ?? true),
                                title: const Text(
                                    'Delete all player accounts on regen'),
                                subtitle: const Text(
                                  'Permanently removes all saved player data. '
                                  'Use for testing new features.',
                                  style: TextStyle(fontSize: 11),
                                ),
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Generate Button
                        FilledButton.icon(
                          onPressed: () =>
                              widget.onRegenerate(_buildSettings()),
                          icon: const Icon(Icons.auto_fix_high_rounded),
                          label: const Text('Generate New Universe',
                              style: TextStyle(fontSize: 16)),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ==================== PLANET CONSTRUCTION ====================
          _buildConstructionSection(theme, cs),

          const SizedBox(height: 12),

          // ==================== MODULES ====================
          _buildModulesSection(theme, cs),

          const SizedBox(height: 12),

          // ==================== VIDEO SETTINGS ====================
          VideoSettingsWidget(
            fullscreen: _fullscreen,
            resolutionWidth: _resolutionWidth,
            resolutionHeight: _resolutionHeight,
            animationSpeed: _animationSpeed,
            onFullscreenChanged: (v) => setState(() => _fullscreen = v),
            onResolutionWidthChanged: (v) =>
                setState(() => _resolutionWidth = v),
            onResolutionHeightChanged: (v) =>
                setState(() => _resolutionHeight = v),
            onAnimationSpeedChanged: (v) => setState(() => _animationSpeed = v),
            buildSettings: _buildSettings,
            onSaveSettings: widget.onSettingsChanged,
          ),

          const SizedBox(height: 12),

          // ==================== UI SCALE ====================
          UiScaleSettingsWidget(
            auto: _uiScaleAuto,
            scale: _uiScale,
            density: _uiDensity,
            onAutoChanged: (v) {
              setState(() => _uiScaleAuto = v);
              UiScale.autoNotifier.value = v;
            },
            onScaleChanged: (v) {
              // A manual value (slider or preset chip) is an explicit
              // override — switch auto-detect off so the chosen scale
              // persists and is honored on the next launch.
              setState(() {
                _uiScale = v;
                _uiScaleAuto = false;
              });
              UiScale.scaleNotifier.value = v;
              UiScale.autoNotifier.value = false;
            },
            onScaleChangeEnd: (_) {
              widget.onSettingsChanged?.call(_buildSettings());
            },
            onDensityChanged: (d) {
              setState(() => _uiDensity = d);
              UiScale.densityNotifier.value = d;
            },
            onReDetect: _reDetectUiScale,
            buildSettings: _buildSettings,
            onSaveSettings: widget.onSettingsChanged,
          ),

          const SizedBox(height: 12),

          // ==================== AUDIO SETTINGS ====================
          AudioSettingsWidget(
            musicVolume: _musicVolume,
            sfxVolume: _sfxVolume,
            onMusicVolumeChanged: (v) {
              setState(() => _musicVolume = v);
              AudioService.musicVolume.value = v;
            },
            onSfxVolumeChanged: (v) {
              setState(() => _sfxVolume = v);
              AudioService.sfxVolume.value = v;
            },
            onSaveSettings: widget.onSettingsChanged,
            buildSettings: _buildSettings,
          ),

          const SizedBox(height: 12),

          // ==================== SYSTEM RESOURCES ===================
          const SystemResourcesWidget(),
          const SizedBox(height: 12),

          // ==================== AUTOMATION (DEV) ===================
          AutomationConsoleWidget(
            tickIntervalSeconds: widget.automationTickIntervalSeconds,
            tickPaused: widget.automationTickPaused,
            onTickIntervalChanged: widget.onAutomationTickIntervalChanged,
            onTickPausedChanged: widget.onAutomationTickPausedChanged,
            playerCredits: widget.automationPlayerCredits,
            playerScrapMetal: widget.automationPlayerScrapMetal,
            playerScrapTech: widget.automationPlayerScrapTech,
            playerEnergy: widget.automationPlayerEnergy,
            playerMaxEnergy: widget.automationPlayerMaxEnergy,
            onGrantCredits: widget.onAutomationGrantCredits,
            onGrantScrapMetal: widget.onAutomationGrantScrapMetal,
            onGrantScrapTech: widget.onAutomationGrantScrapTech,
            onDrainPlayerEnergy: widget.onAutomationDrainPlayerEnergy,
            onDrainNpcEnergy: widget.onAutomationDrainNpcEnergy,
            onDumpDiagnostics: widget.onAutomationDumpDiagnostics,
          ),
          const SizedBox(height: 12),

          // ==================== ABOUT ====================
          Card(
            elevation: 0,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: false,
                leading: Icon(Icons.info_outline_rounded, color: cs.primary),
                title: Text('About',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Cosmic Trader',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'A sci-fi space trading and combat simulator. '
                          'Navigate the galaxy, trade commodities, battle NPCs, '
                          'capture ports, upgrade your ship, and build your empire. '
                          'Inspired by classic BBS-era space trading games.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: cs.onSurface.withValues(alpha: 0.8),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Open Source',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Built with Flutter. Community-driven development.',
                          style: TextStyle(
                            fontSize: 13,
                            color: cs.onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Audio / Music',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Music and sound effects provided by Eric Matyas.',
                          style: TextStyle(
                            fontSize: 13,
                            color: cs.onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 4),
                        GestureDetector(
                          onTap: () {
                            Clipboard.setData(const ClipboardData(
                                text: 'https://soundimage.org/sfx-scifi/'));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: const Text('Link copied to clipboard'),
                                behavior: SnackBarBehavior.floating,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                            );
                          },
                          child: Text(
                            'https://soundimage.org/sfx-scifi/',
                            style: TextStyle(
                              fontSize: 13,
                              color: cs.primary,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 32),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Theme widgets
  // ---------------------------------------------------------------------------

  /// Construction-speed presets.
  ///
  /// Presets rather than a free slider, because the useful choices are coarse —
  /// "I want to grind this out" and "I do not want to wait" — and because a
  /// continuous slider would need a live readout to be meaningful at all.
  static const List<({double value, String label})> _constructionPresets = [
    (value: 0.0, label: 'Instant'),
    (value: 0.5, label: 'Fast (half)'),
    (value: 1.0, label: 'Standard'),
    (value: 2.0, label: 'Slow (double)'),
  ];

  /// World production multiplier presets. 1.0 is the stock TW2002 table.
  static const List<({double value, String label})> _productionPresets = [
    (value: 1.0, label: '1.0× Classic'),
    (value: 2.0, label: '2.0× Fast'),
    (value: 3.0, label: '3.0× Rich'),
    (value: 4.0, label: '4.0× Abundant'),
  ];

  /// Construction-speed preference, with the resulting per-tier times shown.
  ///
  /// The tier times are **displayed** rather than hidden behind the chips,
  /// because a bare "Standard" tells the player nothing about whether a Citadel
  /// is twenty minutes or two hours. The list is generated from
  /// [Planet.levelConstructionTicks], so it cannot drift from the model — the
  /// same rule the Planet Guide's tables follow.
  ///
  /// The explanatory note is here rather than on the planet screen because this
  /// is the one place a player goes looking for "why did my build not finish
  /// while I was away", and the answer is a design decision rather than a bug.
  Widget _buildConstructionSection(ThemeData theme, ColorScheme cs) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          leading: Icon(Icons.construction_rounded, color: cs.primary),
          title: Text('Planet Construction',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final opt in _constructionPresets)
                        ChoiceChip(
                          label: Text(opt.label),
                          selected: (_constructionTimeScale - opt.value).abs() <
                              0.001,
                          onSelected: _persistentWorldMode
                              ? null
                              : (_) {
                                  setState(
                                      () => _constructionTimeScale = opt.value);
                                  widget.onSettingsChanged
                                      ?.call(_buildSettings());
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  for (final step in Planet.levelTransitions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 132,
                            child: Text(
                              '${Planet.levelTitles[step.from - 1]} → '
                              '${Planet.levelTitles[step.to - 1]}',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurface.withValues(alpha: 0.8),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              _constructionTimeFor(step.from),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Persistent world timing (multiplayer)'),
                    subtitle: Text(
                      _persistentWorldMode
                          ? 'Using the day-scale Citadel timetable; local '
                              'construction speed presets are ignored.'
                          : 'Single-player Citadel times. Turn on for a '
                              'persistent/server-paced universe.',
                      style: const TextStyle(fontSize: 11),
                    ),
                    value: _persistentWorldMode,
                    onChanged: (v) {
                      setState(() => _persistentWorldMode = v);
                      widget.onSettingsChanged?.call(_buildSettings());
                    },
                  ),
                  const SizedBox(height: 12),
                  Text('World production',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final opt in _productionPresets)
                        ChoiceChip(
                          label: Text(opt.label),
                          selected:
                              (_planetProductionMultiplier - opt.value).abs() <
                                  0.001,
                          onSelected: (_) {
                            setState(
                                () => _planetProductionMultiplier = opt.value);
                            widget.onSettingsChanged?.call(_buildSettings());
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Multiplies every planet\'s goods and drone output. 1.0× '
                    'keeps the stock TW2002 figures; a future multiplayer '
                    'server would own this value for the whole universe.',
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Builds advance one step per game tick, so they only move '
                    'while you are playing — the same clock the galaxy runs on. '
                    'A build already underway keeps the length it started with.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: cs.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Optional gameplay systems, each behind its own gate.
  ///
  /// Created for the first one rather than ahead of need: the name promises a
  /// home for future gates, and the second arrival should think about what
  /// belongs here before landing. Toggles save immediately, so the gate flips
  /// live rather than waiting for a universe regen that has nothing to do
  /// with it.
  Widget _buildModulesSection(ThemeData theme, ColorScheme cs) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          leading: Icon(Icons.extension_rounded, color: cs.primary),
          title: Text('Modules',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          children: [
            CheckboxListTile(
              value: _planetTradingEnabled,
              onChanged: (v) {
                setState(() => _planetTradingEnabled = v ?? false);
                widget.onSettingsChanged?.call(_buildSettings());
              },
              title: const Text('Planet Trading'),
              subtitle: const Text(
                'Owned worlds can place bulk Buy/Sell orders against live '
                'port markets. A port freighter flies the runs over '
                'several minutes; you pay credits, not cargo space.',
                style: TextStyle(fontSize: 11),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ],
        ),
      ),
    );
  }

  /// Time to build the step out of [fromLevel] at the current preference.
  String _constructionTimeFor(int fromLevel) {
    final ticks = _persistentWorldMode
        ? (Planet.persistentLevelConstructionTicks[fromLevel] ?? 0)
        : Planet.constructionLengthFor(fromLevel,
            timeScale: _constructionTimeScale);
    if (ticks <= 1) return 'instant';
    const secondsPerTick = 30;
    final minutes = (ticks * secondsPerTick / 60).round();
    if (minutes < 1) return 'under a minute';
    if (minutes < 60) return '$minutes min';
    final hours = minutes / 60;
    if (hours >= 24) {
      return '${(hours / 24).toStringAsFixed(1)} days';
    }
    return '${hours.toStringAsFixed(hours < 2 ? 1 : 0)} hr';
  }

  Widget _themePicker(ColorScheme cs, ThemeData theme) {
    final currentSeed = ThemeService.colorNotifier.value;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Colour Scheme',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: themePresets.map((preset) {
                final selected = preset.seed == currentSeed;
                return ChoiceChip(
                  selected: selected,
                  label:
                      Text(preset.name, style: const TextStyle(fontSize: 12)),
                  avatar: Icon(preset.icon, size: 18),
                  onSelected: (_) {
                    ThemeService.colorNotifier.value = preset.seed;
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _brightnessToggle(ColorScheme cs, ThemeData theme) {
    final isDark = ThemeService.brightnessNotifier.value == Brightness.dark;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                color: cs.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(isDark ? 'Dark Mode' : 'Light Mode',
                  style: theme.textTheme.bodyLarge),
            ),
            Switch.adaptive(
              value: isDark,
              onChanged: (v) {
                ThemeService.brightnessNotifier.value =
                    v ? Brightness.dark : Brightness.light;
              },
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Shared helpers
  // ---------------------------------------------------------------------------

  void _randomizeWarpDistribution() {
    final rng = math.Random();
    final values = List.generate(7, (_) => rng.nextDouble());
    final sum = values.fold(0.0, (a, b) => a + b);
    final List<int> pcts = values.map((v) => (v / sum * 100).round()).toList();
    var diff = 100 - pcts.fold(0, (a, b) => a + b);
    while (diff != 0) {
      for (int i = 0; i < 7 && diff != 0; i++) {
        if (diff > 0) {
          pcts[i]++;
          diff--;
        } else if (pcts[i] > 0) {
          pcts[i]--;
          diff++;
        }
      }
    }

    _warp1PctController.text = pcts[0].toString();
    _warp2PctController.text = pcts[1].toString();
    _warp3PctController.text = pcts[2].toString();
    _warp4PctController.text = pcts[3].toString();
    _warp5PctController.text = pcts[4].toString();
    _warp6PctController.text = pcts[5].toString();
    _warp7PctController.text = pcts[6].toString();
  }

  Widget _intField(String label, TextEditingController ctrl,
      [int? min, int? max]) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: ctrl,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          isDense: true,
        ),
      ),
    );
  }

  Widget _rangeField(
    String label,
    TextEditingController minCtrl,
    TextEditingController maxCtrl, {
    bool isInt = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: minCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Min',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                isDense: true,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text('–'),
          ),
          Expanded(
            child: TextField(
              controller: maxCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Max',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _warpDistributionIndicator() {
    final controllers = [
      _warp1PctController,
      _warp2PctController,
      _warp3PctController,
      _warp4PctController,
      _warp5PctController,
      _warp6PctController,
      _warp7PctController,
    ];

    final values = controllers.map((c) {
      return double.tryParse(c.text) ?? 0;
    }).toList();

    final total = values.fold(0.0, (a, b) => a + b);
    final ok = (total - 100).abs() < 0.5;

    return Row(
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.error_rounded,
          size: 18,
          color: ok ? Colors.green : Colors.red.shade400,
        ),
        const SizedBox(width: 6),
        Text(
          'Total: ${total.toStringAsFixed(0)}% ${ok ? "✓" : "(must be 100%)"}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: ok ? Colors.green : Colors.red.shade400,
          ),
        ),
      ],
    );
  }

  Widget _pctField(String label, TextEditingController ctrl) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: ctrl,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          suffixText: '%',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          isDense: true,
        ),
      ),
    );
  }
}
