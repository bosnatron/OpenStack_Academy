"""Verify the bilingual lesson with fictional local accounts."""
import argparse
import json
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

p = argparse.ArgumentParser()
p.add_argument('--base-url', required=True)
p.add_argument('--screenshots', required=True)
p.add_argument('--chromium', default='/usr/bin/chromium')
a = p.parse_args()
base = a.base_url.rstrip('/')
origin = urlsplit(base).netloc
screens = Path(a.screenshots)
screens.mkdir(parents=True, exist_ok=True)
expected = ['setterm --foreground green', 'setterm --foreground red', 'setterm --foreground default',
            'cd /', 'pwd', 'ls', 'cd ~', 'pwd']
results = []
with sync_playwright() as pw:
    browser = pw.chromium.launch(headless=True, executable_path=a.chromium)
    for width in (1440, 390):
        context = browser.new_context(viewport={'width': width, 'height': 900}, service_workers='block')
        context.route('**/*', lambda r: r.continue_() if urlsplit(r.request.url).netloc == origin else r.abort())
        page = context.new_page()
        assert page.request.get(base+'/academy/admin/preview/2', max_redirects=0).status == 403
        assert page.request.get(base+'/Step02', max_redirects=0).status == 302
        page.goto(base+'/academy/admin/sign-in')
        page.locator('#academy-username').fill('fixture-ceo')
        page.locator('#academy-password').fill('fictional-passphrase-123')
        page.locator('#academy-login-form button').click()
        page.wait_for_url(base+'/academy/admin')
        for language in ('bs','en'):
            page.locator('.academy-language-select').select_option(language)
            response = page.goto(base+'/academy/admin/preview/2')
            assert response.status == 200
            page.wait_for_function('(lang)=>document.documentElement.lang===lang', arg=language)
            section = page.locator('main [data-lesson-language]:visible')
            assert section.count() == 1
            commands = section.locator('pre code').all_text_contents()
            assert commands[:8] == expected, (language, commands[:8])
            assert section.locator('kbd').filter(has_text='Enter').count() >= 3
            assert section.get_by_text('root', exact=True).count() >= 1
            assert page.locator('#ceo-dashboard-link').count() == 1
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth + 2')
            page.screenshot(path=str(screens/f'{language}-{width}.png'), full_page=True)
            results.append({'width': width, 'language': language, 'commands': 'PASS', 'navigation': 'PASS'})
        context.close()
    browser.close()
print(json.dumps({'result': 'PASS', 'cases': results, 'accounts': 'fictional'}, ensure_ascii=False))
