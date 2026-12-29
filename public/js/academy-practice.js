(() => {
  'use strict';
  const form=document.querySelector('#practice-form');const output=document.querySelector('#practice-output');
  if (!form || !output) return;
  form.addEventListener('submit',async event => {
    event.preventDefault();const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) {window.AcademyI18n.setStatus(output,()=>window.AcademyI18n.t('practice_error'));return;}
    const button=form.querySelector('button');button.disabled=true;
    try {
      const fields=new URLSearchParams(new FormData(form));fields.set('language',document.documentElement.lang === 'en' ? 'en' : 'bs');
      const response=await fetch(form.action,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:fields});
      if (!response.ok) throw new Error('unavailable');
      const result=await response.json();
      window.AcademyI18n.setStatus(output,()=>result.accepted ? result.output : window.AcademyI18n.t('practice_unknown'));
    } catch (_) {window.AcademyI18n.setStatus(output,()=>window.AcademyI18n.t('practice_error'));}
    finally {button.disabled=false;}
  });
})();
