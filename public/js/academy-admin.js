(() => {
  'use strict';
  const select=document.querySelector('#admin-kind'), table=document.querySelector('#admin-inventory-table');
  const status=document.querySelector('#admin-inventory-status'), previous=document.querySelector('#admin-previous'), next=document.querySelector('#admin-next');
  const questionForm=document.querySelector('#admin-question-form'), questionStatus=document.querySelector('#admin-question-status');
  const questionNew=document.querySelector('#admin-question-new');
  const timingForm=document.querySelector('#admin-timing-form'), timingStatus=document.querySelector('#admin-timing-status');
  const classForm=document.querySelector('#admin-class-form'), classStatus=document.querySelector('#admin-class-status');
  const materialForm=document.querySelector('#admin-material-form'), materialStatus=document.querySelector('#admin-material-status'), materialNew=document.querySelector('#material-new');
  const courseButton=document.querySelector('#admin-course-initialize'),courseStatus=document.querySelector('#admin-course-status');
  if (!select || !table || !status || !previous || !next) return;
  const columns={
    accounts:[['id','admin_id'],['username','auth_username'],['contact_email','verification_email'],['identity_verified','admin_identity'],['active','admin_active'],['admission_status','admin_admission'],['administrator_status','admin_administrator_role']],
    professor_requests:[['id','admin_id'],['username','auth_username'],['status','admin_role_status'],['verification_status','admin_verification']],
    classes:[['id','admin_id'],['professor_id','admin_professor_id'],['school','professor_school'],['city','professor_city'],['grade','professor_grade'],['academic_year','professor_year'],['capacity','professor_capacity'],['members','admin_members'],['active','admin_active']],
    invitations:[['id','admin_id'],['class_id','admin_class_id'],['state','admin_state'],['expires_at','admin_expires'],['used_by','admin_used_by']],
    lessons:[['id','admin_id'],['position','admin_position'],['assessment_enabled','admin_assessment_enabled'],['student_available','admin_available'],['study_wait_seconds','admin_study_wait'],['answer_wait_seconds','admin_answer_wait']],
    questions:[['id','admin_id'],['lesson_id','admin_lesson_id'],['question','admin_question_content'],['correct_choice','admin_correct_answer'],['approved','admin_approved'],['revision','admin_revision']],
    materials:[['id','admin_id'],['lesson_id','admin_lesson_id'],['kind','admin_material_kind'],['status','admin_state'],['revision','admin_revision'],['title_bs','admin_material_title_bs'],['title_en','admin_material_title_en']],
    study_times:[['id','admin_id'],['username','auth_username'],['lesson_id','admin_lesson_id'],['started_at','study_started'],['total_seconds','study_total'],['running','admin_state']],
    results:[['id','admin_id'],['learner_id','admin_learner_id'],['lesson_id','admin_lesson_id'],['class_id','admin_class_id'],['state','admin_state'],['score','admin_score'],['result','admin_result'],['invalidated','admin_attempt_invalidated']]
  };
  let items=[], cursors=[0], busy=false, selectedMaterial=null, materialUncertain=false, selectedQuestion=null, questionUncertain=false;
  const t=key=>window.AcademyI18n.t(key);
  const show=key=>window.AcademyI18n.setStatus(status,()=>t(key));
  function cellValue(row,key) {
    const lang=document.documentElement.lang==='en'?'en-GB':'bs-BA';
    if (key==='username' && ['accounts','study_times'].includes(select.value)) {
      const date=row.registered_at == null ? t('registration_unknown') : new Date(Number(row.registered_at)*1000).toLocaleDateString(lang);
      return `${row.username || '—'} · ${date}`;
    }
    if (select.value==='study_times' && key==='started_at') return new Date(Number(row[key])*1000).toLocaleString(lang);
    if (select.value==='study_times' && key==='running') return t(Number(row[key])?'study_running':'study_paused');
    if (select.value==='study_times' && key==='total_seconds') {const n=Math.max(0,Number(row[key])||0);return `${Math.floor(n/3600)} h ${Math.floor(n%3600/60)} min ${Math.floor(n%60)} s`;}
    if (key==='question') return ['bs','en'].map(lang=>`${lang.toUpperCase()}: ${row['prompt_'+lang]}\n${[1,2,3,4].map(n=>`${n}. ${row['choice'+n+'_'+lang]}`).join('\n')}`).join('\n\n');
    if (key==='kind' && ['teaching','solution'].includes(row[key])) return t('professor_materials_'+row[key]);
    if (key==='expires_at' && row[key]) return new Date(Number(row[key])*1000).toLocaleString(document.documentElement.lang==='en'?'en-GB':'bs-BA');
    if (['active','identity_verified','assessment_enabled','student_available','approved','invalidated'].includes(key)) return t(Number(row[key])?'admin_yes':'admin_no');
    if (['status','verification_status','administrator_status','admission_status','state'].includes(key) && row[key] != null) {
      const known=['none','active','pending','approved','revoked','verified','open','used','graded','draft','published','withdrawn'];
      if (known.includes(row[key])) return t('admin_status_'+row[key]);
    }
    if (key==='result' && ['FAIL','PASS','ALMOST PERFECT','PERFECT'].includes(row[key])) return t('assessment_result_'+row[key].replace(/ /g,'_'));
    const value=row[key];return value == null ? '—' : String(value);
  }
  function draw() {
    const thead=table.tHead, tbody=table.tBodies[0];thead.replaceChildren();tbody.replaceChildren();
    const spec=columns[select.value], header=document.createElement('tr');
    for (const [,label] of spec) {const th=document.createElement('th');th.scope='col';th.textContent=t(label);if (label==='auth_username' && ['accounts','study_times'].includes(select.value)) th.textContent+=` · ${t('registration_date')}`;header.append(th);}
    if (['accounts','professor_requests','classes','invitations','questions','lessons','materials'].includes(select.value)) {const th=document.createElement('th');th.scope='col';th.textContent=t('admin_actions');header.append(th);}
    thead.append(header);
    for (const row of items) {
      const tr=document.createElement('tr');
      for (const [key] of spec) {const td=document.createElement('td');td.textContent=(select.value==='materials' && key==='status' && row.unavailable)?`${cellValue(row,key)} · ${t('admin_material_unavailable')}`:cellValue(row,key);tr.append(td);}
      if (['accounts','professor_requests','classes','invitations','questions','lessons','materials'].includes(select.value)) {
        const td=document.createElement('td');let action=null;
        if (select.value==='questions') action={path:'/academy/api/admin/questions/approval',fields:{question_id:row.id,expected_revision:row.revision,approved:Number(row.approved)?0:1},label:Number(row.approved)?'admin_withdraw':'admin_approve'};
        if (select.value==='accounts') action={path:'/academy/api/admin/accounts/active',fields:{target_id:row.id,expected_active:Number(row.active),expected_generation:row.auth_generation,active:Number(row.active)?0:1},label:Number(row.active)?'admin_account_disable':'admin_account_enable'};
        if (select.value==='classes') action={path:'/academy/api/admin/classes/active',fields:{class_id:row.id,expected_active:Number(row.active),expected_revision:row.revision,active:Number(row.active)?0:1},label:Number(row.active)?'admin_class_archive':'admin_class_restore',confirm:Number(row.active)?'class_archive_confirm':'class_restore_confirm'};
        if (select.value==='invitations' && row.state==='open') action={path:'/academy/api/admin/invitations/revoke',fields:{class_id:row.class_id,invitation_id:row.id},label:'professor_revoke'};
        if (select.value==='professor_requests' && ['pending','active'].includes(row.status)) action={path:'/academy/api/admin/professors/verify',fields:{professor_id:row.id,expected_status:row.status,expected_generation:row.auth_generation,status:row.status==='active'?'revoked':'verified'},label:row.status==='active'?'admin_withdraw':'admin_approve',confirm:row.status==='active'?'professor_revoke_confirm':'admin_confirm'};
        if (action) {const button=document.createElement('button');button.type='button';button.className='academy-nav-button';button.textContent=t(action.label);button.disabled=busy;button.addEventListener('click',()=>mutate(action));td.append(button);}
        if (select.value==='classes' && Number(row.active) && classForm && classStatus) {
          const edit=document.createElement('button');edit.type='button';edit.className='academy-nav-button';edit.textContent=t('professor_edit');edit.disabled=busy;
          edit.addEventListener('click',()=>{
            classForm.elements.class_id.value=row.id;classForm.elements.expected_revision.value=row.revision;
            for (const field of ['school','city','grade','academic_year','language','course','capacity']) classForm.elements[field].value=row[field];
            classForm.dataset.selected='1';window.AcademyI18n.setStatus(classStatus,()=>t('admin_class_chosen'));draw();
          });td.append(edit);
        }
        if (select.value==='accounts' && (row.administrator_status==='active' || (Number(row.active) && Number(row.identity_verified)))) {
          const role=document.createElement('button');role.type='button';role.className='academy-nav-button';role.disabled=busy;
          const revoke=row.administrator_status==='active';role.textContent=t(revoke?'admin_role_revoke':'admin_role_grant');
          role.addEventListener('click',()=>mutate({path:'/academy/api/admin/administrators/role',fields:{target_id:row.id,expected_status:row.administrator_status,expected_generation:row.auth_generation,status:revoke?'revoked':'active'},confirm:revoke?'admin_role_revoke_confirm':'admin_role_grant_confirm'}));td.append(role);
        }
        if (select.value==='accounts' && Number(row.learner_account) && Number(row.active) && Number(row.identity_verified)) {
          const admission=document.createElement('button');admission.type='button';admission.className='academy-nav-button';admission.disabled=busy;
          const revoke=row.admission_status==='approved';admission.textContent=t(revoke?'admin_admission_revoke':'admin_admission_approve');
          admission.addEventListener('click',()=>mutate({path:'/academy/api/admin/admission',fields:{learner_id:row.id,expected_revision:row.admission_revision,status:revoke?'revoked':'approved'},confirm:'admin_confirm'}));td.append(admission);
        }
        if (select.value==='questions' && questionForm && questionStatus) {
          const edit=document.createElement('button');edit.type='button';edit.className='academy-nav-button';edit.textContent=t('admin_question_edit');edit.disabled=busy;
          edit.addEventListener('click',()=>{
            selectedQuestion={id:row.id,revision:row.revision};questionUncertain=false;
            for (const field of ['lesson_id','prompt_bs','prompt_en','choice1_bs','choice1_en','choice2_bs','choice2_en','choice3_bs','choice3_en','choice4_bs','choice4_en','correct_choice']) questionForm.elements[field].value=row[field];
            questionForm.elements.lesson_id.readOnly=true;window.AcademyI18n.setStatus(questionStatus,()=>t('admin_question_loaded'));draw();
          });td.append(edit);
        }
        if (select.value==='lessons' && timingForm && timingStatus) {
          const button=document.createElement('button');button.type='button';button.className='academy-nav-button';button.textContent=t('admin_timing_select');button.disabled=busy;
          button.addEventListener('click',()=>{
            timingForm.elements.lesson_id.value=row.id;
            timingForm.elements.expected_revision.value=row.timing_revision;
            timingForm.elements.expected_study_wait.value=row.study_wait_seconds;
            timingForm.elements.expected_answer_wait.value=row.answer_wait_seconds;
            timingForm.elements.study_wait_seconds.value=row.study_wait_seconds;
            timingForm.elements.answer_wait_seconds.value=row.answer_wait_seconds;
            timingForm.dataset.selected='1';timingForm.querySelector('button').disabled=false;
            window.AcademyI18n.setStatus(timingStatus,()=>t('admin_timing_chosen'));
          });td.append(button);
          if (Number(row.position)===1) {
            const assessment=document.createElement('button');assessment.type='button';assessment.className='academy-nav-button';assessment.disabled=busy;
            assessment.textContent=t(Number(row.assessment_enabled)?'admin_assessment_disable':'admin_assessment_enable');
            assessment.addEventListener('click',()=>mutate({path:'/academy/api/admin/lessons/assessment',fields:{lesson_id:row.id,expected_enabled:Number(row.assessment_enabled),expected_revision:row.assessment_revision,enabled:Number(row.assessment_enabled)?0:1}}));td.append(assessment);
          }
        }
        if (select.value==='materials' && materialForm && materialStatus) {
          const edit=document.createElement('button');edit.type='button';edit.className='academy-nav-button';edit.textContent=t('admin_material_edit');edit.disabled=busy || Boolean(row.unavailable);
          edit.addEventListener('click',()=>loadMaterial(row.id));td.append(edit);
          const withdraw=row.status==='published' || (Boolean(row.unavailable) && row.status==='draft');
          const change=document.createElement('button');change.type='button';change.className='academy-nav-button';change.disabled=busy || (Boolean(row.unavailable) && !withdraw);
          change.textContent=t(withdraw?'admin_withdraw':'admin_material_publish');
          change.addEventListener('click',()=>mutate({path:withdraw?'/academy/api/admin/materials/withdraw':'/academy/api/admin/materials/publish',fields:{material_id:row.id,expected_revision:row.revision}}));td.append(change);
        }
        tr.append(td);
      }
      tbody.append(tr);
    }
    previous.disabled=busy || cursors.length===1;next.disabled=busy || items.length<50;select.disabled=busy;
    if (questionForm) questionForm.querySelector('button[type="submit"]').disabled=busy || questionUncertain;
    if (questionNew) questionNew.disabled=busy;
    if (timingForm) timingForm.querySelector('button[type="submit"]').disabled=busy || timingForm.dataset.selected!=='1';
    if (classForm) classForm.querySelector('button[type="submit"]').disabled=busy || classForm.dataset.selected!=='1';
    if (materialForm) materialForm.querySelector('button[type="submit"]').disabled=busy || materialUncertain;
    if (materialNew) materialNew.disabled=busy;
    if (courseButton) courseButton.disabled=busy;
  }
  async function fetchPage() {
    const response=await fetch(`/academy/api/admin/inventory/${encodeURIComponent(select.value)}?after=${cursors[cursors.length-1]}`,{credentials:'same-origin',cache:'no-store'});
    if (!response.ok) throw new Error('unavailable');items=await response.json();draw();
  }
  async function load() {
    if (busy) return;busy=true;draw();
    try {await fetchPage();show(items.length?'admin_loaded':'admin_empty');}
    catch (_) {items=[];draw();show('admin_error');}
    finally {busy=false;draw();}
  }
  async function mutate(action) {
    if (busy || !window.confirm(t(action.confirm || 'admin_confirm'))) return;
    const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) {show('admin_error');return;}
    busy=true;draw();
    try {
      const response=await fetch(action.path,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams(action.fields)});
      if (!response.ok) {show(response.status>=500?'admin_uncertain':'admin_error');return;}
      try {await fetchPage();show('admin_saved');} catch (_) {show('admin_saved_refresh');}
    } catch (_) {show('admin_uncertain');}
    finally {busy=false;draw();}
  }
  if (courseButton && courseStatus) courseButton.addEventListener('click',async ()=>{
    if (busy || !window.confirm(t('admin_course_confirm'))) return;
    const display=key=>window.AcademyI18n.setStatus(courseStatus,()=>t(key));
    const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) {display('admin_error');return;}
    busy=true;draw();
    try {
      const response=await fetch('/academy/api/admin/course/initialize',{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams()});
      if (!response.ok) {display(response.status>=500?'admin_uncertain':'admin_error');return;}
      const created=await response.json();
      select.value='lessons';cursors=[0];items=[];
      try {await fetchPage();display(created?'admin_course_created':'admin_course_exists');} catch (_) {display('admin_saved_refresh');}
    } catch (_) {display('admin_uncertain');}
    finally {busy=false;draw();}
  });
  async function loadMaterial(id) {
    if (busy) return;busy=true;draw();
    const display=key=>window.AcademyI18n.setStatus(materialStatus,()=>t(key));
    try {
      const response=await fetch(`/academy/api/admin/materials/${encodeURIComponent(id)}`,{credentials:'same-origin',cache:'no-store'});
      if (!response.ok) throw new Error('unavailable');
      const row=await response.json();selectedMaterial={id:row.id,revision:row.revision};materialUncertain=false;
      for (const field of ['lesson_id','kind','title_bs','title_en','body_bs','body_en']) materialForm.elements[field].value=row[field];
      materialForm.elements.lesson_id.readOnly=true;materialForm.elements.kind.disabled=true;display('admin_material_loaded');
    } catch (_) {materialUncertain=true;display('admin_error');}
    finally {busy=false;draw();}
  }
  if (materialForm && materialStatus && materialNew) {
    materialNew.addEventListener('click',()=>{if(busy)return;selectedMaterial=null;materialUncertain=false;materialForm.reset();materialForm.elements.lesson_id.readOnly=false;materialForm.elements.kind.disabled=false;window.AcademyI18n.setStatus(materialStatus,()=> '');draw();});
    materialForm.addEventListener('submit',async event=>{
      event.preventDefault();if (busy || materialUncertain) return;
      const display=key=>window.AcademyI18n.setStatus(materialStatus,()=>t(key));
      const token=document.querySelector('meta[name="csrf-token"]')?.content;
      if (!token) {display('admin_error');return;}
      const fields=new URLSearchParams(new FormData(materialForm));
      const path=selectedMaterial?'/academy/api/admin/materials/update':materialForm.action;
      if (selectedMaterial) {fields.set('material_id',selectedMaterial.id);fields.set('expected_revision',selectedMaterial.revision);}
      busy=true;draw();
      try {
        const response=await fetch(path,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:fields});
        if (!response.ok) {if(response.status>=500)materialUncertain=true;display(response.status>=500?'admin_uncertain':'admin_error');return;}
        selectedMaterial=null;materialForm.reset();materialForm.elements.lesson_id.readOnly=false;materialForm.elements.kind.disabled=false;
        select.value='materials';cursors=[0];items=[];
        try {await fetchPage();display('admin_draft_saved');} catch (_) {display('admin_saved_refresh');}
      } catch (_) {materialUncertain=true;display('admin_uncertain');}
      finally {busy=false;draw();}
    });
  }
  select.addEventListener('change',()=>{cursors=[0];items=[];load();});
  previous.addEventListener('click',()=>{if(cursors.length>1){cursors.pop();load();}});
  next.addEventListener('click',()=>{if(items.length===50){cursors.push(items[items.length-1].id);load();}});
  if (questionNew && questionForm && questionStatus) questionNew.addEventListener('click',()=>{if(busy)return;selectedQuestion=null;questionUncertain=false;questionForm.reset();questionForm.elements.lesson_id.readOnly=false;window.AcademyI18n.setStatus(questionStatus,()=> '');draw();});
  if (questionForm && questionStatus) questionForm.addEventListener('submit',async event=>{
    event.preventDefault();if (busy || questionUncertain) return;
    const display=key=>window.AcademyI18n.setStatus(questionStatus,()=>t(key));
    const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) {display('admin_error');return;}
    busy=true;draw();
    try {
      const fields=new URLSearchParams(new FormData(questionForm));
      const path=selectedQuestion?'/academy/api/admin/questions/update':questionForm.action;
      if (selectedQuestion) {fields.delete('lesson_id');fields.set('question_id',selectedQuestion.id);fields.set('expected_revision',selectedQuestion.revision);}
      const response=await fetch(path,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:fields});
      if (!response.ok) {if(response.status>=500)questionUncertain=true;display(response.status>=500?'admin_uncertain':'admin_error');return;}
      selectedQuestion=null;questionForm.reset();questionForm.elements.lesson_id.readOnly=false;select.value='questions';cursors=[0];items=[];
      try {await fetchPage();display('admin_draft_saved');} catch (_) {display('admin_saved_refresh');}
    } catch (_) {questionUncertain=true;display('admin_uncertain');}
    finally {busy=false;draw();}
  });
  if (timingForm && timingStatus) timingForm.addEventListener('submit',async event=>{
    event.preventDefault();if (busy || timingForm.dataset.selected!=='1') return;
    const display=key=>window.AcademyI18n.setStatus(timingStatus,()=>t(key));
    const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) {display('admin_error');return;}
    busy=true;draw();
    try {
      const response=await fetch(timingForm.action,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams(new FormData(timingForm))});
      timingForm.dataset.selected='0';
      if (!response.ok) {display(response.status>=500?'admin_uncertain':'admin_error');return;}
      try {await fetchPage();display('admin_saved');} catch (_) {display('admin_saved_refresh');}
    } catch (_) {timingForm.dataset.selected='0';display('admin_uncertain');}
    finally {busy=false;draw();}
  });
  if (classForm && classStatus) classForm.addEventListener('submit',async event=>{
    event.preventDefault();if (busy || classForm.dataset.selected!=='1') return;
    const display=key=>window.AcademyI18n.setStatus(classStatus,()=>t(key));
    const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) {display('admin_error');return;}
    busy=true;draw();
    try {
      const response=await fetch(classForm.action,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams(new FormData(classForm))});
      classForm.dataset.selected='0';
      if (!response.ok) {display(response.status>=500?'admin_uncertain':'admin_error');return;}
      select.value='classes';cursors=[0];items=[];
      try {await fetchPage();display('admin_saved');} catch (_) {display('admin_saved_refresh');}
    } catch (_) {classForm.dataset.selected='0';display('admin_uncertain');}
    finally {busy=false;draw();}
  });
  document.querySelectorAll('.academy-language-select').forEach(input=>input.addEventListener('change',()=>queueMicrotask(draw)));
  load();
})();
