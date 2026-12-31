(() => {
  'use strict';
  const list=document.querySelector('#achievement-list'),medals=document.querySelector('#medal-list'),status=document.querySelector('#achievements-status');
  const form=document.querySelector('#achievement-submit'),choice=document.querySelector('#achievement-choice'),classes=document.querySelector('#achievement-class'),rubric=document.querySelector('#achievement-rubric');
  if (!list || !medals || !status || !form) return;
  const t=k=>window.AcademyI18n.t(k), lang=()=>document.documentElement.lang==='en'?'en':'bs';
  const show=k=>window.AcademyI18n.setStatus(status,()=>t(k));
  let data=null,progress=null,busy=false;
  async function get(path) {const r=await fetch(path,{credentials:'same-origin',cache:'no-store'});if(!r.ok) throw Error('unavailable');return r.json()}
  async function post(path,fields) {const token=document.querySelector('meta[name="csrf-token"]')?.content;if(!token) throw Error('unavailable');const r=await fetch(path,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams(fields)});if(!r.ok) throw Error('unavailable');return r.json()}
  function draw() {
    if(!data||!progress)return;
    const language=lang(),chosen=choice.value,chosenClass=classes.value;list.replaceChildren();medals.replaceChildren();choice.replaceChildren();classes.replaceChildren();
    const names=new Map(data.achievements.map(a=>[a.id,a['name_'+language]]));
    for(const a of data.achievements) {
      const section=document.createElement('section'),heading=document.createElement('h3'),detail=document.createElement('p');
      heading.textContent=a['name_'+language];detail.textContent=a['criteria_'+language];section.append(heading,detail);
      const state=document.createElement('p');state.textContent=t(a.earned?'achievement_earned':a.available?'achievement_available':'achievement_locked');section.append(state);
      if(a.submission_status) {const submission=document.createElement('p');submission.textContent=t('achievement_'+a.submission_status);section.append(submission)}
      list.append(section);
      if(a.available&&!a.earned&&a.submission_status!=='pending'&&a.submission_status!=='approved') {const o=document.createElement('option');o.value=a.id;o.textContent=a['name_'+language];choice.append(o)}
    }
    for(const m of data.medals) {
      const section=document.createElement('section'),heading=document.createElement('h3'),state=document.createElement('p'),required=document.createElement('p');
      heading.textContent='◯ '+m['name_'+language];state.textContent=t(m.earned?'achievement_earned':'achievement_locked');required.textContent=t('achievement_prerequisites')+': '+m.prerequisites.map(id=>names.get(id)||id).join(', ');section.append(heading,state,required);medals.append(section);
    }
    for(const c of progress.classes) {const o=document.createElement('option');o.value=String(c.id);o.textContent=[c.school,c.city,c.grade,c.academic_year].join(' · ');classes.append(o)}
    if([...choice.options].some(o=>o.value===chosen))choice.value=chosen;if([...classes.options].some(o=>o.value===chosenClass))classes.value=chosenClass;
    form.hidden=!choice.options.length||!classes.options.length;
    const selected=data.achievements.find(a=>a.id===choice.value);rubric.textContent=selected?.['rubric_'+language]||'';
  }
  async function reload() {await post('/academy/api/achievements/reconcile',{});[data,progress]=await Promise.all([get('/academy/api/achievements'),get('/academy/api/progress')]);draw()}
  choice.addEventListener('change',draw);
  document.querySelectorAll('.academy-language-select').forEach(el=>el.addEventListener('change',()=>queueMicrotask(draw)));
  form.addEventListener('submit',async e=>{e.preventDefault();if(busy)return;busy=true;form.querySelector('button').disabled=true;try {await post('/academy/api/achievements/submit',new FormData(form));form.elements.submitted_work.value='';await reload();show('achievement_saved')}catch(_){show('achievement_error')}finally{busy=false;form.querySelector('button').disabled=false}});
  reload().catch(()=>show('achievement_error'));
})();
