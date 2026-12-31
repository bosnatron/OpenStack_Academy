"""Run against a disposable Perl Academy server with Playwright + Chromium installed.

python t/browser/chess_offline.py --base-url http://127.0.0.1:5102 --chromium /usr/bin/chromium
"""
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
with sync_playwright() as pw:
    options = {'headless': True}
    if args.chromium:
        options['executable_path'] = args.chromium
    browser = pw.chromium.launch(**options)
    cases = []
    for finish, width in [('f1', 1440), ('e8', 390), ('missing_library', 390), ('missing_catalog', 390)]:
        context = browser.new_context(viewport={'width': width, 'height': 900}, service_workers='block')
        context.add_init_script("sessionStorage.setItem('academy-next-on-failure','mate-three-09tn6')")
        context.add_init_script("localStorage.setItem('perl-academy-language','en')")
        external = []
        def route(request):
            url = request.request.url
            if urlsplit(url).netloc != origin:
                external.append(url)
                return request.abort()
            if finish == 'missing_library' and '/vendor/chessground/chessground.js' in url:
                return request.abort()
            if finish == 'missing_catalog' and '/data/mate-in-three.json' in url:
                return request.fulfill(status=503, body='Unavailable')
            return request.continue_()
        context.route('**/*', route)
        page = context.new_page()
        page.goto(base, wait_until='domcontentloaded')
        # Initialize immediately; the actual board opens before chess import finishes.
        page.locator('#pa-init').click()
        assert page.locator('#pa-orbit').is_hidden()
        assert page.locator('#academy-chess-gate').is_visible()
        if finish.startswith('missing_'):
            page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Unable')")
            for path in ('/Step01', '/Step01/slackware', '/Step01/debian'):
                assert context.request.get(base + path, max_redirects=0).status == 302
        else:
            page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Attempt 1')")
            for move_number, (source, target) in enumerate([('d5', 'f7'), ('e3', 'e8'), (finish, 'f8')], start=1):
                box = page.locator('cg-board').bounding_box()
                for square in (source, target):
                    page.mouse.click(box['x'] + (ord(square[0]) - ord('a') + .5) * box['width'] / 8,
                                     box['y'] + (8 - int(square[1]) + .5) * box['height'] / 8)
                if target != 'f8':
                    # The next click is valid only after the opponent has replied.
                    expected = f'Your move {move_number + 1} of 3.'
                    page.wait_for_function(
                        "expected => document.querySelector('#academy-board-status').textContent.includes(expected)",
                        arg=expected, timeout=15000,
                    )
            page.wait_for_selector('#lessons-title', timeout=15000)
            assert not external, external
            assert page.locator('.lesson-list .lesson-locked').count() == 10
            assert page.locator('.lesson-list .lesson-locked').get_by_text('Locked', exact=True).count() == 10
            assert page.locator('.lesson-list a[href^="/Step0"]').count() == 1
            for number in range(2, 10):
                path = f'/Step{number:02}'
                for method in ('get', 'post'):
                    response = getattr(context.request, method)(base + path, max_redirects=0)
                    assert response.status == 302, (method, path, response.status)
                    assert response.headers.get('location', '').endswith('/')
                page.goto(base + path, wait_until='domcontentloaded')
                assert page.url.rstrip('/') == base, (path, page.url)
                assert page.locator('#lessons-title').is_visible()
            page.locator('.lesson-next').click()
            page.wait_for_url(base + '/Step01')
            assert page.locator('button.lesson-next').is_disabled()
            assert 'questionnaire' in page.locator('#lesson-next-reason').inner_text().lower()
            assert page.locator('a[href="/Step02"]').count() == 0
            assert page.locator('a.linux-choice-slackware').count() == 1
            assert page.locator('a.linux-choice-debian').count() == 1
            page.locator('a.linux-choice-slackware').click()
            page.wait_for_url(base + '/Step01/slackware')
            assert page.get_by_text('Creating new partitions', exact=True).is_visible()
            page.locator('.academy-language-select').select_option('bs')
            assert page.get_by_text('Kreiranje novih particija', exact=True).is_visible()
            page.locator('.academy-language-select').select_option('en')
            assert page.get_by_text('Creating new partitions', exact=True).is_visible()
            assert page.locator('button.lesson-next').is_disabled()
            page.locator('.lesson-previous').click()
            page.wait_for_url(base + '/Step01')
            page.locator('a.linux-choice-debian').click()
            page.wait_for_url(base + '/Step01/debian')
            assert page.get_by_role('heading', name='Installing Debian 13 without a graphical desktop').is_visible()
            assert page.get_by_role('heading', name='Verification note').is_visible()
            assert page.locator('button.lesson-next').is_disabled()
            assert page.locator('a[href="/Step02"]').count() == 0
            page.locator('.lesson-previous').click()
            page.wait_for_url(base + '/Step01')
        # Lesson 1 may contain external instructional images. The entrance
        # and unlocked index must have used only Perl Academy resources.
        if finish.startswith('missing_'):
            assert not external, external
        else:
            assert not any('esm.sh' in u or 'jsdelivr.net' in u for u in external), external
        cases.append(finish)
        context.close()
    browser.close()
    print(json.dumps({'status': 'PASS', 'cases': cases, 'fresh_contexts': 4,
                      'external_network': 'blocked', 'library_fixtures': False}))
