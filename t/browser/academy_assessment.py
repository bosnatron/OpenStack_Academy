"""Exercise fictional assessments in an isolated browser fixture."""
import argparse,json
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--chromium');a=p.parse_args()
base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;results=[]
with sync_playwright() as pw:
    options={'headless':True}
    if a.chromium:options['executable_path']=a.chromium
    browser=pw.chromium.launch(**options)
    for width in (1440,390):
        context=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        context.add_init_script("sessionStorage.setItem('academy-next-on-failure','mate-three-09tn6')")
        context.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
        page=context.new_page();page.goto(base,wait_until='domcontentloaded');page.locator('#pa-init').click()
        page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Pokušaj 1')")
        for source,target in [('d5','f7'),('e3','e8'),('f1','f8')]:
            box=page.locator('cg-board').bounding_box()
            for square in (source,target):page.mouse.click(box['x']+(ord(square[0])-ord('a')+.5)*box['width']/8,box['y']+(8-int(square[1])+.5)*box['height']/8)
            if target!='f8':page.wait_for_timeout(750)
        page.wait_for_selector('#lessons-title',timeout=15000);page.locator('.lesson-next').click();page.wait_for_url(base+'/academy/sign-in')
        page.locator('#academy-username').fill('fictional');page.locator('#academy-password').fill('fixture-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/Step01')
        page.get_by_role('link',name='Upitnik').click();page.wait_for_selector('#assessment-questions fieldset:nth-child(10)',timeout=15000)
        assert page.locator('#assessment-questions fieldset').count()==10
        assert page.locator('#assessment-questions fieldset').first.locator('legend').inner_text().startswith('1. Pitanje <')
        page.locator('#assessment-questions fieldset').first.locator('input[value="1"]').check()
        page.wait_for_function("document.querySelector('#assessment-questions fieldset input[value=\"1\"]:checked:not(:disabled)')")
        page.locator('.academy-language-select').select_option('en')
        page.wait_for_function("document.querySelector('#assessment-questions legend').textContent.includes('Question <')")
        assert page.locator('#assessment-questions fieldset').first.locator('input[value="1"]').is_checked()
        page.reload();page.wait_for_selector('#assessment-questions fieldset:nth-child(10)',timeout=15000)
        assert page.locator('#assessment-questions fieldset').first.locator('input[value="1"]').is_checked()
        for n in range(1,10):
            choice='1' if n<8 else '2'
            page.locator('#assessment-questions fieldset').nth(n).locator(f'input[value="{choice}"]').check()
            page.wait_for_function("([n,c]) => !!document.querySelectorAll('#assessment-questions fieldset')[n].querySelector('input[value=\"'+c+'\"]:checked:not(:disabled)')",arg=[n,choice])
        assert page.locator('#assessment-grade').is_enabled();page.locator('#assessment-grade').click()
        page.wait_for_function("document.querySelector('#assessment-status').textContent.includes('8/10 — PASS')")
        assert page.locator('#assessment-grade').is_disabled();assert page.locator('#assessment-questions img').count()==0
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'questions':'fictional only','external_network':'blocked'}))
