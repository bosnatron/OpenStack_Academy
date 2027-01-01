(() => {
  'use strict';
  const panel=document.querySelector('#academy-study-time');
  if (!panel) return;
  const started=document.querySelector('#study-time-started'),total=document.querySelector('#study-time-total');
  const status=document.querySelector('#study-time-status'),toggle=document.querySelector('#study-time-toggle');
  const assessmentLinks=document.querySelectorAll('.study-assessment-link');
  const lesson=panel.dataset.lessonId,t=key=>window.AcademyI18n.t(key);
  let state=null,base=0,busy=false,valid=false;
  const duration=seconds=>{
    const value=Math.max(0,Math.floor(seconds)),hours=Math.floor(value/3600),minutes=Math.floor(value%3600/60),secs=value%60;
    return `${hours} h ${minutes} min ${secs} s`;
  };
  function render() {
    assessmentLinks.forEach(link=>{link.hidden=!valid;});
    if (!state) return;
    const lang=document.documentElement.lang==='en'?'en-GB':'bs-BA';
    started.dateTime=new Date(Number(state.started_at)*1000).toISOString();
    started.textContent=new Date(Number(state.started_at)*1000).toLocaleString(lang);
    const extra=state.running?Math.max(0,(performance.now()-base)/1000):0;
    total.textContent=duration(Number(state.total_seconds)+extra);
    toggle.textContent=t(state.running?'study_pause':'study_resume');toggle.disabled=busy || !valid;
    status.textContent=t(!valid?'study_error':state.running?'study_running':'study_paused');
  }
  async function post(path,fields) {
    const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) throw new Error('missing token');
    const response=await fetch(path,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams(fields)});
    if (!response.ok) throw new Error('unavailable');
    const result=await response.json();
    if (!result || !Number.isFinite(Number(result.started_at)) || !Number.isFinite(Number(result.total_seconds)) || !Number.isInteger(Number(result.revision))) throw new Error('invalid result');
    return result;
  }
  async function synchronize() {
    if (busy) return;
    busy=true;toggle.disabled=true;
    try {state=await post('/academy/api/study/time/start',{lesson_id:lesson});base=performance.now();valid=true;}
    catch (_) {valid=false;status.textContent=t('study_error');}
    finally {busy=false;render();}
  }
  toggle.addEventListener('click',async ()=>{
    if (busy || !valid || !state) return;
    busy=true;render();
    try {
      state=await post('/academy/api/study/time/change',{lesson_id:lesson,revision:state.revision,action:state.running?'pause':'resume'});
      base=performance.now();valid=true;
    } catch (_) {valid=false;}
    finally {busy=false;render();}
    if (!valid) await synchronize();
  });
  document.querySelectorAll('.academy-language-select').forEach(input=>input.addEventListener('change',()=>queueMicrotask(render)));
  document.addEventListener('visibilitychange',()=>{if (!document.hidden) synchronize();});
  setInterval(render,1000);synchronize();
})();
