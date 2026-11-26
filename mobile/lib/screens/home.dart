part of '../main.dart';

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  int tab = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('UPSGlam'),
      actions: [
        IconButton(
          onPressed: () => configureApi(context),
          icon: const Icon(Icons.settings),
        ),
        IconButton(
          onPressed: () => Supabase.instance.client.auth.signOut(),
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    body: IndexedStack(
      index: tab,
      children: const [Feed(), Editor(), History(), Profile()],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (i) => setState(() => tab = i),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.public), label: 'Feed'),
        NavigationDestination(
          icon: Icon(Icons.auto_awesome),
          label: 'Procesar',
        ),
        NavigationDestination(icon: Icon(Icons.history), label: 'Historial'),
        NavigationDestination(icon: Icon(Icons.person), label: 'Perfil'),
      ],
    ),
  );
}
