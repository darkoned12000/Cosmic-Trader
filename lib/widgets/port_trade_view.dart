import 'package:cosmic_trader/services/game_clock.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'dart:async';

import 'package:cosmic_trader/core/faction_colors.dart';
import 'package:cosmic_trader/core/ui_scale.dart';
import 'package:cosmic_trader/data/models/commodity.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/auto_trade_service.dart';
import 'package:cosmic_trader/services/economy_metrics.dart';
import 'package:cosmic_trader/screens/port_management_screen.dart';
import 'package:cosmic_trader/services/audio_service.dart';
import 'package:cosmic_trader/widgets/lottery_widget.dart';
import 'package:cosmic_trader/widgets/hold_button.dart';
import 'package:cosmic_trader/widgets/shared/data_table_shell.dart';
import 'package:cosmic_trader/widgets/shared/hud_pill.dart';
import 'package:cosmic_trader/widgets/trade_route_widget.dart';

/// Compact, HUD-styled trade view. Same trading logic as before -- only the
/// layout changed: single-row header, one stat strip, and the three
/// commodity cards collapsed into a dense table.
class PortTradeView extends StatelessWidget {
  final Port port;
  final Player player;
  final Function(Player) onPlayerUpdate;
  final void Function(Port) onPortUpdated;
  final VoidCallback onHackPort;
  final VoidCallback onStealResources;
  final VoidCallback onBuyPort;
  final VoidCallback onAttackPort;
  final VoidCallback onOpenHackCodex;
  final int hackFailCount;
  final int maxHackAttempts;
  final int? hackBannedUntilTick;
  final VoidCallback? onBanExpired;

  /// Units moved per buy/sell tap, or [maxTradeAmount] for "as much as possible".
  ///
  /// Lifted to the parent because this widget is `@immutable` with a const
  /// constructor, so it cannot own the selection itself.
  final int tradeAmount;
  final ValueChanged<int> onTradeAmountChanged;

  /// Trade route setup/execution (optional; requires sector context).
  final int? currentSectorId;
  final List<Sector> allSectors;
  final void Function(TradeRouteConfig config)? onExecuteTradeRoute;

  /// Sentinel for the MAX step. Negative so it cannot collide with a real size.
  static const int maxTradeAmount = -1;
  static const List<int> tradeAmountSteps = [1, 10, 100, 1000, maxTradeAmount];

  const PortTradeView({
    super.key,
    this.tradeAmount = 10,
    required this.onTradeAmountChanged,
    required this.port,
    required this.player,
    required this.onPlayerUpdate,
    required this.onPortUpdated,
    required this.onHackPort,
    required this.onStealResources,
    required this.onBuyPort,
    required this.onAttackPort,
    required this.onOpenHackCodex,
    required this.hackFailCount,
    required this.maxHackAttempts,
    this.hackBannedUntilTick,
    this.onBanExpired,
    this.currentSectorId,
    this.allSectors = const [],
    this.onExecuteTradeRoute,
  });

  static List<String> get _commodities => CommodityRegistry.names;
  static const _commodityIcons = {
    'minerals': Icons.diamond_rounded,
    'organics': Icons.eco_rounded,
    'industrial': Icons.precision_manufacturing_rounded,
  };
  static const _commodityLabels = {
    'minerals': 'Minerals',
    'organics': 'Organics',
    'industrial': 'Industrial',
  };
  static const _portClassLabels = {
    PortClass.federal: 'Federal',
    PortClass.free: 'Free',
    PortClass.independent: 'Independent',
    PortClass.hardwareEmporium: 'Hardware',
  };

  int _remainingSupply(String commodity) => port.getSupply(commodity);
  int _remainingDemand(String commodity) => port.getDemand(commodity);

  /// Player standing toward the port's owner faction (0 when unowned).
  /// Drives B3 standing-discounted prices in _canBuy/_canSell/_buy/_sell.
  int get _portStanding => player.standingAt(port);

