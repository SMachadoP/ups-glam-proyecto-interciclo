part of '../main.dart';

class Setup extends StatefulWidget {
  const Setup({super.key});
  @override
  State<Setup> createState() => _Setup();
}

class _Setup extends State<Setup> {
  final url = TextEditingController(),
      key = TextEditingController(),
      address = TextEditingController(text: initialApi);
  bool busy = false;
  @override
  void dispose() {
    url.dispose();
    key.dispose();
    address.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (!url.text.startsWith('https://') ||
          key.text.trim().isEmpty ||
          !address.text.startsWith(RegExp(r'https?://'))) {
        throw Exception('Revisa las URLs y la clave publicable.');
      }
      if (key.text.startsWith('sb_secret_')) {
        throw Exception(
          'La clave secreta nunca va en la APK. Usa la publicable.',
        );
      }
      if (key.text.startsWith('eyJ')) {
        final parts = key.text.trim().split('.');
        if (parts.length == 3) {
          final payload = jsonDecode(
            utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
          );
          if (payload['role'] == 'service_role') {
            throw Exception('Usa anon/publicable, no service_role.');
          }
        }
      }
      await Supabase.initialize(url: url.text.trim(), anonKey: key.text.trim());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('supabase_url', url.text.trim());
      await prefs.setString('supabase_key', key.text.trim());
      await prefs.setString('api_url', address.text.trim());
      api = Api(address.text.trim());
      launchApp();
    } catch (e) {
      if (mounted) {
        message(context, e);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('Configurar UPSGlam')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Primera ejecución. Ingresa los datos públicos de TU proyecto Supabase y la dirección del backend.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: url,
          decoration: const InputDecoration(labelText: 'SUPABASE_URL'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: key,
          decoration: const InputDecoration(
            labelText: 'Clave publicable / anon',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: address,
          decoration: const InputDecoration(labelText: 'URL de WebFlux'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: busy ? null : save,
          child: const Text('Guardar configuración pública'),
        ),
      ],
    ),
  );
}
