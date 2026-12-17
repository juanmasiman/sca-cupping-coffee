/* Microsoft Clarity: grabaciones de visitas y mapas de calor.
   Para activarlo, poné el código del proyecto de clarity.microsoft.com en CLARITY_ID.
   Vacío = no carga nada. Los campos de nombre, WhatsApp y correo van enmascarados
   (data-clarity-mask), así que en las grabaciones no se leen. */
(function () {
  var CLARITY_ID = 'zubqpw843h';
  if (!CLARITY_ID) return;
  window.clarity = window.clarity || function () { (window.clarity.q = window.clarity.q || []).push(arguments); };
  var s = document.createElement('script');
  s.async = true;
  s.src = 'https://www.clarity.ms/tag/' + encodeURIComponent(CLARITY_ID);
  document.head.appendChild(s);
})();
