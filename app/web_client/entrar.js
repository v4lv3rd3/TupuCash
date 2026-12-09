// Entrar al cliente web con un formulario HTML normal (lo entienden los gestores de contraseñas). Guarda la sesión como
// la guarda la app (`SyncSession`) en el almacenamiento del navegador (o solo en el de la pestaña con «Ordenador
// compartido») y pasa a la app.
(function () {
  'use strict';
  var es = (navigator.language || 'es').toLowerCase().indexOf('es') === 0;
  var t = es ? {
    title: 'Tus finanzas', note: 'Entra con tu cuenta del servidor', user: 'Usuario', pass: 'Contraseña',
    shared: 'Ordenador compartido', sharedSub: 'No se guarda nada: al cerrar la pestaña se borra todo',
    go: 'Entrar', bad: 'Usuario o contraseña incorrectos', many: 'Demasiados intentos: espera unos minutos',
    net: 'No se ha podido hablar con el servidor', busy: 'El servidor está ocupado: prueba en un momento',
    other: 'No se ha podido entrar', setup: 'Este servidor aún no tiene cuentas: crea la primera desde la app o el panel.',
    devices: 'Tienes demasiados dispositivos: quita alguno desde la app o el panel'
  } : {
    title: 'Your finances', note: 'Sign in with your server account', user: 'Username', pass: 'Password',
    shared: 'Shared computer', sharedSub: 'Nothing is kept: closing the tab erases everything',
    go: 'Sign in', bad: 'Wrong username or password', many: 'Too many attempts: wait a few minutes',
    net: 'Could not reach the server', busy: 'The server is busy: try again in a moment', other: 'Could not sign in',
    setup: 'This server has no accounts yet: create the first one from the app or the panel.',
    devices: 'You have too many devices: remove one from the app or the panel'
  };
  document.documentElement.lang = es ? 'es' : 'en';
  document.querySelectorAll('[data-t]').forEach(function (el) { el.textContent = t[el.getAttribute('data-t')]; });

  var KEY = 'tupucash.session', SHARED = 'tupucash.shared';
  // Con sesión, directamente a la app.
  if (localStorage.getItem(KEY) || sessionStorage.getItem(KEY)) { location.replace('./'); return; }

  // Nombre de este dispositivo para el servidor: «Chrome en Windows», «Safari en iPhone»…
  function deviceName() {
    var ua = navigator.userAgent;
    var b = /Edg\//.test(ua) ? 'Edge' : /Firefox\//.test(ua) ? 'Firefox' : /Chrome\//.test(ua) ? 'Chrome'
      : /Safari\//.test(ua) ? 'Safari' : (es ? 'Navegador' : 'Browser');
    var os = /iPhone/.test(ua) ? 'iPhone' : /iPad/.test(ua) ? 'iPad' : /Android/.test(ua) ? 'Android'
      : /Windows/.test(ua) ? 'Windows' : /Mac OS X/.test(ua) ? 'Mac' : /Linux/.test(ua) ? 'Linux' : '';
    return os ? b + (es ? ' en ' : ' on ') + os : b;
  }

  var form = document.getElementById('login');
  var error = document.getElementById('error');
  var button = form.querySelector('button');
  var info = null;
  fetch('api/info').then(function (r) { return r.json(); }).then(function (j) {
    info = j;
    if (j.needsSetup) { document.getElementById('note').textContent = t.setup; button.disabled = true; }
  }).catch(function () { error.textContent = t.net; });

  form.addEventListener('submit', function (e) {
    e.preventDefault();
    error.textContent = '';
    button.disabled = true;
    fetch('api/auth/login', {
      method: 'POST',
      headers: { 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify({
        username: form.username.value.trim(), password: form.password.value,
        device: { name: deviceName(), platform: 'web' }
      })
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (b) {
        if (r.ok && b.token && b.user) {
          var shared = document.getElementById('shared').checked;
          var session = JSON.stringify({
            url: location.origin, pin: null, more: [], token: b.token, userId: b.user.id,
            username: b.user.username || '', deviceId: b.deviceId, isAdmin: b.user.isAdmin === true,
            serverId: info && info.serverId || null
          });
          var store = shared ? sessionStorage : localStorage;
          if (shared) sessionStorage.setItem(SHARED, '1'); else sessionStorage.removeItem(SHARED);
          store.setItem(KEY, session);
          store.setItem('tupucash.active', String(Date.now()));
          location.replace('./');
          return;
        }
        var code = (b && b.error) || '';
        error.textContent = code === 'bad_credentials' ? t.bad : code === 'too_many_attempts' ? t.many
          : code === 'busy' ? t.busy : code === 'too_many_devices' ? t.devices : t.other;
        button.disabled = false;
        form.password.select();
      });
    }).catch(function () {
      error.textContent = t.net;
      button.disabled = false;
    });
  });
})();
