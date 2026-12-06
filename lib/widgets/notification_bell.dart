import 'dart:async';

import 'package:flutter/material.dart';

import '../services/cloud/ai_relay.dart';
import '../services/cloud/cloud_session.dart';
import '../services/cloud/troop_cloud.dart';
import '../theme/app_theme.dart';

/// The notification center's bell: how many answers from the troop
/// computer haven't been read, and a list of them when tapped. Hidden when
/// not signed in to a troop.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<AiJob>>(
      valueListenable: AiNotifications.instance.jobs,
      builder: (context, jobs, _) {
        if (!AiRelay.available) return const SizedBox.shrink();
        final unread = AiNotifications.instance.unread;
        return IconButton(
          tooltip: unread == 0
              ? 'Notifications'
              : 'Notifications ($unread new)',
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: Icon(
              unread > 0
                  ? Icons.notifications_active
                  : Icons.notifications_none,
            ),
          ),
          onPressed: () => showNotifications(context),
        );
      },
    );
  }
}

/// Opens the list of answers from the troop computer, and marks them read.
Future<void> showNotifications(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => const _NotificationList(),
  );
  final cloud = AiRelay.cloud;
  final troopId = AiRelay.troopId;
  if (cloud != null && troopId != null) {
    await AiNotifications.instance.markAllSeen(cloud, troopId);
  }
}

class _NotificationList extends StatelessWidget {
  const _NotificationList();

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (context, scroll) => ValueListenableBuilder<List<AiJob>>(
        valueListenable: AiNotifications.instance.jobs,
        builder: (context, jobs, _) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                'Notifications',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.scoutingDarkBlue,
                ),
              ),
            ),
            if (jobs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Nothing yet. Questions put on queue for the troop computer '
                  'show here, and their answers come here when it answers.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final job in jobs) _NotificationCard(job: job),
          ],
        ),
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.job});

  final AiJob job;

  String get _title => switch (job.status) {
    'done' => 'It answered your question. Here is the answer:',
    'failed' => "The troop computer couldn't answer your question.",
    'working' => 'The troop computer is working on your question.',
    _ => 'Waiting for the troop computer to come on.',
  };

  IconData get _icon => switch (job.status) {
    'done' => Icons.mark_chat_read_outlined,
    'failed' => Icons.error_outline,
    'working' => Icons.hourglass_top,
    _ => Icons.schedule,
  };

  @override
  Widget build(BuildContext context) {
    final fresh = job.finished && !job.seen;
    return Card(
      color: fresh ? const Color(0xFFEAF1FA) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(_icon, color: AppTheme.scoutingBlue),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _title,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    job.label,
                    style: const TextStyle(
                      fontStyle: FontStyle.italic,
                      color: AppTheme.scoutingDarkBlue,
                    ),
                  ),
                  if (job.status == 'done') ...[
                    const SizedBox(height: 8),
                    SelectableText(job.answer),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close, size: 20),
              onPressed: () {
                final cloud = AiRelay.cloud;
                final troopId = AiRelay.troopId;
                if (cloud != null && troopId != null) {
                  unawaited(
                    cloud.deleteAiJob(troopId, job.id).catchError((_) {}),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Pops up a message when an answer arrives while the app is open, with a
/// button to read it. Wraps the whole app.
class NotificationPopups extends StatefulWidget {
  const NotificationPopups({
    super.key,
    required this.messenger,
    required this.navigator,
    required this.child,
  });

  final GlobalKey<ScaffoldMessengerState> messenger;
  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  @override
  State<NotificationPopups> createState() => _NotificationPopupsState();
}

class _NotificationPopupsState extends State<NotificationPopups> {
  StreamSubscription<AiJob>? _arrived;

  @override
  void initState() {
    super.initState();
    CloudSession.instance.state.addListener(_follow);
    _follow();
    _arrived = AiNotifications.instance.arrived.stream.listen(_announce);
  }

  void _follow() {
    final session = CloudSession.instance;
    AiNotifications.instance.follow(
      session.cloud,
      session.cloud == null ? null : session.state.value.troop?.id,
    );
  }

  void _announce(AiJob job) {
    widget.messenger.currentState?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          job.status == 'done'
              ? 'It answered your question: "${job.label}"'
              : "The troop computer couldn't answer: \"${job.label}\"",
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        action: SnackBarAction(
          label: 'See answer',
          onPressed: () {
            final context = widget.navigator.currentContext;
            if (context != null) showNotifications(context);
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    CloudSession.instance.state.removeListener(_follow);
    _arrived?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
