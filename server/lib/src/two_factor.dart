import 'api.dart' show ApiError;
import 'store.dart';
import 'totp.dart';

/// Verificación en dos pasos (TOTP) de las cuentas: lo común a la API de la app y al panel. Quien llama comprueba
/// antes la contraseña donde haga falta.
class TwoFactorFlows {
  final Store store;
  final DateTime Function() now;
  TwoFactorFlows(this.store, this.now);

  /// Comprueba el segundo paso al entrar: un código de la app o uno de recuperación (que se gasta). Sin 2FA activada no
  /// hace nada. `otp_required` si falta; `bad_otp` si no vale.
  void check(String userId, String? otp) {
    final tf = store.twoFactorOf(userId);
    if (!tf.enabled) return;
    final typed = (otp ?? '').trim();
    if (typed.isEmpty) throw const ApiError(401, 'otp_required', 'Falta el código de verificación');
    if (typed.length > 32) throw const ApiError(401, 'bad_otp');
    final step = Totp.verify(tf.secret!, typed, now(), lastStep: tf.lastStep);
    if (step != null) {
      store.setTotpLastStep(userId, step);
      return;
    }
    final h = Totp.recoveryHash(typed);
    if (typed.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length == 10 && tf.recoveryHashes.contains(h)) {
      store.setRecoveryHashes(userId, [...tf.recoveryHashes]..remove(h));
      return;
    }
    throw const ApiError(401, 'bad_otp', 'El código no es válido');
  }

  /// Empezar a activarla: un secreto nuevo (aún sin valer hasta confirmar un código) y su dirección para la app.
  Map<String, Object?> setup(User u) {
    final secret = Totp.newSecret();
    store.setTotpPending(u.id, secret);
    return {'secret': secret, 'uri': Totp.uri(secret, u.username)};
  }

  /// Confirmar con un código de la app: queda activada y se dan los códigos de recuperación (una sola vez).
  Map<String, Object?> enable(User u, String code) {
    final pending = store.twoFactorOf(u.id).pending;
    if (pending == null) throw const ApiError(409, 'no_pending', 'Empieza otra vez la activación');
    final step = Totp.verify(pending, code, now());
    if (step == null) throw const ApiError(400, 'bad_otp', 'El código no es válido');
    final codes = Totp.newRecoveryCodes();
    store.enableTotp(u.id, pending, step, [for (final c in codes) Totp.recoveryHash(c)]);
    return {'recoveryCodes': codes};
  }
}
