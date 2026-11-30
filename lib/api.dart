import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Endereço e chave pública do projeto Supabase HubWork.
/// A chave publicável pode ficar no app: as tabelas são fechadas (RLS) e
/// tudo passa pelas funções do banco, que conferem quem está logado.
const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://aeocxnugbeqyfqmfgceu.supabase.co',
);
const supabaseKey = String.fromEnvironment(
  'SUPABASE_KEY',
  defaultValue: 'sb_publishable_haAkTMaNcNpiTr2YVfMprA_VdSsk4NX',
);

/// Endereço público da foto de perfil guardada no Storage (bucket "avatars").
String? avatarUrl(Map user) {
  final path = user['avatar'];
  return path is String && path.isNotEmpty
      ? '$supabaseUrl/storage/v1/object/public/avatars/$path'
      : null;
}

const _photoTypes = {
  'image/png': 'png',
  'image/jpeg': 'jpg',
  'image/webp': 'webp',
  'image/gif': 'gif',
};

Future<void> initHubApi() =>
    Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);

/// Mesma interface de antes (`request()` e `request({'action': ...})`),
/// agora falando direto com o Supabase em vez do servidor Node.
class HubApi {
  SupabaseClient get _db => Supabase.instance.client;
  GoTrueClient get _auth => _db.auth;

  Future<Map<String, dynamic>> request([Map<String, dynamic>? body]) async {
    try {
      return await _handle(body).timeout(const Duration(seconds: 20));
    } on AuthException catch (e) {
      throw Exception(_authMessage(e));
    } on StorageException catch (e) {
      throw Exception(
        e.statusCode == '413'
            ? 'A foto deve ter no máximo 2 MB.'
            : 'Não foi possível enviar a foto. Tente novamente.',
      );
    } on PostgrestException catch (e) {
      // Mensagens de validação da função hub() vêm prontas em português.
      throw Exception(
        e.code == 'P0001'
            ? e.message
            : 'Não foi possível salvar. Tente novamente.',
      );
    } on Exception catch (e) {
      final text = e.toString();
      if (text.startsWith('Exception: ')) rethrow;
      throw Exception('Não foi possível conectar ao HubWork.');
    }
  }

  Future<Map<String, dynamic>> _hub([Map<String, dynamic>? body]) async {
    final data = await _db.rpc('hub', params: {'body': body});
    return Map<String, dynamic>.from(data as Map);
  }

