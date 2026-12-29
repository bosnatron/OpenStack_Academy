(() => {
  'use strict';
  const form=document.querySelector('#join-class-form'),status=document.querySelector('#join-status');
  if (!form || !status) return;
  const show=key=>window.AcademyI18n.setStatus(status,()=>window.AcademyI18n.t(key));
  form.addEventListener('submit',async event=>{
    event.preventDefault();const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) {show('join_error');return;}
    const button=form.querySelector('button');button.disabled=true;
    try {
      const response=await fetch(form.action,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams(new FormData(form))});
      if (!response.ok) {show(response.status>=500?'join_uncertain':'join_error');return;}
      form.reset();show('join_success');
    } catch (_) {show('join_uncertain');}
    finally {button.disabled=false;}
  });
})();
