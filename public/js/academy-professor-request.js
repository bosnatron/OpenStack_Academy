(() => {
  'use strict';
  const form=document.querySelector('#professor-request-form');
  const status=document.querySelector('#professor-request-status');
  if (!form || !status) return;
  const button=form.querySelector('button');
  const show=key=>window.AcademyI18n.setStatus(status,()=>window.AcademyI18n.t(key));
  const refresh=async () => {
    button.disabled=true;
    try {
      const response=await fetch('/academy/api/progress',{credentials:'same-origin',cache:'no-store'});
      if (!response.ok) throw new Error('unavailable');
      const data=await response.json();
      const state=data.professor_status;
      if (!['none','pending','verified','revoked'].includes(state)) throw new Error('unavailable');
      show('professor_request_'+state);
      button.disabled=state!=='none' && state!=='revoked';
    } catch (_) {show('professor_request_unknown');}
  };
  form.addEventListener('submit',async event=>{
    event.preventDefault();
    if (button.disabled) return;
    button.disabled=true;
    const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) {show('professor_request_unknown');return;}
    try {
      await fetch(form.action,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams()});
      await refresh();
    } catch (_) {show('professor_request_unknown');}
  });
  refresh();
})();
