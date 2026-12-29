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
        index=0 if width==1440 else 1
        page.locator('#admin-kind').select_option('invitations');row=page.locator('#admin-inventory-table tbody tr').nth(index)
        row.get_by_role('button',name='Revoke').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        row=page.locator('#admin-inventory-table tbody tr').nth(index);assert 'Revoked' in row.inner_text()
        page.locator('#admin-kind').select_option('classes');row=page.locator('#admin-inventory-table tbody tr').filter(has_text='Fixture '+str(index+1))
        before=next(item['revision'] for item in context.request.get(base+'/academy/api/admin/inventory/classes').json() if item['id']==index+1)
        row.get_by_role('button',name='Archive class').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text='Fixture '+str(index+1));row.get_by_role('button',name='Restore class').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        row.get_by_role('button',name='Archive class').wait_for()
        stale='''async x => {const token=document.querySelector('meta[name="csrf-token"]').content;const body=new URLSearchParams({class_id:String(x.id),expected_active:'1',expected_revision:String(x.revision),active:'0'});return (await fetch('/academy/api/admin/classes/active',{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body})).status}'''
        assert page.evaluate(stale,{'id':index+1,'revision':before})==403
        assert any('revokes all unused invitations' in d for d in dialogs) and any('will not reactivate old invitations' in d for d in dialogs)
        assert context.request.post(base+'/academy/api/admin/classes/active',form={'class_id':'1','expected_active':'1','active':'0'}).status!=200
        page.locator('.academy-language-select').select_option('bs');page.locator('#admin-inventory-table tbody tr').filter(has_text='Fixture '+str(index+1)).get_by_role('button',name='Arhiviraj razred').wait_for()
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
