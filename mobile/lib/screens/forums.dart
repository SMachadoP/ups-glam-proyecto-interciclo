part of '../main.dart';

class Forums extends StatefulWidget {
  const Forums({super.key});

  @override
  State<Forums> createState() => _Forums();
}

class _Forums extends State<Forums> {
  List<dynamic> forums = [];
  List<dynamic> posts = [];
  String? selectedForum;
  String? error;
  bool loadingForums = false;
  bool loadingPosts = false;
  bool moreAvailable = false;
  bool posting = false;

  @override
  void initState() {
    super.initState();
    unawaited(loadForums());
  }

  Future<void> loadForums() async {
    if (loadingForums) return;
    setState(() {
      loadingForums = true;
      error = null;
    });
    try {
      final result = List<dynamic>.from(
        await api.call('GET', '/api/forums') as List,
      );
      if (!mounted) return;
      final selected =
          result.any((item) => item['id']?.toString() == selectedForum)
              ? selectedForum
              : result.isEmpty
              ? null
              : result.first['id']?.toString();
      setState(() {
        forums = result;
        selectedForum = selected;
        posts = [];
        moreAvailable = false;
      });
      if (selected != null) await loadPosts();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loadingForums = false);
    }
  }

  Future<void> loadPosts({bool more = false}) async {
    final forum = selectedForum;
    if (loadingPosts || forum == null) return;
    setState(() {
      loadingPosts = true;
      error = null;
    });
    try {
      final result = List<dynamic>.from(
        await api.call(
              'GET',
              '/api/forums/$forum/posts?offset=${more ? posts.length : 0}',
            )
            as List,
      );
      if (mounted) {
        setState(() {
          posts = more ? [...posts, ...result] : result;
          moreAvailable = result.length == 30;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loadingPosts = false);
    }
  }

  Future<void> selectForum(String forum) async {
    if (forum == selectedForum || loadingPosts) return;
    setState(() {
      selectedForum = forum;
      posts = [];
      moreAvailable = false;
    });
    await loadPosts();
  }

  Future<void> createPost() async {
    final forum = selectedForum;
    if (forum == null || posting) return;
    final title = TextEditingController();
    final body = TextEditingController();
    var invalid = false;
    Map<String, String>? values;
    try {
      values = await showDialog<Map<String, String>>(
        context: context,
        builder:
            (dialogContext) => StatefulBuilder(
              builder:
                  (context, setDialogState) => AlertDialog(
                    title: const Text('Nueva publicación'),
                    content: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextField(
                            controller: title,
                            maxLength: 120,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Título',
                            ),
                          ),
                          TextField(
                            controller: body,
                            maxLength: 2000,
                            minLines: 3,
                            maxLines: 6,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Escribe tu publicación',
                            ),
                          ),
                          if (invalid)
                            const Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Completa el título y el contenido.',
                                style: TextStyle(color: Colors.redAccent),
                              ),
                            ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cancelar'),
                      ),
                      FilledButton(
                        onPressed: () {
                          if (title.text.trim().isEmpty ||
                              body.text.trim().isEmpty) {
                            setDialogState(() => invalid = true);
                            return;
                          }
                          Navigator.pop(dialogContext, {
                            'title': title.text.trim(),
                            'body': body.text.trim(),
                          });
                        },
                        child: const Text('Publicar'),
                      ),
                    ],
                  ),
            ),
      );
    } finally {
      title.dispose();
      body.dispose();
    }
    if (!mounted || values == null) return;

    setState(() => posting = true);
    try {
      await api.call('POST', '/api/forums/$forum/posts', values);
      if (!mounted) return;
      message(context, 'Publicación compartida en el foro.');
      await loadPosts();
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => posting = false);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () => loadPosts(),
    child: ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Foros UPSGlam',
                style: theme.textTheme.headlineSmall,
              ),
            ),
            IconButton(
              tooltip: 'Actualizar foros',
              onPressed:
                  loadingForums || loadingPosts ? null : () => loadForums(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const Text(
          'Tablones públicos para compartir publicaciones, no son chats.',
          style: TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 12),
        if (loadingForums) const LinearProgressIndicator(),
        if (forums.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in forums)
                  Builder(
                    builder: (context) {
                      final forum = Map<String, dynamic>.from(item as Map);
                      final id = forum['id']?.toString() ?? '';
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(forum['name']?.toString() ?? 'Foro'),
                          selected: selectedForum == id,
                          onSelected:
                              loadingPosts ? null : (_) => selectForum(id),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        if (selectedForum != null)
          Builder(
            builder: (context) {
              final forum = forums
                  .map((item) => Map<String, dynamic>.from(item as Map))
                  .firstWhere(
                    (item) => item['id']?.toString() == selectedForum,
                    orElse: () => {},
                  );
              return Padding(
                padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
                child: Text(
                  forum['description']?.toString() ?? '',
                  style: theme.textTheme.bodyMedium,
                ),
              );
            },
          ),
        if (selectedForum != null)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: posting ? null : createPost,
              icon: const Icon(Icons.edit_outlined),
              label: Text(posting ? 'Publicando…' : 'Nueva publicación'),
            ),
          ),
        if (loadingPosts || posting) const LinearProgressIndicator(),
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton.icon(
            onPressed: loadingPosts ? null : () => loadPosts(),
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ],
        if (!loadingPosts && posts.isEmpty && error == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(
              child: Text('Aún no hay publicaciones en este foro.'),
            ),
          ),
        for (final item in posts)
          Builder(
            builder: (context) {
              final post = Map<String, dynamic>.from(item as Map);
              final author =
                  post['profiles']?['display_name']?.toString() ??
                  'Usuario UPS';
              return Card(
                margin: const EdgeInsets.only(top: 8),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 17,
                            backgroundColor: const Color(0xff102440),
                            child: Text(
                              author.trim().isEmpty
                                  ? 'U'
                                  : author
                                      .trim()
                                      .characters
                                      .first
                                      .toUpperCase(),
                              style: const TextStyle(color: Color(0xff58b8ff)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              author,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            formatReadableDateTime(post['created_at']),
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        post['title']?.toString() ?? '',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(post['body']?.toString() ?? ''),
                      if (post['image_url']?.toString().isNotEmpty == true) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: networkImage(post['image_url']?.toString()),
                        ),
                      ],
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed:
                            () => Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder:
                                    (_) => ForumComments(
                                      forumPostId: post['id'].toString(),
                                      title:
                                          post['title']?.toString() ?? 'Foro',
                                    ),
                              ),
                            ),
                        icon: const Icon(Icons.mode_comment_outlined),
                        label: Text(
                          '${post['comments_count'] ?? 0} comentarios',
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        if (moreAvailable)
          TextButton(
            onPressed: loadingPosts ? null : () => loadPosts(more: true),
            child: const Text('Cargar más'),
          ),
      ],
    ),
  );
}

