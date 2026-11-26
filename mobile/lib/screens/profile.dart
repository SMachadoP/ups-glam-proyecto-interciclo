part of '../main.dart';

class Profile extends StatefulWidget {
  const Profile({super.key});
  @override
  State<Profile> createState() => _Profile();
}

class _Profile extends State<Profile> {
  final name = TextEditingController(), bio = TextEditingController();
  bool busy = false;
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
    try {
      final r = await api.call('GET', '/api/me');
      if (mounted) {
        setState(() {
          name.text = r['display_name'];
          bio.text = r['bio'];
        });
      }
    } catch (e) {
      if (mounted) message(context, e);
    }
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await api.call('PATCH', '/api/me', {
        'display_name': name.text.trim(),
        'bio': bio.text.trim(),
      });
      if (mounted) message(context, 'Perfil guardado.');
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('Tu perfil', style: theme.textTheme.headlineSmall),
      Text(Supabase.instance.client.auth.currentUser?.email ?? ''),
      const SizedBox(height: 20),
      TextField(
        controller: name,
        maxLength: 60,
        decoration: const InputDecoration(labelText: 'Nombre visible'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: bio,
        maxLength: 300,
        maxLines: 3,
        decoration: const InputDecoration(labelText: 'Biografía'),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: const Text('Guardar perfil'),
      ),
      TextButton(onPressed: load, child: const Text('Actualizar')),
    ],
  );
}
