part of '../main.dart';

class Feed extends StatefulWidget {
  const Feed({super.key});
  @override
  State<Feed> createState() => _Feed();
}

class _Feed extends State<Feed> {
  List<dynamic> rows = [];
  String? error;
  bool busy = false;
  bool pendingRefresh = false;
  bool hasUnreadNotifications = false;
  RealtimeChannel? channel;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    load();
    loadUnreadNotifications();
    channel = Supabase.instance.client.channel(
      'feed-${DateTime.now().microsecondsSinceEpoch}',
    );
    for (final table in ['posts', 'likes', 'comments']) {
      channel!.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (payload) {
          debounce?.cancel();
          debounce = Timer(const Duration(milliseconds: 400), () {
            if (mounted) load();
          });
        },
      );
    }
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId != null) {
      channel!.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'notifications',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'recipient_id',
          value: userId,
        ),
        callback: (_) => loadUnreadNotifications(),
      );
    }
    channel!.subscribe();
  }

  @override
  void dispose() {
    debounce?.cancel();
    if (channel != null) Supabase.instance.client.removeChannel(channel!);
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    if (busy) {
      if (!more) pendingRefresh = true;
      return;
    }
    setState(() => busy = true);
    try {
      final r = await api.call(
        'GET',
        '/api/posts?offset=${more ? rows.length : 0}',
      );
      if (mounted) {
        setState(() {
          rows = more ? [...rows, ...r] : r;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (pendingRefresh) {
          pendingRefresh = false;
          unawaited(load());
        }
      }
    }
  }

  Future<void> action(Future<dynamic> Function() f) async {
    try {
      await f();
      await load();
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<void> loadUnreadNotifications() async {
    try {
      final result = Map<String, dynamic>.from(
        await api.call('GET', '/api/notifications/unread') as Map,
      );
      if (mounted) {
        setState(() => hasUnreadNotifications = result['has_unread'] == true);
      }
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<void> openNotifications() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const Notifications()),
    );
    if (mounted) unawaited(loadUnreadNotifications());
  }

  @override
  Widget build(BuildContext c) => RefreshIndicator(
    onRefresh: load,
    child: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Comunidad UPS',
                style: theme.textTheme.headlineSmall,
              ),
            ),
            IconButton(
              tooltip: 'Notificaciones',
              onPressed: openNotifications,
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.notifications_outlined),
                  if (hasUnreadNotifications)
                    Positioned(
                      right: -1,
                      top: -1,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          color: Color(0xff168cff),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
          ],
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null) Text(error!),
        if (!busy && rows.isEmpty) const Text('Publica tu primer resultado.'),
        for (final p in rows)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text(p['profiles']?['display_name'] ?? 'Usuario'),
                  subtitle: Text(formatReadableDateTime(p['created_at'])),
                ),
                networkImage(p['image_url']),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(p['caption']),
                ),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed:
                          () => action(
                            () => api.call(
                              p['liked'] == true ? 'DELETE' : 'PUT',
                              '/api/posts/${p['id']}/like',
                            ),
                          ),
                      icon: Icon(
                        p['liked'] == true
                            ? Icons.favorite
                            : Icons.favorite_border,
                      ),
                      label: Text('${p['likes_count']}'),
                    ),
                    TextButton.icon(
                      onPressed:
                          () => Navigator.push(
                            c,
                            MaterialPageRoute<void>(
                              builder: (c) => Comments(postId: p['id']),
                            ),
                          ),
                      icon: const Icon(Icons.comment_outlined),
                      label: Text('${p['comments_count']}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (rows.isNotEmpty)
          TextButton(
            onPressed: busy ? null : () => load(more: true),
            child: const Text('Cargar más'),
          ),
      ],
    ),
  );
}