  Future<Map<String, dynamic>> _handle(Map<String, dynamic>? body) async {
    final action = body?['action'];
    switch (action) {
      case null:
        return _hub();
      case 'login':
        _check(
          body!['password'] is String && body['password'].length <= 128,
          'E-mail ou senha incorretos.',
        );
        try {
          await _auth.signInWithPassword(
            email: _email(body['email']),
            password: body['password'],
          );
        } on AuthException catch (e) {
          if (e.code == 'email_not_confirmed') {
            throw Exception(
              'Confirme seu e-mail pelo link que enviamos antes de entrar.',
            );
          }
          throw Exception('E-mail ou senha incorretos.');
        }
        final state = await _hub();
        if (state['user'] == null) {
          await _auth.signOut();
          throw Exception('E-mail ou senha incorretos.');
        }
        return state;
      case 'register':
        final name = _text(body!['name'], 80);
        final mail = _email(body['email']);
        final password = body['password'];
        _check(
          password is String && password.length >= 8 && password.length <= 128,
          'A senha deve ter entre 8 e 128 caracteres.',
        );
        _check(
          ['client', 'professional'].contains(body['role']),
          'Selecione seu perfil.',
        );
        final res = await _auth.signUp(
          email: mail,
          password: password,
          data: {'name': name, 'role': body['role']},
        );
        if (res.user != null && (res.user!.identities ?? []).isEmpty) {
          throw Exception('Já existe uma conta com este e-mail.');
        }
        if (res.session == null) {
          return {
            'user': null,
            'message':
                'Cadastro criado! Confirme seu e-mail pelo link que enviamos e depois entre na sua conta.',
          };
        }
        return _hub();
      case 'recover':
        await _db.rpc('hub_recover', params: {'email': _email(body!['email'])});
        return {
          'message':
              'Se o e-mail estiver cadastrado, a solicitação ficará disponível para o administrador. O envio de e-mail ainda não está conectado.',
        };
      case 'logout':
        await _auth.signOut();
        return {'user': null};
      case 'password':
        final email = _auth.currentUser?.email;
        _check(email != null, 'Entre na sua conta para continuar.');
        _check(body!['current'] is String, 'Senha atual incorreta.');
        try {
          await _auth.signInWithPassword(
            email: email!,
            password: body['current'],
          );
        } on AuthException {
          throw Exception('Senha atual incorreta.');
        }
        final password = body['password'];
        _check(
          password is String && password.length >= 8 && password.length <= 128,
          'Use uma senha de 8 a 128 caracteres.',
        );
        await _auth.updateUser(UserAttributes(password: password));
        return _hub();
      case 'profile':
        final mail = _email(body!['email']);
        final current = (_auth.currentUser?.email ?? '').toLowerCase();
        final state = await _hub(body);
        if (mail != current) {
          await _auth.updateUser(UserAttributes(email: mail));
          return {
            ...state,
            'message':
                'Enviamos um link para o novo e-mail. A troca vale depois da confirmação.',
          };
        }
        return state;
      case 'avatar':
        final uid = _auth.currentUser?.id;
        _check(uid != null, 'Entre na sua conta para continuar.');
        final old = body!['old'];
        String? path;
        if (body['bytes'] != null) {
          final bytes = body['bytes'] as Uint8List;
          final ext = _photoTypes[body['type']];
          _check(ext != null, 'Escolha uma imagem PNG, JPG, WEBP ou GIF.');
          _check(
            bytes.length <= 2 * 1024 * 1024,
            'A foto deve ter no máximo 2 MB.',
          );
          path = '$uid/foto-${DateTime.now().millisecondsSinceEpoch}.$ext';
          await _db.storage
              .from('avatars')
              .uploadBinary(
                path,
                bytes,
                fileOptions: FileOptions(contentType: body['type']),
              );
        }
        final data = await _db.rpc('hub_avatar', params: {'path': path});
        if (old is String && old.isNotEmpty && old != path) {
          // A foto antiga sai do Storage; se falhar, só sobra um arquivo sem uso.
          try {
            await _db.storage.from('avatars').remove([old]);
          } catch (_) {}
        }
        return {
          ...Map<String, dynamic>.from(data as Map),
          'message': path == null ? 'Foto removida.' : 'Foto atualizada.',
        };
      default:
        return _hub(body);
    }
  }

  void _check(bool ok, String message) {
    if (!ok) throw Exception(message);
  }

  String _text(dynamic v, int max) {
    _check(
      v is String && v.trim().isNotEmpty && v.length <= max,
      'Confira os campos preenchidos.',
    );
    return (v as String).trim();
  }

  String _email(dynamic v) {
    final s = _text(v, 200).toLowerCase();
    _check(
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s),
      'Digite um e-mail válido.',
    );
    return s;
  }

  String _authMessage(AuthException e) {
    if (e.code == 'user_already_exists' || e.code == 'email_exists') {
      return 'Já existe uma conta com este e-mail.';
    }
    if (e.code == 'over_request_rate_limit' ||
        e.code == 'over_email_send_rate_limit') {
      return 'Muitas tentativas. Aguarde alguns minutos.';
    }
    if (e.code == 'weak_password') return 'Escolha uma senha mais forte.';
    if (e.code == 'email_address_invalid') return 'Digite um e-mail válido.';
    return 'Não foi possível concluir a ação. Tente novamente.';
  }
}
