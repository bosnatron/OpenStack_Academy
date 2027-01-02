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
        year=datetime.now().year+1
        page.locator('#professor-expiry-date').fill(f'02.01.{year}.');page.locator('#professor-expiry-time').fill('12:30')
        assert page.locator('#professor-calendar-toggle').is_enabled() and page.locator('#professor-calendar-unavailable').is_hidden()
        page.locator('#professor-calendar-toggle').click()
        assert 'January' in page.locator('#professor-calendar').inner_text()
        page.locator('#professor-expiry-date').fill('');page.locator('#professor-expiry-date').press_sequentially(f'0311{year}')
        assert page.locator('#professor-expiry-date').input_value()==f'03.11.{year}.'
        assert 'November' in page.locator('#professor-calendar').inner_text()
        assert page.locator('#professor-expiry').input_value()==f'{year}-11-03T12:30'
        page.locator('.academy-language-select').select_option('bs');assert 'novembar' in page.locator('#professor-calendar').inner_text()
        page.locator('.academy-language-select').select_option('en');assert 'November' in page.locator('#professor-calendar').inner_text()
        assert page.locator('#professor-expiry-date').input_value()==f'03.11.{year}.'
        page.locator('#professor-calendar-toggle').click()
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
        old_revision=teacher.request.get(base+f'/academy/api/classes/{class_id}/report').json()['class']['revision']
        page.locator('#edit-grade').fill('III-2');page.locator('#professor-edit-form button').click()
        page.wait_for_function("document.querySelector('#professor-details-status').textContent === 'Change saved.'")
        assert 'III-2' in page.locator('#professor-class option:checked').inner_text()
        stale='''async x => {const token=document.querySelector('meta[name="csrf-token"]').content;const body=new URLSearchParams({class_id:String(x.id),expected_revision:String(x.revision),school:'Fictional',city:'Old',grade:'III-1',academic_year:'2026/2027',language:'bs',course:'Linux',capacity:'24'});return (await fetch('/academy/api/classes/update',{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body})).status}'''
        assert page.evaluate(stale,{'id':class_id,'revision':old_revision})==403
        page.on('dialog',lambda dialog:dialog.accept());page.locator('#professor-archive').click()
        page.wait_for_function("document.querySelector('#professor-class').value === ''")
        assert teacher.request.get(base+f'/academy/api/classes/{class_id}/report').status==403
        fallback=teacher.new_page();fallback.route('**/js/academy-professor.js*',lambda route:route.abort());fallback.goto(base+'/academy/professor')
        assert fallback.locator('#professor-expiry').is_hidden() and fallback.locator('#professor-expiry-date').is_visible()
        assert fallback.locator('#professor-calendar-toggle').is_disabled() and fallback.locator('#professor-calendar-unavailable').is_visible()
        assert fallback.locator('#professor-invite-form button[type=submit]').is_disabled()
        fallback.close()
        missing_language=teacher.new_page();missing_language.route('**/js/academy-i18n.js*',lambda route:route.abort());missing_language.goto(base+'/academy/professor')
        assert missing_language.locator('#professor-expiry').is_hidden() and missing_language.locator('#professor-expiry-date').is_visible()
        assert missing_language.locator('#professor-calendar-toggle').is_disabled() and missing_language.locator('#professor-invite-form button[type=submit]').is_disabled()
        missing_language.close()
        results.append({'width':width,'result':'PASS'});student.close();teacher.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
