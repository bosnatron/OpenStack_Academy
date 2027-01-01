"""Test local-only fictional logins and normal registration in a disposable home."""
import argparse, os, re, socket, sqlite3, subprocess, time
from pathlib import Path
import pexpect
from playwright.sync_api import sync_playwright, expect
p=argparse.ArgumentParser();p.add_argument('--home',required=True);p.add_argument('--perl5lib',required=True);p.add_argument('--plackup',required=True);a=p.parse_args()
home=Path(a.home).resolve();repo=Path.cwd().resolve();assert str(home).startswith('/workspace/') and not home.exists()
(home/'Library'/'Application Support').mkdir(parents=True,mode=0o700);(home/'perl5'/'bin').mkdir(parents=True,mode=0o700);os.symlink(a.plackup,home/'perl5'/'bin'/'plackup')
env=os.environ.copy();env.update(HOME=str(home),PERL5LIB=a.perl5lib);env.pop('ACADEMY_LOCAL_HOME',None)
base=home/'Library'/'Application Support'/'PerlAcademy-local';dbpath=base/'academy.sqlite'
def run(args):return pexpect.spawn('/usr/bin/perl',args,cwd=str(repo),env=env,encoding='utf8',timeout=120)
def done(c):c.expect(pexpect.EOF);c.close();return c.exitstatus,c.before
c=run(['tools/academy-local.pl','init']);c.expect('CEO local username:');c.sendline('fixture_ceo');c.expect('CEO local contact email');c.sendline('ceo@example.test');c.expect('CEO password');c.sendline('fictional-CEO-password-48261');c.expect('Repeat CEO password:');c.sendline('fictional-CEO-password-48261');status,out=done(c);assert status==0,(status,out)
subprocess.run(['/usr/bin/perl','-Ilib','-MDBI','-MAcademy::CourseSetup','-e',"my $d=DBI->connect('dbi:SQLite:dbname='.$ARGV[0],'','',{RaiseError=>1,PrintError=>0,AutoCommit=>1});$d->do('PRAGMA foreign_keys=ON');Academy::CourseSetup->new(dbh=>$d)->initialize(administrator_id=>1)",str(dbpath)],cwd=repo,env=env,check=True)
db=sqlite3.connect(dbpath);original=db.execute('SELECT username,password_hash FROM academy_local_identities WHERE account_id=1').fetchone();assert original

def setup_attempt(password,repeat=None):
 c=run(['tools/academy-local.pl','test-accounts']);c.expect('Test password:');c.sendline(password);c.expect('Repeat test password:');c.sendline(password if repeat is None else repeat);return done(c)
