(() => {
  'use strict';
  const form = document.querySelector('#verification-form');
  const status = document.querySelector('#verification-status');
  if (!form || !status) return;
  const show = key => window.AcademyI18n.setStatus(status, () => window.AcademyI18n.t(key));
  form.addEventListener('submit', async event => {
    event.preventDefault();
    const token = document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) { show('verification_error'); return; }
    const button = form.querySelector('button[type="submit"]');button.disabled = true;
    const fields = new URLSearchParams(new FormData(form));
    fields.set('language', document.documentElement.lang === 'en' ? 'en' : 'bs');
    try {
      const response = await fetch(form.action,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:fields});
      if (!response.ok) { show(response.status === 429 ? 'auth_rate' : 'verification_error'); return; }
      if (form.dataset.mode === 'confirm') { form.reset(); show('verification_done'); }
      else show('verification_sent');
    } catch (_) { show('verification_uncertain'); }
    finally { button.disabled = false; }
  });
})();
