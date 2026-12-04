part of '../main.dart';

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> {
  int tab = 0;
  final GlobalKey<_Editor> editorKey = GlobalKey<_Editor>();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: appBrand(),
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
      children: [
        const Feed(),
        const Forums(),
        const UserSearch(),
        Editor(key: editorKey),
        const Profile(),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (i) {
        if (tab == 3 && i != 3) editorKey.currentState?.resetAfterAction();
        setState(() => tab = i);
      },
      destinations: const [
        NavigationDestination(icon: Icon(Icons.public), label: 'Feed'),
        NavigationDestination(icon: Icon(Icons.forum_outlined), label: 'Foros'),
        NavigationDestination(icon: Icon(Icons.search), label: 'Buscar'),
        NavigationDestination(
          icon: Icon(Icons.auto_awesome),
          label: 'Procesar',
        ),
        NavigationDestination(icon: Icon(Icons.person), label: 'Perfil'),
      ],
    ),
  );
}