status,out=setup_attempt('1234','5678');assert status!=0 and 'Passwords do not match' in out;assert db.execute('SELECT COUNT(*) FROM academy_accounts').fetchone()[0]==1
# A failure inside professor approval must roll back both identities.
db.execute("CREATE TRIGGER fictional_failure BEFORE INSERT ON academy_professor_verifications BEGIN SELECT RAISE(ABORT,'fixture failure'); END");db.commit()
status,out=setup_attempt('1234');assert status!=0 and 'fixture failure' in out;assert db.execute('SELECT COUNT(*) FROM academy_accounts').fetchone()[0]==1
db.execute('DROP TRIGGER fictional_failure');db.commit()
status,out=setup_attempt('1234');assert status==0,(status,out);assert 'profesor_demo and ucenik_demo' in out
rows=db.execute("SELECT i.username,i.contact_email,i.password_hash,a.identity_verified FROM academy_local_identities i JOIN academy_accounts a ON a.id=i.account_id WHERE i.username IN ('profesor_demo','ucenik_demo') ORDER BY i.username").fetchall();assert len(rows)==2 and all(x[1].endswith('@example.test') and x[2].startswith('$argon2id$') and x[3]==1 for x in rows);assert rows[0][2]!=rows[1][2] and all('1234' not in row[2] for row in rows)
assert db.execute("SELECT count(*) FROM academy_account_roles r JOIN academy_local_identities i ON i.account_id=r.account_id WHERE i.username IN ('profesor_demo','ucenik_demo') AND r.role='administrator'").fetchone()[0]==0
assert db.execute("SELECT v.status FROM academy_professor_verifications v JOIN academy_local_identities i ON i.account_id=v.professor_id WHERE i.username='profesor_demo'").fetchone()[0]=='verified'
assert db.execute("SELECT v.status FROM academy_independent_admission v JOIN academy_local_identities i ON i.account_id=v.learner_id WHERE i.username='ucenik_demo'").fetchone()[0]=='approved'
assert db.execute('SELECT username,password_hash FROM academy_local_identities WHERE account_id=1').fetchone()==original
c=run(['tools/academy-local.pl','test-accounts']);status,out=done(c);assert status!=0 and 'already exists' in out;assert db.execute('SELECT COUNT(*) FROM academy_accounts').fetchone()[0]==3
other=home/'not-the-local-profile';other.mkdir(mode=0o700);env_other=env.copy();env_other['ACADEMY_LOCAL_HOME']=str(other)
c=pexpect.spawn('/usr/bin/perl',['tools/academy-local.pl','test-accounts'],cwd=str(repo),env=env_other,encoding='utf8',timeout=30);status,out=done(c);assert status!=0 and 'default local test profile' in out
server_log=(home/'server.log').open('w')
server=subprocess.Popen(['/usr/bin/perl','tools/academy-local.pl','start'],cwd=repo,env=env,stdout=server_log,stderr=subprocess.STDOUT)
try:
 for _ in range(120):
  if server.poll() is not None:raise RuntimeError('local server exited')
  try:
   with socket.create_connection(('127.0.0.1',5001),timeout=0.2):break
  except OSError:time.sleep(0.5)
 else:raise RuntimeError('local server did not start')
 base_url='http://127.0.0.1:5001'
 with sync_playwright() as pw:
  browser=pw.chromium.launch(headless=True,executable_path='/usr/bin/chromium')
  for username,path in [('profesor_demo','/academy/professor'),('ucenik_demo','/Step01')]:
   ctx=browser.new_context();page=ctx.new_page();page.goto(base_url);token=page.locator('meta[name="csrf-token"]').get_attribute('content')
   status=page.evaluate('''async t => (await fetch('/api/chess/unlock',{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':t},body:JSON.stringify({puzzleId:'queen-sacrifice-001',line:['a2c4','c3d2','c4c1','d2c1','c5b3']})})).status''',token);assert status==200
   page.goto(base_url+'/academy/sign-in');page.locator('#academy-username').fill(username);page.locator('#academy-password').fill('1234');page.locator('#academy-login-form button').click()
   page.wait_for_url(re.compile(r'/academy/waiting$|/Step01$'));assert ctx.request.get(base_url+path).status==200
   assert ctx.request.get(base_url+'/academy/admin',max_redirects=0).status!=200
   if username=='ucenik_demo':assert ctx.request.get(base_url+'/academy/professor',max_redirects=0).status!=200;assert ctx.request.get(base_url+'/Step02',max_redirects=0).status==302
   if username=='profesor_demo':
    page.goto(base_url+'/academy/professor');expect(page.locator('#professor-create-class')).to_be_visible()
   ctx.close()
  # Ordinary registration remains subject to its original password policy.
  ctx=browser.new_context();page=ctx.new_page();page.goto(base_url);token=page.locator('meta[name="csrf-token"]').get_attribute('content')
  assert page.evaluate('''async t => (await fetch('/api/chess/unlock',{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':t},body:JSON.stringify({puzzleId:'queen-sacrifice-001',line:['a2c4','c3d2','c4c1','d2c1','c5b3']})})).status''',token)==200
  page.goto(base_url+'/academy/register');page.locator('#verify-username').fill('normal_fixture');page.locator('#verify-email').fill('normal@example.test');page.locator('#verification-form button').click();expect(page.locator('#verification-status')).to_contain_text('kod')
  code_cmd=run(['tools/academy-local.pl','code']);code_status,code_out=done(code_cmd);assert code_status==0;code=re.search(r'Verification code:\s*([0-9a-f]{64})',code_out).group(1)
  response=page.evaluate('''async ({code,token}) => (await fetch('/academy/api/password-confirm',{method:'POST',headers:{'X-CSRF-Token':token},body:new URLSearchParams({code,password:'1234'})})).status''',{'code':code,'token':page.locator('meta[name="csrf-token"]').get_attribute('content')});assert response==400
  ctx.close();browser.close()
finally:
 server.terminate();server.wait(timeout=30);server_log.close();db.close()
print('PASS: local short-password logins, authorization, collision and rollback safety, normal registration policy, local-profile restriction')