class ForumComments extends StatefulWidget {
  const ForumComments({
    super.key,
    required this.forumPostId,
    required this.title,
  });

  final String forumPostId;
  final String title;

  @override
  State<ForumComments> createState() => _ForumComments();
}

class _ForumComments extends State<ForumComments> {
  final TextEditingController text = TextEditingController();
  List<dynamic> rows = [];
  bool loading = false;
  bool pendingRefresh = false;
  bool sending = false;
  RealtimeChannel? channel;

  @override
  void initState() {
    super.initState();
    load();
    channel =
        Supabase.instance.client
            .channel('forum-comments-${widget.forumPostId}')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'forum_comments',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'forum_post_id',
                value: widget.forumPostId,
              ),
              callback: (_) {
                if (mounted) unawaited(load());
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
      final result = await api.call(
        'GET',
        '/api/forum-posts/${widget.forumPostId}/comments',
      );
      if (mounted) setState(() => rows = List<dynamic>.from(result as List));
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
    final body = text.text.trim();
    if (sending || body.isEmpty) return;
    setState(() => sending = true);
    try {
      await api.call(
        'POST',
        '/api/forum-posts/${widget.forumPostId}/comments',
        {'body': body},
      );
      text.clear();
      await load();
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              if (loading) const LinearProgressIndicator(),
              if (rows.isEmpty && !loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Aún no hay comentarios.')),
                ),
              for (final item in rows)
                Builder(
                  builder: (context) {
                    final comment = Map<String, dynamic>.from(item as Map);
                    return ListTile(
                      title: Text(
                        comment['profiles']?['display_name'] ?? 'Usuario',
                      ),
                      subtitle: Text(comment['body']?.toString() ?? ''),
                      trailing:
                          comment['user_id'] ==
                                  Supabase.instance.client.auth.currentUser?.id
                              ? IconButton(
                                tooltip: 'Eliminar comentario',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  try {
                                    await api.call(
                                      'DELETE',
                                      '/api/forum-comments/${comment['id']}',
                                    );
                                    await load();
                                  } catch (e) {
                                    if (context.mounted) message(context, e);
                                  }
                                },
                              )
                              : null,
                    );
                  },
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: text,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      labelText: 'Escribe un comentario',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Enviar comentario',
                  onPressed: sending ? null : send,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
