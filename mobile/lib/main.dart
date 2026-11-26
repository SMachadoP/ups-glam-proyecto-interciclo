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
part 'screens/editor.dart';
part 'screens/job_card.dart';
part 'screens/history.dart';
part 'screens/feed.dart';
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
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff173f70)),
  scaffoldBackgroundColor: const Color(0xfff5f6fa),
  inputDecorationTheme: const InputDecorationTheme(
    border: OutlineInputBorder(),
  ),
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

Future<String?> ask(
  BuildContext c,
  String title,
  String initial, {
  bool multiline = false,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: c,
    builder:
        (context) => AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            maxLines: multiline ? 3 : 1,
            maxLength: multiline ? 1000 : 100,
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
        ),
  );
  controller.dispose();
  return result;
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
Future<void> saveImage(BuildContext c, String url, String id) async {
  try {
    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      throw Exception('Actualiza el historial para renovar la URL.');
    }
    final saved = await const MethodChannel('upsglam/files').invokeMethod<bool>(
      'savePng',
      {'name': 'upsglam_$id.png', 'bytes': response.bodyBytes},
    );
    if (c.mounted && saved == true) {
      message(c, 'PNG guardado en la ubicación seleccionada.');
    }
  } catch (e) {
    if (c.mounted) message(c, e);
  }
}
