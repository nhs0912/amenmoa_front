(() => {
  document.querySelectorAll('nav a').forEach(link => link.addEventListener('click', () => {
    try { localStorage.setItem('amenmoa.language',link.lang); } catch {}
  }));
  const track = event => fetch('/api/v1/discovery/event', {
    method:'POST', credentials:'omit', referrerPolicy:'no-referrer', keepalive:true, body:event
  }).catch(() => {});
  track('landing_view');
  document.querySelectorAll('.actions a').forEach(link =>
    link.addEventListener('click', () => track('cta_start_click')));
})();
