import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'firestore_service.dart';
import 'group_view.dart';
import 'map_widgets.dart';
import 'models.dart';
import 'survey_form.dart';
import 'widgets.dart';

/// A canvasser works through an assigned group of houses in any order:
/// tap a door, then record the survey or what happened.
class CanvasserGroupScreen extends StatefulWidget {
  final String groupId;
  const CanvasserGroupScreen({super.key, required this.groupId});

  @override
  State<CanvasserGroupScreen> createState() => _CanvasserGroupScreenState();
}

class _CanvasserGroupScreenState extends State<CanvasserGroupScreen> {
  late final Stream<HouseGroup?> _groupStream = Db.groupStream(widget.groupId);
  late final Stream<Map<String, HouseResult>> _resultsStream = Db.groupResults(
    widget.groupId,
  );

  Future<void> _openHouse(
    HouseGroup group,
    House house,
    HouseResult? existing,
  ) async {
    final action = await showModalBottomSheet<_DoorAction>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _DoorSheet(
        house: house,
        existing: existing,
        recordedBy: existing == null ? null : group.canvasserLabel(existing),
      ),
    );
    if (!mounted || action == null) return;

    switch (action) {
      case _RecordOutcome(outcome: Outcome.surveyed):
        final answers = await showModalBottomSheet<SurveyAnswers>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          constraints: const BoxConstraints(maxWidth: 560),
          builder: (_) => SurveyForm(
            house: house,
            existing: existing?.outcome == Outcome.surveyed ? existing : null,
          ),
        );
        if (!mounted || answers == null) return;
        await _save(group, house, Outcome.surveyed, answers);
      case _RecordOutcome(:final outcome):
        await _save(group, house, outcome, null);
      case _ClearResult():
        await _clear(group, house, existing);
      case _Directions():
        await _directions(house);
    }
  }

  Future<void> _save(
    HouseGroup group,
    House house,
    Outcome outcome,
    SurveyAnswers? answers,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Don't wait on the server: Firestore saves locally first and syncs
      // when there's signal, so canvassers can keep going offline.
      final pending = Db.saveResult(
        group: group,
        house: house,
        outcome: outcome,
        answers: answers,
      );
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Saved: ${outcome.label}')));
      await pending;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }

  Future<void> _clear(
    HouseGroup group,
    House house,
    HouseResult? existing,
  ) async {
    if (existing == null) return;
    final ok = await confirm(
      context,
      title: 'Clear this door?',
      message:
          'Removes "${existing.outcome.label}" so the door shows as not visited.',
      action: 'Clear',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Db.clearResult(group.id, house.id);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not clear: $e')));
    }
  }

  Future<void> _directions(House house) async {
    final p = house.point;
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&travelmode=walking'
      '&destination=${p.latitude},${p.longitude}',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open a maps app')),
      );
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
              icon: Icons.lock_outline,
              title: 'Group unavailable',
              message:
                  'You may no longer be assigned to this group.\n\n${groupSnap.error}',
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
              appBar: AppBar(title: Text(group.name)),
              body: GroupHousesView(
                group: group,
                results: results,
                useLocation: true,
                initialFilter: HouseFilter.todo,
                onHouseTap: (h) => _openHouse(group, h, results[h.id]),
                header: [
                  if (group.instructions.isNotEmpty)
                    Card(
                      elevation: 0,
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: ListTile(
                        leading: const Icon(Icons.sticky_note_2_outlined),
                        title: const Text('Notes from your organizer'),
                        subtitle: Text(group.instructions),
                      ),
                    ),
                  if (group.assigneeIds.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.group_outlined, size: 18),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Shared with ${group.assigneeIds.length - 1} '
                              'other canvasser${group.assigneeIds.length == 2 ? '' : 's'}. '
                              'Their doors update here live.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// The sheet shown when a canvasser taps a door.
// ---------------------------------------------------------------------------

sealed class _DoorAction {
  const _DoorAction();
}

class _RecordOutcome extends _DoorAction {
  final Outcome outcome;
  const _RecordOutcome(this.outcome);
}

class _ClearResult extends _DoorAction {
  const _ClearResult();
}

class _Directions extends _DoorAction {
  const _Directions();
}

class _DoorSheet extends StatelessWidget {
  final House house;
  final HouseResult? existing;

  /// Name of whoever recorded [existing].
  final String? recordedBy;

  const _DoorSheet({
    required this.house,
    required this.existing,
    this.recordedBy,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final e = existing;

    Widget outcomeButton(Outcome o) => OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: outcomeColor(context, o),
        side: BorderSide(color: outcomeColor(context, o).withAlpha(120)),
      ),
      onPressed: () => Navigator.pop(context, _RecordOutcome(o)),
      icon: Icon(outcomeIcon(o)),
      label: Text(o.shortLabel),
    );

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
            if (e != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: outcomeColor(context, e.outcome).withAlpha(30),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        outcomeIcon(e.outcome),
                        color: outcomeColor(context, e.outcome),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${e.outcome.label}'
                          '${e.name != null ? ' · ${e.name}' : ''}\n'
                          'By ${recordedBy ?? e.canvasserEmail}'
                          '${e.visits > 1 ? ' · ${e.visits} visits' : ''}',
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            Navigator.pop(context, const _ClearResult()),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.pop(
                context,
                const _RecordOutcome(Outcome.surveyed),
              ),
              icon: const Icon(Icons.assignment_outlined),
              label: Text(
                e?.outcome == Outcome.surveyed
                    ? 'Edit survey'
                    : 'Someone answered: start survey',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Or record what happened',
              style: textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: outcomeButton(Outcome.notHome)),
                const SizedBox(width: 8),
                Expanded(child: outcomeButton(Outcome.comeBack)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: outcomeButton(Outcome.declined)),
                const SizedBox(width: 8),
                Expanded(child: outcomeButton(Outcome.moved)),
              ],
            ),
            const SizedBox(height: 8),
            outcomeButton(Outcome.inaccessible),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => Navigator.pop(context, const _Directions()),
              icon: const Icon(Icons.directions_walk),
              label: const Text('Walking directions'),
            ),
          ],
        ),
      ),
    );
  }
}
