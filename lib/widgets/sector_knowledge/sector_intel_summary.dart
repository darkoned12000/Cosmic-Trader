import 'package:flutter/material.dart';

import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_knowledge_style.dart';

/// The stored intel for one sector, rendered the same wherever it is shown.
///
/// One widget rather than a copy per screen: the Galaxy Map, the Navigation
/// Computer and the Sector View all answer "what did I know about this place,
/// and when", and three renderings would drift the moment a field is added.
///
/// Stored intel prices are captured at neutral standing. When [player] is
/// supplied the quoted prices are re-priced with the pilot's current standing
/// toward the port's owner faction — the same adjustment `PortQuote.intel`
/// applies for the Trade Finder — so the Port Report and the finder agree.
class SectorIntelSummary extends StatelessWidget {
  const SectorIntelSummary({
    super.key,
    required this.knowledge,
    this.player,
    this.showPrices = true,
    this.showFreshness = true,
  });

  final SectorKnowledge knowledge;
  final Player? player;
  final bool showPrices;
  final bool showFreshness;

  static int _standingFor(SectorIntel intel, Player? player) {
    if (player == null) return 0;
    final ownerName = intel.portOwnerFaction;
    if (ownerName == null) return 0;
    for (final faction in FactionClass.values) {
      if (faction.name == ownerName) return player.factionStandingWith(faction);
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final intel = knowledge.intel;
    final age = knowledge.intelAgeAt(GameClock.tick);
    final freshness = knowledge.freshnessAt(GameClock.tick);

    if (intel == null) {
      return Row(
        children: [
          Icon(Icons.info_outline_rounded,
              size: 14, color: cs.onSurface.withValues(alpha: 0.4)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              knowledge.visited
                  ? 'Visited, but no intel was recorded for this sector.'
                  : 'No intel recorded. Fly here to see what it holds.',
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ),
        ],
      );
    }

    final portClass = intel.portClassValue;
    final commodities =
        {...intel.buyPrices.keys, ...intel.sellPrices.keys}.toList()..sort();
    final standing = _standingFor(intel, player);
    final sellMultiplier = Port.standingBuyMultiplier(standing);
    final buyMultiplier = Port.standingSellMultiplier(standing);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showFreshness)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IntelFreshnessChip(
                  freshness: freshness,
                  ageLabel: age == null ? null : GameClock.format(age),
                ),
                if (knowledge.scannedTick != null)
                  Text(
                    'scanned',
                    style: TextStyle(
                      fontSize: 10,
                      color: cs.onSurface.withValues(alpha: 0.45),
                    ),
                  ),
                Text(
                  'seen ${knowledge.lastSeenTick ?? 0}',
                  style: TextStyle(
                    fontSize: 10,
                    color: cs.onSurface.withValues(alpha: 0.35),
                  ),
                ),
              ],
            ),
          ),
        if (intel.hasPort) ...[
          _row(
            cs,
            Icons.store_rounded,
            intel.portName ?? 'Port',
            trailing: portClass == null
                ? null
                : _pill(
                    cs, _portClassLabel(portClass), _portClassColor(portClass)),
          ),
          _row(
            cs,
            Icons.shield_outlined,
            'Defenses L${intel.portDefenseLevel}'
            '${intel.ownedPort ? ' · owned' : ' · unowned'}'
            '${intel.hardwareEmporium ? ' · hardware' : ''}',
          ),
          if (intel.portOwner != null)
            _row(cs, Icons.person_outline_rounded, 'Owner: ${intel.portOwner}'),
        ] else
          _row(cs, Icons.store_mall_directory_outlined, 'No port'),
        if (showPrices && intel.hasPort && commodities.isNotEmpty) ...[
          const SizedBox(height: 4),
          for (final c in commodities)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      c,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (intel.sellPrices[c] case final p?)
                    SizedBox(
                      width: 78,
                      child: Text(
                        '${compact((p * sellMultiplier).round())} cr',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.red.shade300,
                        ),
                      ),
                    ),
                  if (intel.buyPrices[c] case final p?)
                    SizedBox(
                      width: 78,
                      child: Text(
                        '${compact((p * buyMultiplier).round())} cr',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.green.shade300,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'red = port sells (you buy) · green = port buys (you sell)',
              style: TextStyle(
                fontSize: 9,
                color: cs.onSurface.withValues(alpha: 0.4),
              ),
            ),
          ),
        ],
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            if (intel.navHaz) _pill(cs, 'Nav hazard', Colors.orange),
            if (intel.anomaly != null)
              _pill(cs, intel.anomaly!, Colors.deepOrange),
            if (intel.fedSpace) _pill(cs, 'FedSpace', cs.primary),
            if (intel.npcCount > 0)
              _pill(
                cs,
                '${intel.npcCount} NPC${intel.npcCount == 1 ? '' : 's'}'
                '${intel.pirateCount > 0 ? ' (${intel.pirateCount} pirate)' : ''}',
                Colors.amber,
              ),
            if (intel.planetCount > 0)
              _pill(
                  cs,
                  '${intel.planetCount} world${intel.planetCount == 1 ? '' : 's'}',
                  Colors.brown),
            if (intel.drones > 0)
              _pill(
                cs,
                '${compact(intel.drones)} drones'
                '${intel.droneOwner != null ? ' (${intel.droneOwner})' : ''}'
                '${intel.droneStance != null ? ' · ${intel.droneStance}' : ''}',
                Colors.white,
              ),
          ],
        ),
      ],
    );
  }

  static Widget _row(ColorScheme cs, IconData icon, String text,
      {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 14, color: cs.onSurface.withValues(alpha: 0.5)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 6), trailing],
        ],
      ),
    );
  }

  static Widget _pill(ColorScheme cs, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  static String _portClassLabel(PortClass c) => switch (c) {
        PortClass.federal => 'Federal',
        PortClass.free => 'Free',
        PortClass.independent => 'Independent',
        PortClass.hardwareEmporium => 'Hardware',
      };

  static Color _portClassColor(PortClass c) => switch (c) {
        PortClass.federal => Colors.blue,
        PortClass.free => Colors.green,
        PortClass.independent => Colors.orange,
        PortClass.hardwareEmporium => Colors.deepPurpleAccent,
      };
}
