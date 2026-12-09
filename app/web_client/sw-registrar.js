// Registra el service worker del cliente web (si el navegador lo permite: hace falta https con certificado válido).
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register('sw.js').catch(function () {});
}
