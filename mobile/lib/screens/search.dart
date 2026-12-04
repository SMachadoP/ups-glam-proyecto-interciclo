part of '../main.dart';

class UserSearch extends StatefulWidget {
  const UserSearch({super.key});
  @override
  State<UserSearch> createState() => _UserSearch();
}

class _UserSearch extends State<UserSearch> {
  final TextEditingController query = TextEditingController();
  Timer? debounce;
  List<dynamic> users = [];
  bool loading = false, moreAvailable = true;
  String? error;
  int requestVersion = 0;

  @override
  void initState() {
    super.initState();
    loadUsers();
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    super.dispose();
  }

  void onQueryChanged(String _) {
    debounce?.cancel();
    requestVersion++;
    setState(() {
      loading = true;
      error = null;
      moreAvailable = true;
    });
    debounce = Timer(const Duration(milliseconds: 300), () => loadUsers());
  }

  Future<void> loadUsers({bool more = false}) async {
    if (more && (loading || !moreAvailable)) return;
    final version = ++requestVersion;
    final search = query.text.trim();
    if (mounted) {
      setState(() {
        loading = true;
        if (!more) {
          error = null;
          moreAvailable = true;
        }
      });
    }
    try {
      final result = List<dynamic>.from(
        await api.call(
              'GET',
              '/api/users?query=${Uri.encodeQueryComponent(search)}&offset=${more ? users.length : 0}',
            )
            as List,
      );
      if (mounted && version == requestVersion) {
        setState(() {
          users = more ? [...users, ...result] : result;
          moreAvailable = result.length == 50;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && version == requestVersion) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted && version == requestVersion) {
        setState(() => loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () => loadUsers(),
    child: ListView(
      padding: const EdgeInsets.all(14),
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        Text('Buscar usuarios', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 12),
        TextField(
          controller: query,
          textInputAction: TextInputAction.search,
          onChanged: onQueryChanged,
          onSubmitted: (_) {
            debounce?.cancel();
            loadUsers();
          },
          decoration: InputDecoration(
            hintText: 'Buscar por nombre',
            prefixIcon: const Icon(Icons.search),
            suffixIcon:
                query.text.isEmpty
                    ? null
                    : IconButton(
                      tooltip: 'Limpiar búsqueda',
                      onPressed: () {
                        query.clear();
                        debounce?.cancel();
                        loadUsers();
                      },
                      icon: const Icon(Icons.close),
                    ),
          ),
        ),
        if (loading) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton.icon(
            onPressed: loading ? null : () => loadUsers(),
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ],
        if (!loading && users.isEmpty && error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: Text(
                query.text.trim().isEmpty
                    ? 'Aún no hay usuarios para mostrar.'
                    : 'No se encontraron usuarios.',
              ),
            ),
          ),
        for (final item in users)
          Builder(
            builder: (context) {
              final user = Map<String, dynamic>.from(item as Map);
              final name = user['display_name']?.toString().trim();
              final displayName =
                  name == null || name.isEmpty ? 'Usuario UPS' : name;
              final bio = user['bio']?.toString().trim() ?? '';
              final userId = user['id']?.toString() ?? '';
              return Card(
                margin: const EdgeInsets.only(top: 8),
                child: ListTile(
                  onTap:
                      userId.isEmpty
                          ? null
                          : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder:
                                  (_) => PublicProfile(userId: userId),
                            ),
                          ),
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xff102440),
                    child: Text(
                      displayName.characters.first.toUpperCase(),
                      style: const TextStyle(
                        color: Color(0xff58b8ff),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(displayName),
                  subtitle: Text(
                    bio.isEmpty ? 'Usuario de UPSGlam' : bio,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(
                    Icons.person_outline,
                    color: Color(0xff58b8ff),
                  ),
                ),
              );
            },
          ),
        if (moreAvailable && users.isNotEmpty)
          TextButton(
            onPressed: loading ? null : () => loadUsers(more: true),
            child: const Text('Cargar más usuarios'),
          ),
      ],
    ),
  );
}
