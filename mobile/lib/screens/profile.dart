part of '../main.dart';

class Profile extends StatefulWidget {
  const Profile({super.key});
  @override
  State<Profile> createState() => _Profile();
}

class _Profile extends State<Profile> {
  final name = TextEditingController(), bio = TextEditingController();
  final ImagePicker picker = ImagePicker();
  List<dynamic> posts = [];
  List<dynamic> filters = [];
  final Set<String> updatingPosts = {};
  String savedName = '', savedBio = '';
  String? avatarUrl;
  bool loading = false,
      busy = false,
      editing = false,
      loadingFilters = false,
      filtersLoaded = false,
      pendingRefresh = false,
      updatingAvatar = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    name.dispose();
    bio.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (loading) {
      pendingRefresh = true;
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final results = await Future.wait([
        api.call('GET', '/api/me'),
        api.call('GET', '/api/me/posts'),
      ]);
      final profile = Map<String, dynamic>.from(results[0] as Map);
      if (mounted) {
        setState(() {
          savedName = profile['display_name']?.toString() ?? 'Usuario UPS';
          savedBio = profile['bio']?.toString() ?? '';
          avatarUrl = profile['avatar_url']?.toString();
          name.text = savedName;
          bio.text = savedBio;
          posts = results[1] as List<dynamic>;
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

  Future<void> loadFilterCatalog() async {
    if (filtersLoaded || loadingFilters) return;
    setState(() => loadingFilters = true);
    try {
      final result = List<dynamic>.from(
        await api.call('GET', '/api/filters') as List,
      );
      if (mounted) {
        setState(() {
          filters = result;
          filtersLoaded = true;
        });
      }
    } finally {
      if (mounted) setState(() => loadingFilters = false);
    }
  }

  Future<void> editPostFilter(Map<String, dynamic> post) async {
    final postId = post['id']?.toString();
    final originalJobId = post['job_id']?.toString();
    if (postId == null ||
        postId.isEmpty ||
        originalJobId == null ||
        originalJobId.isEmpty ||
        updatingPosts.contains(postId) ||
        loadingFilters) {
      return;
    }
    try {
      await loadFilterCatalog();
      if (!mounted) return;
      final currentFilter = post['filter_id']?.toString();
      final selectedFilter = await showModalBottomSheet<String>(
        context: context,
        builder:
            (context) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Text(
                      'Cambiar filtro de la publicación',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  for (final item in filters)
                    Builder(
                      builder: (context) {
                        final filter = Map<String, dynamic>.from(item as Map);
                        final id = filter['id']?.toString() ?? '';
                        final isCurrent = id == currentFilter;
                        return ListTile(
                          leading: Icon(
                            isCurrent
                                ? Icons.check_circle
                                : Icons.auto_awesome_outlined,
                            color: const Color(0xff58b8ff),
                          ),
                          title: Text(filter['name']?.toString() ?? 'Filtro'),
                          subtitle:
                              isCurrent ? const Text('Filtro actual') : null,
                          enabled: id.isNotEmpty && !isCurrent,
                          onTap: () => Navigator.pop(context, id),
                        );
                      },
                    ),
                ],
              ),
            ),
      );
      if (!mounted || selectedFilter == null) return;

      setState(() => updatingPosts.add(postId));
      final sourceJob = Map<String, dynamic>.from(
        await api.call('GET', '/api/jobs/$originalJobId') as Map,
      );
      final originalUrl = sourceJob['original_url']?.toString();
      if (originalUrl == null || originalUrl.isEmpty) {
        throw Exception(
          'No se encontró la imagen original de esta publicación.',
        );
      }
      final original = await http
          .get(Uri.parse(originalUrl))
          .timeout(const Duration(seconds: 60));
      if (original.statusCode != 200 || original.bodyBytes.isEmpty) {
        throw Exception('No se pudo descargar la imagen original.');
      }
      final accepted = await api.process(
        original.bodyBytes,
        selectedFilter,
        fixedFilterParameters(selectedFilter),
        256,
      );
      final requestId = accepted['request_id']?.toString();
      if (requestId == null || requestId.isEmpty) {
        throw Exception(
          'El backend no devolvió el identificador de solicitud.',
        );
      }
      final completed = await waitForCompletedJob(requestId);
      await api.call('PATCH', '/api/posts/$postId/job', {'job_id': requestId});
      if (mounted) {
        setState(() {
          final index = posts.indexWhere(
            (item) => item['id']?.toString() == postId,
          );
          if (index >= 0) {
            final updated = Map<String, dynamic>.from(posts[index] as Map);
            updated['job_id'] = requestId;
            updated['filter_id'] = selectedFilter;
            updated['image_url'] = completed['result_url'];
            posts[index] = updated;
          }
        });
        message(context, 'Filtro actualizado en la publicación.');
        await load();
      }
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted && postId.isNotEmpty) {
        setState(() => updatingPosts.remove(postId));
      }
    }
  }

  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await api.call('PATCH', '/api/me', {
        'display_name': name.text.trim(),
        'bio': bio.text.trim(),
      });
      if (mounted) {
        setState(() {
          savedName = name.text.trim();
          savedBio = bio.text.trim();
          editing = false;
        });
        message(context, 'Perfil guardado.');
      }
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> changeAvatar() async {
    if (updatingAvatar) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder:
          (context) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Elegir de la galería'),
                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),
                ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text('Tomar una foto'),
                  onTap: () => Navigator.pop(context, ImageSource.camera),
                ),
              ],
            ),
          ),
    );
    if (!mounted || source == null) return;

    try {
      final selected = await picker.pickImage(
        source: source,
        requestFullMetadata: false,
      );
      if (selected == null) return;
      final bytes = await selected.readAsBytes();
      if (bytes.isEmpty || bytes.length > 20 * 1024 * 1024) {
        throw Exception('La foto debe pesar como máximo 20 MiB.');
      }

      setState(() => updatingAvatar = true);
      final accepted = await api.processProfileAvatar(bytes);
      final requestId = accepted['request_id']?.toString();
      if (requestId == null || requestId.isEmpty) {
        throw Exception(
          'El backend no devolvió el identificador de procesamiento.',
        );
      }
      final completed = await waitForCompletedJob(requestId);
      final resultUrl = completed['result_url']?.toString();
      if (resultUrl == null || resultUrl.isEmpty) {
        throw Exception('El resultado procesado no tiene una URL disponible.');
      }
      await api.call('PATCH', '/api/me/avatar', {'job_id': requestId});
      if (mounted) {
        setState(() => avatarUrl = resultUrl);
        message(context, 'Foto de perfil actualizada con UPS ilustrado.');
      }
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => updatingAvatar = false);
    }
  }

  void cancelEditing() {
    setState(() {
      name.text = savedName;
      bio.text = savedBio;
      editing = false;
    });
  }

  int get likesCount => posts.fold<int>(
    0,
    (total, post) => total + ((post['likes_count'] as num?)?.toInt() ?? 0),
  );

  int get commentsCount => posts.fold<int>(
    0,
    (total, post) => total + ((post['comments_count'] as num?)?.toInt() ?? 0),
  );

  void showPost(Map<String, dynamic> post) {
    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => _ProfilePostDialog(
            post: post,
            displayName: savedName,
            onAction: (action) => selectPostAction(action, post, dialogContext),
            onChanged: updatePost,
          ),
    );
  }

  void updatePost(Map<String, dynamic> updatedPost) {
    if (!mounted) return;
    setState(() {
      final index = posts.indexWhere(
        (item) => item['id']?.toString() == updatedPost['id']?.toString(),
      );
      if (index >= 0) posts[index] = updatedPost;
    });
  }

  void selectPostAction(
    String action,
    Map<String, dynamic> post,
    BuildContext dialogContext,
  ) {
    Navigator.of(dialogContext).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (action) {
        case 'caption':
          unawaited(editPostCaption(post));
          break;
        case 'filter':
          unawaited(editPostFilter(post));
          break;
        case 'delete':
          unawaited(deletePost(post));
          break;
      }
    });
  }

  Future<void> editPostCaption(Map<String, dynamic> post) async {
    final caption = await ask(
      context,
      'Editar descripción',
      post['caption']?.toString() ?? '',
      multiline: true,
    );
    if (!mounted || caption == null || caption.isEmpty) return;
    try {
      await api.call('PATCH', '/api/posts/${post['id']}', {'caption': caption});
      if (mounted) {
        setState(() {
          final index = posts.indexWhere(
            (item) => item['id']?.toString() == post['id']?.toString(),
          );
          if (index >= 0) {
            final updated = Map<String, dynamic>.from(posts[index] as Map);
            updated['caption'] = caption;
            posts[index] = updated;
          }
        });
        message(context, 'Descripción actualizada.');
      }
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<void> deletePost(Map<String, dynamic> post) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Eliminar publicación'),
            content: const Text(
              '¿Seguro que quieres eliminar esta publicación? El procesamiento seguirá disponible en tu historial.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Eliminar'),
              ),
            ],
          ),
    );
    if (!mounted || confirm != true) return;
    try {
      await api.call('DELETE', '/api/posts/${post['id']}');
      if (mounted) {
        setState(
          () => posts.removeWhere(
            (item) => item['id']?.toString() == post['id']?.toString(),
          ),
        );
        message(context, 'Publicación eliminada.');
      }
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                Supabase.instance.client.auth.currentUser?.email
                        ?.split('@')
                        .first ??
                    'Tu perfil',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Opciones del perfil',
              icon: const Icon(Icons.menu),
              onSelected: (value) {
                if (value == 'edit') {
                  setState(() => editing = true);
                } else if (value == 'history') {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const History()),
                  );
                } else if (value == 'refresh') {
                  load();
                }
              },
              itemBuilder:
                  (context) => const [
                    PopupMenuItem(
                      value: 'edit',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Editar perfil'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'history',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.history),
                        title: Text('Consultar historial técnico'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'refresh',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.refresh),
                        title: Text('Actualizar perfil'),
                      ),
                    ),
                  ],
            ),
          ],
        ),
        if (loading) const LinearProgressIndicator(),
        if (updatingPosts.isNotEmpty) ...[
          const LinearProgressIndicator(),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Aplicando el nuevo filtro a la publicación…'),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xff168cff), width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x44168cff),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  profileAvatar(avatarUrl, savedName, radius: 40),
                  Positioned(
                    right: -7,
                    bottom: -7,
                    child: Material(
                      color: const Color(0xff168cff),
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: 'Cambiar foto de perfil',
                        visualDensity: VisualDensity.compact,
                        onPressed: updatingAvatar ? null : changeAvatar,
                        icon:
                            updatingAvatar
                                ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                                : const Icon(
                                  Icons.camera_alt_outlined,
                                  size: 18,
                                ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _ProfileStat(value: '${posts.length}', label: 'Posts'),
                  _ProfileStat(value: '$likesCount', label: 'Me gusta'),
                  _ProfileStat(value: '$commentsCount', label: 'Comentarios'),
                ],
              ),
            ),
          ],
        ),
        if (updatingAvatar)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Procesando la foto de perfil con UPS ilustrado…'),
          ),
        const SizedBox(height: 16),
        Text(
          savedName.isEmpty ? 'Usuario UPS' : savedName,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (savedBio.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(savedBio, style: theme.textTheme.bodyMedium),
        ],
        if (editing) ...[
          const SizedBox(height: 16),
          TextField(
            controller: name,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Nombre visible'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: bio,
            maxLength: 300,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Biografía'),
          ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : cancelEditing,
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : save,
                  icon: const Icon(Icons.check),
                  label: Text(busy ? 'Guardando…' : 'Guardar'),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        const Divider(),
        const SizedBox(height: 8),
        const Center(
          child: Icon(Icons.grid_on_outlined, color: Color(0xff58b8ff)),
        ),
        const SizedBox(height: 12),
        if (!loading && error == null && posts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Column(
              children: [
                const Icon(Icons.photo_library_outlined, size: 42),
                const SizedBox(height: 8),
                Text(
                  'Tus publicaciones aparecerán aquí',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        if (posts.isNotEmpty)
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: posts.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 3,
              mainAxisSpacing: 3,
            ),
            itemBuilder: (context, index) {
              final post = Map<String, dynamic>.from(posts[index] as Map);
              return InkWell(
                onTap: () => showPost(post),
                child: Ink(
                  color: const Color(0xff101722),
                  child: Image.network(
                    post['image_url']?.toString() ?? '',
                    fit: BoxFit.cover,
                    errorBuilder:
                        (context, error, stackTrace) => const Center(
                          child: Icon(Icons.broken_image_outlined),
                        ),
                  ),
                ),
              );
            },
          ),
      ],
    ),
  );
}

class _ProfilePostDialog extends StatefulWidget {
  const _ProfilePostDialog({
    required this.post,
    required this.displayName,
    required this.onAction,
    required this.onChanged,
  });

  final Map<String, dynamic> post;
  final String displayName;
  final ValueChanged<String> onAction;
  final ValueChanged<Map<String, dynamic>> onChanged;

  @override
  State<_ProfilePostDialog> createState() => _ProfilePostDialogState();
}

class _ProfilePostDialogState extends State<_ProfilePostDialog> {
  late Map<String, dynamic> post;
  bool liking = false;

  @override
  void initState() {
    super.initState();
    post = Map<String, dynamic>.from(widget.post);
  }

  Future<void> toggleLike() async {
    if (liking) return;
    final wasLiked = post['liked'] == true;
    setState(() => liking = true);
    try {
      await api.call(
        wasLiked ? 'DELETE' : 'PUT',
        '/api/posts/${post['id']}/like',
      );
      if (!mounted) return;
      final updated = Map<String, dynamic>.from(post);
      final count = (post['likes_count'] as num?)?.toInt() ?? 0;
      updated['liked'] = !wasLiked;
      updated['likes_count'] =
          wasLiked ? (count > 0 ? count - 1 : 0) : count + 1;
      setState(() => post = updated);
      widget.onChanged(updated);
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => liking = false);
    }
  }

  Future<void> openComments() async {
    final postId = post['id']?.toString();
    if (postId == null || postId.isEmpty) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => Comments(postId: postId)),
    );
    if (!mounted) return;
    try {
      final refreshedPosts =
          await api.call('GET', '/api/me/posts?offset=0') as List;
      final refreshedPost = refreshedPosts.cast<Map>().firstWhere(
        (item) => item['id']?.toString() == postId,
        orElse: () => {},
      );
      if (refreshedPost.isEmpty) return;
      final updated = Map<String, dynamic>.from(refreshedPost);
      setState(() => post = updated);
      widget.onChanged(updated);
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: const Color(0xff0c1018),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(widget.displayName),
              subtitle: Text(formatReadableDateTime(post['created_at'])),
              trailing: PopupMenuButton<String>(
                tooltip: 'Opciones de la publicación',
                icon: const Icon(Icons.more_vert, color: Color(0xff58b8ff)),
                onSelected: widget.onAction,
                itemBuilder:
                    (context) => const [
                      PopupMenuItem(
                        value: 'caption',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Editar descripción'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'filter',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.auto_awesome_outlined),
                          title: Text('Cambiar filtro'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            Icons.delete_outline,
                            color: Colors.redAccent,
                          ),
                          title: Text('Eliminar publicación'),
                        ),
                      ),
                    ],
              ),
            ),
            AspectRatio(
              aspectRatio: 1,
              child: Image.network(
                post['image_url']?.toString() ?? '',
                fit: BoxFit.contain,
                errorBuilder:
                    (context, error, stackTrace) => const Center(
                      child: Icon(Icons.broken_image_outlined, size: 44),
                    ),
              ),
            ),
            if ((post['caption']?.toString() ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(post['caption'].toString()),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: liking ? null : toggleLike,
                    icon: Icon(
                      post['liked'] == true
                          ? Icons.favorite
                          : Icons.favorite_border,
                    ),
                    label: Text('${post['likes_count'] ?? 0}'),
                  ),
                  TextButton.icon(
                    onPressed: openComments,
                    icon: const Icon(Icons.comment_outlined),
                    label: Text('${post['comments_count'] ?? 0}'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        label,
        textAlign: TextAlign.center,
        style: theme.textTheme.labelSmall?.copyWith(color: Colors.white70),
      ),
    ],
  );
}
