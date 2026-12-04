part of '../main.dart';

class Editor extends StatefulWidget {
  const Editor({super.key});
  @override
  State<Editor> createState() => _Editor();
}

class _Editor extends State<Editor> {
  final PageController carousel = PageController();
  final ImagePicker picker = ImagePicker();
  List<dynamic> filters = [];
  Uint8List? image;
  final Map<int, Map<String, dynamic>> jobs = {};
  final Map<int, String> activeRequestIds = {};
  final Set<String> publishedJobs = {};
  int selectedIndex = 0;
  int publishedPosts = 0;
  bool gokuUnlocked = false;
  bool loadingFilters = false, processing = false, publishing = false;
  bool saving = false, resetWhenActionFinishes = false;
  bool actionCompleted = false;
  String? error;

  @override
  void initState() {
    super.initState();
    loadFilters();
  }

  @override
  void dispose() {
    carousel.dispose();
    super.dispose();
  }

  Future<void> loadFilters() async {
    if (loadingFilters) return;
    setState(() => loadingFilters = true);
    try {
      final results = await Future.wait([
        api.call('GET', '/api/filters'),
        api.call('GET', '/api/me/achievements'),
      ]);
      final data = results[0];
      final achievement = Map<String, dynamic>.from(results[1] as Map);
      if (mounted) {
        setState(() {
          filters = List<dynamic>.from(data as List);
          publishedPosts =
              (achievement['published_posts'] as num?)?.toInt() ?? 0;
          gokuUnlocked = achievement['goku_unlocked'] == true;
        });
        if (image != null && filters.isNotEmpty) {
          unawaited(loadProcessing(selectedIndex));
        }
      }
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => loadingFilters = false);
    }
  }

  String filterId(int index) => filters[index]['id'] as String;

  String filterName(int index) => filters[index]['name'] as String;

  Future<void> chooseImage(ImageSource source) async {
    try {
      final chosen = await picker.pickImage(
        source: source,
        requestFullMetadata: false,
      );
      if (chosen == null) return;
      final bytes = await chosen.readAsBytes();
      if (bytes.length > 20 * 1024 * 1024) {
        throw Exception('La imagen debe pesar como máximo 20 MiB.');
      }
      if (!mounted) return;
      setState(() {
        image = bytes;
        jobs.clear();
        activeRequestIds.clear();
        publishedJobs.clear();
        selectedIndex = 0;
        actionCompleted = false;
        error = null;
      });
      if (carousel.hasClients) carousel.jumpToPage(0);
      if (filters.isNotEmpty) unawaited(loadProcessing(0));
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  void changeFilter(int index) {
    if (index == selectedIndex || image == null || processing || publishing) {
      return;
    }
    setState(() {
      selectedIndex = index;
      error = null;
    });
    unawaited(loadProcessing(index));
  }

  Future<Map<String, dynamic>> waitForJob(String id, int index) =>
      waitForCompletedJob(
        id,
        onTerminalFailure: () {
          activeRequestIds.remove(index);
        },
      );

  Future<void> loadProcessing(int index) async {
    final source = image;
    if (source == null ||
        filters.isEmpty ||
        processing ||
        jobs.containsKey(index)) {
      return;
    }
    setState(() {
      processing = true;
      error = null;
    });
    try {
      var id = activeRequestIds[index];
      if (id == null) {
        final filter = filterId(index);
        final accepted = await api.process(
          source,
          filter,
          fixedFilterParameters(filter),
          256,
        );
        id = accepted['request_id']?.toString();
        if (id == null || id.isEmpty) {
          throw Exception(
            'El backend no devolvió el identificador de solicitud.',
          );
        }
        activeRequestIds[index] = id;
      }
      final completed = await waitForJob(id, index);
      if (mounted) setState(() => jobs[index] = completed);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => processing = false);
    }
  }

  Future<void> publishSelectedFilter() async {
    final job = jobs[selectedIndex];
    if (publishing || processing || job == null) return;
    final caption = await ask(
      context,
      'Publicar resultado',
      '',
      multiline: true,
    );
    if (!mounted || caption == null || caption.isEmpty) return;
    setState(() {
      publishing = true;
      error = null;
    });
    var succeeded = false;
    try {
      await api.call('POST', '/api/posts', {
        'job_id': job['request_id'],
        'caption': caption,
      });
      if (mounted) {
        setState(() => publishedJobs.add(job['request_id'].toString()));
        succeeded = true;
        await loadFilters();
        if (!mounted) return;
        markActionCompleted();
        message(context, 'Publicado en Comunidad UPS.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
        message(context, e);
      }
    } finally {
      if (mounted) {
        setState(() {
          publishing = false;
          if (!succeeded) resetWhenActionFinishes = false;
        });
      }
    }
  }

  Future<void> saveSelectedImage() async {
    final job = jobs[selectedIndex];
    if (job == null || processing || publishing || saving) return;
    setState(() => saving = true);
    try {
      final saved = await saveImage(context, job['request_id'].toString());
      if (saved && mounted) {
        markActionCompleted();
      } else if (mounted) {
        setState(() => resetWhenActionFinishes = false);
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void markActionCompleted() {
    if (resetWhenActionFinishes) {
      clearProcessedImage();
    } else {
      setState(() => actionCompleted = true);
    }
  }

  void resetAfterAction() {
    if (!actionCompleted) {
      if (publishing || saving) resetWhenActionFinishes = true;
      return;
    }
    clearProcessedImage();
  }

  void clearProcessedImage() {
    setState(() {
      image = null;
      jobs.clear();
      activeRequestIds.clear();
      publishedJobs.clear();
      selectedIndex = 0;
      actionCompleted = false;
      resetWhenActionFinishes = false;
      error = null;
    });
    if (carousel.hasClients) carousel.jumpToPage(0);
  }

  @override
  Widget build(BuildContext context) {
    final currentJob = jobs[selectedIndex];
    final height = MediaQuery.sizeOf(context).height * 0.51;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        Text('Procesar imagen', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text(
          'Cada filtro aplicado se guarda en tu historial. Luego puedes guardar el PNG o publicarlo.',
          style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
        ),
        if (!gokuUnlocked) ...[
          const SizedBox(height: 8),
          Text(
            'Publica ${3 - publishedPosts} ${publishedPosts == 2 ? 'post' : 'posts'} más para desbloquear el filtro Goku.',
            style: const TextStyle(color: Color(0xff58b8ff)),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    processing || publishing || saving
                        ? null
                        : () => chooseImage(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Galería'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    processing || publishing || saving
                        ? null
                        : () => chooseImage(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Tomar foto'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (image == null)
          Container(
            height: height,
            decoration: BoxDecoration(
              color: const Color(0xff0c1018),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xff183c66)),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.add_a_photo_outlined,
                  size: 54,
                  color: Color(0xff168cff),
                ),
                SizedBox(height: 12),
                Text('Tu foto aparecerá aquí'),
              ],
            ),
          )
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (filters.isNotEmpty)
                    PageView.builder(
                      controller: carousel,
                      itemCount: filters.length,
                      physics:
                          processing || publishing || saving
                              ? const NeverScrollableScrollPhysics()
                              : const PageScrollPhysics(),
                      onPageChanged: changeFilter,
                      itemBuilder: (context, index) {
                        final job = jobs[index];
                        final url = job?['result_url']?.toString();
                        return ColoredBox(
                          color: const Color(0xff080b11),
                          child:
                              url != null && url.isNotEmpty
                                  ? Image.network(
                                    url,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                    errorBuilder:
                                        (context, error, stackTrace) =>
                                            const Center(
                                              child: Icon(
                                                Icons.broken_image_outlined,
                                                size: 44,
                                              ),
                                            ),
                                  )
                                  : Image.memory(
                                    image!,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                  ),
                        );
                      },
                    )
                  else
                    ColoredBox(
                      color: const Color(0xff080b11),
                      child: Image.memory(image!, fit: BoxFit.contain),
                    ),
                  if (processing || publishing || saving)
                    ColoredBox(
                      color: const Color(0x66000000),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircularProgressIndicator(),
                            const SizedBox(height: 12),
                            Text(
                              publishing
                                  ? 'Publicando el resultado…'
                                  : 'Procesando ${filters.isEmpty ? 'imagen' : filterName(selectedIndex)} y guardándolo en el historial…',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (filters.isNotEmpty)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xdd05070b),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xff168cff)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Text(
                              '${filterName(selectedIndex)}  ${selectedIndex + 1}/${filters.length}',
                              style: const TextStyle(
                                color: Color(0xff74c4ff),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (loadingFilters && filters.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (filters.isEmpty && !loadingFilters)
          TextButton(
            onPressed: loadFilters,
            child: const Text('Volver a cargar filtros'),
          ),
        if (filters.isNotEmpty && image != null) ...[
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < filters.length; index++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: selectedIndex == index ? 20 : 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color:
                        selectedIndex == index
                            ? const Color(0xff168cff)
                            : const Color(0xff687386),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Desliza para procesar y comparar los filtros.',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium?.copyWith(color: Colors.white60),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(
              error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            TextButton.icon(
              onPressed:
                  processing || publishing
                      ? null
                      : () => loadProcessing(selectedIndex),
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar procesamiento'),
            ),
          ],
          if (currentJob != null) ...[
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed:
                      processing || publishing || saving
                          ? null
                          : saveSelectedImage,
                  icon: const Icon(Icons.download),
                  label: const Text('Guardar PNG'),
                ),
                FilledButton.icon(
                  onPressed:
                      processing ||
                              publishing ||
                              saving ||
                              publishedJobs.contains(
                                currentJob['request_id']?.toString(),
                              )
                          ? null
                          : publishSelectedFilter,
                  icon: Icon(
                    publishedJobs.contains(currentJob['request_id']?.toString())
                        ? Icons.check
                        : Icons.public,
                  ),
                  label: Text(
                    publishedJobs.contains(currentJob['request_id']?.toString())
                        ? 'Publicado'
                        : publishing
                        ? 'Publicando…'
                        : saving
                        ? 'Guardando…'
                        : 'Publicar',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Este resultado ya está guardado en tu historial técnico.',
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ],
    );
  }
}
