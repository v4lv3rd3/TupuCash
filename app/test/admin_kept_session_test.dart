import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/ui/admin_in_app.dart';
import 'package:tupucash/ui/guide.dart' show appLocked;

/// El panel dentro de la app: su sesión se guarda 5 minutos al salir (solo en memoria) para no pedir otra vez la
/// contraseña y el código; se tira al pasar ese rato, al bloquearse la app o con otra cuenta.
void main() {
  tearDown(KeptAdminSession.drop);

  testWidgets('se reutiliza si se vuelve antes de 5 minutos; después, una nueva', (tester) async {
    final a = KeptAdminSession.take('https://casa.lan:8444/', 'AA:BB', 'u1');
    KeptAdminSession.keep(a);
    await tester.pump(const Duration(minutes: 4));
    final b = KeptAdminSession.take('https://casa.lan:8444/', 'AA:BB', 'u1');
    expect(identical(a, b), isTrue, reason: 'sin volver a entrar');
    KeptAdminSession.keep(b);
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    expect(identical(KeptAdminSession.take('https://casa.lan:8444/', 'AA:BB', 'u1'), b), isFalse, reason: 'caducada');
  });

  testWidgets('otra cuenta u otro servidor: no vale la de antes; al bloquearse la app, se tira', (tester) async {
    final a = KeptAdminSession.take('https://casa.lan:8444/', 'AA:BB', 'u1');
    KeptAdminSession.keep(a);
    expect(identical(KeptAdminSession.take('https://casa.lan:8444/', 'AA:BB', 'u2'), a), isFalse);
    final c = KeptAdminSession.take('https://casa.lan:8444/', 'AA:BB', 'u1');
    KeptAdminSession.keep(c);
    appLocked.value = true;
    appLocked.value = false;
    expect(identical(KeptAdminSession.take('https://casa.lan:8444/', 'AA:BB', 'u1'), c), isFalse, reason: 'bloqueada: fuera');
  });
}
