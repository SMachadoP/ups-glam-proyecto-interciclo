import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'api.dart';
part 'screens/setup.dart';
part 'screens/auth.dart';
part 'screens/home.dart';
part 'screens/forums.dart';
part 'screens/editor.dart';
part 'screens/search.dart';
part 'screens/public_profile.dart';
part 'screens/job_card.dart';
part 'screens/history.dart';
part 'screens/feed.dart';
part 'screens/notifications.dart';
part 'screens/comments.dart';
part 'screens/profile.dart';

const sbUrl = String.fromEnvironment('SUPABASE_URL');
const sbKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const initialApi = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:8080',
);
late Api api;
final theme = ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xff087cff),
    brightness: Brightness.dark,
    surface: const Color(0xff0c1018),
  ),
  scaffoldBackgroundColor: const Color(0xff05070b),
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xff05070b),
    foregroundColor: Colors.white,
    elevation: 0,
  ),
  cardTheme: const CardTheme(
    color: Color(0xff0c1018),
    surfaceTintColor: Colors.transparent,
    margin: EdgeInsets.zero,
  ),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: Color(0xff101722),
    border: OutlineInputBorder(),
    enabledBorder: OutlineInputBorder(
      borderSide: BorderSide(color: Color(0xff26364d)),
    ),
    focusedBorder: OutlineInputBorder(
      borderSide: BorderSide(color: Color(0xff168cff), width: 1.5),
    ),
  ),
  dividerColor: Color(0xff1a2636),
);

Widget appBrand() => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Image.asset(
      'assets/LogoFondo.png',
      width: 34,
      height: 34,
      fit: BoxFit.cover,
    ),
    const SizedBox(width: 8),
    const Text('UPSGlam'),
  ],
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final url = prefs.getString('supabase_url') ?? sbUrl;
  final key = prefs.getString('supabase_key') ?? sbKey;
  api = Api(prefs.getString('api_url') ?? initialApi);
  if (url.isEmpty || key.isEmpty || url.contains('TU_PROYECTO')) {
    runApp(MaterialApp(theme: theme, home: const Setup()));
    return;
  }
  await Supabase.initialize(url: url, anonKey: key);
  launchApp();
}

void launchApp() => runApp(
  MaterialApp(
    title: 'UPSGlam',
    theme: theme,
    debugShowCheckedModeBanner: false,
    home: const SessionGate(),
  ),
);
void message(BuildContext c, Object error) {
  ScaffoldMessenger.of(c).showSnackBar(
    SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
  );
}

String formatReadableDateTime(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    return 'Fecha no disponible';
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return 'Fecha no disponible';

  final local = parsed.toLocal();
  const months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.day} de ${months[local.month - 1]} de ${local.year}, '
      '$hour:$minute';
}

Map<String, dynamic> fixedFilterParameters(String filter) => switch (filter) {
  'media' => {'mask': 9},
  'radial_zoom_blur' => {'strength': 0.2},
  'ups_ilustrado' => {'edge_strength': 1.5},
  _ => <String, dynamic>{},
};

Future<Map<String, dynamic>> waitForCompletedJob(
  String id, {
  void Function()? onTerminalFailure,
}) async {
  final deadline = DateTime.now().add(const Duration(minutes: 6));
  while (DateTime.now().isBefore(deadline)) {
    final current = Map<String, dynamic>.from(
      await api.call('GET', '/api/jobs/$id'),
    );
    if (current['status'] == 'completed') return current;
    if (['failed', 'rejected'].contains(current['status'])) {
      onTerminalFailure?.call();
      throw Exception(current['error'] ?? 'No se pudo procesar el filtro.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
  }
  throw Exception(
    'La solicitud sigue registrada. Consulta el historial antes de reintentar.',
  );
}

Future<String?> ask(
  BuildContext c,
  String title,
  String initial, {
  bool multiline = false,
}) => showDialog<String>(
  context: c,
  builder:
      (context) =>
          _AskDialog(title: title, initial: initial, multiline: multiline),
);

class _AskDialog extends StatefulWidget {
  const _AskDialog({
    required this.title,
    required this.initial,
    required this.multiline,
  });

  final String title;
  final String initial;
  final bool multiline;

  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  late final TextEditingController controller;

  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: controller,
      maxLines: widget.multiline ? 3 : 1,
      maxLength: widget.multiline ? 1000 : 100,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text.trim()),
        child: const Text('Guardar'),
      ),
    ],
  );
}

Future<void> configureApi(BuildContext c) async {
  final url = await ask(c, 'URL del backend', api.base);
  if (url == null || url.isEmpty) return;
  final parsed = Uri.tryParse(url);
  if (parsed == null ||
      !['http', 'https'].contains(parsed.scheme) ||
      parsed.host.isEmpty) {
    if (c.mounted) message(c, 'URL inválida.');
    return;
  }
  api.base = url.replaceAll(RegExp(r'/$'), '');
  await (await SharedPreferences.getInstance()).setString('api_url', api.base);
  if (c.mounted) message(c, 'API guardada: ${api.base}');
}

Widget networkImage(String? url) =>
    url == null || url.isEmpty
        ? const SizedBox.shrink()
        : Image.network(
          url,
          fit: BoxFit.contain,
          errorBuilder:
              (c, e, s) => const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'No se pudo descargar la imagen. Actualiza para renovar su URL.',
                ),
              ),
        );

Widget profileAvatar(String? url, String name, {double radius = 40}) {
  final initial =
      name.trim().isEmpty ? 'U' : name.trim().characters.first.toUpperCase();
  Widget fallback() => Center(
    child: Text(
      initial,
      style: TextStyle(
        color: const Color(0xff58b8ff),
        fontSize: radius * 0.75,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
  return CircleAvatar(
    radius: radius,
    backgroundColor: const Color(0xff102440),
    child:
        url == null || url.isEmpty
            ? fallback()
            : ClipOval(
              child: Image.network(
                url,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallback(),
              ),
            ),
  );
}

Future<bool> saveImage(BuildContext c, String id) async {
  try {
    final job = Map<String, dynamic>.from(
      await api.call('GET', '/api/jobs/$id') as Map,
    );
    final url = job['result_url']?.toString();
    if (url == null || url.isEmpty) {
      throw Exception('El resultado todavía no está disponible para guardar.');
    }
    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      throw Exception('No se pudo descargar el resultado.');
    }
    final saved = await const MethodChannel('upsglam/files').invokeMethod<bool>(
      'savePng',
      {'name': 'upsglam_$id.png', 'bytes': response.bodyBytes},
    );
    if (c.mounted && saved == true) {
      message(c, 'PNG guardado en la ubicación seleccionada.');
      return true;
    }
    return false;
  } catch (e) {
    if (c.mounted) message(c, e);
    return false;
  }
}
