part of '../main.dart';

class Comments extends StatefulWidget {
  const Comments({super.key, required this.postId});
  final String postId;
  @override
  State<Comments> createState() => _Comments();
}

class _Comments extends State<Comments> {
  List<dynamic> rows = [];
  final text = TextEditingController();
  bool busy = false;
  bool loading = false, pendingRefresh = false;
  RealtimeChannel? channel;
  @override
  void initState() {
    super.initState();
    load();
    channel =
        Supabase.instance.client
            .channel('comments-${widget.postId}')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'comments',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'post_id',
                value: widget.postId,
              ),
              callback: (_) {
                if (mounted) load();
              },
            )
            .subscribe();
  }

  @override
  void dispose() {
    text.dispose();
    if (channel != null) Supabase.instance.client.removeChannel(channel!);
    super.dispose();
  }

  Future<void> load() async {
    if (loading) {
      pendingRefresh = true;
      return;
    }
    loading = true;
    try {
      final r = await api.call('GET', '/api/posts/${widget.postId}/comments');
      if (mounted) setState(() => rows = r);
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      loading = false;
      if (mounted && pendingRefresh) {
        pendingRefresh = false;
        unawaited(load());
      }
    }
  }

  Future<void> send() async {
    if (busy || text.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      await api.call('POST', '/api/posts/${widget.postId}/comments', {
        'body': text.text.trim(),
      });
      text.clear();
      await load();
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('Comentarios')),
    body: Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              for (final r in rows)
                ListTile(
                  title: Text(r['profiles']?['display_name'] ?? 'Usuario'),
                  subtitle: Text(r['body']),
                  trailing:
                      r['user_id'] ==
                              Supabase.instance.client.auth.currentUser?.id
                          ? IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              try {
                                await api.call(
                                  'DELETE',
                                  '/api/comments/${r['id']}',
                                );
                                await load();
                              } catch (e) {
                                if (c.mounted) message(c, e);
                              }
                            },
                          )
                          : null,
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: text,
                  maxLength: 1000,
                  decoration: const InputDecoration(labelText: 'Comentar'),
                ),
              ),
              IconButton(
                onPressed: busy ? null : send,
                icon: const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
