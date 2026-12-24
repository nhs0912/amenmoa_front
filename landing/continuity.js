// Never transfer session credentials or storage across origins.
(() => {
  const installed = navigator.standalone === true || matchMedia('(display-mode: standalone)').matches;
  let returning = installed;
  try {
    returning ||= localStorage.getItem('amenmoa.lastOpenedRelease') !== null ||
      localStorage.getItem('flutter.appLanguage') !== null ||
      sessionStorage.getItem('amenmoa.discovery') !== null;
  } catch {
    // Prefer the original app when the browser blocks storage.
    returning = true;
  }
  if (location.pathname === '/') {
    if (returning || location.hash || /[?&](?!utm_[^=]*=|gclid=|fbclid=)[^&]+/.test(location.search)) {
      location.replace('/index.html' + location.search + location.hash);
      return;
    }
    let preferred;
    try { preferred = localStorage.getItem('amenmoa.language'); } catch {}
    location.replace(preferred === 'ko' || (preferred !== 'en' && /^ko/i.test(navigator.language)) ? '/ko' : '/en');
    return;
  }
  if (returning) {
    document.querySelectorAll('.actions a, a.cta').forEach(link => {
      if (/^#(start|create|invite=[A-Za-z0-9_-]{43})$/.test(link.hash)) {
        link.href = '/index.html' + link.hash;
      }
    });
  }
})();
