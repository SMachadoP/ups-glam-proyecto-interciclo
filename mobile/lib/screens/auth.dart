part of '../main.dart';

class SessionGate extends StatelessWidget {
  const SessionGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: Supabase.instance.client.auth.onAuthStateChange,
    builder:
        (context, snapshot) =>
            Supabase.instance.client.auth.currentSession == null
                ? const Login()
                : const Home(),
  );
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController();
  bool register = false, busy = false;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (register) {
        final result = await Supabase.instance.client.auth.signUp(
          email: email.text.trim(),
          password: password.text,
          data: {
            'display_name':
                name.text.trim().isEmpty ? 'Usuario UPS' : name.text.trim(),
          },
        );
        if (mounted && result.session == null) {
          message(
            context,
            'Revisa tu correo para confirmar la cuenta y luego inicia sesión.',
          );
        }
      } else {
        await Supabase.instance.client.auth.signInWithPassword(
          email: email.text.trim(),
          password: password.text,
        );
      }
    } catch (e) {
      if (mounted) message(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('UPSGlam'),
      actions: [
        IconButton(
          onPressed: () => configureApi(context),
          icon: const Icon(Icons.settings),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(24),
          children: [
            const Icon(Icons.auto_awesome, size: 64, color: Color(0xff173f70)),
            const SizedBox(height: 20),
            Text(
              register ? 'Crea tu cuenta' : 'Tus imágenes, en paralelo',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 24),
            if (register) ...[
              TextField(
                controller: name,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'Nombre visible'),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Correo'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Contraseña'),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy ? null : submit,
              child: Text(
                busy
                    ? 'Espera…'
                    : register
                    ? 'Registrarme'
                    : 'Ingresar',
              ),
            ),
            TextButton(
              onPressed:
                  busy ? null : () => setState(() => register = !register),
              child: Text(register ? 'Ya tengo cuenta' : 'Crear una cuenta'),
            ),
          ],
        ),
      ),
    ),
  );
}
