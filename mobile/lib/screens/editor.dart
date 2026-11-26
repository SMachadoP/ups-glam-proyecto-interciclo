part of '../main.dart';

class Editor extends StatefulWidget {
  const Editor({super.key});
  @override
  State<Editor> createState() => _Editor();
}

class _Editor extends State<Editor> {
  List<dynamic> filters = [];
  String selected = 'media';
  Map<String, dynamic> params = {};
  int threads = 256;
  Uint8List? image;
  bool busy = false;
  String state = 'Selecciona una imagen RGB.';
  Map<String, dynamic>? job;
  @override
  void initState() {
    super.initState();
    loadFilters();
  }

  Future<void> loadFilters() async {
    try {
      final data = await api.call('GET', '/api/filters');
      if (mounted) {
        setState(() {
          filters = data;
          defaults();
        });
      }
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Map<String, dynamic> get spec =>
      filters.isEmpty
          ? {}
          : Map<String, dynamic>.from(
            filters.firstWhere((f) => f['id'] == selected)['parameters'],
          );
  void defaults() {
    params = {for (final e in spec.entries) e.key: e.value['default']};
  }

  Future<void> pick() async {
    try {
      final chosen = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (chosen == null) return;
      final bytes = await chosen.readAsBytes();
      if (bytes.length > 20 * 1024 * 1024) throw Exception('Máximo 20 MiB.');
      if (mounted) {
        setState(() {
          image = bytes;
          job = null;
        });
      }
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<void> run() async {
    if (busy || image == null) return;
    setState(() {
      busy = true;
      state = 'Enviando imagen…';
      job = null;
    });
    String? id;
    try {
      final accepted = await api.process(image!, selected, params, threads);
      id = accepted['request_id'];
      final deadline = DateTime.now().add(const Duration(minutes: 6));
      while (DateTime.now().isBefore(deadline)) {
        final current = Map<String, dynamic>.from(
          await api.call('GET', '/api/jobs/$id'),
        );
        if (!mounted) return;
        setState(() {
          state = '${current['status']} · $id';
          job = current;
        });
        if (current['status'] == 'completed') {
          message(context, 'Resultado listo.');
          return;
        }
        if (['failed', 'rejected'].contains(current['status'])) {
          throw Exception(current['error'] ?? 'No se pudo procesar.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      throw Exception(
        'La espera terminó. Consulta el historial antes de volver a enviar.',
      );
    } catch (e) {
      if (mounted) {
        setState(
          () =>
              state = '${e.toString()}${id == null ? '' : ' · Solicitud $id'}',
        );
        message(context, e);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text('Laboratorio RGB', style: theme.textTheme.headlineSmall),
      const Text('Seis efectos calculados en la GPU del servidor.'),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: busy ? null : pick,
        icon: const Icon(Icons.photo_library),
        label: const Text('Seleccionar imagen'),
      ),
      if (image != null) SizedBox(height: 200, child: Image.memory(image!)),
      const SizedBox(height: 12),
      if (filters.isEmpty)
        TextButton(
          onPressed: loadFilters,
          child: const Text('Cargar catálogo de filtros'),
        ),
      if (filters.isNotEmpty)
        DropdownButtonFormField<String>(
          value: selected,
          decoration: const InputDecoration(labelText: 'Filtro'),
          items:
              filters
                  .map(
                    (f) => DropdownMenuItem(
                      value: f['id'] as String,
                      child: Text(f['name']),
                    ),
                  )
                  .toList(),
          onChanged:
              busy
                  ? null
                  : (s) => setState(() {
                    selected = s!;
                    defaults();
                  }),
        ),
      for (final entry in spec.entries) ...[
        const SizedBox(height: 12),
        if (entry.value['values'] != null)
          DropdownButtonFormField<num>(
            value: params[entry.key],
            decoration: InputDecoration(labelText: entry.key),
            items:
                (entry.value['values'] as List)
                    .map(
                      (v) => DropdownMenuItem<num>(value: v, child: Text('$v')),
                    )
                    .toList(),
            onChanged:
                busy ? null : (v) => setState(() => params[entry.key] = v),
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${entry.key}: ${(params[entry.key] as num).toStringAsFixed(1)}',
              ),
              Slider(
                value: (params[entry.key] as num).toDouble(),
                min: (entry.value['min'] as num).toDouble(),
                max: (entry.value['max'] as num).toDouble(),
                divisions: 20,
                onChanged:
                    busy ? null : (v) => setState(() => params[entry.key] = v),
              ),
            ],
          ),
      ],
      const SizedBox(height: 12),
      DropdownButtonFormField<int>(
        value: threads,
        decoration: const InputDecoration(labelText: 'Hilos por bloque'),
        items:
            [128, 256, 512]
                .map((v) => DropdownMenuItem(value: v, child: Text('$v')))
                .toList(),
        onChanged: busy ? null : (v) => setState(() => threads = v!),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: busy || image == null || filters.isEmpty ? null : run,
        icon: const Icon(Icons.bolt),
        label: Text(busy ? 'Procesando…' : 'Procesar en GPU'),
      ),
      if (busy) const LinearProgressIndicator(),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: SelectableText(state),
      ),
      if (job?['status'] == 'completed') JobCard(job: job!),
    ],
  );
}
