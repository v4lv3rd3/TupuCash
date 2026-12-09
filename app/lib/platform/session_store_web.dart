import 'package:web/web.dart' as web;

import 'session_store.dart';

const _key = 'tupucash.session';
const _sharedKey = 'tupucash.shared';

/// La sesión en el almacenamiento del navegador. Con «Ordenador compartido», en el de la pestaña (se borra al cerrarla).
class BrowserSessionStore implements SessionStore {
  web.Storage get _store => sharedComputer ? web.window.sessionStorage : web.window.localStorage;

  @override
  Future<String?> read() async => _store.getItem(_key);

  @override
  Future<void> write(String value) async => _store.setItem(_key, value);

  @override
  Future<void> delete() async {
    web.window.localStorage.removeItem(_key);
    web.window.sessionStorage.removeItem(_key);
  }
}

SessionStore platformSessionStore() => BrowserSessionStore();

/// «Ordenador compartido»: no se guarda nada que sobreviva a la pestaña.
bool get sharedComputer => web.window.sessionStorage.getItem(_sharedKey) == '1';
set sharedComputer(bool v) => v ? web.window.sessionStorage.setItem(_sharedKey, '1') : web.window.sessionStorage.removeItem(_sharedKey);
