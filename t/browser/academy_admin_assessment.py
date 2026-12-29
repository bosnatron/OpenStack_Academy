"""Review and update fictional administrator records in an isolated fixture."""
import argparse,json
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--chromium');a=p.parse_args();base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;results=[]
with sync_playwright() as pw:
    options={'headless':True}
    if a.chromium:options['executable_path']=a.chromium
    browser=pw.chromium.launch(**options)
    for width in (1440,390):
        context=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        context.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
        page=context.new_page();page.on('dialog',lambda dialog:dialog.accept());page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded')
        page.locator('.academy-language-select').select_option('en');page.locator('#academy-username').fill('fictional-admin');page.locator('#academy-password').fill('fixture-admin-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        page.locator('#admin-kind').select_option('lessons');row=page.locator('#admin-inventory-table tbody tr').first
        observed=context.request.get(base+'/academy/api/admin/inventory/lessons').json()[0]['assessment_revision']
        row.get_by_role('button',name='Enable first assessment').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        row=page.locator('#admin-inventory-table tbody tr').first;assert row.locator('td').nth(2).inner_text()=='Yes'
        page.locator('#admin-kind').select_option('questions');question=page.locator('#admin-inventory-table tbody tr').filter(has_text='Fictional assessment item 1').first
        question.get_by_role('button',name='Withdraw').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        page.locator('#admin-kind').select_option('lessons');row=page.locator('#admin-inventory-table tbody tr').first;row.get_by_role('button',name='Enable first assessment').wait_for();assert row.locator('td').nth(2).inner_text()=='No'
        row.get_by_role('button',name='Enable first assessment').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'The request was not accepted.'")
        page.locator('#admin-kind').select_option('questions');page.locator('#admin-inventory-table tbody tr').filter(has_text='Fictional assessment item 1').first.get_by_role('button',name='Approve').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        page.locator('#admin-inventory-table tbody tr').filter(has_text='Fictional assessment item 1').first.get_by_role('button',name='Withdraw').wait_for()
        stale='''async rev => {const token=document.querySelector('meta[name="csrf-token"]').content;const body=new URLSearchParams({lesson_id:'1',expected_enabled:'0',expected_revision:String(rev),enabled:'1'});return (await fetch('/academy/api/admin/lessons/assessment',{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body})).status}'''
        assert page.evaluate(stale,observed)==403
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        page.locator('.academy-language-select').select_option('bs');assert page.get_by_text('Za prvi upitnik potrebno je tačno deset odobrenih pitanja. Ostali upitnici ostaju zaključani.').is_visible()
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