  /// True when the port refuses this pilot service (standing at or below
  /// [Port.hostileServiceThreshold]). The same rule the Hardware Emporium,
  /// `AutoTradeService` and `_autoRefuel` enforce.
  bool get _serviceRefused => port.deniesServiceTo(_portStanding);

  int _playerAmount(String commodity) => player.cargo[commodity] ?? 0;

  String _formatCredits(double value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    } else if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toStringAsFixed(0);
  }

  double get _ownerFeeRate => AutoTradeService.ownerFeeRate(port, player);

  /// This used to be hard-coded to 1 unit per tap, which quietly disabled the
  /// entire economy's sink. A port's buying capacity is finite and refills over
  /// 24 hours, which is the intended brake on a colony's output — but absorbing
  /// even a modest port's stock meant one click per unit, so the brake was
  /// unreachable in practice and a planet's shipment pool could not be cashed in
  /// at all. The balance was right; the control surface was not.

  /// How many units a buy of [commodity] could actually move right now,
  /// after clamping to port stock, cargo space, and the player's credits.
  int _maxBuyable(String commodity) {
    if (_serviceRefused || !port.sells(commodity)) return 0;
    final price = port
        .getEffectiveSellPriceFor(commodity, standing: _portStanding)
        .toInt();
    if (price <= 0) return 0;
    final byStock = _remainingSupply(commodity);
    final bySpace = player.maxCargo - player.cargoUsed;
    if (bySpace <= 0) return 0;
    final perUnit = (price * (1 + _ownerFeeRate)).ceil();
    if (perUnit <= 0) return 0;
    final byCredits = (player.credits / perUnit).floor();
    return <int>[byStock, bySpace, byCredits]
        .reduce((a, b) => a < b ? a : b)
        .clamp(0, 1 << 30);
  }

  /// How many units a sell of [commodity] could actually move right now.
  int _maxSellable(String commodity) {
    if (_serviceRefused || !port.buys(commodity)) return 0;
    if (port
            .getEffectiveBuyPriceFor(commodity, standing: _portStanding)
            .toInt() <=
        0) {
      return 0;
    }
    final byCargo = player.cargo[commodity] ?? 0;
    final byDemand = _remainingDemand(commodity);
    return <int>[byCargo, byDemand]
        .reduce((a, b) => a < b ? a : b)
        .clamp(0, 1 << 30);
  }

  /// The tap size for a buy: the selected amount, or the whole remaining
  /// capacity when the selector is on MAX.
  int _buySize(String commodity) {
    final ceiling = _maxBuyable(commodity);
    if (ceiling <= 0) return 0;
    return tradeAmount == maxTradeAmount
        ? ceiling
        : math.min(tradeAmount, ceiling);
  }

  int _sellSize(String commodity) {
    final ceiling = _maxSellable(commodity);
    if (ceiling <= 0) return 0;
    return tradeAmount == maxTradeAmount
        ? ceiling
        : math.min(tradeAmount, ceiling);
  }

  bool _canBuy(String commodity) {
    if (_serviceRefused) return false;
    if (!port.sells(commodity)) return false;
    if (_remainingSupply(commodity) <= 0) return false;
    final price = port
        .getEffectiveSellPriceFor(commodity, standing: _portStanding)
        .toInt();
    if (price <= 0) return false;
    final totalCost = price * (1 + _ownerFeeRate);
    if (player.credits < totalCost) return false;
    if (player.cargoUsed >= player.maxCargo) return false;
    return true;
  }

  bool _canSell(String commodity) {
    if (_serviceRefused) return false;
    if (!port.buys(commodity)) return false;
    if (_remainingDemand(commodity) <= 0) return false;
    final price = port
        .getEffectiveBuyPriceFor(commodity, standing: _portStanding)
        .toInt();
    if (price <= 0) return false;
    if ((player.cargo[commodity] ?? 0) <= 0) return false;
    return true;
  }

  void _buy(String commodity) {
    if (_serviceRefused) return;
    final price = port
        .getEffectiveSellPriceFor(commodity, standing: _portStanding)
        .toInt();
    if (price <= 0) return;
    if (_remainingSupply(commodity) <= 0) return;
    AudioService.instance.playSfx('assets/sfx/buy.ogg');

    final amount = _buySize(commodity);
    if (amount <= 0) return;
    final newCargo = Map<String, int>.from(player.cargo);
    newCargo[commodity] = (newCargo[commodity] ?? 0) + amount;

    final transactionValue = price * amount;
    final ownerFee =
        AutoTradeService.ownerFee(port, player, transactionValue.toDouble());

    onPortUpdated(port.copyWith(
      supply: <String, int>{
        ...port.supply,
        commodity: _remainingSupply(commodity) - amount,
      },
      portCredits: port.portCredits + transactionValue,
      accumulatedRevenue: port.accumulatedRevenue + ownerFee,
    ));

    onPlayerUpdate(_withTradeReputation(player.copyWith(
      cargo: newCargo,
      cargoUsed: player.cargoUsed + amount,
      credits: player.credits - transactionValue - ownerFee,
    )));
    EconomyMetrics.global.recordTrade(
      commodity: commodity,
      units: amount,
      credits: transactionValue + ownerFee,
      actorFaction: player.faction.name,
      isPlayer: true,
      isBuy: true,
    );
  }

  void _sell(String commodity) {
    if (_serviceRefused) return;
    final price = port
        .getEffectiveBuyPriceFor(commodity, standing: _portStanding)
        .toInt();
    if (price <= 0) return;
    final currentQty = player.cargo[commodity] ?? 0;
    if (currentQty <= 0) return;
    if (_remainingDemand(commodity) <= 0) return;
    AudioService.instance.playSfx('assets/sfx/sell.ogg');

    final amount = _sellSize(commodity);
    if (amount <= 0) return;
    final newCargo = Map<String, int>.from(player.cargo);
    newCargo[commodity] = currentQty - amount;
    if (newCargo[commodity] == 0) newCargo.remove(commodity);

    final transactionValue = price * amount;
    final ownerFee =
        AutoTradeService.ownerFee(port, player, transactionValue.toDouble());

    onPortUpdated(port.copyWith(
      demand: <String, int>{
        ...port.demand,
        commodity: _remainingDemand(commodity) - amount,
      },
      portCredits:
          (port.portCredits - transactionValue).clamp(0, double.infinity),
      accumulatedRevenue: port.accumulatedRevenue + ownerFee,
    ));

    onPlayerUpdate(_withTradeReputation(player.copyWith(
      cargo: newCargo,
      cargoUsed: player.cargoUsed - amount,
      credits: player.credits + transactionValue - ownerFee,
    )));
    EconomyMetrics.global.recordTrade(
      commodity: commodity,
      units: amount,
      credits: transactionValue - ownerFee,
      actorFaction: player.faction.name,
      isPlayer: true,
      isBuy: false,
    );
  }

  Player _withTradeReputation(Player updated) {
    final ownerFaction = port.ownerFaction;
    if (ownerFaction == null) return updated;
    return updated.withFactionStandingChange(ownerFaction, 1);
  }

  @override
  Widget build(BuildContext context) {
    const mono = 'monospace';
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SingleChildScrollView(
      padding: EdgeInsets.all(UiScale.spacing(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _headerBar(theme, cs),
          SizedBox(height: UiScale.spacing(10)),
          _statsStrip(cs, mono),
          SizedBox(height: UiScale.spacing(20)),
          _sectionLabel(
            cs,
            'TRADE',
            icon: Icons.swap_vert_rounded,
            accent: Colors.green.shade400,
          ),
          SizedBox(height: UiScale.spacing(6)),
          if (_serviceRefused) ...[
            _serviceRefusedCard(cs),
            SizedBox(height: UiScale.spacing(10)),
          ],
          _amountSelector(cs),
          SizedBox(height: UiScale.spacing(8)),
          _tradeTable(cs, mono),
          SizedBox(height: UiScale.spacing(24)),
          _sectionLabel(
            cs,
            'TRADE ROUTE',
            icon: Icons.route_rounded,
            accent: Colors.cyan.shade400,
          ),
          SizedBox(height: UiScale.spacing(6)),
          TradeRouteWidget(
            currentPort: port,
            currentSectorId: currentSectorId ?? player.currentSectorId,
            player: player,
            onPlayerUpdate: onPlayerUpdate,
            allSectors: allSectors,
            onExecute: _serviceRefused ? null : onExecuteTradeRoute,
          ),
          SizedBox(height: UiScale.spacing(24)),
          _sectionLabel(
            cs,
            'EXTRAS',
            icon: Icons.extension_rounded,
            accent: Colors.amber.shade400,
          ),
          SizedBox(height: UiScale.spacing(6)),
          LotteryWidget(player: player, onPlayerUpdate: onPlayerUpdate),
          SizedBox(height: UiScale.spacing(8)),
          _extrasSection(context, cs),
        ],
      ),
    );
  }

  /// Shown when the port refuses service because of hostile faction standing.
  /// Mirrors the refusal card in the Hardware Emporium.
  Widget _serviceRefusedCard(ColorScheme cs) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.block_rounded, size: 32, color: Colors.redAccent),
          const SizedBox(height: 8),
          const Text(
            'Service refused',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 6),
          Text(
            'This port will not serve you while your standing '
            'is $_portStanding (needs above ${Port.hostileServiceThreshold}). '
            'Trade, hail, or stop shooting at their faction first.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  /// Units-per-tap selector.
  ///
  /// Without this the port's 24-hour demand cycle is not a difficulty setting,
  /// it is a wall: a single port holding ~78,000 minerals of demand would take
  /// 78,000 taps to cash in. The selector is what makes the existing economy
  /// sink actually reachable.
  Widget _amountSelector(ColorScheme cs) {
    return Row(
      children: [
        Text(
          'UNITS/TAP',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: cs.onSurface.withValues(alpha: 0.5),
          ),
        ),
        const SizedBox(width: 8),
        for (final step in tradeAmountSteps) ...[
          _amountChip(
            cs,
            step == maxTradeAmount ? 'MAX' : '$step',
            tradeAmount == step,
            () => onTradeAmountChanged(step),
          ),
          const SizedBox(width: 4),
        ],
        const Spacer(),
        Flexible(
          child: Text(
            tradeAmount == maxTradeAmount
                ? 'sells/buys the full amount available'
                : 'sells/buys $tradeAmount per tap',
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              color: cs.onSurface.withValues(alpha: 0.45),
            ),
          ),
        ),
      ],
    );
  }

  Widget _amountChip(
      ColorScheme cs, String label, bool selected, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? cs.primary
              : cs.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? cs.primary : cs.onSurface.withValues(alpha: 0.15),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color:
                selected ? cs.onPrimary : cs.onSurface.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(
    ColorScheme cs,
    String text, {
    required IconData icon,
    required Color accent,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: BorderSide(color: accent.withValues(alpha: 0.85), width: 3),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: accent.withValues(alpha: 0.9)),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: accent.withValues(alpha: 0.95),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------

  Widget _headerBar(ThemeData theme, ColorScheme cs) {
    return Container(
      padding:
          EdgeInsets.symmetric(horizontal: 14, vertical: UiScale.spacing(12)),
      decoration: BoxDecoration(
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.12)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.store_rounded, size: 22, color: cs.tertiary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        port.name,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (port.portType != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        port.portType!,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: cs.onSurface.withValues(alpha: 0.4),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    HudPill(
                      text: (_portClassLabels[port.portClass] ?? 'unknown')
                          .toLowerCase(),
                      background: cs.onSurface.withValues(alpha: 0.06),
                      foreground: cs.onSurface.withValues(alpha: 0.6),
                    ),
                    if (port.ownerFaction != null) ...[
                      const SizedBox(width: 6),
                      HudPill(
                        text: port.ownerFaction!.displayName.toLowerCase(),
                        background: factionColor(port.ownerFaction!)
                            .withValues(alpha: 0.15),
                        foreground: factionColor(port.ownerFaction!),
                        bold: true,
                      ),
                    ],
                    if (port.isSecurityCompromised) ...[
                      const SizedBox(width: 6),
                      HudPill(
                        text: 'sabotaged',
                        background: Colors.orange.withValues(alpha: 0.15),
                        foreground: Colors.orange,
                        bold: true,
                      ),
                    ],
                  ],
                ),
                if (port.owner != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'owner: ${port.owner}',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurface.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: _headerButton(
              icon: Icons.menu_book_rounded,
              label: 'Codex',
              color: cs.primary,
              onPressed: onOpenHackCodex,
            ),
          ),
          if (port.portClass != PortClass.federal &&
              !player.ownsPort(port.name))
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: _headerButton(
                icon: Icons.shopping_cart_rounded,
                label: 'Buy port',
                color: cs.primary,
                onPressed: onBuyPort,
              ),
            ),
          if (!Port.isInSafeZone(player.currentSectorId) &&
              !player.ownsPort(port.name) &&
              port.defenseLevel > 0)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: _headerButton(
                icon: Icons.local_fire_department_rounded,
                label: 'Attack',
                color: Colors.red.shade400,
                onPressed: onAttackPort,
              ),
            ),
        ],
      ),
    );
  }

  Widget _headerButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 14, color: color),
      label: Text(label, style: TextStyle(fontSize: 11, color: color)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 28),
        side: BorderSide(color: color.withValues(alpha: 0.4)),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Stats strip
  // ---------------------------------------------------------------------

  Widget _statsStrip(ColorScheme cs, String mono) {
    final ratio = port.cashRatio;
    final pct = (ratio * 100).round();
    final cashColor = ratio < 0.7
        ? Colors.deepOrange
        : ratio < 1.3
            ? Colors.green
            : Colors.amber;
    final cashLabel = ratio < 0.7
        ? 'distressed'
        : ratio < 1.3
            ? 'healthy'
            : 'flush';

    final chips = <(String, String, Color?)>[
      ('credits', '${player.credits}', null),
      ('cargo', '${player.cargoUsed}/${player.maxCargo}', null),
      ('energy', '${player.energy}/${player.maxEnergy}', null),
      ('net worth', _formatCredits(port.netWorth), null),
      ('defense', '${port.defenseLevel}/4', null),
      ('cash', '$pct% $cashLabel', cashColor.shade300),
    ];

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.12)),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: EdgeInsets.symmetric(vertical: UiScale.spacing(10)),
      child: Row(
        children: [
          for (var i = 0; i < chips.length; i++) ...[
            if (i > 0)
              SizedBox(
                height: 28,
                child: VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: cs.onSurface.withValues(alpha: 0.1),
                ),
              ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    chips[i].$1,
                    style: TextStyle(
                      fontSize: 10,
                      color: cs.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    chips[i].$2,
                    style: TextStyle(
                      fontFamily: mono,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: chips[i].$3 ?? cs.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Trade table
  // ---------------------------------------------------------------------

  Widget _tradeTable(ColorScheme cs, String mono) {
    final cashRatio = port.cashRatio;
    final showPricingNote = (cashRatio - 1.0).abs() > 0.15;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showPricingNote || _ownerFeeRate > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                if (showPricingNote)
                  _noteChip(
                    cashRatio < 0.85
                        ? Icons.local_fire_department_rounded
                        : Icons.trending_up_rounded,
                    cashRatio < 0.85
                        ? 'Distressed pricing active'
                        : 'Premium pricing active',
                    cashRatio < 0.85
                        ? Colors.deepOrange.shade300
                        : Colors.amber.shade300,
                  ),
                if (_ownerFeeRate > 0)
                  _noteChip(
                    Icons.account_balance_wallet_rounded,
                    'Includes ${(_ownerFeeRate * 100).round()}% owner fee',
                    Colors.amber.shade400,
                  ),
              ],
            ),
          ),
        DataTableShell(
          zebra: true,
          headers: const [
            'commodity',
            'buy',
            'sell',
            'supply/dem',
            'hold',
            'actions'
          ],
          flexes: const [3, 1, 1, 2, 1, 3],
          headerAlignments: const [
            null,
            null,
            null,
            null,
            null,
            TextAlign.right
          ],
          itemCount: _commodities.length,
          rowBuilder: (context, i) => _tradeRow(cs, mono, _commodities[i]),
        ),
      ],
    );
  }

  Widget _noteChip(IconData icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
              fontSize: 11, color: color, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  Widget _tradeRow(ColorScheme cs, String mono, String commodity) {
    // Same standing-adjusted prices the trade action and _canBuy/_canSell
    // use, so the table cannot quote a different price from the one charged.
    final buyPrice =
        port.getEffectiveBuyPriceFor(commodity, standing: _portStanding);
    final sellPrice =
        port.getEffectiveSellPriceFor(commodity, standing: _portStanding);
    final icon = _commodityIcons[commodity] ?? Icons.shopping_cart_rounded;
    final label = _commodityLabels[commodity] ?? commodity;
    final amount = _playerAmount(commodity);
    final remainingSupply = _remainingSupply(commodity);
    final remainingDemand = _remainingDemand(commodity);

    String supplyDemandText;
    Color supplyDemandColor;
    if (port.sells(commodity)) {
      supplyDemandText = 'S $remainingSupply';
      supplyDemandColor =
          remainingSupply > 0 ? cs.onSurface.withValues(alpha: 0.6) : cs.error;
    } else if (port.buys(commodity)) {
      supplyDemandText = 'D $remainingDemand';
      supplyDemandColor =
          remainingDemand > 0 ? cs.onSurface.withValues(alpha: 0.6) : cs.error;
    } else {
      supplyDemandText = '—';
      supplyDemandColor = cs.onSurface.withValues(alpha: 0.4);
    }

    return Padding(
      padding:
          EdgeInsets.symmetric(horizontal: 10, vertical: UiScale.spacing(6)),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Icon(icon, size: 15, color: cs.primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              sellPrice > 0 ? sellPrice.toInt().toString() : '—',
              style: TextStyle(
                fontFamily: mono,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: sellPrice > 0
                    ? cs.error
                    : cs.onSurface.withValues(alpha: 0.3),
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              buyPrice > 0 ? buyPrice.toInt().toString() : '—',
              style: TextStyle(
                fontFamily: mono,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: buyPrice > 0
                    ? Colors.green
                    : cs.onSurface.withValues(alpha: 0.3),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              supplyDemandText,
              style: TextStyle(
                  fontFamily: mono, fontSize: 12, color: supplyDemandColor),
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              '$amount',
              style: TextStyle(
                fontFamily: mono,
                fontSize: 12,
                color: cs.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Expanded(
                  child: HoldButton(
                    enabled: _canSell(commodity),
                    onPressed: () => _sell(commodity),
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                    label: 'sell',
                    height: 28,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: HoldButton(
                    enabled: _canBuy(commodity),
                    onPressed: () => _buy(commodity),
                    backgroundColor: cs.primary,
                    foregroundColor: cs.onPrimary,
                    label: 'buy',
                    height: 28,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Extras
  // ---------------------------------------------------------------------

  Widget _extrasSection(BuildContext context, ColorScheme cs) {
    final isBanned = hackFailCount >= maxHackAttempts;
    final ownsThisPort = player.ownsPort(port.name);

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.12)),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _extrasRow(
            icon: isBanned ? Icons.block_rounded : Icons.security_rounded,
            iconColor: isBanned ? Colors.grey : cs.error,
            title: isBanned ? 'Port banned' : 'Hack port',
            trailing: isBanned
                ? _LiveBanCountdown(
                    banUntilTick: hackBannedUntilTick ??
                        player.portHackBannedUntilTick[port.name],
                    onExpired: onBanExpired,
                    color: cs.error.withValues(alpha: 0.6),
                  )
                : Text(
                    '${maxHackAttempts - hackFailCount}/$maxHackAttempts attempts',
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.error.withValues(alpha: 0.6),
                    ),
                  ),
            trailingColor: cs.error.withValues(alpha: 0.6),
            onTap: isBanned ? null : onHackPort,
            showDivider: true,
          ),
          _extrasRow(
            icon: Icons.flash_on_rounded,
            iconColor: Colors.orange,
            title: 'Steal resources',
            trailing: const Text(
              'jam security freq',
              style: TextStyle(fontSize: 11),
            ),
            trailingColor: Colors.orange.withValues(alpha: 0.6),
            onTap: onStealResources,
            showDivider: ownsThisPort,
          ),
          if (ownsThisPort)
            _extrasRow(
              icon: Icons.admin_panel_settings_rounded,
              iconColor: cs.primary,
              title: 'Port management',
              trailing: null,
              trailingColor: null,
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PortManagementScreen(
                      port: port,
                      player: player,
                      onPlayerUpdate: onPlayerUpdate,
                      onPortUpdated: onPortUpdated,
                    ),
                  ),
                );
              },
              showDivider: false,
            ),
        ],
      ),
    );
  }

  Widget _extrasRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required Widget? trailing,
    required Color? trailingColor,
    required VoidCallback? onTap,
    required bool showDivider,
  }) {
    final disabled = onTap == null;
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: 12, vertical: UiScale.spacing(11)),
            child: Row(
              children: [
                Icon(icon, size: 18, color: disabled ? Colors.grey : iconColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: disabled ? Colors.grey : null,
                    ),
                  ),
                ),
                if (trailing != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: trailing,
                  ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: Colors.grey.withValues(alpha: 0.6),
                ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(
              height: 1,
              thickness: 1,
              color: Colors.grey.withValues(alpha: 0.15)),
      ],
    );
  }
}

