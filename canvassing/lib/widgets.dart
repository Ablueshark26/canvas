import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'firestore_service.dart';
import 'map_widgets.dart';
import 'models.dart';

/// Centered icon + title + message, used for empty and error states.
class MessageView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const MessageView({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: scheme.outline),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// Little gray bar at the top of draggable sheets.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.outlineVariant,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// Rounded surface used for draggable sheets over a map.
class MapSheet extends StatelessWidget {
  final double initial;
  final double min;
  final double max;
  final List<Widget> Function(BuildContext context) children;

  const MapSheet({
    super.key,
    required this.children,
    this.initial = 0.36,
    this.min = 0.14,
    this.max = 0.92,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DraggableScrollableSheet(
      initialChildSize: initial,
      minChildSize: min,
      maxChildSize: max,
      builder: (context, controller) => Material(
        elevation: 8,
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          controller: controller,
          padding: const EdgeInsets.only(bottom: 32),
          children: [const SheetHandle(), ...children(context)],
        ),
      ),
    );
  }
}

/// Progress bar split into colored segments by outcome.
class OutcomeProgressBar extends StatelessWidget {
  final GroupStats stats;
  final double height;

  const OutcomeProgressBar({super.key, required this.stats, this.height = 10});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: stats.total == 0
            ? ColoredBox(color: scheme.surfaceContainerHighest)
            : Row(
                // Stretch: the segments have no child of their own, so
                // without this they collapse to zero height.
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final o in Outcome.values)
                    if ((stats.byOutcome[o] ?? 0) > 0)
                      Expanded(
                        flex: stats.byOutcome[o]!,
                        child: ColoredBox(color: outcomeColor(context, o)),
                      ),
                  if (stats.remaining > 0)
                    Expanded(
                      flex: stats.remaining,
                      child: ColoredBox(color: scheme.surfaceContainerHighest),
                    ),
                ],
              ),
      ),
    );
  }
}

/// Chips summarizing outcome counts.
class OutcomeChips extends StatelessWidget {
  final GroupStats stats;
  const OutcomeChips({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final o in Outcome.values)
          if ((stats.byOutcome[o] ?? 0) > 0)
            _CountTag(
              color: outcomeColor(context, o),
              count: stats.byOutcome[o]!,
              label: o.shortLabel.toLowerCase(),
            ),
        if (stats.remaining > 0)
          _CountTag(
            color: outcomeColor(context, null),
            count: stats.remaining,
            label: 'to go',
            hollow: true,
          ),
      ],
    );
  }
}

/// "● 10 surveyed": a colored dot, a count and a word. Plain text with a
/// thin outline, so a row of them reads like a tally rather than buttons.
class _CountTag extends StatelessWidget {
  final Color color;
  final int count;
  final String label;
  final bool hollow;

  const _CountTag({
    required this.color,
    required this.count,
    required this.label,
    this.hollow = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: hollow ? null : color,
              shape: BoxShape.circle,
              border: hollow ? Border.all(color: color, width: 1.5) : null,
            ),
          ),
          const SizedBox(width: 6),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$count ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: label),
              ],
            ),
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// Big number with a caption, for stat rows. [icon] is accepted for older
/// callers but no longer drawn: a number reads faster without one.
class StatTile extends StatelessWidget {
  final String value;
  final String label;
  final IconData? icon;
  final Color? color;

  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.icon,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(color: color ?? scheme.onSurface, height: 1.1),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Avatar button in the app bar: who is signed in, change display name,
/// log out.
class UserMenuButton extends StatelessWidget {
  final AppUser user;
  const UserMenuButton({super.key, required this.user});

