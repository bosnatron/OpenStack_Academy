"""Exercise simultaneous fictional learner pages and confirmed time."""
import argparse,json,sqlite3,time
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--database',required=True);p.add_argument('--chromium');a=p.parse_args()
base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;db=sqlite3.connect(a.database)
with sync_playwright() as pw:
 opts={'headless':True}
 if a.chromium:opts['executable_path']=a.chromium
 browser=pw.chromium.launch(**opts);first=browser.new_context(service_workers='block');first.route('**/*',lambda r:r.continue_() if urlsplit(r.request.url).netloc==origin else r.abort())
 page=first.new_page();page.goto(base);csrf=page.locator('meta[name="csrf-token"]').get_attribute('content')
 assert page.evaluate('''async t => (await fetch('/api/chess/unlock',{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':t},body:JSON.stringify({puzzleId:'queen-sacrifice-001',line:['a2c4','c3d2','c4c1','d2c1','c5b3']})})).status''',csrf)==200
 page.goto(base+'/academy/sign-in');page.locator('#academy-username').fill('fixture-student-two');page.locator('#academy-password').fill('fictional-passphrase-123');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/Step01')
 second=browser.new_context(storage_state=first.storage_state(),service_workers='block');second.route('**/*',lambda r:r.continue_() if urlsplit(r.request.url).netloc==origin else r.abort());other=second.new_page();other.goto(base+'/Step01')
 deadline=time.monotonic()+10
 while db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=3 AND closed=0').fetchone()[0]<2 and time.monotonic()<deadline:time.sleep(.1)
 assert db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=3 AND closed=0').fetchone()[0]>=2
 start=time.monotonic();before=db.execute('SELECT accumulated_seconds FROM academy_study_time WHERE learner_id=3 AND lesson_id=1').fetchone()[0];time.sleep(12)
 page.close();other.close();deadline=time.monotonic()+10
 while db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=3 AND closed=0').fetchone()[0] and time.monotonic()<deadline:time.sleep(.1)
 assert db.execute('SELECT COUNT(*) FROM academy_study_activity_tabs WHERE learner_id=3 AND closed=0').fetchone()[0]==0
 total=db.execute('SELECT accumulated_seconds FROM academy_study_time WHERE learner_id=3 AND lesson_id=1').fetchone()[0];assert 8<=total-before<=int(time.monotonic()-start)+4,(before,total)
 time.sleep(2);assert db.execute('SELECT accumulated_seconds FROM academy_study_time WHERE learner_id=3 AND lesson_id=1').fetchone()[0]==total
 first.close();second.close();browser.close();print(json.dumps({'concurrent_pages':2,'credited_seconds':total-before,'after_close':'unchanged','result':'PASS'}))
db.close()