class _LiveBanCountdown extends StatefulWidget {
  const _LiveBanCountdown({
    required this.banUntilTick,
    required this.color,
    this.onExpired,
  });

  /// Game tick at which the ban lifts. Null = no ban. See `GameClock`.
  final int? banUntilTick;
  final Color color;
  final VoidCallback? onExpired;

  @override
  State<_LiveBanCountdown> createState() => _LiveBanCountdownState();
}

class _LiveBanCountdownState extends State<_LiveBanCountdown> {
  Timer? _timer;
  bool _didNotify = false;

  /// Ticks until the ban lifts. Zero means expired **or** no ban, which is the
  /// same thing to every caller.
  int get _remainingTicks => GameClock.remaining(widget.banUntilTick ?? -1);

  /// `23h 58m`, tick-granular.
  ///
  /// Deliberately not `23:58:31`. A tick is 30 seconds, so a seconds-resolution
  /// display would be inventing precision the deadline does not have — the value
  /// could only ever change once every 30 frames, and the last two digits would be
  /// a lie for 29 of them.
  String get _formatted {
    final ticks = _remainingTicks;
    if (ticks <= 0) return 'expired';
    return GameClock.format(ticks);
  }

  @override
  void initState() {
    super.initState();
    // Re-renders once a second so the ban clears promptly on a tick boundary
    // rather than only when something else forces a rebuild. The *string* it
    // renders only changes every 30 seconds, which is the deadline's real
    // resolution — see [_formatted].
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_remainingTicks == 0) {
        _timer?.cancel();
        _timer = null;
        if (!_didNotify) {
          _didNotify = true;
          widget.onExpired?.call();
        }
        setState(() {});
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _formatted,
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: 11,
        fontWeight: FontWeight.bold,
        color: widget.color,
      ),
    );
  }
}
