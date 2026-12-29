"""Exercise fictional professor invitation and student join, without external services."""
import argparse,json
from datetime import datetime,timedelta
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--chromium');a=p.parse_args();base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;results=[]
def sign_in(context,username,password):
    context.add_init_script("sessionStorage.setItem('academy-next-on-failure','mate-three-09tn6')")
    context.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
    page=context.new_page();page.goto(base,wait_until='domcontentloaded');page.locator('#pa-init').click()
    page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Pokušaj 1')")
    for source,target in [('d5','f7'),('e3','e8'),('f1','f8')]:
        box=page.locator('cg-board').bounding_box()
        for square in (source,target):page.mouse.click(box['x']+(ord(square[0])-ord('a')+.5)*box['width']/8,box['y']+(8-int(square[1])+.5)*box['height']/8)
        if target!='f8':page.wait_for_timeout(750)
    page.wait_for_selector('#lessons-title',timeout=15000);page.locator('.lesson-next').click();page.wait_for_url(base+'/academy/sign-in')
    page.locator('#academy-username').fill(username);page.locator('#academy-password').fill(password);page.locator('#academy-login-form button').click();page.wait_for_url(base+'/Step01')
    return page
with sync_playwright() as pw:
    options={'headless':True}
    if a.chromium:options['executable_path']=a.chromium
    browser=pw.chromium.launch(**options)
    for width in (1440,390):
        student=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        page=sign_in(student,'fictional-student','fixture-student-password');page.locator('.academy-language-select').select_option('en')
        page.wait_for_function("document.querySelector('#learner-progress-status').textContent === 'Your assessment attempts are shown.'")
        row=page.locator('#learner-attempts li');assert row.count()==2 and '9/10' in row.nth(0).inner_text() and 'ALMOST PERFECT' in row.nth(0).inner_text().upper()
        assert 'Interrupted because a question changed' in row.nth(1).inner_text()
        assert 'Lesson 1 · Available' in page.locator('#learner-lessons').inner_text()
        page.locator('.academy-language-select').select_option('bs');assert '9/10' in row.nth(0).inner_text()
        assert 'Prekinut zbog izmjene pitanja' in row.nth(1).inner_text()
        data=student.request.get(base+'/academy/api/progress?learner_id=1').json();assert len(data['attempts'])==2 and data['attempts'][0]['score']==9 and data['attempts'][1]['invalidated']==1
        student.close()
        teacher=browser.new_context(viewport={'width':width,'height':900},service_workers='block');tp=sign_in(teacher,'fictional','fixture-password')
        tp.locator('.academy-language-select').select_option('en');tp.wait_for_function("document.querySelector('#learner-progress-status').textContent === 'You have no assessment attempts yet.'")
        assert tp.locator('#learner-attempts li').count()==0
        teacher.close();results.append({'width':width,'result':'PASS'})
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
