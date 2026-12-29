"""Check post-chess corrections using an isolated fictional fixture."""
import argparse, json, sqlite3
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
p=argparse.ArgumentParser();p.add_argument('--base-url',required=True);p.add_argument('--database',required=True);p.add_argument('--chromium',required=True);a=p.parse_args()
base=a.base_url.rstrip('/');origin=urlsplit(base).netloc;results=[]
def progress():
    with sqlite3.connect(a.database) as db:
        return tuple(db.execute('SELECT COUNT(*) FROM '+table).fetchone()[0] for table in ('academy_progress','assessment_attempts'))
with sync_playwright() as pw:
    browser=pw.chromium.launch(headless=True,executable_path=a.chromium,args=['--no-sandbox','--disable-dev-shm-usage'])
    for width in (1280,390):
        context=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        context.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
        page=context.new_page();page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded');page.locator('.academy-language-select').select_option('en')
        page.locator('#academy-username').fill('fixture-ordinary');page.locator('#academy-password').fill('fixture-admin-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        assert page.locator('#academy-account-summary dd').nth(0).inner_text()=='5'
        assert page.locator('#academy-account-summary dd').nth(1).inner_text()=='1'
        form=page.locator('#admin-question-form');form.locator('#q-lesson').fill('1');form.locator('#q-bs').fill('Fiktivni nacrt '+str(width));form.locator('#q-en').fill('Own draft '+str(width))
        for n in range(1,5):form.locator(f'#q-choice{n}-bs').fill(f'Odgovor {n}');form.locator(f'#q-choice{n}-en').fill(f'Choice {n}')
        form.locator('#q-correct').select_option('2');form.get_by_role('button',name='Save draft').click()
        page.wait_for_function("document.querySelector('#admin-question-status').textContent.includes('Draft saved')")
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text='Own draft '+str(width));row.wait_for()
        assert not page.locator('#admin-inventory-table tbody').inner_text().count('Other admin private draft')
        row.get_by_role('button',name='Edit question').click();form.locator('#q-en').fill('Edited own draft '+str(width));form.get_by_role('button',name='Save draft').click()
        page.locator('#admin-inventory-table tbody tr').filter(has_text='Edited own draft '+str(width)).wait_for()
        before=progress()
        for n in range(1,12):
            for path in (f'/academy/admin/preview/{n}',f'/academy/admin/preview/assessment/{n}'):
                assert context.request.get(base+path).status==403,path
        assert progress()==before
        assert form.bounding_box()['width']<=width
        context.close()
        ceo=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
        ceo.route('**/*',lambda route:route.continue_() if urlsplit(route.request.url).netloc==origin else route.abort())
        page=ceo.new_page();page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded');page.locator('#academy-username').fill('fixture-ceo');page.locator('#academy-password').fill('fixture-admin-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        before=progress()
        for n in range(1,12):
            for path in (f'/academy/admin/preview/{n}',f'/academy/admin/preview/assessment/{n}'):
                assert ceo.request.get(base+path).status==200,path
        assert progress()==before
        page.locator('#admin-kind').select_option('questions');page.locator('#admin-inventory-table tbody tr').filter(has_text='Other admin private draft').wait_for();page.locator('#admin-inventory-table tbody tr').filter(has_text='Edited own draft '+str(width)).wait_for()
        results.append({'width':width,'own_draft_create_edit':'PASS','pending_professor_count':'PASS','ceo_non_ceo_previews':'PASS','unchanged_progress':'PASS'})
        ceo.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'accounts':'fictional only','external_network':'blocked'}))
