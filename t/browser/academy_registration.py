"""Exercise registration using an isolated in-process fictional delivery."""
import argparse,json,os,sqlite3
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright, expect
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--chromium');a=p.parse_args()
base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;results=[]
with sync_playwright() as pw:
    options={'headless':True}
    if a.chromium: options['executable_path']=a.chromium
    browser=pw.chromium.launch(**options)
    for width in (1440,390):
        context=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        context.add_init_script("sessionStorage.setItem('academy-next-on-failure','mate-three-09tn6')")
        context.route('**/*',lambda route: route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
        page=context.new_page();page.goto(base,wait_until='domcontentloaded');page.locator('#pa-init').click()
        page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Pokušaj 1')")
        for source,target in [('d5','f7'),('e3','e8'),('f1','f8')]:
            box=page.locator('cg-board').bounding_box()
            for square in (source,target):page.mouse.click(box['x']+(ord(square[0])-ord('a')+.5)*box['width']/8,box['y']+(8-int(square[1])+.5)*box['height']/8)
            if target!='f8':page.wait_for_timeout(750)
        page.wait_for_selector('#lessons-title',timeout=15000);page.locator('.lesson-next').click();page.wait_for_url(base+'/academy/sign-in')
        page.locator('.academy-language-select').select_option('en');page.get_by_role('link',name='Create account').click()
        expect(page.get_by_role('heading',name='Create account')).to_be_visible()
        page.locator('#verify-username').fill(f'fictional{width}');page.locator('#verify-email').fill(f'fictional{width}@example.test')
        page.locator('#verification-form button').click();page.wait_for_function("document.querySelector('#verification-status').textContent.includes('Check your email')")
        code=context.request.get(base+'/__fixture/last-code').text();assert len(code)==64 and code not in page.content()
        page.get_by_role('link',name='I have a code').click();page.locator('#verify-code').fill(code);page.locator('#verify-password').fill('fixture-registration-password')
        page.locator('#verification-form button').click();page.wait_for_function("document.querySelector('#verification-status').textContent.includes('Password set')")
        assert page.locator('#verify-password').input_value()==''
        page.get_by_role('link',name='Sign in').click();page.locator('#academy-username').fill(f'fictional{width}');page.locator('#academy-password').fill('fixture-registration-password')
        page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/waiting')
        assert page.get_by_role('heading',name='Awaiting approval').is_visible()
        assert context.request.get(base+'/Step01',max_redirects=0).headers.get('location','').endswith('/academy/waiting')
        # Test-only database fixture grants the existing positive control; the
        # application itself has no such endpoint or self-approval path.
        with sqlite3.connect(os.environ['ACADEMY_FIXTURE_DB']) as db:
            account=db.execute('SELECT account_id FROM academy_local_identities WHERE username=?',(f'fictional{width}',)).fetchone()[0]
            db.execute("INSERT INTO academy_independent_admission(learner_id,status,revision,reviewed_by) VALUES(?,'approved',1,?)",(account,account))
        page.get_by_role('link',name='Check lesson access').click();page.wait_for_url(base+'/Step01')
        assert page.locator('button.lesson-next').is_disabled();assert context.request.get(base+'/Step02',max_redirects=0).status==302
        assert page.locator('html').get_attribute('lang')=='en';results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'delivery':'fictional in-process fixture','external_network':'blocked'}))
