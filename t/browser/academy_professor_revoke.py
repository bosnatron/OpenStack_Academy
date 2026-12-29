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
        old=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        sign_in(old,'fictional','fixture-password');assert old.request.get(base+'/academy/professor').status==200
        admin=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        admin.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
        page=admin.new_page();dialogs=[]
        def accept(dialog):
            dialogs.append(dialog.message);dialog.accept()
        page.on('dialog',accept);page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded');page.locator('.academy-language-select').select_option('en')
        page.locator('#academy-username').fill('fictional-admin');page.locator('#academy-password').fill('fixture-admin-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        inventory=admin.request.get(base+'/academy/api/admin/inventory/professor_requests').json();old_generation=next(item['auth_generation'] for item in inventory if item['username']=='fictional')
        page.locator('#admin-kind').select_option('professor_requests');row=page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional')
        row.get_by_role('button',name='Withdraw').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional').get_by_text('Revoked',exact=True).first.wait_for()
        assert any('must sign in again' in d for d in dialogs);assert old.request.get(base+'/academy/professor').status==403
        fresh=browser.new_context(viewport={'width':width,'height':900},service_workers='block');fp=sign_in(fresh,'fictional','fixture-password')
        fp.locator('.academy-language-select').select_option('en');fp.wait_for_function("document.querySelector('#professor-request-status').textContent === 'Professor status was withdrawn. You may submit a new request.'")
        fp.locator('#professor-request-form button').click();fp.wait_for_function("document.querySelector('#professor-request-status').textContent === 'Your request is awaiting review.'")
        stale='''async gen => {const token=document.querySelector('meta[name="csrf-token"]').content;const body=new URLSearchParams({professor_id:'1',expected_status:'active',expected_generation:String(gen),status:'revoked'});return (await fetch('/academy/api/admin/professors/verify',{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body})).status}'''
        assert page.evaluate(stale,old_generation)==403
        page.locator('#admin-kind').select_option('accounts');page.locator('#admin-kind').select_option('professor_requests')
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional');row.get_by_role('button',name='Approve').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional').get_by_role('button',name='Withdraw').wait_for()
        assert page.evaluate(stale,old_generation)==403
        assert old.request.get(base+'/academy/professor').status==403 and fresh.request.get(base+'/academy/professor').status==200
        results.append({'width':width,'result':'PASS'});old.close();fresh.close();admin.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
