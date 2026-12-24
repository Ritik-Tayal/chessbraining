import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../api/chessbraining_api.dart';
import 'guest_session.dart';
import 'google_button_stub.dart'
    if (dart.library.js_interop) 'package:google_sign_in_web/web_only.dart'
    as google_web;

class Account {
  const Account(this.player, this.token, this.expiresAt);
  final GuestSession player;
  final String token;
  final DateTime expiresAt;
}

class AccountClient extends http.BaseClient {
  AccountClient(this.account, {http.Client? client})
      : _inner = client ?? http.Client();
  final Account account;
  final http.Client _inner;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.origin !=
        Uri.parse(ChessbrainingApi.defaultBaseUrl).origin) {
      throw StateError('Sign out before changing servers.');
    }
    request.headers['Authorization'] = 'Bearer ${account.token}';
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

class AccountScope extends InheritedWidget {
  const AccountScope(
      {required this.signedIn,
      required this.change,
      required super.child,
      super.key});
  final bool signedIn;
  final ValueChanged<Account?> change;

  @override
  bool updateShouldNotify(AccountScope oldWidget) =>
      signedIn != oldWidget.signedIn;

  static Widget controls(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AccountScope>();
    if (scope == null) return const SizedBox.shrink();
    return OutlinedButton(
      onPressed: () async {
        if (scope.signedIn) {
          scope.change(null);
          return;
        }
        final result = await showDialog<Account>(
            context: context, builder: (_) => const _LoginDialog());
        if (result != null && context.mounted) scope.change(result);
      },
      child: Text(scope.signedIn ? 'Sign out' : 'Sign in or register'),
    );
  }
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog();

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  static const base = ChessbrainingApi.defaultBaseUrl;
  static Future<void>? googleSetup;
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  StreamSubscription<GoogleSignInAuthenticationEvent>? events;
  bool register = false;
  bool busy = false;
  bool googleReady = false;
  String? error;

  @override
  void initState() {
    super.initState();
    unawaited(setupGoogle());
  }

  Future<void> setupGoogle() async {
    try {
      final response = await http
          .get(Uri.parse('$base/auth/config'))
          .timeout(const Duration(seconds: 75));
      final id = jsonDecode(response.body)['googleClientId'] as String;
      if (!mounted || id.isEmpty) return;
      final google = GoogleSignIn.instance;
      googleSetup ??= google.initialize(
          clientId: kIsWeb ? id : null, serverClientId: kIsWeb ? null : id);
      await googleSetup;
      if (!mounted || (!kIsWeb && !google.supportsAuthenticate())) return;
      events = google.authenticationEvents.listen((event) {
        if (event is GoogleSignInAuthenticationEventSignIn) {
          unawaited(submit(
              'google', {'credential': event.user.authentication.idToken}));
        }
      }, onError: (Object _) => googleFailure());
      setState(() => googleReady = true);
    } catch (_) {
      if (mounted) googleFailure();
    }
  }

  void googleFailure() {
    if (mounted) {
      setState(() => error = 'Google sign-in unavailable. Try email.');
    }
  }

  Future<void> submit(String method, Map<String, dynamic> data) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = await http
          .post(Uri.parse('$base/auth/$method'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(data))
          .timeout(const Duration(seconds: 75));
      if (!mounted) return;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        setState(() => error = body['message'] as String? ?? 'Sign-in failed.');
        return;
      }
      final user = body['user'];
      Navigator.pop(
          context,
          Account(
              GuestSession(
                  playerId: user['playerId'], playerName: user['playerName']),
              body['token'],
              DateTime.parse(body['expiresAt'])));
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not sign in. Check your connection.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    events?.cancel();
    email.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(register ? 'Create account' : 'Sign in'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (register)
          TextField(
              controller: name,
              maxLength: 32,
              decoration: const InputDecoration(labelText: 'Player name')),
        TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email')),
        TextField(
            controller: password,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
                labelText: 'Password',
                helperText: register ? '12 to 128 characters' : null)),
        if (error != null)
          Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: busy
                ? null
                : () => submit(register ? 'register' : 'login', {
                      'playerName': name.text,
                      'email': email.text,
                      'password': password.text,
                    }),
            child: Text(busy
                ? 'Please wait'
                : register
                    ? 'Register'
                    : 'Sign in')),
        TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                      register = !register;
                      error = null;
                    }),
            child: Text(
                register ? 'Already registered? Sign in' : 'Create account')),
        if (googleReady)
          if (kIsWeb)
            google_web.renderButton()
          else
            OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        try {
                          await GoogleSignIn.instance.authenticate();
                        } catch (_) {
                          googleFailure();
                        }
                      },
                child: const Text('Sign in with Google')),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'))
      ],
    );
  }
}
