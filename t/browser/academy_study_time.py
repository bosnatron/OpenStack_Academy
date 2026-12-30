"""Exercise the study timer in an isolated fictional local fixture."""
import argparse,json,sqlite3,time
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright,expect
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--database',required=True);p.add_argument('--chromium');a=p.parse_args()
base=a.base_url.rstrip('/');origin=urlsplit(base).netloc
with sync_playwright() as pw:
 options={'headless':True}
 if a.chromium:options['executable_path']=a.chromium
 browser=pw.chromium.launch(**options)
 for width in (1440,390):
  ctx=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
  ctx.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
  page=ctx.new_page();page.goto(base);token=page.locator('meta[name="csrf-token"]').get_attribute('content')
  assert page.evaluate('''async t => (await fetch('/api/chess/unlock',{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':t},body:JSON.stringify({puzzleId:'queen-sacrifice-001',line:['a2c4','c3d2','c4c1','d2c1','c5b3']})})).status''',token)==200
  page.goto(base+'/academy/sign-in');page.locator('#academy-username').fill('fictional1440');page.locator('#academy-password').fill('fictional-student-password-2323');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/Step01')
  expect(page.locator('#study-time-started')).not_to_have_text('—');expect(page.locator('#study-time-toggle')).to_be_enabled()
  db=sqlite3.connect(a.database);row=db.execute("SELECT s.started_at,s.accumulated_seconds,s.running_since,s.revision FROM academy_study_time s JOIN academy_local_identities i ON i.account_id=s.learner_id WHERE i.username='fictional1440' AND s.lesson_id=1").fetchone();assert row
  first=row[0]
  if row[2] is not None:
   page.locator('#study-time-toggle').click();expect(page.locator('#study-time-status')).to_have_text('Pauzirano.')
  paused=db.execute("SELECT accumulated_seconds,running_since FROM academy_study_time WHERE started_at=? AND lesson_id=1",(first,)).fetchone();assert paused and paused[1] is None
  page.reload();expect(page.locator('#study-time-status')).to_have_text('Pauzirano.');assert db.execute("SELECT started_at FROM academy_study_time WHERE started_at=?",(first,)).fetchone()
  page.locator('.academy-language-select').select_option('en');expect(page.locator('#study-time-toggle')).to_have_text('Resume');page.locator('#study-time-toggle').click();expect(page.locator('#study-time-status')).to_have_text('Timer running.')
  db.execute('UPDATE academy_study_time SET running_since=running_since-120 WHERE started_at=?',(first,));db.commit();page.reload();expect(page.locator('#study-time-total')).to_contain_text(f'{((paused[0]+120)%3600)//60} min');page.locator('#study-time-toggle').click();expect(page.locator('#study-time-status')).to_have_text('Paused.')
  spent=db.execute('SELECT accumulated_seconds FROM academy_study_time WHERE started_at=?',(first,)).fetchone()[0];assert spent>=paused[0]+120
  page.goto(base+'/Step01/slackware');expect(page.locator('#study-time-status')).to_have_text('Paused.');assert db.execute('SELECT started_at FROM academy_study_time WHERE started_at=?',(first,)).fetchone()
  assert ctx.request.get(base+'/Step02',max_redirects=0).status==302
  db.close();ctx.close();print(f'{width}px: automatic start, pause, refresh, resume, accumulated time and lesson navigation: PASS',flush=True)
 ctx=browser.new_context();page=ctx.new_page();page.goto(base+'/academy/admin/sign-in');page.locator('#academy-username').fill('fictional-ceo');page.locator('#academy-password').fill('local-fixture-password-2323');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
 db=sqlite3.connect(a.database);before=db.execute('SELECT COUNT(*) FROM academy_study_time').fetchone()[0];page.goto(base+'/academy/admin/preview/1');assert page.locator('#academy-study-time').count()==0;assert db.execute('SELECT COUNT(*) FROM academy_study_time').fetchone()[0]==before
 page.goto(base+'/academy/admin');page.locator('.academy-language-select').select_option('en');page.locator('#admin-kind').select_option('study_times');expect(page.locator('#admin-inventory-table tbody tr').first).to_be_visible();assert 'fictional1440' in page.locator('#admin-inventory-table').inner_text();assert 'Date not recorded' in page.locator('#admin-inventory-table').inner_text()
 page.locator('#admin-kind').select_option('accounts');expect(page.locator('#admin-inventory-table tbody tr').first).to_be_visible();assert 'Registration date' in page.locator('#admin-inventory-table').inner_text();assert 'Date not recorded' in page.locator('#admin-inventory-table').inner_text()
 db.close();ctx.close();browser.close()
 print('CEO preview does not change clocks; administration shows study time and honest legacy registration dates: PASS',flush=True)
