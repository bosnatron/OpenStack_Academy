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
        page=context.new_page();dialogs=[]
        def accept(dialog):
            dialogs.append(dialog.message);dialog.accept()
        page.on('dialog',accept);page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded')
        page.locator('.academy-language-select').select_option('en');page.locator('#academy-username').fill('fictional-admin');page.locator('#academy-password').fill('fixture-admin-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        inventory=context.request.get(base+'/academy/api/admin/inventory/accounts').json();initial=next(item['auth_generation'] for item in inventory if item['username']=='fictional-student')
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional-student');row.get_by_role('button',name='Grant administrator role').click()
        page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional-student');row.get_by_role('button',name='Revoke administrator role').click()
        page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional-student');row.get_by_role('button',name='Grant administrator role').wait_for()
        row.get_by_role('button',name='Grant administrator role').click();row=page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional-student');row.get_by_role('button',name='Revoke administrator role').wait_for()
        stale='''async gen => {const token=document.querySelector('meta[name="csrf-token"]').content;const body=new URLSearchParams({target_id:'2',expected_status:'active',expected_generation:String(gen),status:'revoked'});return (await fetch('/academy/api/admin/administrators/role',{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body})).status}'''
        assert page.evaluate(stale,initial+1)==403
        row.get_by_role('button',name='Revoke administrator role').click();row=page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional-student');row.get_by_role('button',name='Grant administrator role').wait_for()
        assert any('full administrator access' in d for d in dialogs) and any('must sign in again' in d for d in dialogs)
        assert context.request.post(base+'/academy/api/admin/administrators/role',form={'target_id':'2','expected_status':'revoked','status':'active'}).status!=200
        page.locator('.academy-language-select').select_option('bs');page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional-student').get_by_role('button',name='Dodijeli administratorsku ulogu').wait_for()
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
