import 'package:flutter/material.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';

/// Shows the route from the player to [targetSectorId] and offers to fly it.
///
/// Returns true when the player pressed Travel, null/false otherwise. Shared by
/// every finder that lists distant sectors: two copies of this dialog would be
/// two places for the quoted energy to disagree with the warp it launches.
Future<bool?> showSectorPathDialog(
  BuildContext context, {
  required Player player,
  required List<Sector> sectors,
  required int targetSectorId,
  bool canTravel = true,
}) {
  final path = PathfindingService.findPath(
      sectors, player.currentSectorId, targetSectorId);
  if (path == null || path.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No route to that sector.')),
    );
    return Future.value(null);
  }

  final hops = path.length - 1;
  final energy = hops == 0 ? 0 : EnergyService.warpCost(player, hops: hops);
  final here = hops == 0;

  return showDialog<bool>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: Text(here
            ? 'Sector #$targetSectorId'
            : 'Path to Sector #$targetSectorId'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (here)
              const Text('You are already here.')
            else ...[
              Wrap(
                spacing: 2,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (var i = 0; i < path.length; i++) ...[
                    if (i > 0)
                      Icon(Icons.chevron_right_rounded,
                          size: 14, color: cs.onSurface.withValues(alpha: 0.4)),
                    Text('#${path[i]}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: i == path.length - 1
                              ? FontWeight.bold
                              : FontWeight.normal,
                        )),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text('$hops hop${hops == 1 ? '' : 's'} · $energy energy'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Close'),
          ),
          if (!here)
            FilledButton(
              onPressed: canTravel ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Travel'),
            ),
        ],
      );
    },
  );
}
