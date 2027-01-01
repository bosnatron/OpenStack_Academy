"""Bilingual desktop/mobile curriculum and first-login checks on fictional data."""
import argparse, json
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--chromium',default='/usr/bin/chromium');p.add_argument('--screenshots',required=True)
a=p.parse_args();base=a.base_url.rstrip('/');origin=urlsplit(base).netloc
password='fictional-passphrase-123'
headings={'bs':['Instalacija Linuxa','Osnove Linux terminala','Vim','tmux','Lynx','Perl','CPAN','Git i GitHub','Server','Baze podataka','Dancer2'],
          'en':['Linux installation','Linux terminal basics','Vim','tmux','Lynx','Perl','CPAN','Git and GitHub','Server','Databases','Dancer2']}

def context(browser,width):
    c=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
    c.route('**/*',lambda r:r.continue_() if urlsplit(r.request.url).netloc==origin else r.abort())
    return c

def solve_and_signin(c,user,language):
    c.add_init_script("sessionStorage.setItem('academy-next-on-failure','mate-three-09tn6')")
    page=c.new_page();page.goto(base,wait_until='domcontentloaded');page.locator('#pa-init').click()
    page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Pokušaj 1')")
    for source,target in [('d5','f7'),('e3','e8'),('f1','f8')]:
        box=page.locator('cg-board').bounding_box()
        for sq in (source,target):
            page.mouse.click(box['x']+(ord(sq[0])-ord('a')+.5)*box['width']/8,box['y']+(8-int(sq[1])+.5)*box['height']/8)
        if target!='f8':page.wait_for_timeout(750)
    page.wait_for_selector('#lessons-title',timeout=15000)
    page.locator('.academy-language-select').select_option(language)
    page.locator('.lesson-next').click();page.wait_for_url(base+'/academy/sign-in')
    page.locator('#academy-username').fill(user);page.locator('#academy-password').fill(password);page.locator('#academy-login-form button').click()
    page.wait_for_url(base+'/Step01');return page

results=[]
with sync_playwright() as pw:
    browser=pw.chromium.launch(headless=True,executable_path=a.chromium)
    for width in (1440,390):
        c=context(browser,width);page=c.new_page();page.goto(base+'/academy/admin/sign-in')
        page.locator('#academy-username').fill('fixture-ceo');page.locator('#academy-password').fill(password);page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        assert page.locator('#academy-first-login-wisdom').count()==0
        for language in ('bs','en'):
            page.locator('.academy-language-select').select_option(language)
            for position,want in enumerate(headings[language],1):
                response=page.goto(base+'/academy/admin/preview/'+str(position));assert response.status==200
                page.wait_for_function('(lang)=>document.documentElement.lang===lang',arg=language)
                title=page.locator('main h1:visible').first.inner_text();assert want.lower() in title.lower(),(language,position,title,want)
                assert page.locator('#ceo-dashboard-link').count()==1
                assert page.evaluate('document.documentElement.scrollWidth <= innerWidth + 2'),(width,language,position,'horizontal overflow')
                if position in (9,10,11):page.screenshot(path=f'{a.screenshots}/{language}-{position}-{width}.png',full_page=False)
            for route in ('9/apache','9/nginx','10/mariadb','10/mysql'):
                response=page.goto(base+'/academy/admin/preview/'+route);assert response.status==200,(route,response.status)
                assert page.locator('main h1:visible').count()>0
        c.close();results.append({'width':width,'ceo_lessons':'11 in both languages','guides':'4','overflow':'none'})
    for width,user,language in ((1440,'fixture-student-one','bs'),(390,'fixture-student-two','en')):
        c=context(browser,width);page=solve_and_signin(c,user,language)
        notice=page.locator('#academy-first-login-wisdom');notice.wait_for(state='visible')
        expected='Nije sramota ne znati.' if language=='bs' else 'There is no shame in not knowing.'
        assert expected in notice.inner_text()
        page.locator('.academy-language-select').select_option('en' if language=='bs' else 'bs')
        assert notice.is_visible(),'the message must not block language selection'
        notice.wait_for(state='detached',timeout=6500)
        page.locator('#academy-logout-form button').click();page.wait_for_url(base+'/')
        page.goto(base+'/academy/sign-in');page.locator('#academy-username').fill(user);page.locator('#academy-password').fill(password);page.locator('#academy-login-form button').click();page.wait_for_url(base+'/Step01')
        assert page.locator('#academy-first-login-wisdom').count()==0
        assert page.request.get(base+'/Step02',max_redirects=0).status==302
        c.close();results.append({'width':width,'learner':user,'language':language,'first_login':'PASS','timer':'PASS','nonblocking':'PASS','repeat':'absent','lesson_gate':'retained'})
    browser.close()
print(json.dumps({'result':'PASS','cases':results},ensure_ascii=False))
