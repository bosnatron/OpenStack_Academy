"""Verify automatic timing in an isolated fictional local profile."""
import argparse,json,sqlite3,time
from urllib.parse import urlsplit,parse_qs
from playwright.sync_api import sync_playwright,expect
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--database',required=True);p.add_argument('--chromium');a=p.parse_args()
base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;db=sqlite3.connect(a.database)
with sync_playwright() as pw:
 options={'headless':True}
 if a.chromium:options['executable_path']=a.chromium
 browser=pw.chromium.launch(**options)
 for width in (1440,390):
  ctx=browser.new_context(viewport={'width':width,'height':900},service_workers='block');ctx.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
  page=ctx.new_page();page.goto(base);token=page.locator('meta[name="csrf-token"]').get_attribute('content')
  assert page.evaluate('''async t => (await fetch('/api/chess/unlock',{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':t},body:JSON.stringify({puzzleId:'queen-sacrifice-001',line:['a2c4','c3d2','c4c1','d2c1','c5b3']})})).status''',token)==200
  page.goto(base+'/academy/sign-in');page.locator('#academy-username').fill('fictional1440');page.locator('#academy-password').fill('fictional-student-password-2323');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/Step01')
  page.wait_for_function("document.querySelector('script[data-lesson-id]') !== null")
  for language in ('bs','en'):
   page.locator('.academy-language-select').select_option(language)
   assert page.locator('#academy-study-time,#study-time-started,#study-time-total,#study-time-toggle,#study-time-status').count()==0
  deadline=time.monotonic()+10
  while not db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=2 AND closed=0').fetchone()[0] and time.monotonic()<deadline:time.sleep(.1)
  assert db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=2 AND closed=0').fetchone()[0]>=1
  time.sleep(2);page.goto(base+'/')
  deadline=time.monotonic()+10
  while db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=2 AND closed=0').fetchone()[0] and time.monotonic()<deadline:time.sleep(.1)
  assert db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=2 AND closed=0').fetchone()[0]==0
  spent=db.execute('SELECT accumulated_seconds FROM academy_study_time WHERE learner_id=2 AND lesson_id=1').fetchone()[0];time.sleep(2)
  assert db.execute('SELECT accumulated_seconds FROM academy_study_time WHERE learner_id=2 AND lesson_id=1').fetchone()[0]==spent
  page.goto(base+'/academy/privacy');expect(page.locator('body')).to_contain_text('scroll positions');assert ctx.request.get(base+'/Step02',max_redirects=0).status==302
  # Leave while the open request has reached SQLite but its response is still
  # delayed; page teardown must not strand an open activity token.
  page.add_init_script('''(() => {if(location.pathname!='/Step01'||sessionStorage.getItem('delayed-open-tested'))return;
    const original=window.fetch;let delayed=false;
    window.fetch=(url,options)=>{const open=String(url).includes('/study/time/activity') && options?.body?.get('action')==='open';
      if(open && !delayed){delayed=true;sessionStorage.setItem('delayed-open-tested','1');
        return original(url,options).then(response=>new Promise(resolve=>setTimeout(()=>resolve(response),2000)));}
      return original(url,options);};})();''')
  page.goto(base+'/Step01');deadline=time.monotonic()+10
  while not db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=2 AND closed=0').fetchone()[0] and time.monotonic()<deadline:time.sleep(.1)
  assert db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=2 AND closed=0').fetchone()[0]>=1
  page.goto(base+'/')
  deadline=time.monotonic()+10
  while db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=2 AND closed=0').fetchone()[0] and time.monotonic()<deadline:time.sleep(.1)
  assert db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=2 AND closed=0').fetchone()[0]==0
  if width==1440:
   events=[]
   def simulate(route):
    fields=parse_qs(route.request.post_data or '')
    assert set(fields)=={'lesson_id','tab_token','sequence','action','event_at'}
    events.append(fields['action'][0]);route.fulfill(status=200,content_type='application/json',body=json.dumps({'observed_at':int(time.time())}))
   page.route('**/academy/api/study/time/activity',simulate);page.clock.install();page.goto(base+'/Step01')
   deadline=time.monotonic()+10
   while 'open' not in events and time.monotonic()<deadline:page.wait_for_timeout(50)
   assert 'open' in events
   page.clock.fast_forward(301000)
   deadline=time.monotonic()+10
   while 'close' not in events and time.monotonic()<deadline:page.wait_for_timeout(50)
   assert 'close' in events
   count=events.count('open');page.keyboard.press('ArrowDown')
   deadline=time.monotonic()+10
   while events.count('open')==count and time.monotonic()<deadline:page.wait_for_timeout(50)
   assert events.count('open')>count
   page.unroute('**/academy/api/study/time/activity')
  page.close();ctx.close();print(json.dumps({'width':width,'panel':'absent bs/en','leave':'saved and stopped','reload':'resumed','privacy':'visible','locks':'preserved'}),flush=True)
 ctx=browser.new_context();page=ctx.new_page();page.goto(base+'/academy/admin/sign-in');page.locator('#academy-username').fill('fictional-ceo');page.locator('#academy-password').fill('local-fixture-password-2323');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
 before=db.execute('SELECT COUNT(*) FROM academy_study_time').fetchone()[0];page.goto(base+'/academy/admin/preview/1');assert page.locator('script[data-lesson-id]').count()==0;assert db.execute('SELECT COUNT(*) FROM academy_study_time').fetchone()[0]==before
 page.goto(base+'/academy/admin');page.locator('.academy-language-select').select_option('en');page.locator('#admin-kind').select_option('study_times');expect(page.locator('#admin-inventory-table tbody tr').first).to_be_visible();assert 'fictional1440' in page.locator('#admin-inventory-table').inner_text();assert 'Overall study time' in page.locator('#admin-inventory-table').inner_text()
 db.close();ctx.close();browser.close();print('CEO preview does not alter study time; CEO inventory shows lesson and overall totals: PASS',flush=True)
