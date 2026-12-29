(() => {
  const form = document.querySelector('#academy-login-form');
  const status = document.querySelector('#academy-login-status');
  if (!form || !status) return;
  const show = key => window.AcademyI18n.setStatus(status, () => window.AcademyI18n.t(key));
  form.addEventListener('submit', async event => {
    event.preventDefault();
    const token = document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) { show('auth_unavailable'); return; }
    const button = form.querySelector('button[type="submit"]');
    button.disabled = true;
    try {
      const response = await fetch(form.action, {
        method: 'POST', credentials: 'same-origin',
        headers: { 'X-CSRF-Token': token }, body: new URLSearchParams(new FormData(form))
      });
      if (response.ok) { window.location.assign(form.dataset.successPath === '/academy/admin' ? '/academy/admin' : '/Step01'); return; }
      show(response.status === 429 ? 'auth_rate' : 'auth_unavailable');
    } catch (_) { show('auth_unavailable'); }
    button.disabled = false;
  });
})();
