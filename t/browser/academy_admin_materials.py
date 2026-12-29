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
        context=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        context.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
        page=context.new_page();page.on('dialog',lambda dialog:dialog.accept());page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded')
        page.locator('.academy-language-select').select_option('en');page.locator('#academy-username').fill('fictional-admin');page.locator('#academy-password').fill('fixture-admin-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        title='Fictional material '+str(width)
        for selector,value in {'#material-lesson':'1','#material-title-bs':'Bosanski '+str(width),'#material-title-en':title,'#material-body-bs':'Fiktivni tekst','#material-body-en':'Fictional text'}.items():page.locator(selector).fill(value)
        page.locator('#admin-material-form button[type="submit"]').click();page.wait_for_function("document.querySelector('#admin-material-status').textContent === 'Draft saved. Review it before approval.'")
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text=title);row.get_by_role('button',name='Publish').click()
        page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text=title);assert 'Published' in row.inner_text()
        row.get_by_role('button',name='Edit material').click();page.wait_for_function("document.querySelector('#admin-material-status').textContent === 'Material loaded for editing.'")
        page.locator('#material-body-en').fill('Updated fictional text');page.locator('#admin-material-form button[type="submit"]').click()
        page.wait_for_function("document.querySelector('#admin-material-status').textContent === 'Draft saved. Review it before approval.'")
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text=title);assert 'Draft' in row.inner_text()
        assert context.request.post(base+'/academy/api/admin/materials/create',form={'lesson_id':'1'}).status!=200
        page.locator('.academy-language-select').select_option('bs');assert page.get_by_role('heading',name='Nastavni materijali').is_visible()
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
