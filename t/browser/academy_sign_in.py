"""Exercise chess and local sign-in on a disposable fictional fixture."""
import argparse
import json
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

parser = argparse.ArgumentParser()
parser.add_argument('--base-url', required=True)
parser.add_argument('--chromium')
args = parser.parse_args()
base = args.base_url.rstrip('/')
origin = urlsplit(base).netloc
results = []

with sync_playwright() as pw:
    options = {'headless': True}
    if args.chromium:
        options['executable_path'] = args.chromium
    browser = pw.chromium.launch(**options)
    for width in (1440, 390):
        context = browser.new_context(viewport={'width': width, 'height': 900}, service_workers='block')
        context.add_init_script("sessionStorage.setItem('academy-next-on-failure','mate-three-09tn6')")
        context.route('**/*', lambda route: route.continue_() if urlsplit(route.request.url).netloc == origin else route.abort())
        page = context.new_page()
        page.goto(base, wait_until='domcontentloaded')
        page.locator('#pa-init').click()
        page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Pokušaj 1')")
        for source, target in [('d5', 'f7'), ('e3', 'e8'), ('f1', 'f8')]:
            box = page.locator('cg-board').bounding_box()
            for square in (source, target):
                page.mouse.click(box['x'] + (ord(square[0]) - ord('a') + .5) * box['width'] / 8,
                                 box['y'] + (8 - int(square[1]) + .5) * box['height'] / 8)
            if target != 'f8':
                page.wait_for_timeout(750)
        page.wait_for_selector('#lessons-title', timeout=15000)
        page.locator('.lesson-next').click()
        page.wait_for_url(base + '/academy/sign-in')
        assert page.get_by_role('heading', name='Prijava u PerlAcademy').is_visible()
        assert page.locator('#academy-login-form').bounding_box()['width'] <= width
        page.locator('#academy-username').fill('fictional')
        page.locator('#academy-password').fill('wrong-fixture-password')
        page.locator('#academy-login-form button').click()
        page.wait_for_function("document.querySelector('#academy-login-status').textContent.includes('Prijava nije uspjela')")
        assert 'Prijava nije uspjela' in page.locator('#academy-login-status').inner_text()
        page.locator('.academy-language-select').select_option('en')
        assert page.get_by_role('heading', name='Sign in to PerlAcademy').is_visible()
        assert 'Sign-in failed' in page.locator('#academy-login-status').inner_text()
        page.locator('#academy-password').fill('fixture-password')
        page.locator('#academy-login-form button').click()
        page.wait_for_url(base + '/Step01')
        assert page.locator('html').get_attribute('lang') == 'en'
        assert page.locator('button.lesson-next').is_disabled()
        assert context.request.get(base + '/Step02', max_redirects=0).status == 302
        page.locator('#academy-logout-form button').click()
        page.wait_for_url(base + '/')
        blocked = context.request.get(base + '/Step01', max_redirects=0)
        assert blocked.status == 302 and blocked.headers.get('location', '').endswith('/academy/sign-in')
        results.append({'width': width, 'result': 'PASS'})
        context.close()
    browser.close()
print(json.dumps({'status': 'PASS', 'cases': results, 'external_network': 'blocked'}))
