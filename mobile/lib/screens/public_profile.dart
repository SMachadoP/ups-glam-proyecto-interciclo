part of '../main.dart';

class PublicProfile extends StatefulWidget {
  const PublicProfile({super.key, required this.userId});
  final String userId;

  @override
  State<PublicProfile> createState() => _PublicProfile();
}

class _PublicProfile extends State<PublicProfile> {
  Map<String, dynamic>? profile;
  List<dynamic> posts = [];
  bool loading = false, moreAvailable = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      if (!more) error = null;
    });
    try {
      late final List<dynamic> result;
      if (more) {
        result = List<dynamic>.from(
          await api.call(
                'GET',
                '/api/users/${Uri.encodeComponent(widget.userId)}/posts?offset=${posts.length}',
              )
              as List,
        );
      } else {
        final results = await Future.wait([
          api.call('GET', '/api/users/${Uri.encodeComponent(widget.userId)}'),
          api.call(
            'GET',
            '/api/users/${Uri.encodeComponent(widget.userId)}/posts?offset=0',
          ),
        ]);
        if (!mounted) return;
        profile = Map<String, dynamic>.from(results[0] as Map);
        result = List<dynamic>.from(results[1] as List);
      }
      if (mounted) {
        setState(() {
          posts = more ? [...posts, ...result] : result;
          moreAvailable = result.length == 30;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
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
          (context) => Dialog(
            backgroundColor: const Color(0xff0c1018),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(post['caption']?.toString() ?? ''),
                ),
              ],
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = profile?['display_name']?.toString().trim();
    final displayName = name == null || name.isEmpty ? 'Usuario UPS' : name;
    final bio = profile?['bio']?.toString().trim() ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Text(displayName),
        actions: [
          IconButton(
            tooltip: 'Actualizar perfil',
            onPressed: loading ? null : () => load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => load(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (loading) const LinearProgressIndicator(),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton.icon(
                onPressed: loading ? null : () => load(),
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
            if (profile != null) ...[
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xff168cff),
                        width: 2,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x44168cff),
                          blurRadius: 16,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: profileAvatar(
                      profile?['avatar_url']?.toString(),
                      displayName,
                      radius: 40,
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _ProfileStat(value: '${posts.length}', label: 'Posts'),
                        _ProfileStat(value: '$likesCount', label: 'Me gusta'),
                        _ProfileStat(
                          value: '$commentsCount',
                          label: 'Comentarios',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                displayName,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (bio.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(bio, style: theme.textTheme.bodyMedium),
              ],
              const SizedBox(height: 20),
              const Divider(),
              const SizedBox(height: 8),
              const Center(
                child: Icon(Icons.grid_on_outlined, color: Color(0xff58b8ff)),
              ),
              const SizedBox(height: 12),
              if (!loading && error == null && posts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Column(
                    children: [
                      Icon(Icons.photo_library_outlined, size: 42),
                      SizedBox(height: 8),
                      Text('Este usuario todavía no tiene publicaciones.'),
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
              if (moreAvailable && posts.isNotEmpty)
                TextButton(
                  onPressed: loading ? null : () => load(more: true),
                  child: const Text('Cargar más publicaciones'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
