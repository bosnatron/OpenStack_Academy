"""Exercise administrator class editing against isolated fictional accounts."""
import argparse, json
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--chromium');a=p.parse_args()
base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;results=[]
with sync_playwright() as pw:
    options={'headless':True}
    if a.chromium: options['executable_path']=a.chromium
    browser=pw.chromium.launch(**options)
    for index,width in enumerate((1440,390),1):
        context=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        context.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
        page=context.new_page();page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded')
        page.locator('.academy-language-select').select_option('en')
        page.locator('#academy-username').fill('fictional-admin');page.locator('#academy-password').fill('fixture-admin-password')
        page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        assert page.locator('#admin-class-form button[type=submit]').is_disabled()
        page.locator('#admin-kind').select_option('classes')
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text='Fixture '+str(index)).first
        row.get_by_role('button',name='Edit class').click()
        revision=page.locator('#admin-class-form [name=expected_revision]').input_value()
        class_id=page.locator('#admin-class-id').input_value()
        city='Fictional city '+str(width);page.locator('#admin-city').fill(city)
        page.locator('#admin-class-form button[type=submit]').click()
        page.wait_for_function("document.querySelector('#admin-class-status').textContent === 'Change saved.'")
        assert page.locator('#admin-class-form button[type=submit]').is_disabled()
        assert page.locator('#admin-inventory-table tbody tr').filter(has_text=city).count()==1
        stale='''async p => {const token=document.querySelector('meta[name="csrf-token"]').content;const body=new URLSearchParams({class_id:p.id,expected_revision:p.rev,school:'Fixture',city:'Stale',grade:'III-1',academic_year:'2026/2027',language:'bs',course:'Linux',capacity:'24'});return (await fetch('/academy/api/admin/classes/update',{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body})).status}'''
        assert page.evaluate(stale,{'id':class_id,'rev':revision})==403
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        page.locator('.academy-language-select').select_option('bs')
        assert page.get_by_text('Izaberite aktivan razred u pregledu. Za novu izmjenu ponovo izaberite razred.').is_visible()
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
