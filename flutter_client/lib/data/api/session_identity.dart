import 'dart:convert';

/// Логічна сесія входу за токеном: однакова до і після звичайного оновлення токена, інша — після
/// нового входу (Supabase зберігає `session_id`). Токен розбираємо лише для порівняння на
/// телефоні; підпис і права перевіряє сервер. Немає потрібних полів — `null`.
typedef SessionIdentity = (String issuer, String user, String session, bool? anonymous);

SessionIdentity? sessionIdentity(String token) {
  try {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    if (claims is! Map<String, dynamic>) return null;
    final issuer = claims['iss'];
    final user = claims['sub'];
    final session = claims['session_id'];
    final anonymous = claims['is_anonymous'];
    if (issuer is! String || issuer.isEmpty ||
        user is! String || user.isEmpty ||
        session is! String || session.isEmpty ||
        (anonymous != null && anonymous is! bool)) {
      return null;
    }
    return (issuer, user, session, anonymous as bool?);
  } on FormatException {
    return null;
  }
}

/// Ключ сесії для кешу: оновлення токена його не змінює; незрозумілий токен — сам собі ключ.
Object? sessionKey(String? token) => token == null ? null : sessionIdentity(token) ?? token;
