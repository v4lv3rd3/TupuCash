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
    devices: 'Tienes demasiados dispositivos: quita alguno desde la app o el panel',
    otp: 'Código de verificación', otpSub: 'Las 6 cifras de tu app de códigos (o un código de recuperación)',
    otpNeeded: 'Escribe el código de tu app de códigos', otpUseRecovery: 'Usar un código de recuperación', otpUseApp: 'Usar el código de la app', otpBad: 'El código no es válido (o ya se usó)'
  } : {
    title: 'Your finances', note: 'Sign in with your server account', user: 'Username', pass: 'Password',
    shared: 'Shared computer', sharedSub: 'Nothing is kept: closing the tab erases everything',
    go: 'Sign in', bad: 'Wrong username or password', many: 'Too many attempts: wait a few minutes',
    net: 'Could not reach the server', busy: 'The server is busy: try again in a moment', other: 'Could not sign in',
    setup: 'This server has no accounts yet: create the first one from the app or the panel.',
    devices: 'You have too many devices: remove one from the app or the panel',
    otp: 'Verification code', otpSub: 'The 6 digits from your authenticator app (or a recovery code)',
    otpNeeded: 'Enter the code from your authenticator app', otpUseRecovery: 'Use a recovery code', otpUseApp: 'Use the app code', otpBad: 'The code is not valid (or was already used)'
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
        device: { name: deviceName(), platform: 'web' },
        otp: otpBox.hidden ? undefined : form.otp.value.trim()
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
          // Para abrir las huchas cifradas sin volver a pedirla: la app la recoge al arrancar y la borra enseguida (y no
          // vale pasados unos minutos). Solo en esta pestaña.
          sessionStorage.setItem('tupucash.pw', JSON.stringify({ p: form.password.value, t: Date.now() }));
          location.replace('./');
          return;
        }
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
          : code === 'busy' ? t.busy : code === 'too_many_devices' ? t.devices : t.other;
        form.password.select();
      });
    }).catch(function () {
      error.textContent = t.net;
      button.disabled = false;
    });
  });
})();
