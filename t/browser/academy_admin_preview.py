"""Exercise the visible administrator preview using fictional local data."""
import argparse
import json
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

parser = argparse.ArgumentParser()
parser.add_argument('--base-url', required=True)
parser.add_argument('--chromium')
parser.add_argument('--screenshots')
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
        context.route('**/*', lambda route: route.continue_() if urlsplit(route.request.url).netloc == origin else route.abort())
        page = context.new_page()
        page.goto(base + '/academy/admin/sign-in', wait_until='domcontentloaded')
        assert page.get_by_role('heading', name='Administratorska prijava').is_visible()
        if args.screenshots:
            page.screenshot(path=f'{args.screenshots}/admin-login-{width}.png', full_page=True)
        page.locator('#academy-username').fill('fictional-admin')
        page.locator('#academy-password').fill('fixture-admin-password')
        page.locator('#academy-login-form button').click()
        page.wait_for_url(base + '/academy/admin')
        assert page.get_by_role('heading', name='Administracija').is_visible()
        assert page.locator('a[href^="/academy/admin/preview/"]').count() == 22
        if width < 700:
            layers = page.evaluate("[getComputedStyle(document.querySelector('.slackware-penguin')).zIndex, getComputedStyle(document.querySelector('#main-content')).zIndex]")
            assert int(layers[0]) < int(layers[1]), 'mascot overlays administrator content'
        if args.screenshots:
            page.screenshot(path=f'{args.screenshots}/admin-dashboard-{width}.png', full_page=True)
        page.locator('a[href="/academy/admin/preview/1"]').click()
        page.locator('a.linux-choice-debian').click()
        page.wait_for_url(base + '/academy/admin/preview/1/debian')
        assert page.get_by_role('heading', name='Instalacija Debiana 13 bez grafičkog okruženja').is_visible()
        page.goto(base + '/academy/admin/preview/assessment/1', wait_until='domcontentloaded')
        assert page.get_by_text('Fiktivno pitanje', exact=True).is_visible()
        page.locator('.academy-language-select').select_option('en')
        assert page.get_by_text('Fictional question', exact=True).is_visible()
        assert page.get_by_text('Fiktivno pitanje', exact=True).is_hidden()
        page.goto(base + '/academy/admin/preview/4', wait_until='domcontentloaded')
        assert page.get_by_role('heading', name='tmux — terminal sessions').is_visible()
        assert page.get_by_text('This lesson is being prepared.', exact=True).count() == 0
        assert page.get_by_text('tmux new -s study', exact=False).is_visible()
        page.locator('#academy-logout-form button').click()
        page.wait_for_url(base + '/academy/admin/sign-in')
        assert context.request.get(base + '/academy/admin', max_redirects=0).status == 403
        results.append({'width': width, 'result': 'PASS'})
        context.close()
    browser.close()
print(json.dumps({'status': 'PASS', 'cases': results, 'external_network': 'blocked'}))
