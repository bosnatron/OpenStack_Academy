(() => {
  const form = document.querySelector('#academy-logout-form');
  const status = document.querySelector('#academy-logout-status');
  if (!form || !status) return;
  form.addEventListener('submit', async event => {
    event.preventDefault();
    const token = document.querySelector('meta[name="csrf-token"]')?.content;
    try {
      if (!token) throw new Error('token unavailable');
      const response = await fetch(form.action, { method: 'POST', credentials: 'same-origin', headers: { 'X-CSRF-Token': token } });
      if (!response.ok) throw new Error('logout unavailable');
      window.location.assign(form.dataset.target === '/academy/admin/sign-in' ? '/academy/admin/sign-in' : '/');
    } catch (_) {
      window.AcademyI18n.setStatus(status, () => window.AcademyI18n.t('auth_logout_error'));
    }
  });
})();
