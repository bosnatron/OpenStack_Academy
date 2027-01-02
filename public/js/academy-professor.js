(() => {
  'use strict';
  const form=document.querySelector('#professor-create-class'),list=document.querySelector('#professor-classes'),status=document.querySelector('#professor-status');
  const selected=document.querySelector('#professor-class'),detailsStatus=document.querySelector('#professor-details-status');
  const members=document.querySelector('#professor-members'),results=document.querySelector('#professor-results'),invitations=document.querySelector('#professor-invitations'),studyTimes=document.querySelector('#professor-study-times');
  const inviteForm=document.querySelector('#professor-invite-form'),inviteNote=document.querySelector('#professor-invite-note'),inviteToken=document.querySelector('#professor-invite-token');
  const csv=document.querySelector('#professor-csv'),xml=document.querySelector('#professor-xml'),pdf=document.querySelector('#professor-pdf'),refreshButton=document.querySelector('#professor-refresh');
  const editControls=document.querySelector('#professor-edit-controls'),editForm=document.querySelector('#professor-edit-form'),archive=document.querySelector('#professor-archive');
  if (!window.AcademyI18n || !form || !list || !status || !selected || !detailsStatus || !members || !results || !invitations || !inviteForm || !inviteNote || !inviteToken || !csv || !refreshButton || !editControls || !editForm || !archive) return;
  const t=key=>window.AcademyI18n.t(key), show=key=>window.AcademyI18n.setStatus(status,()=>t(key));
  const showDetails=key=>window.AcademyI18n.setStatus(detailsStatus,()=>t(key));
  let current=null,version=0,writing=false,editId=null,editRevision=null;
  function syncControls() {
    selected.disabled=writing;refreshButton.disabled=writing || !selected.value;inviteForm.querySelector('button[type="submit"]').disabled=writing || !selected.value;
    form.querySelector('button').disabled=writing;editForm.querySelector('button').disabled=writing || !current;archive.disabled=writing || !current;
    members.querySelectorAll('button').forEach(button=>{button.disabled=writing});
    invitations.querySelectorAll('button').forEach(button=>{button.disabled=writing});
  }
  async function getJSON(path) {
    const response=await fetch(path,{credentials:'same-origin',cache:'no-store'});
    if (!response.ok) {const error=new Error('unavailable');error.definite=response.status<500;throw error;}return response.json();
  }
  async function post(path,fields) {
    const token=document.querySelector('meta[name="csrf-token"]')?.content;
    if (!token) throw new Error('unavailable');
    const response=await fetch(path,{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body:new URLSearchParams(fields)});
    if (!response.ok) {const error=new Error('unavailable');error.definite=response.status<500;throw error;}return response.json();
  }
  function clearToken() {inviteToken.textContent='';inviteNote.hidden=true;}
  // A browser's date control follows its own locale, which can differ from Academy's language.
  const nativeExpiry=inviteForm.elements.expiry, bsExpiry=document.querySelector('#professor-expiry-bs');
  const dateInput=document.querySelector('#professor-expiry-date'), timeInput=document.querySelector('#professor-expiry-time');
  const calendar=document.querySelector('#professor-calendar'), calendarToggle=document.querySelector('#professor-calendar-toggle');
  let calendarYear, calendarMonth;
  const pad=n=>String(n).padStart(2,'0');
  function parsedDate() {
    const match=/^(\d{2})\.(\d{2})\.(\d{4})\.?$/.exec(dateInput.value.trim());
    if (!match) return null;
    const day=Number(match[1]), month=Number(match[2]), year=Number(match[3]);
    if (year<1000 || month<1 || month>12 || day<1 || day>new Date(year,month,0).getDate()) return null;
    return {day,month,year};
  }
  function syncExpiryDate() {
    const date=parsedDate();
    dateInput.setCustomValidity(dateInput.value && !date ? t('professor_date_invalid') : '');
    nativeExpiry.value=date && timeInput.value ? `${date.year}-${pad(date.month)}-${pad(date.day)}T${timeInput.value}` : '';
  }
  function closeCalendar() { calendar.hidden=true;calendarToggle.setAttribute('aria-expanded','false'); }
  function drawCalendar() {
    calendar.replaceChildren();
    const header=document.createElement('div');header.className='professor-calendar-header';
    const nav=(label,delta)=>{const button=document.createElement('button');button.type='button';button.className='academy-nav-button';button.textContent=delta<0?'‹':'›';button.setAttribute('aria-label',t(label));button.addEventListener('click',()=>{const d=new Date(calendarYear,calendarMonth+delta,1);calendarYear=d.getFullYear();calendarMonth=d.getMonth();drawCalendar();});return button;};
    const english=document.documentElement.lang==='en';
    const months=english ? ['January','February','March','April','May','June','July','August','September','October','November','December'] : ['januar','februar','mart','april','maj','juni','juli','august','septembar','oktobar','novembar','decembar'];
    const title=document.createElement('strong');title.textContent=`${months[calendarMonth]} ${calendarYear}.`;
    header.append(nav('professor_previous_month',-1),title,nav('professor_next_month',1));calendar.append(header);
    const grid=document.createElement('div');grid.className='professor-calendar-grid';
    for (const name of (english ? ['M','T','W','T','F','S','S'] : ['P','U','S','Č','P','S','N'])) {const node=document.createElement('span');node.textContent=name;grid.append(node);}
    const offset=(new Date(calendarYear,calendarMonth,1).getDay()+6)%7;
    for(let i=0;i<offset;i++) grid.append(document.createElement('span'));
    const count=new Date(calendarYear,calendarMonth+1,0).getDate();
    for(let day=1;day<=count;day++) {
      const button=document.createElement('button');button.type='button';button.className='academy-nav-button';button.textContent=day;
      button.setAttribute('aria-label',`${pad(day)}.${pad(calendarMonth+1)}.${calendarYear}.`);
      button.addEventListener('click',()=>{dateInput.value=`${pad(day)}.${pad(calendarMonth+1)}.${calendarYear}.`;syncExpiryDate();closeCalendar();dateInput.focus();});grid.append(button);
    }
    calendar.append(grid);
  }
  calendarToggle.addEventListener('click',()=>{
    if (!calendar.hidden) {closeCalendar();return;}
    const date=parsedDate(),now=new Date();calendarYear=date?date.year:now.getFullYear();calendarMonth=date?date.month-1:now.getMonth();
    drawCalendar();calendar.hidden=false;calendarToggle.setAttribute('aria-expanded','true');
  });
  dateInput.addEventListener('input',()=>{
    if (/^\d{8}$/.test(dateInput.value)) dateInput.value=`${dateInput.value.slice(0,2)}.${dateInput.value.slice(2,4)}.${dateInput.value.slice(4)}.`;
    syncExpiryDate();
    const date=parsedDate();
    if (!calendar.hidden && date && (calendarYear!==date.year || calendarMonth!==date.month-1)) {
      calendarYear=date.year;calendarMonth=date.month-1;drawCalendar();
    }
  });
  timeInput.addEventListener('input',syncExpiryDate);
  function expiryLanguage() {
    bsExpiry.hidden=false;nativeExpiry.hidden=true;nativeExpiry.disabled=true;
    dateInput.disabled=false;timeInput.disabled=false;dateInput.required=true;timeInput.required=true;
    dateInput.placeholder=document.documentElement.lang==='en' ? 'DD.MM.YYYY.' : 'DD.MM.GGGG.';
    syncExpiryDate();
    if (!calendar.hidden) drawCalendar();
  }
  calendarToggle.disabled=false;document.querySelector('#professor-calendar-unavailable').hidden=true;
  window.addEventListener('academy:languagechange',expiryLanguage);expiryLanguage();
  inviteForm.addEventListener('reset',()=>{dateInput.setCustomValidity('');closeCalendar();});
  function drawDetails() {
    members.replaceChildren();results.replaceChildren();invitations.replaceChildren();studyTimes.replaceChildren();
    csv.hidden=!current;xml.hidden=!current;if (pdf) pdf.hidden=!current;editControls.hidden=!current;
    if (!current) {syncControls();return;}
    const id=current.id,lang=document.documentElement.lang==='en'?'en':'bs';
    const registration=row=>row.registered_at == null ? t('registration_unknown') : new Date(Number(row.registered_at)*1000).toLocaleDateString(lang==='en'?'en-GB':'bs-BA');
    if (editId!==id) {
      for (const field of ['school','city','grade','academic_year','language','course','capacity']) editForm.elements[field].value=current.report.class[field];
      editId=id;editRevision=current.report.class.revision;
    }
    csv.href=`/academy/api/classes/${encodeURIComponent(id)}/export/csv?language=${lang}`;
    xml.href=`/academy/api/classes/${encodeURIComponent(id)}/export/xml?language=${lang}`;
    if (pdf) pdf.href=`/academy/api/classes/${encodeURIComponent(id)}/export/pdf?language=${lang}`;
    for (const member of current.report.members) {
      const row=document.createElement('li');row.append(document.createTextNode(`${t('professor_member_id')}: ${member.learner_id}${member.username ? ' · '+member.username : ''} · ${t('registration_date')}: ${registration(member)} `));
      const remove=document.createElement('button');remove.type='button';remove.className='academy-nav-button';remove.textContent=t('professor_remove');
      remove.addEventListener('click',()=>change('/academy/api/classes/members/remove',{class_id:id,learner_id:member.learner_id}));row.append(remove);members.append(row);
    }
    for (const result of current.report.results) {
      const row=document.createElement('li');const key='assessment_result_'+String(result.result).replace(/ /g,'_');
      row.textContent=`${t('professor_member_id')}: ${result.learner_id}${result.username ? ' · '+result.username : ''} · ${t('registration_date')}: ${registration(result)} · ${t('admin_lesson_id')}: ${result.lesson_id} · ${result.score}/10 · ${t(key)}`;results.append(row);
    }
    for (const study of current.report.study_times) {
      const duration=n=>`${Math.floor(n/3600)} h ${Math.floor(n%3600/60)} min ${n%60} s`;
      const started=new Date(Number(study.started_at)*1000),startedText=`${pad(started.getDate())}.${pad(started.getMonth()+1)}.${started.getFullYear()}. ${pad(started.getHours())}:${pad(started.getMinutes())}`;
      const row=document.createElement('li');row.textContent=`${study.username || study.learner_id} · ${t('registration_date')}: ${registration(study)} · ${t('admin_lesson_id')}: ${study.lesson_id} · ${t('study_started')}: ${startedText} · ${t('study_total')}: ${duration(Number(study.total_seconds))} · ${t('study_overall')}: ${duration(Number(study.overall_seconds))}`;studyTimes.append(row);
    }
    for (const item of current.invitations) {
      const row=document.createElement('li');const expiry=new Date(Number(item.expires_at)*1000);
      const date=`${pad(expiry.getDate())}.${pad(expiry.getMonth()+1)}.${expiry.getFullYear()}. ${pad(expiry.getHours())}:${pad(expiry.getMinutes())}`;
      row.append(document.createTextNode(`#${item.id} · ${t('admin_status_'+item.state)} · ${date} `));
      if (item.state==='open') {const revoke=document.createElement('button');revoke.type='button';revoke.className='academy-nav-button';revoke.textContent=t('professor_revoke');
        revoke.addEventListener('click',()=>change('/academy/api/classes/invitations/revoke',{class_id:id,invitation_id:item.id}));row.append(revoke);}
      invitations.append(row);
    }
    syncControls();
  }
  async function details() {
    const id=selected.value,request=++version;current=null;drawDetails();
    if (!id) return;
    const [report,inviteList]=await Promise.all([getJSON(`/academy/api/classes/${encodeURIComponent(id)}/report`),getJSON(`/academy/api/classes/${encodeURIComponent(id)}/invitations`)]);
    if (request!==version || selected.value!==id) return;
    current={id,report,invitations:inviteList};drawDetails();showDetails('professor_details_loaded');
  }
  async function refresh() {
    const classes=await getJSON('/academy/api/classes');const chosen=selected.value;list.replaceChildren();
    selected.replaceChildren();const empty=document.createElement('option');empty.value='';empty.textContent=t('professor_no_class');empty.dataset.i18n='professor_no_class';selected.append(empty);
    for (const item of classes) {
      const text=`${item.school} · ${item.city} · ${item.grade} · ${item.academic_year} · ${item.course} (${item.member_count}/${item.capacity})`;
      const row=document.createElement('li');row.textContent=text;list.append(row);
      const option=document.createElement('option');option.value=String(item.id);option.textContent=text;selected.append(option);
    }
    selected.value=classes.some(item=>String(item.id)===chosen)?chosen:'';syncControls();
  }
  async function change(path,fields) {
    if (writing || !window.confirm(t('professor_confirm'))) return;
    writing=true;syncControls();
    try {await post(path,fields);try {await details();showDetails('professor_change_saved');} catch (_) {showDetails('professor_saved_refresh');}}
    catch (error) {showDetails(error.definite?'professor_error':'professor_uncertain');}
    finally {writing=false;syncControls();}
  }
  selected.addEventListener('change',()=>{editId=null;clearToken();details().catch(()=>showDetails('professor_error'));});
  refreshButton.addEventListener('click',()=>{editId=null;details().catch(()=>showDetails('professor_error'));});
  document.querySelectorAll('.academy-language-select').forEach(input=>input.addEventListener('change',()=>queueMicrotask(drawDetails)));
  inviteForm.addEventListener('submit',async event=>{
    event.preventDefault();if (writing || !selected.value) return;
    const expires=Math.floor(new Date(inviteForm.elements.expiry.value).getTime()/1000);
    if (!Number.isFinite(expires) || expires<=Date.now()/1000) {showDetails('professor_expiry_error');return;}
    writing=true;syncControls();clearToken();
    try {
      const issued=await post(inviteForm.action,{class_id:selected.value,expires_at:String(expires)});
      inviteToken.textContent=issued.token;inviteNote.hidden=false;inviteForm.reset();
      try {await details();showDetails('professor_invite_created');} catch (_) {showDetails('professor_saved_refresh');}
    } catch (error) {showDetails(error.definite?'professor_error':'professor_uncertain');}
    finally {writing=false;syncControls();}
  });
  editForm.addEventListener('submit',async event=>{
    event.preventDefault();if (writing || !current) return;
    const fields=new URLSearchParams(new FormData(editForm));fields.set('class_id',current.id);fields.set('expected_revision',editRevision);
    writing=true;syncControls();
    try {
      await post(editForm.action,fields);editId=null;
      try {await refresh();await details();showDetails('professor_change_saved');} catch (_) {showDetails('professor_saved_refresh');}
    } catch (error) {showDetails(error.definite?'professor_error':'professor_uncertain');}
    finally {writing=false;syncControls();}
  });
  archive.addEventListener('click',async ()=>{
    if (writing || !current || !window.confirm(t('class_archive_confirm'))) return;
    const id=current.id;writing=true;syncControls();
    try {
      await post('/academy/api/classes/archive',{class_id:id,expected_revision:current.report.class.revision});clearToken();editId=null;current=null;++version;selected.value='';drawDetails();
      try {await refresh();showDetails('professor_change_saved');} catch (_) {showDetails('professor_saved_refresh');}
    } catch (error) {showDetails(error.definite?'professor_error':'professor_uncertain');}
    finally {writing=false;syncControls();}
  });
  form.addEventListener('submit',async event=>{
    event.preventDefault();if (writing) return;writing=true;syncControls();
    try {await post(form.action,new FormData(form));form.reset();try {await refresh();show('professor_created');} catch (_) {show('professor_created_refresh');}}
    catch (error) {show(error.definite?'professor_error':'professor_uncertain');}
    finally {writing=false;syncControls();}
  });
  syncControls();refresh().catch(()=>show('professor_error'));
})();
