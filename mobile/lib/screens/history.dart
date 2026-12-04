part of '../main.dart';

class History extends StatefulWidget {
  const History({super.key});
  @override
  State<History> createState() => _History();
}

class _History extends State<History> {
  List<dynamic> posts = [], jobs = [];
  bool loadingPosts = false, loadingJobs = false;
  bool morePostsAvailable = true, moreJobsAvailable = true;
  String? postsError, jobsError;

  @override
  void initState() {
    super.initState();
    loadPosts();
    loadJobs();
  }

  Future<void> loadPosts({bool more = false}) async {
    if (loadingPosts || (more && !morePostsAvailable)) return;
    setState(() {
      loadingPosts = true;
      postsError = null;
    });
    try {
      final result = List<dynamic>.from(
        await api.call('GET', '/api/me/posts?offset=${more ? posts.length : 0}')
            as List,
      );
      if (mounted) {
        setState(() {
          posts = more ? [...posts, ...result] : result;
          morePostsAvailable = result.length == 30;
        });
      }
    } catch (e) {
      if (mounted) setState(() => postsError = e.toString());
    } finally {
      if (mounted) setState(() => loadingPosts = false);
    }
  }

  Future<void> loadJobs({bool more = false}) async {
    if (loadingJobs || (more && !moreJobsAvailable)) return;
    setState(() {
      loadingJobs = true;
      jobsError = null;
    });
    try {
      final result = List<dynamic>.from(
        await api.call('GET', '/api/history?offset=${more ? jobs.length : 0}')
            as List,
      );
      if (mounted) {
        setState(() {
          jobs = more ? [...jobs, ...result] : result;
          moreJobsAvailable = result.length == 20;
        });
      }
    } catch (e) {
      if (mounted) setState(() => jobsError = e.toString());
    } finally {
      if (mounted) setState(() => loadingJobs = false);
    }
  }

  void openJob(String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ProcessingDetails(requestId: id)),
    );
  }

  Widget postsList() => RefreshIndicator(
    onRefresh: loadPosts,
    child: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (loadingPosts) const LinearProgressIndicator(),
        if (postsError != null) Text(postsError!),
        if (!loadingPosts && postsError == null && posts.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Aún no tienes publicaciones.')),
          ),
        for (final item in posts)
          Builder(
            builder: (context) {
              final post = Map<String, dynamic>.from(item as Map);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 96,
                              height: 96,
                              child: Image.network(
                                post['image_url']?.toString() ?? '',
                                fit: BoxFit.cover,
                                errorBuilder:
                                    (context, error, stackTrace) =>
                                        const Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Publicado · ${post['filter_id'] ?? 'filtro no disponible'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  post['caption']?.toString() ?? '',
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${post['likes_count'] ?? 0} Me gusta · ${post['comments_count'] ?? 0} comentarios',
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => openJob(post['job_id'].toString()),
                        icon: const Icon(Icons.analytics_outlined),
                        label: const Text('Ver detalles técnicos'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        if (morePostsAvailable && posts.isNotEmpty)
          TextButton(
            onPressed: loadingPosts ? null : () => loadPosts(more: true),
            child: const Text('Cargar más publicaciones'),
          ),
      ],
    ),
  );

  Widget jobsList() => RefreshIndicator(
    onRefresh: loadJobs,
    child: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (loadingJobs) const LinearProgressIndicator(),
        if (jobsError != null) Text(jobsError!),
        if (!loadingJobs && jobsError == null && jobs.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Aún no hay solicitudes procesadas.')),
          ),
        for (final item in jobs)
          JobCard(job: Map<String, dynamic>.from(item as Map)),
        if (moreJobsAvailable && jobs.isNotEmpty)
          TextButton(
            onPressed: loadingJobs ? null : () => loadJobs(more: true),
            child: const Text('Cargar más solicitudes'),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Historial técnico'),
        bottom: const TabBar(
          tabs: [
            Tab(icon: Icon(Icons.grid_on_outlined), text: 'Posts'),
            Tab(icon: Icon(Icons.memory_outlined), text: 'Solicitudes'),
          ],
        ),
      ),
      body: TabBarView(children: [postsList(), jobsList()]),
    ),
  );
}

class ProcessingDetails extends StatefulWidget {
  const ProcessingDetails({super.key, required this.requestId});
  final String requestId;

  @override
  State<ProcessingDetails> createState() => _ProcessingDetails();
}

class _ProcessingDetails extends State<ProcessingDetails> {
  Map<String, dynamic>? job;
  bool loading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = Map<String, dynamic>.from(
        await api.call('GET', '/api/jobs/${widget.requestId}') as Map,
      );
      if (mounted) setState(() => job = result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detalles del procesamiento')),
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          if (job != null) JobCard(job: job!),
        ],
      ),
    ),
  );
}
