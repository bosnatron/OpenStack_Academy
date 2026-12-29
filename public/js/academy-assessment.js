(() => {
  'use strict';
  const form = document.querySelector('#assessment-form');
  const questions = document.querySelector('#assessment-questions');
  const status = document.querySelector('#assessment-status');
  const grade = document.querySelector('#assessment-grade');
  const retry = document.querySelector('#assessment-retry');
  if (!form || !questions || !status || !grade || !retry) return;
  let attempt = null, busy = false, refreshPending = false, current = null;
  const show = (key, values = {}) => window.AcademyI18n.setStatus(status, () => window.AcademyI18n.t(key, values));
  const language = () => document.documentElement.lang === 'en' ? 'en' : 'bs';
  async function post(path, data) {
    const token = document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) throw new Error('unavailable');
    const response = await fetch(path,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams(data)});
    if (!response.ok) throw new Error('unavailable');
    return response.json();
  }
  function controls() {
    questions.querySelectorAll('input').forEach(input => { input.disabled = busy || current?.state !== 'open'; });
    grade.disabled = busy || current?.state !== 'open' || !current.questions.every(q => q.selected_choice != null);
    retry.disabled = busy;
  }
  async function present() {
    const data = await post('/academy/api/assessment/present',{attempt_id:attempt,language:language()});
    current=data;questions.replaceChildren();
    for (const q of data.questions) {
      const field = document.createElement('fieldset');const legend = document.createElement('legend');
      legend.textContent = `${q.sequence}. ${q.prompt}`;field.append(legend);
      for (let n=1;n<=4;n++) {
        const label=document.createElement('label');const input=document.createElement('input');
        input.type='radio';input.name=`answer-${q.sequence}`;input.value=String(n);input.checked=Number(q.selected_choice)===n;
        input.addEventListener('change',() => run(async () => {
          try { await post('/academy/api/assessment/answer',{attempt_id:attempt,sequence:q.sequence,choice:n}); }
          catch (_) { show('assessment_uncertain'); await present(); return; }
          await present();
        }));
        label.append(input,document.createTextNode(' '+q[`choice${n}`]));field.append(label,document.createElement('br'));
      }
      questions.append(field);
    }
    retry.hidden = data.state !== 'graded' || data.result !== 'FAIL';
    if (data.state === 'graded') show('assessment_result',{score:data.score,result:window.AcademyI18n.t('assessment_result_'+data.result.replace(/ /g,'_'))});
    controls();
  }
  async function run(work) {
    if (busy) return;
    busy=true;controls();
    try { await work(); }
    catch (_) { show('assessment_uncertain'); retry.hidden=false; }
    finally {
      busy=false;controls();
      if (refreshPending && attempt) {refreshPending=false;run(present);}
    }
  }
  async function start() {
    const data={lesson_id:form.dataset.lessonId};
    if (form.dataset.classId) data.class_id=form.dataset.classId;
    attempt=await post('/academy/api/assessment/start',data);
    await present();
  }
  form.addEventListener('submit',event => {
    event.preventDefault();run(async () => {
      try { await post('/academy/api/assessment/grade',{attempt_id:attempt}); }
      catch (_) { show('assessment_uncertain'); await present(); return; }
      await present();
    });
  });
  retry.addEventListener('click',() => run(start));
  document.querySelectorAll('.academy-language-select').forEach(select => select.addEventListener('change',() => {
    queueMicrotask(() => {if (!attempt) return;if (busy) refreshPending=true;else run(present);});
  }));
  run(start);
})();
