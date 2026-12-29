"""Fictional professor class flow in a locally isolated browser fixture."""
import argparse, json
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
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
            for square in (source,target):
                page.mouse.click(box['x']+(ord(square[0])-ord('a')+.5)*box['width']/8,box['y']+(8-int(square[1])+.5)*box['height']/8)
            if target!='f8': page.wait_for_timeout(750)
        page.wait_for_selector('#lessons-title',timeout=15000);page.locator('.lesson-next').click();page.wait_for_url(base+'/academy/sign-in')
        page.locator('#academy-username').fill('fictional');page.locator('#academy-password').fill('fixture-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/Step01')
        page.goto(base+'/');page.get_by_role('link',name='Moji razredi').click();page.wait_for_url(base+'/academy/professor')
        assert page.get_by_role('heading',name='Moji razredi').is_visible()
        page.locator('.academy-language-select').select_option('en');assert page.get_by_role('heading',name='My classes').is_visible()
        school=f'<img src=x onerror=alert(1)> Example {width}'
        for field,value in {'school':school,'city':'Mostar','grade':'III-1','academic_year':'2026/2027','course':'Linux','capacity':'24'}.items():page.locator('#'+field).fill(value)
        page.locator('#professor-create-class button').click();page.wait_for_function("document.querySelector('#professor-status').textContent === 'Class created.'")
        assert school in page.locator('#professor-classes').inner_text();assert page.locator('#professor-classes img').count()==0
        assert page.locator('#professor-create-class').bounding_box()['width'] <= width
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'external_network':'blocked'}))
