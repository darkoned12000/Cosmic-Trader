import 'package:flutter/material.dart';

import 'package:cosmic_trader/data/models/sector_knowledge.dart';

/// Presentation for the data-layer [SectorTag].
///
/// The colour and icon live here, not on the enum: the model has to stay
/// Flutter-free enough for storage, and a saved tag must not depend on how it
/// is drawn.
extension SectorTagStyle on SectorTag {
  Color get color => switch (this) {
        SectorTag.trade => const Color(0xFF4CAF50),
        SectorTag.danger => const Color(0xFFF44336),
        SectorTag.fuel => const Color(0xFF29B6F6),
        SectorTag.home => const Color(0xFFFFC107),
        SectorTag.mission => const Color(0xFFAB47BC),
        SectorTag.todo => const Color(0xFF9E9E9E),
      };

  IconData get icon => switch (this) {
        SectorTag.trade => Icons.swap_horiz_rounded,
        SectorTag.danger => Icons.warning_amber_rounded,
        SectorTag.fuel => Icons.local_gas_station_rounded,
        SectorTag.home => Icons.home_rounded,
        SectorTag.mission => Icons.flag_rounded,
        SectorTag.todo => Icons.checklist_rounded,
      };
}

/// Presentation for [IntelFreshness]: a traffic light with words attached.
extension IntelFreshnessStyle on IntelFreshness {
  Color get color => switch (this) {
        IntelFreshness.fresh => const Color(0xFF4CAF50),
        IntelFreshness.recent => const Color(0xFFFFC107),
        IntelFreshness.stale => const Color(0xFFFF7043),
        IntelFreshness.unknown => const Color(0xFF9E9E9E),
      };

  IconData get icon => switch (this) {
        IntelFreshness.fresh => Icons.verified_rounded,
        IntelFreshness.recent => Icons.history_rounded,
        IntelFreshness.stale => Icons.hourglass_bottom_rounded,
        IntelFreshness.unknown => Icons.help_outline_rounded,
      };
}

/// A small freshness badge: `● Fresh · 12m`.
class IntelFreshnessChip extends StatelessWidget {
  const IntelFreshnessChip({
    super.key,
    required this.freshness,
    this.ageLabel,
    this.compact = false,
  });

  final IntelFreshness freshness;
  final String? ageLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = compact
        ? freshness.label
        : [
            freshness.label,
            if (ageLabel != null && freshness != IntelFreshness.unknown)
              '· $ageLabel',
          ].join(' ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: freshness.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: freshness.color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(freshness.icon, size: 11, color: freshness.color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: freshness.color,
            ),
          ),
        ],
      ),
    );
  }
}
