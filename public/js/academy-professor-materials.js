(() => {
  'use strict';
  const select=document.querySelector('#professor-materials-lesson');
  const status=document.querySelector('#professor-materials-status');
  const list=document.querySelector('#professor-materials-list');
  if (!select || !status || !list) return;
  const t=key=>window.AcademyI18n.t(key);
  const show=key=>window.AcademyI18n.setStatus(status,()=>t(key));
  const names=[null,'linux_installation','linux_commands','Vim','tmux','Lynx','Perl','CPAN','git_name','Server','database_name','Dancer2'];
  const plain=new Set(['Vim','tmux','Lynx','Server','Perl','CPAN','Dancer2']);
  let lessons=[],generation=0;
  async function get(path) {
    const response=await fetch(path,{credentials:'same-origin',cache:'no-store'});
    if (!response.ok) throw new Error('unavailable');
    return response.json();
  }
  function drawOptions() {
    const chosen=select.value;select.replaceChildren();
    const empty=document.createElement('option');empty.value='';empty.textContent=t('professor_materials_choose');select.append(empty);
    for (const lesson of lessons) {
      const option=document.createElement('option');option.value=String(lesson.id);
      const key=names[Number(lesson.position)];
      option.textContent=key ? (plain.has(key) ? key : t(key)) : `${t('admin_position')} ${lesson.position}`;
      select.append(option);
    }
    select.value=lessons.some(lesson=>String(lesson.id)===chosen)?chosen:'';
  }
  async function loadMaterials() {
    const request=++generation,id=select.value,lang=document.documentElement.lang==='en'?'en':'bs';
    list.replaceChildren();
    if (!id) {window.AcademyI18n.setStatus(status,()=> '');return;}
    try {
      const response=await fetch(`/academy/api/materials/${encodeURIComponent(id)}?language=${lang}`,{credentials:'same-origin',cache:'no-store'});
      if (!response.ok) throw new Error('unavailable');
      const rows=await response.json(), unavailable=response.headers.get('X-Academy-Materials-Unavailable')==='1';
      if (request!==generation || select.value!==id) return;
      for (const item of rows) {
        const section=document.createElement('section'),heading=document.createElement('h3'),type=document.createElement('p'),body=document.createElement('p');
        heading.textContent=item.title;type.textContent=t(item.kind==='solution'?'professor_materials_solution':'professor_materials_teaching');
        body.textContent=item.body;body.style.whiteSpace='pre-wrap';section.append(heading,type,body);list.append(section);
      }
      show(unavailable?'professor_materials_partial':(rows.length?'professor_materials_loaded':'professor_materials_empty'));
    } catch (_) {if (request===generation) show('professor_materials_error');}
  }
  select.addEventListener('change',loadMaterials);
  document.querySelectorAll('.academy-language-select').forEach(input=>input.addEventListener('change',()=>queueMicrotask(()=>{drawOptions();loadMaterials();})));
  get('/academy/api/professor/lessons').then(rows=>{lessons=rows;drawOptions();select.disabled=false;}).catch(()=>show('professor_materials_error'));
})();
