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
        page=sign_in(teacher,'fictional','fixture-password');page.locator('.academy-language-select').select_option('en');page.goto(base+'/');page.get_by_role('link',name='My classes').click()
        school=f'Example school {width}'
        for field,value in {'school':school,'city':'Mostar','grade':'III-1','academic_year':'2026/2027','course':'Linux','capacity':'24'}.items():page.locator('#'+field).fill(value)
        page.locator('#professor-create-class button').click();page.wait_for_function("document.querySelector('#professor-status').textContent === 'Class created.'")
        option=page.locator('#professor-class option').filter(has_text=school);option.wait_for(state='attached');class_id=option.get_attribute('value');page.locator('#professor-class').select_option(class_id)
        expiry=datetime.now()+timedelta(days=1)
        page.locator('#professor-expiry-date').fill(expiry.strftime('%d.%m.%Y.'));page.locator('#professor-expiry-time').fill(expiry.strftime('%H:%M'))
        page.locator('#professor-invite-form button[type=submit]').click();page.wait_for_function("document.querySelector('#professor-details-status').textContent === 'Invitation created.'")
        token=page.locator('#professor-invite-token').inner_text();assert len(token)==64
        student=browser.new_context(viewport={'width':width,'height':900},service_workers='block');spage=sign_in(student,'fictional-student','fixture-student-password')
        spage.locator('.academy-language-select').select_option('en');spage.locator('#join-token').fill(token);spage.locator('#join-class-form button').click()
        spage.wait_for_function("document.querySelector('#join-status').textContent === 'You joined the class.'")
        spage.locator('#join-token').fill(token);spage.locator('#join-class-form button').click();spage.wait_for_function("document.querySelector('#join-status').textContent === 'The invitation was not accepted.'")
        page.locator('#professor-refresh').click();page.get_by_text('Learner ID: 2',exact=False).wait_for()
        assert 'fictional-student' in page.locator('#professor-members').inner_text()
        csv=teacher.request.get(base+f'/academy/api/classes/{class_id}/export/csv?language=en');assert csv.status==200 and 'fictional-student' in csv.text()
        assert teacher.request.get(base+f'/academy/api/classes/{class_id}/export/pdf?language=en').status==200
        assert student.request.get(base+f'/academy/api/classes/{class_id}/report').status==403
        results.append({'width':width,'result':'PASS'});student.close();teacher.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
