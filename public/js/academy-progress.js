(() => {
  'use strict';
  const list=document.querySelector('#learner-attempts'),lessonsList=document.querySelector('#learner-lessons'),status=document.querySelector('#learner-progress-status');
  const reports=document.querySelector('#learner-report-links');
  if (!list || !lessonsList || !status) return;
  const t=key=>window.AcademyI18n.t(key),show=key=>window.AcademyI18n.setStatus(status,()=>t(key));
  let attempts=[],lessons=[];
  function draw() {
    list.replaceChildren();lessonsList.replaceChildren();
    const language=document.documentElement.lang === 'en' ? 'en' : 'bs';
    for (const format of ['xml','pdf']) document.querySelector(`#learner-report-${format}`).href=`/academy/api/progress/export/${format}?language=${language}`;
    for (const lesson of lessons) {
      const row=document.createElement('li');
      // Later routes remain explicitly locked in this candidate even if a
      // record were mistakenly marked available.
      const available=Number(lesson.position)===1 && Number(lesson.unlocked)===1 && Number(lesson.student_available)===1;
      row.textContent=`${t('learner_lesson')} ${lesson.position} · ${t(available?'learner_lesson_available':'learner_lesson_locked')}`;
      lessonsList.append(row);
    }
    for (const attempt of attempts) {
      const row=document.createElement('li');
      const state=Number(attempt.invalidated)===1?'learner_attempt_invalidated':(attempt.state==='open'?'learner_attempt_open':'learner_attempt_graded');
      let text=`${t('learner_attempt_number')} ${attempt.id} · ${t('admin_lesson_id')}: ${attempt.lesson_id} · ${t(state)}`;
      if (attempt.state==='graded' && Number.isInteger(attempt.score) && ['FAIL','PASS','ALMOST PERFECT','PERFECT'].includes(attempt.result)) {
        text+=` · ${attempt.score}/10 · ${t('assessment_result_'+attempt.result.replace(/ /g,'_'))}`;
      }
      row.textContent=text;list.append(row);
    }
  }
  document.querySelectorAll('.academy-language-select').forEach(input=>input.addEventListener('change',()=>queueMicrotask(draw)));
  fetch('/academy/api/progress',{credentials:'same-origin',cache:'no-store'}).then(response=>{
    if (!response.ok) throw new Error('unavailable');return response.json();
  }).then(data=>{if (!Array.isArray(data.attempts) || !Array.isArray(data.lessons)) throw new Error('unavailable');attempts=data.attempts;lessons=data.lessons;reports.hidden=!data.progress_report_available;draw();show(attempts.length?'learner_attempt_loaded':'learner_attempt_empty');}).catch(()=>{list.replaceChildren();lessonsList.replaceChildren();reports.hidden=true;show('learner_attempt_error');});
})();
