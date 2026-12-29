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
        page=context.new_page();page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded')
        page.locator('.academy-language-select').select_option('en')
        page.locator('#academy-username').fill('fictional-admin');page.locator('#academy-password').fill('fixture-admin-password')
        page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
        page.locator('#admin-kind').select_option('lessons')
        original=context.request.get(base+'/academy/api/admin/inventory/lessons').json()[0]
        row=page.locator('#admin-inventory-table tbody tr').first;row.get_by_role('button',name='Edit timing').click()
        assert page.locator('#timing-lesson').input_value()=='1'
        page.locator('#timing-study').fill('12' if width==1440 else '24');page.locator('#timing-answer').fill('3')
        page.locator('#admin-timing-form button').click()
        page.wait_for_function("document.querySelector('#admin-timing-status').textContent === 'Change saved.'")
        assert page.locator('#admin-timing-form button').is_disabled()
        assert row.locator('td').nth(2).inner_text()=='No'
        assert row.locator('td').nth(4).inner_text()==('12' if width==1440 else '24')
        assert context.request.post(base+'/academy/api/admin/lessons/timing',form={'lesson_id':'1'}).status!=200
        row=page.locator('#admin-inventory-table tbody tr').first;row.get_by_role('button',name='Edit timing').click()
        page.locator('#timing-study').fill(str(original['study_wait_seconds']));page.locator('#timing-answer').fill(str(original['answer_wait_seconds']))
        page.locator('#admin-timing-form button').click()
        page.wait_for_function("v => document.querySelector('#admin-inventory-table tbody tr td:nth-child(5)').textContent === String(v)",arg=original['study_wait_seconds'])
        stale='''async old => {const token=document.querySelector('meta[name="csrf-token"]').content;const body=new URLSearchParams({lesson_id:'1',expected_revision:String(old.timing_revision),expected_study_wait:String(old.study_wait_seconds),expected_answer_wait:String(old.answer_wait_seconds),study_wait_seconds:'99',answer_wait_seconds:'0'});return (await fetch('/academy/api/admin/lessons/timing',{method:'POST',credentials:'same-origin',headers:{'X-CSRF-Token':token},body})).status}'''
        assert page.evaluate(stale,original)==403
        assert context.request.get(base+'/academy/api/admin/inventory/lessons').json()[0]['study_wait_seconds']==original['study_wait_seconds']
        page.locator('.academy-language-select').select_option('bs')
        assert page.get_by_role('heading',name='Vrijeme za učenje i odgovore').is_visible()
        assert context.request.get(base+'/Step02',max_redirects=0).status==302
        results.append({'width':width,'result':'PASS'});context.close()
    browser.close()
print(json.dumps({'status':'PASS','cases':results,'data':'fictional only','external_network':'blocked'}))
