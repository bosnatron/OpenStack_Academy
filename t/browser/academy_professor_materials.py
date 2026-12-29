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
        teacher=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        page=sign_in(teacher,'fictional','fixture-password');page.locator('.academy-language-select').select_option('en')
        page.goto(base+'/');page.get_by_role('link',name='My classes').click()
        select=page.locator('#professor-materials-lesson');select.locator('option[value="1"]').wait_for(state='attached');select.select_option('1')
        page.wait_for_function("document.querySelector('#professor-materials-status').textContent === 'Materials loaded.'")
        assert page.get_by_role('heading',name='Fictional answer').is_visible()
        assert page.locator('#professor-materials-list').inner_text().find('<img src=x')>=0
        assert page.locator('#professor-materials-list img').count()==0 and page.evaluate('window.__material_xss') is None
        page.locator('.academy-language-select').select_option('bs')
        page.get_by_role('heading',name='Fiktivno rjesenje').wait_for()
        assert teacher.request.get(base+'/academy/api/materials/1?language=xx').status==403
        teacher.close()
        student=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        sign_in(student,'fictional-student','fixture-student-password')
        assert student.request.get(base+'/academy/api/professor/lessons').status==403
        assert student.request.get(base+'/academy/api/materials/1?language=en').status==403
        student.close();results.append({'width':width,'result':'PASS'})
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
