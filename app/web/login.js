// Entrar al panel de administración con un formulario HTML normal (lo entienden los gestores de contraseñas).
(function () {
  'use strict';
  var es = (navigator.language || 'es').toLowerCase().indexOf('es') === 0;
  var t = es ? {
    title: 'Administración', note: 'Solo para administradores del servidor', user: 'Usuario', pass: 'Contraseña',
    go: 'Entrar', bad: 'Usuario o contraseña incorrectos, o no es administrador',
    many: 'Demasiados intentos: espera unos minutos', net: 'No se ha podido hablar con el servidor',
    busy: 'El servidor está ocupado: prueba en un momento', other: 'No se ha podido entrar'
  } : {
    title: 'Administration', note: 'For server administrators only', user: 'Username', pass: 'Password',
    go: 'Sign in', bad: 'Wrong username or password, or not an administrator',
    many: 'Too many attempts: wait a few minutes', net: 'Could not reach the server',
    busy: 'The server is busy: try again in a moment', other: 'Could not sign in'
  };
  document.documentElement.lang = es ? 'es' : 'en';
  document.querySelectorAll('[data-t]').forEach(function (el) { el.textContent = t[el.getAttribute('data-t')]; });

  var api = 'admin/api/';
  // Con sesión abierta, directamente al panel.
  fetch(api + 'session', { credentials: 'same-origin' }).then(function (r) {
    if (r.ok) location.replace('./');
  }).catch(function () {});

  var form = document.getElementById('login');
  var error = document.getElementById('error');
  var button = form.querySelector('button');
  form.addEventListener('submit', function (e) {
    e.preventDefault();
    error.textContent = '';
    button.disabled = true;
    fetch(api + 'login', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'content-type': 'application/json', 'x-tupucash-admin': '1' },
      body: JSON.stringify({ username: form.username.value.trim(), password: form.password.value })
    }).then(function (r) {
      if (r.ok) {
        location.replace('./');
        return;
      }
      return r.json().catch(function () { return {}; }).then(function (b) {
        var code = (b && b.error) || '';
        error.textContent = code === 'bad_credentials' ? t.bad : code === 'too_many_attempts' ? t.many
          : code === 'busy' ? t.busy : t.other;
        button.disabled = false;
        form.password.select();
      });
    }).catch(function () {
      error.textContent = t.net;
      button.disabled = false;
    });
  });
})();
