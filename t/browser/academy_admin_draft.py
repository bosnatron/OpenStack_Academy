"""Create fictional bilingual draft questions in an isolated admin fixture."""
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
        page=context.new_page();page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded');page.locator('.academy-language-select').select_option('en')
        page.locator('#academy-username').fill('fictional-admin');page.locator('#academy-password').fill('fixture-admin-password');page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        form=page.locator('#admin-question-form');form.locator('#q-lesson').fill('1');form.locator('#q-bs').fill(f'Fiktivni nacrt {width}');form.locator('#q-en').fill(f'Fictional draft {width}')
        for n in range(1,5):
            form.locator(f'#q-choice{n}-bs').fill(f'Odgovor {n}');form.locator(f'#q-choice{n}-en').fill(f'Choice {n}')
        form.locator('#q-correct').select_option('2');form.get_by_role('button',name='Save draft').click()
        page.wait_for_function("document.querySelector('#admin-question-status').textContent.includes('Draft saved')")
        row=page.locator('#admin-inventory-table tbody tr').filter(has_text=f'Fictional draft {width}');row.wait_for()
        assert row.locator('td').nth(4).inner_text()=='No';assert row.get_by_role('button',name='Approve').is_visible()
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        assert form.bounding_box()['width']<=width
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'questions':'fictional drafts only','external_network':'blocked'}))
