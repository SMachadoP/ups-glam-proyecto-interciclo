import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

class Api {
  Api(this.base);
  String base;
  Map<String, String> get headers => {
    'Authorization':
        'Bearer ${Supabase.instance.client.auth.currentSession?.accessToken ?? ''}',
    'Content-Type': 'application/json',
  };
  Future<dynamic> call(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final req = http.Request(
      method,
      Uri.parse('${base.replaceAll(RegExp(r"/$"), "")}$path'),
    )..headers.addAll(headers);
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(
      await req.send().timeout(const Duration(seconds: 30)),
    );
    return decode(res);
  }

  dynamic decode(http.Response res) {
    dynamic result;
    try {
      result = jsonDecode(res.body);
    } catch (_) {
      throw Exception('Respuesta inválida del servidor (${res.statusCode}).');
    }
    if (res.statusCode >= 400) {
      throw Exception(
        result is Map
            ? result['error'] ?? 'Error HTTP ${res.statusCode}'
            : 'Error HTTP ${res.statusCode}',
      );
    }
    return result;
  }

  Future<Map<String, dynamic>> process(
    Uint8List bytes,
    String filter,
    Map<String, dynamic> params,
    int threads,
  ) async {
    final r = http.MultipartRequest('POST', Uri.parse('$base/api/process'));
    r.headers['Authorization'] = headers['Authorization']!;
    r.fields.addAll({
      'filter': filter,
      'parameters': jsonEncode(params),
      'threads': '$threads',
    });
    r.files.add(
      http.MultipartFile.fromBytes('image', bytes, filename: 'input.jpg'),
    );
    return Map<String, dynamic>.from(
      decode(
        await http.Response.fromStream(
          await r.send().timeout(const Duration(seconds: 45)),
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> processProfileAvatar(Uint8List bytes) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${base.replaceAll(RegExp(r"/$"), "")}/api/me/avatar'),
    );
    request.headers['Authorization'] = headers['Authorization']!;
    request.files.add(
      http.MultipartFile.fromBytes('image', bytes, filename: 'profile-photo'),
    );
    final response = await http.Response.fromStream(
      await request.send().timeout(const Duration(seconds: 45)),
    );
    return Map<String, dynamic>.from(decode(response) as Map);
  }
}
