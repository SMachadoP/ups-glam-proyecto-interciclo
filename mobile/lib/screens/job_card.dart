part of '../main.dart';

class JobCard extends StatelessWidget {
  const JobCard({super.key, required this.job});
  final Map<String, dynamic> job;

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
              Text('Estado: ${job['status']}'),
              Text('Filtro: ${job['filter_id']}'),
              Text('Imagen: ${metrics?['width']}×${metrics?['height']} px'),
              Text(
                'Bloque GPU: ${metrics?['block']} · Grid GPU: ${metrics?['grid']}',
              ),
              Text('Hilos lanzados: ${metrics?['total_threads']}'),
              Text('Tiempo de kernel GPU: ${metrics?['kernel_ms']} ms'),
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
                    onPressed: () => saveImage(c, job['request_id'].toString()),
                    icon: const Icon(Icons.download),
                    label: const Text('Guardar PNG'),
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
