// Entrar al panel de administración con un formulario HTML normal (lo entienden los gestores de contraseñas).
(function () {
  'use strict';
  var es = (navigator.language || 'es').toLowerCase().indexOf('es') === 0;
  var t = es ? {
    title: 'Administración', note: 'Solo para administradores del servidor', user: 'Usuario', pass: 'Contraseña',
    go: 'Entrar', bad: 'Usuario o contraseña incorrectos, o no es administrador',
    many: 'Demasiados intentos: espera unos minutos', net: 'No se ha podido hablar con el servidor',
    busy: 'El servidor está ocupado: prueba en un momento', other: 'No se ha podido entrar',
    otp: 'Código de verificación', otpSub: 'Las 6 cifras de tu app de códigos (o un código de recuperación)',
    otpNeeded: 'Escribe el código de tu app de códigos', otpUseRecovery: 'Usar un código de recuperación', otpUseApp: 'Usar el código de la app', otpBad: 'El código no es válido (o ya se usó)'
  } : {
    title: 'Administration', note: 'For server administrators only', user: 'Username', pass: 'Password',
    go: 'Sign in', bad: 'Wrong username or password, or not an administrator',
    many: 'Too many attempts: wait a few minutes', net: 'Could not reach the server',
    busy: 'The server is busy: try again in a moment', other: 'Could not sign in',
    otp: 'Verification code', otpSub: 'The 6 digits from your authenticator app (or a recovery code)',
    otpNeeded: 'Enter the code from your authenticator app', otpUseRecovery: 'Use a recovery code', otpUseApp: 'Use the app code', otpBad: 'The code is not valid (or was already used)'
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
  var button = form.querySelector('button[type=submit]');
  var otpBox = document.getElementById('otpbox');
  // El código: teclado numérico y «123 456» mientras se escribe; o, si se elige, un código de recuperación («ABCDE-FGHJK»).
  var otpInput = document.getElementById('otp'), otpMode = document.getElementById('otpmode'), recovery = false;
  otpInput.addEventListener('input', function () {
    var v = recovery ? otpInput.value.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 10)
      : otpInput.value.replace(/\D/g, '').slice(0, 6);
    var cut = recovery ? 5 : 3, sep = recovery ? '-' : ' ';
    otpInput.value = v.length > cut ? v.slice(0, cut) + sep + v.slice(cut) : v;
  });
  otpMode.addEventListener('click', function () {
    recovery = !recovery;
    otpInput.value = '';
    otpInput.setAttribute('inputmode', recovery ? 'text' : 'numeric');
    otpInput.setAttribute('autocomplete', recovery ? 'off' : 'one-time-code');
    otpMode.textContent = recovery ? t.otpUseApp : t.otpUseRecovery;
    otpInput.focus();
  });
  form.addEventListener('submit', function (e) {
    e.preventDefault();
    error.textContent = '';
    button.disabled = true;
    fetch(api + 'login', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'content-type': 'application/json', 'x-tupucash-admin': '1' },
      body: JSON.stringify({
        username: form.username.value.trim(), password: form.password.value,
        otp: otpBox.hidden ? undefined : form.otp.value.trim()
      })
    }).then(function (r) {
      if (r.ok) {
        location.replace('./');
        return;
      }
      return r.json().catch(function () { return {}; }).then(function (b) {
        var code = (b && b.error) || '';
        button.disabled = false;
        // Verificación en dos pasos: aparece el campo del código y se pide.
        if (code === 'otp_required' || code === 'bad_otp') {
          otpBox.hidden = false;
          error.textContent = code === 'bad_otp' ? t.otpBad : t.otpNeeded;
          form.otp.value = '';
          form.otp.focus();
          return;
        }
        error.textContent = code === 'bad_credentials' ? t.bad : code === 'too_many_attempts' ? t.many
          : code === 'busy' ? t.busy : t.other;
        form.password.select();
      });
    }).catch(function () {
      error.textContent = t.net;
      button.disabled = false;
    });
  });
})();
