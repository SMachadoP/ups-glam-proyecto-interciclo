part of '../main.dart';

class Notifications extends StatefulWidget {
  const Notifications({super.key});

  @override
  State<Notifications> createState() => _Notifications();
}

class _Notifications extends State<Notifications> {
  List<dynamic> rows = [];
  bool loading = false;
  bool pendingRefresh = false;
  bool moreAvailable = false;
  bool markingAll = false;
  String? error;
  RealtimeChannel? channel;

  @override
  void initState() {
    super.initState();
    load();
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId != null) {
      channel =
          Supabase.instance.client
              .channel('notifications-$userId')
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'notifications',
                filter: PostgresChangeFilter(
                  type: PostgresChangeFilterType.eq,
                  column: 'recipient_id',
                  value: userId,
                ),
                callback: (_) {
                  if (mounted) unawaited(load());
                },
              )
              .subscribe();
    }
  }

  @override
  void dispose() {
    if (channel != null) Supabase.instance.client.removeChannel(channel!);
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    if (loading) {
      if (!more) pendingRefresh = true;
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = List<dynamic>.from(
        await api.call(
              'GET',
              '/api/notifications?offset=${more ? rows.length : 0}',
            )
            as List,
      );
      if (mounted) {
        setState(() {
          rows = more ? [...rows, ...result] : result;
          moreAvailable = result.length == 30;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() => loading = false);
        if (pendingRefresh) {
          pendingRefresh = false;
          unawaited(load());
        }
      }
    }
  }

  Future<void> markRead(Map<String, dynamic> notification) async {
    final id = notification['id']?.toString();
    if (id == null || id.isEmpty || notification['read_at'] != null) return;
    try {
      await api.call('PATCH', '/api/notifications/$id/read', {});
      if (!mounted) return;
      setState(() {
        final index = rows.indexWhere((item) => item['id']?.toString() == id);
        if (index >= 0) {
          final updated = Map<String, dynamic>.from(rows[index] as Map);
          updated['read_at'] = DateTime.now().toUtc().toIso8601String();
          rows[index] = updated;
        }
      });
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<void> markAllRead() async {
    if (markingAll) return;
    setState(() => markingAll = true);
    try {
      await api.call('PATCH', '/api/notifications/read-all', {});
      if (mounted) {
        final now = DateTime.now().toUtc().toIso8601String();
        setState(() {
          rows =
              rows.map((item) {
                final updated = Map<String, dynamic>.from(item as Map);
                updated['read_at'] ??= now;
                return updated;
              }).toList();
        });
      }
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => markingAll = false);
    }
  }

  Future<void> openNotification(Map<String, dynamic> notification) async {
    await markRead(notification);
    if (!mounted) return;
    final type = notification['type']?.toString();
    if (type == 'post_like' || type == 'post_comment') {
      final postId = notification['post_id']?.toString();
      if (postId != null && postId.isNotEmpty) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => Comments(postId: postId)),
        );
      }
    } else if (type == 'forum_comment') {
      final forumPostId = notification['forum_post_id']?.toString();
      if (forumPostId != null && forumPostId.isNotEmpty) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder:
                (_) => ForumComments(
                  forumPostId: forumPostId,
                  title: 'Comentarios del foro',
                ),
          ),
        );
      }
    }
  }

  IconData iconFor(String? type) => switch (type) {
    'post_like' => Icons.favorite,
    'post_comment' => Icons.mode_comment_outlined,
    'achievement_unlocked' => Icons.auto_awesome,
    'forum_comment' => Icons.forum_outlined,
    _ => Icons.notifications_outlined,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Notificaciones'),
      actions: [
        TextButton(
          onPressed: markingAll ? null : markAllRead,
          child: Text(markingAll ? 'Guardando…' : 'Marcar todas leídas'),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!loading && rows.isEmpty && error == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Center(child: Text('Aún no tienes notificaciones.')),
            ),
          for (final item in rows)
            Builder(
              builder: (context) {
                final notification = Map<String, dynamic>.from(item as Map);
                final unread = notification['read_at'] == null;
                final actor =
                    notification['profiles']?['display_name']?.toString();
                return ListTile(
                  onTap: () => openNotification(notification),
                  leading: CircleAvatar(
                    backgroundColor:
                        unread
                            ? const Color(0xff102440)
                            : const Color(0xff101722),
                    child: Icon(
                      iconFor(notification['type']?.toString()),
                      color: unread ? const Color(0xff58b8ff) : Colors.white70,
                    ),
                  ),
                  title: Text(
                    notification['body']?.toString() ?? 'Notificación',
                    style: TextStyle(
                      fontWeight: unread ? FontWeight.w700 : FontWeight.normal,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if (actor != null && actor.isNotEmpty) actor,
                      formatReadableDateTime(notification['created_at']),
                    ].where((part) => part.isNotEmpty).join(' · '),
                  ),
                  trailing:
                      unread
                          ? const Icon(
                            Icons.circle,
                            size: 9,
                            color: Color(0xff168cff),
                          )
                          : null,
                );
              },
            ),
          if (moreAvailable)
            TextButton(
              onPressed: loading ? null : () => load(more: true),
              child: const Text('Cargar más'),
            ),
        ],
      ),
    ),
  );
}
