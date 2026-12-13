import 'package:flutter/material.dart';

import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_knowledge_style.dart';

/// The pilot's log for the sector they are standing in: bookmark, tags,
/// mission marker, intel freshness, a note, and a rescan.
///
/// Compact and self-contained so the Sector View can mount it in all three
/// layouts with one line. It listens to [SectorKnowledgeService] itself rather
/// than making the whole sector screen rebuild for a bookmark toggle.
class SectorKnowledgeBar extends StatelessWidget {
  const SectorKnowledgeBar({
    super.key,
    required this.sector,
    this.fedSpaceEnd = 0,
  });

  final Sector sector;
  final int fedSpaceEnd;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final service = SectorKnowledgeService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final k = service[sector.id];
        final bookmarked = k?.bookmarked ?? false;
        final tags = k?.tags ?? const <SectorTag>{};
        final freshness =
            k?.freshnessAt(GameClock.tick) ?? IntelFreshness.unknown;
        final age = k?.intelAgeAt(GameClock.tick);
        return Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'SECTOR LOG',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.bold,
                    color: cs.onSurface.withValues(alpha: 0.55),
                  ),
                ),
                IntelFreshnessChip(
                  freshness: freshness,
                  ageLabel: age == null ? null : GameClock.format(age),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: bookmarked ? 'Remove bookmark' : 'Bookmark',
                  icon: Icon(
                    bookmarked ? Icons.bookmark : Icons.bookmark_border,
                    size: 18,
                    color: bookmarked ? const Color(0xFFFFC107) : null,
                  ),
                  onPressed: () => service.toggleBookmark(sector.id),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tags.contains(SectorTag.mission)
                      ? 'Clear mission marker'
                      : 'Mark as mission target',
                  icon: Icon(
                    tags.contains(SectorTag.mission)
                        ? Icons.flag
                        : Icons.outlined_flag,
                    size: 18,
                    color: tags.contains(SectorTag.mission)
                        ? SectorTag.mission.color
                        : null,
                  ),
                  onPressed: () =>
                      service.toggleTag(sector.id, SectorTag.mission),
                ),
                PopupMenuButton<SectorTag>(
                  tooltip: 'Tags',
                  onSelected: (tag) => service.toggleTag(sector.id, tag),
                  itemBuilder: (context) => [
                    for (final tag in SectorTag.values)
                      CheckedPopupMenuItem(
                        value: tag,
                        checked: tags.contains(tag),
                        child: Row(
                          children: [
                            Icon(tag.icon, size: 16, color: tag.color),
                            const SizedBox(width: 8),
                            Text(tag.label),
                          ],
                        ),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.label_outline_rounded,
                      size: 18,
                      color: tags.isEmpty ? null : tags.first.color,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Sector note',
                  icon: Icon(
                    (k?.notes.trim().isNotEmpty ?? false)
                        ? Icons.sticky_note_2
                        : Icons.sticky_note_2_outlined,
                    size: 18,
                  ),
                  onPressed: () => _editNote(context, k?.notes ?? ''),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Refresh intel from this sector',
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  onPressed: () {
                    service.recordScan(sector, fedSpaceEnd: fedSpaceEnd);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Sector intel refreshed.'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                ),
                if (tags.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      tags.map((t) => t.label).join(' · '),
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                if (k?.intel != null && k!.intel!.hasPort)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      '${k.intel!.portName ?? 'Port'} · def L${k.intel!.portDefenseLevel}'
                      '${k.intel!.ownedPort ? ' · owned' : ''}',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                if (k?.intel?.drones case final drones? when drones > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      '${compact(drones)} drones',
                      style:
                          const TextStyle(fontSize: 11, color: Colors.white70),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _editNote(BuildContext context, String initial) {
    return showDialog<void>(
      context: context,
      builder: (_) => _SectorNoteDialog(
        sectorId: sector.id,
        sectorName: sector.name,
        initial: initial,
      ),
    );
  }
}

/// A dialog that owns its controller.
///
/// The caller must not dispose it: the route is still animating out when the
/// `showDialog` future completes, and disposing under a popping `TextField`
/// throws mid-frame and leaks focus state into everything after it.
class _SectorNoteDialog extends StatefulWidget {
  const _SectorNoteDialog({
    required this.sectorId,
    required this.sectorName,
    required this.initial,
  });

  final int sectorId;
  final String sectorName;
  final String initial;

  @override
  State<_SectorNoteDialog> createState() => _SectorNoteDialogState();
}

class _SectorNoteDialogState extends State<_SectorNoteDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Note · ${widget.sectorName}'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        maxLength: 500,
        decoration: const InputDecoration(
          hintText: 'Good pair, danger, mission target…',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            SectorKnowledgeService.instance.setNotes(widget.sectorId, '');
            Navigator.pop(context);
          },
          child: const Text('Clear'),
        ),
        FilledButton(
          onPressed: () {
            SectorKnowledgeService.instance
                .setNotes(widget.sectorId, _ctrl.text);
            Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
