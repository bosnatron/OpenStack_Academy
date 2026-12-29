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
        page.locator('#admin-kind').select_option('lessons');row=page.locator('#admin-inventory-table tbody tr').first;row.get_by_role('button',name='Enable first assessment').click()
        page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        page.locator('#admin-kind').select_option('questions');question=page.locator('#admin-inventory-table tbody tr').nth(1)
        question.get_by_role('button',name='Edit question').click();page.wait_for_function("document.querySelector('#admin-question-status').textContent === 'Question loaded for editing; saving returns it to draft.'")
        page.locator('#q-en').fill('Updated fictional question '+str(width));page.locator('#admin-question-form button[type="submit"]').click()
        page.wait_for_function("document.querySelector('#admin-question-status').textContent === 'Draft saved. Review it before approval.'")
        question=page.locator('#admin-inventory-table tbody tr').nth(1);assert question.locator('td').nth(4).inner_text()=='No'
        page.locator('#admin-kind').select_option('lessons');row=page.locator('#admin-inventory-table tbody tr').first;row.get_by_role('button',name='Enable first assessment').wait_for();assert row.locator('td').nth(2).inner_text()=='No'
        page.locator('#admin-kind').select_option('questions');page.locator('#admin-inventory-table tbody tr').nth(1).get_by_role('button',name='Approve').click();page.wait_for_function("document.querySelector('#admin-inventory-status').textContent === 'Change saved.'")
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        page.locator('.academy-language-select').select_option('bs');page.get_by_role('button',name='Novo pitanje').wait_for()
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
