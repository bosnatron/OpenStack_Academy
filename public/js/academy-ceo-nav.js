// Static pages have no server-side layout; ask the server to verify the session.
(async () => {
  try {
    const response = await fetch('/academy/api/ceo-dashboard', {credentials: 'same-origin', cache: 'no-store'});
    if (!response.ok || document.getElementById('ceo-dashboard-link')) return;
    const brand = document.querySelector('.site-header .brand');
    if (!brand) return;
    const link = document.createElement('a');
    link.id = 'ceo-dashboard-link';
    link.href = '/academy/admin';
    link.textContent = 'CEO Dashboard';
    brand.insertAdjacentElement('afterend', link);
  } catch (_) { /* Without verification, do not show the link. */ }
})();
