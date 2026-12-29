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
        page=context.new_page();page.on('dialog',lambda dialog:dialog.accept())
        page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded');page.locator('.academy-language-select').select_option('en')
        page.locator('#academy-username').fill('fictional-admin');page.locator('#academy-password').fill('fixture-admin-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        page.locator('#admin-inventory-table tbody').get_by_text('fictional-admin').wait_for()
        assert page.get_by_role('heading',name='Data overview').is_visible()
        page.locator('#admin-kind').select_option('questions');page.locator('#admin-inventory-table tbody').get_by_text('<img src=x onerror=window.__academy_xss=1>',exact=False).wait_for()
        assert page.locator('#admin-inventory-table img').count()==0 and page.evaluate('window.__academy_xss') is None
        question=page.locator('#admin-inventory-table tbody tr').first;before=question.locator('td').nth(4).inner_text()
        question.get_by_role('button',name='Approve' if before=='No' else 'Withdraw').click()
        page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        assert page.locator('#admin-inventory-table tbody tr').first.locator('td').nth(4).inner_text() != before
        page.locator('#admin-kind').select_option('professor_requests');row=page.locator('#admin-inventory-table tbody tr').filter(has_text='fictional-pending');row.wait_for()
        role=row.locator('td').nth(2).inner_text();row.get_by_role('button',name='Approve' if role=='Pending' else 'Withdraw').click()
        page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        assert row.locator('td').nth(2).inner_text() != role
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
