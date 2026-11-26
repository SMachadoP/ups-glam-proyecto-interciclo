part of '../main.dart';

class History extends StatefulWidget {
  const History({super.key});
  @override
  State<History> createState() => _History();
}

class _History extends State<History> {
  List<dynamic> rows = [];
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool more = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final r = await api.call(
        'GET',
        '/api/history?offset=${more ? rows.length : 0}',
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
      if (mounted) setState(() => busy = false);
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
            Text('Tu historial', style: theme.textTheme.headlineSmall),
            IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
          ],
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null) Text(error!),
        if (!busy && rows.isEmpty) const Text('Aún no hay procesamientos.'),
        for (final r in rows) JobCard(job: Map<String, dynamic>.from(r)),
        if (rows.isNotEmpty)
          TextButton(
            onPressed: busy ? null : () => load(more: true),
            child: const Text('Cargar más'),
          ),
      ],
    ),
  );
}
