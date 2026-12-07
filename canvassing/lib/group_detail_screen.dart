import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'csv_export.dart';
import 'firestore_service.dart';
import 'group_editor_screen.dart';
import 'group_view.dart';
import 'map_widgets.dart';
import 'models.dart';
import 'widgets.dart';

/// Organizer's view of one house group: houses colored by result, progress,
/// assignment, and the answers collected at each door.
class GroupDetailScreen extends StatefulWidget {
  final String groupId;
  const GroupDetailScreen({super.key, required this.groupId});

  @override
  State<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends State<GroupDetailScreen> {
  late final Stream<HouseGroup?> _groupStream = Db.groupStream(widget.groupId);
  late final Stream<Map<String, HouseResult>> _resultsStream = Db.groupResults(
    widget.groupId,
  );

  void _showResult(HouseGroup group, House house, HouseResult? r) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        final textTheme = Theme.of(sheetContext).textTheme;
        final rows = <(String, String)>[
          if (r != null && r.outcome == Outcome.surveyed) ...[
            ('Name', r.name ?? '-'),
            ('Age', r.age?.toString() ?? '-'),
            ('Plans to vote', r.plansToVote ?? '-'),
            if ((r.notes ?? '').isNotEmpty) ('Notes', r.notes!),
          ],
          if (r != null) ...[
            ('Canvasser', group.canvasserLabel(r)),
            ('Visits', '${r.visits}'),
            if (r.updatedAt != null)
              (
                'Last update',
                '${MaterialLocalizations.of(sheetContext).formatMediumDate(r.updatedAt!)} '
                    '${MaterialLocalizations.of(sheetContext).formatTimeOfDay(TimeOfDay.fromDateTime(r.updatedAt!))}',
              ),
          ],
        ];
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HouseAddressText(
                  house: house,
                  maxLines: 2,
                  style: textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    HousePin(
                      color: outcomeColor(sheetContext, r?.outcome),
                      icon: outcomeIcon(r?.outcome),
                      size: 26,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      outcomeLabel(r?.outcome),
                      style: textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final (k, v) in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 110,
                          child: Text(
                            k,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Expanded(child: SelectableText(v)),
                      ],
                    ),
                  ),
                if (r != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await confirm(
                        sheetContext,
                        title: 'Clear this result?',
                        message: 'The door will show as not visited again. This cannot be undone.',
                        action: 'Clear',
                        destructive: true,
                      );
                      if (!ok) return;
                      await Db.clearResult(group.id, house.id);
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('Clear result'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _menu(
    String value,
    HouseGroup group,
    Map<String, HouseResult> results,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    switch (value) {
      case 'edit':
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => GroupEditorScreen(group: group)),
        );
      case 'export':
        await copyCsv(context, buildResultsCsv([group], {group.id: results}));
      case 'archive':
        await Db.setArchived(group.id, !group.isArchived);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              group.isArchived
                  ? 'Group restored. Canvassers can see it again.'
                  : 'Group archived. Canvassers no longer see it.',
            ),
          ),
        );
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Delete "${group.name}"?',
          message:
              'This deletes the group and all ${results.length} results recorded in it. '
              'Export first if you want to keep them.',
          action: 'Delete',
          destructive: true,
        );
        if (!ok) return;
        try {
          await Db.deleteGroup(group.id);
          navigator.pop();
          messenger.showSnackBar(
            const SnackBar(content: Text('Group deleted')),
          );
        } catch (e) {
          messenger.showSnackBar(
            SnackBar(content: Text('Could not delete: $e')),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<HouseGroup?>(
      stream: _groupStream,
      builder: (context, groupSnap) {
        if (groupSnap.hasError) {
          return Scaffold(
            appBar: AppBar(),
            body: MessageView(
              icon: Icons.error_outline,
              title: 'Could not load this group',
              message: '${groupSnap.error}',
            ),
          );
        }
        if (groupSnap.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final group = groupSnap.data;
        if (group == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const MessageView(
              icon: Icons.search_off,
              title: 'Group not found',
              message: 'This group may have been deleted.',
            ),
          );
        }

        return StreamBuilder<Map<String, HouseResult>>(
          stream: _resultsStream,
          builder: (context, resSnap) {
            final results = resSnap.data ?? const <String, HouseResult>{};
            return Scaffold(
              appBar: AppBar(
                title: Text(group.name),
                actions: [
                  IconButton(
                    tooltip: 'Edit houses',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _menu('edit', group, results),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) => _menu(v, group, results),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'export',
                        child: ListTile(
                          leading: Icon(Icons.content_copy_outlined),
                          title: Text('Copy as CSV'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'archive',
                        child: ListTile(
                          leading: Icon(
                            group.isArchived
                                ? Icons.unarchive_outlined
                                : Icons.archive_outlined,
                          ),
                          title: Text(group.isArchived ? 'Restore' : 'Archive'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          leading: Icon(Icons.delete_outline),
                          title: Text('Delete'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              body: GroupHousesView(
                group: group,
                results: results,
                onHouseTap: (h) => _showResult(group, h, results[h.id]),
                header: [
                  if (group.isArchived)
                    Card(
                      elevation: 0,
                      color: Theme.of(context).colorScheme.tertiaryContainer,
                      child: const ListTile(
                        leading: Icon(Icons.archive_outlined),
                        title: Text('Archived'),
                        subtitle: Text('Canvassers no longer see this group.'),
                      ),
                    ),
                  AssigneeField(
                    selectedIds: group.assigneeIds,
                    knownNames: group.assigneeNames,
                    onChanged: (users) => Db.setAssignees(group.id, users),
                  ),
                  if (group.instructions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.sticky_note_2_outlined),
                      title: const Text('Notes for canvassers'),
                      subtitle: Text(group.instructions),
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Copies a CSV to the clipboard and says how to use it. No preview: the
/// organizer just pastes it into a spreadsheet.
Future<void> copyCsv(BuildContext context, String csv) async {
  final messenger = ScaffoldMessenger.of(context);
  final rows = csv.isEmpty ? 0 : '\n'.allMatches(csv).length;
  await Clipboard.setData(ClipboardData(text: csv));
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          'Copied $rows ${rows == 1 ? 'row' : 'rows'}. '
          'Paste into Google Sheets or Excel.',
        ),
      ),
    );
}
