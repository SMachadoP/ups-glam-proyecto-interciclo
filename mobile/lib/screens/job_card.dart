part of '../main.dart';

class JobCard extends StatelessWidget {
  const JobCard({super.key, required this.job});
  final Map<String, dynamic> job;
  Future<void> publish(BuildContext c) async {
    final caption = await ask(c, 'Publicar resultado', '', multiline: true);
    if (caption == null || caption.isEmpty) return;
    try {
      await api.call('POST', '/api/posts', {
        'job_id': job['request_id'],
        'caption': caption,
      });
      if (c.mounted) message(c, 'Publicado en el feed.');
    } catch (e) {
      if (c.mounted) message(c, e);
    }
  }

  @override
  Widget build(BuildContext c) {
    final metrics = job['metrics'];
    final details = metrics?['details'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${job['filter_id']} · ${job['status']}',
              style: theme.textTheme.titleMedium,
            ),
            SelectableText('${job['request_id']}'),
            if (job['error'] != null)
              Text(job['error'], style: const TextStyle(color: Colors.red)),
            if (job['status'] == 'completed') ...[
              const SizedBox(height: 8),
              const Text('Original RGB'),
              networkImage(job['original_url']),
              const Text('Resultado RGB'),
              networkImage(job['result_url']),
              Text(
                'GPU: ${metrics?['kernel_ms']} ms · ${metrics?['width']}×${metrics?['height']} · hilos lanzados: ${metrics?['total_threads']}',
              ),
              if (details != null)
                ExpansionTile(
                  title: const Text('Métricas y lanzamientos'),
                  children: [
                    SelectableText(
                      const JsonEncoder.withIndent('  ').convert(details),
                    ),
                  ],
                ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed:
                        () =>
                            saveImage(c, job['result_url'], job['request_id']),
                    icon: const Icon(Icons.download),
                    label: const Text('Guardar PNG'),
                  ),
                  TextButton.icon(
                    onPressed: () => publish(c),
                    icon: const Icon(Icons.public),
                    label: const Text('Publicar'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
