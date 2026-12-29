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
        page.locator('#admin-course-initialize').click()
        expected='The lesson structure is prepared.' if width==1440 else 'The lesson structure is already prepared.'
        page.wait_for_function('(s) => document.querySelector("#admin-course-status").textContent === s',arg=expected)
        rows=page.locator('#admin-inventory-table tbody tr');assert rows.count()==11
        assert rows.nth(0).locator('td').nth(2).inner_text()=='No'
        for i in range(1,11):assert rows.nth(i).locator('td').nth(2).inner_text()=='No' and rows.nth(i).locator('td').nth(3).inner_text()=='No'
        assert context.request.post(base+'/academy/api/admin/course/initialize').status!=200
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        page.locator('.academy-language-select').select_option('bs');page.get_by_role('button',name='Pripremi strukturu').wait_for()
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
