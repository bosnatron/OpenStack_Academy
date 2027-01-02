"""Exercise timing, completed work and private reports in a fictional local fixture."""
import argparse, json, sqlite3, subprocess, time, xml.etree.ElementTree as ET
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright, expect
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--database',required=True);p.add_argument('--output',required=True);a=p.parse_args()
base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;out=Path(a.output);out.mkdir(parents=True,exist_ok=True);db=sqlite3.connect(a.database);results=[]
with sync_playwright() as pw:
 browser=pw.chromium.launch(headless=True,executable_path='/usr/bin/chromium')
 anonymous=browser.new_context();assert anonymous.request.get(base+'/academy/api/progress/export/xml?language=en').status==403;anonymous.close()
 for width,user,uid in ((1440,'fixture-student-one',2),(390,'fixture-student-two',3)):
  ctx=browser.new_context(viewport={'width':width,'height':900},service_workers='block');ctx.route('**/*',lambda r:r.continue_() if urlsplit(r.request.url).netloc==origin else r.abort());page=ctx.new_page();page.goto(base);token=page.locator('meta[name="csrf-token"]').get_attribute('content')
  code=page.evaluate('''async t => (await fetch('/api/chess/unlock',{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':t},body:JSON.stringify({puzzleId:'queen-sacrifice-001',line:['a2c4','c3d2','c4c1','d2c1','c5b3']})})).status''',token);assert code==200
  if uid==2:page.route('**/academy/api/study/time/activity',lambda route:route.abort())
  page.goto(base+'/academy/sign-in');page.locator('#academy-username').fill(user);page.locator('#academy-password').fill('fictional-passphrase-123');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/Step01')
  if uid==2:
   expect(page.locator('a[href="/academy/assessment/1"]')).to_be_hidden()
   page.unroute('**/academy/api/study/time/activity');page.reload()
  assert page.locator('#academy-study-time, #study-time-toggle, #study-time-status').count()==0
  expect(page.locator('a[href="/academy/assessment/1"]')).to_be_visible()
  start=db.execute('SELECT started_at FROM academy_study_time WHERE learner_id=? AND lesson_id=1',(uid,)).fetchone()[0];assert db.execute('SELECT started_at FROM academy_study_sessions WHERE learner_id=? AND lesson_id=1',(uid,)).fetchone()[0]==start
  page.wait_for_timeout(2500);page.locator('a[href="/academy/assessment/1"]').click();expect(page.locator('#assessment-questions fieldset')).to_have_count(10)
  for n in range(1,11):
   page.locator(f'input[name="answer-{n}"][value="1"]').check()
   page.wait_for_function("n => { const x = document.querySelector(`input[name=\"answer-${n}\"][value=\"1\"]`); return x && x.checked && !x.disabled }",arg=n)
  page.locator('#assessment-grade').click();expect(page.locator('#assessment-status')).to_contain_text('10/10')
  page.goto(base+'/Step01');expect(page.locator('a[href="/academy/assessment/1"]')).to_be_visible();page.goto(base+'/')
  deadline=time.monotonic()+10
  while db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=? AND closed=0',(uid,)).fetchone()[0] and time.monotonic()<deadline:time.sleep(.1)
  assert db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=? AND closed=0',(uid,)).fetchone()[0]==0
  total=db.execute('SELECT accumulated_seconds FROM academy_study_time WHERE learner_id=? AND lesson_id=1',(uid,)).fetchone()[0]
  page.goto(base+'/Step01');expect(page.locator('a[href="/academy/assessment/1"]')).to_be_visible();assert db.execute('SELECT started_at FROM academy_study_time WHERE learner_id=? AND lesson_id=1',(uid,)).fetchone()[0]==start
  expect(page.locator('#learner-report-links')).to_be_visible()
  for lang in ('bs','en'):
   page.locator('.academy-language-select').select_option(lang)
   with page.expect_download() as event:page.locator('#learner-report-xml').click()
   xmlpath=out/f'{uid}-{lang}.xml';event.value.save_as(str(xmlpath));root=ET.parse(xmlpath).getroot();assert root.attrib['language']==lang and root.attrib['learner_id']==str(uid)
   assert int(root.find('lesson').attrib['study_seconds'])>=total;assert int(root.attrib['overall_study_seconds'])>=total;assert any(x.attrib['score']=='10' for x in root.findall('assessment'))
   practical=root.findall('practical');assert len(practical)==(1 if uid==2 else 0)
   if practical:assert practical[0].attrib['name']==('Siguran početak' if lang=='bs' else 'Safe Start')
   assert b'Private fictional work' not in xmlpath.read_bytes()
   with page.expect_download() as event:page.locator('#learner-report-pdf').click()
   pdfpath=out/f'{uid}-{lang}.pdf';event.value.save_as(str(pdfpath));assert pdfpath.read_bytes().startswith(b'%PDF-')
   text=subprocess.check_output(['pdftotext',str(pdfpath),'-']).decode();assert ('Izvještaj o napretku' if lang=='bs' else 'Progress report') in text
  stolen=ctx.request.get(base+'/academy/api/progress/export/xml?language=en&learner_id=999');assert ET.fromstring(stolen.body()).attrib['learner_id']==str(uid)
  assert ctx.request.get(base+'/Step02',max_redirects=0).status==302
  page.screenshot(path=str(out/f'{uid}-{width}.png'),full_page=True);results.append({'width':width,'quiz':'10/10','saved_seconds':total,'xml_pdf':'bs/en','cross_account':'denied','lesson_lock':'retained'});ctx.close()
 browser.close()
db.close();print(json.dumps({'status':'PASS','cases':results},ensure_ascii=False))