  Future<void> _editName(BuildContext context) async {
    final controller = TextEditingController(text: user.displayName ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Name shown to your team',
          ),
          onSubmitted: (v) => Navigator.pop(dialogContext, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    try {
      await Db.updateDisplayName(name);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: 'Account menu',
      icon: CircleAvatar(
        radius: 17,
        backgroundColor: scheme.primary,
        child: Text(
          user.initials,
          style: TextStyle(
            color: scheme.onPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
      onSelected: (value) {
        if (value == 'logout') FirebaseAuth.instance.signOut();
        if (value == 'name') _editName(context);
        if (value == 'delete') {
          showDialog<void>(
            context: context,
            builder: (_) => DeleteAccountDialog(user: user),
          );
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          enabled: false,
          child: Text(
            '${user.label}\n${user.displayName != null ? '${user.email}\n' : ''}${user.roleLabel}',
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'name',
          child: ListTile(
            leading: Icon(Icons.badge_outlined),
            title: Text('Edit name'),
          ),
        ),
        const PopupMenuItem(
          value: 'logout',
          child: ListTile(leading: Icon(Icons.logout), title: Text('Log out')),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            leading: Icon(
              Icons.person_remove_outlined,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              'Delete account',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
      ],
    );
  }
}

/// Permanently deletes the signed-in account after asking for the
/// password again. Required by the App Store and Google Play for any app
/// that lets people create an account.
class DeleteAccountDialog extends StatefulWidget {
  final AppUser user;
  const DeleteAccountDialog({super.key, required this.user});

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your password to confirm.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Db.deleteMyAccount(_password.text);
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Your account has been deleted.')),
      );
      // Signing out happens on its own: the sign-in no longer exists.
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e.code) {
          'wrong-password' ||
          'invalid-credential' => 'That password is not right.',
          'too-many-requests' => 'Too many tries. Wait a few minutes.',
          'network-request-failed' => 'No connection. Try again when online.',
          _ => e.message ?? 'Could not delete the account.',
        };
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not delete the account: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final organizer = widget.user.role == UserRole.organizer;
    return AlertDialog(
      title: const Text('Delete your account?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This removes your sign-in, your name and your email, and takes '
              'you off any groups. It can\'t be undone.',
            ),
            const SizedBox(height: 10),
            Text(
              organizer
                  ? 'Groups and results stay for the rest of your team. If '
                        'you are the only organizer, make sure someone else '
                        'has an organizer account first.'
                  : 'Doors you already recorded stay with your organizer, '
                        'but no longer show who knocked them.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              enabled: !_busy,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Password',
                helperText: 'For ${widget.user.email}',
                errorText: _error,
                errorMaxLines: 3,
              ),
              onSubmitted: (_) => _busy ? null : _delete(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(80, 40),
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _busy ? null : _delete,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Delete account'),
        ),
      ],
    );
  }
}

/// Shows who is assigned and opens a checklist of canvassers to change it.
class AssigneeField extends StatelessWidget {
  final List<String> selectedIds;
  final Map<String, String> knownNames;
  final ValueChanged<List<AppUser>> onChanged;

  const AssigneeField({
    super.key,
    required this.selectedIds,
    required this.onChanged,
    this.knownNames = const {},
  });

  @override
  Widget build(BuildContext context) {
    final text = selectedIds.isEmpty
        ? 'Unassigned'
        : [for (final id in selectedIds) knownNames[id] ?? 'Canvasser']
              .join(', ');
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final picked = await showDialog<List<AppUser>>(
          context: context,
          builder: (_) => _AssigneeDialog(initial: selectedIds.toSet()),
        );
        if (picked != null) onChanged(picked);
      },
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Who is knocking these doors',
          suffixIcon: Icon(Icons.arrow_drop_down),
        ),
        child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _AssigneeDialog extends StatefulWidget {
  final Set<String> initial;
  const _AssigneeDialog({required this.initial});

  @override
  State<_AssigneeDialog> createState() => _AssigneeDialogState();
}

class _AssigneeDialogState extends State<_AssigneeDialog> {
  late final Stream<List<AppUser>> _stream = Db.canvassers();
  late final Set<String> _selected = {...widget.initial};
  List<AppUser> _all = const [];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Assign canvassers'),
      contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
      content: SizedBox(
        width: 380,
        height: 360,
        child: StreamBuilder<List<AppUser>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(
                child: Text('Could not load canvassers.\n${snap.error}'),
              );
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            _all = snap.data!;
            if (_all.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No canvassers have signed up yet. Ask your team to create '
                    'an account and choose "Canvasser".',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView(
              children: [
                for (final u in _all)
                  CheckboxListTile(
                    value: _selected.contains(u.uid),
                    title: Text(u.label),
                    subtitle: u.displayName != null ? Text(u.email) : null,
                    secondary: CircleAvatar(child: Text(u.initials)),
                    onChanged: (v) => setState(() {
                      v == true
                          ? _selected.add(u.uid)
                          : _selected.remove(u.uid);
                    }),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(_selected.clear),
          child: const Text('Clear'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
          onPressed: () => Navigator.pop(context, [
            for (final u in _all)
              if (_selected.contains(u.uid)) u,
          ]),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

/// Yes / no confirmation. Returns true when confirmed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Confirm',
  bool destructive = false,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(80, 40),
            backgroundColor: destructive ? scheme.error : null,
            foregroundColor: destructive ? scheme.onError : null,
          ),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}
