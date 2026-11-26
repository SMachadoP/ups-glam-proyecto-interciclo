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
  RealtimeChannel? channel;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    load();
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

  @override
  Widget build(BuildContext c) => RefreshIndicator(
    onRefresh: load,
    child: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Comunidad UPS', style: theme.textTheme.headlineSmall),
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
                  subtitle: Text(p['created_at'] ?? ''),
                  trailing:
                      p['user_id'] ==
                              Supabase.instance.client.auth.currentUser?.id
                          ? PopupMenuButton<String>(
                            onSelected: (value) async {
                              if (value == 'delete') {
                                await action(
                                  () => api.call(
                                    'DELETE',
                                    '/api/posts/${p['id']}',
                                  ),
                                );
                              } else {
                                final caption = await ask(
                                  c,
                                  'Editar publicación',
                                  p['caption'],
                                  multiline: true,
                                );
                                if (caption != null && caption.isNotEmpty) {
                                  await action(
                                    () => api.call(
                                      'PATCH',
                                      '/api/posts/${p['id']}',
                                      {'caption': caption},
                                    ),
                                  );
                                }
                              }
                            },
                            itemBuilder:
                                (c) => [
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Editar'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Eliminar'),
                                  ),
                                ],
                          )
                          : null,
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
