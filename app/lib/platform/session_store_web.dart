import 'package:web/web.dart' as web;

import 'session_store.dart';

const _key = 'tupucash.session';
const _sharedKey = 'tupucash.shared';

/// La sesión en el almacenamiento del navegador. Con «Ordenador compartido», en el de la pestaña (se borra al cerrarla).
class BrowserSessionStore implements SessionStore {
  final String key;
  BrowserSessionStore([this.key = _key]);
  web.Storage get _store => sharedComputer ? web.window.sessionStorage : web.window.localStorage;

  @override
  Future<String?> read() async => _store.getItem(key);

  @override
  Future<void> write(String value) async => _store.setItem(key, value);

  @override
  Future<void> delete() async {
    web.window.localStorage.removeItem(key);
    web.window.sessionStorage.removeItem(key);
  }
}

SessionStore platformSessionStore() => BrowserSessionStore();

/// Las claves del cifrado de extremo a extremo de este navegador (como la sesión: con «ordenador compartido», solo
/// mientras dure la pestaña).
SessionStore platformE2eStore() => BrowserSessionStore('tupucash.e2e');

/// «Ordenador compartido»: no se guarda nada que sobreviva a la pestaña.
bool get sharedComputer => web.window.sessionStorage.getItem(_sharedKey) == '1';
set sharedComputer(bool v) => v ? web.window.sessionStorage.setItem(_sharedKey, '1') : web.window.sessionStorage.removeItem(_sharedKey);
