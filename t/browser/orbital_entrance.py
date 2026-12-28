"""Exercise the approved orbital entrance against a disposable local server."""
import argparse
import hashlib
import json
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

parser = argparse.ArgumentParser()
parser.add_argument('--base-url', required=True)
parser.add_argument('--chromium')
args = parser.parse_args()
base = args.base_url.rstrip('/')
origin = urlsplit(base).netloc
expected_camel = 'b6752140e3135eed84e833daaa0f7d6d6324f9ddc80e3e7627647c8beaf94811'

with sync_playwright() as pw:
    options = {'headless': True}
    if args.chromium:
        options['executable_path'] = args.chromium
    browser = pw.chromium.launch(**options)
    results = []
    for width, reduced in [(320, False), (390, False), (768, False), (1440, False), (390, True)]:
        ctx = browser.new_context(viewport={'width': width, 'height': 900},
                                  reduced_motion='reduce' if reduced else 'no-preference', service_workers='block')
        requests = []
        def route(request):
            url = request.request.url
            requests.append(url)
            return request.continue_() if urlsplit(url).netloc == origin else request.abort()
        ctx.route('**/*', route)
        page = ctx.new_page()
        page.goto(base, wait_until='domcontentloaded')
        orbit, gate = page.locator('#pa-orbit'), page.locator('#academy-chess-gate')
        cube, motion = page.locator('#pa-cube'), page.locator('#pa-motion')
        selector, start = page.locator('.academy-language-select'), page.locator('#pa-init')
        assert orbit.is_visible() and gate.is_hidden()
        assert selector.input_value() == 'bs'
        assert page.locator('#pa-orbit h2 br').count() == 2
        lines = page.locator('#pa-orbit h2 span').all()
        assert len(lines) == 3
        line_boxes = [line.bounding_box() for line in lines]
        assert all(box and box['x'] >= 0 and box['x'] + box['width'] <= width + 1 for box in line_boxes)
        assert line_boxes[0]['y'] < line_boxes[1]['y'] < line_boxes[2]['y']
        assert page.get_by_text('Prvo misli.', exact=True).is_visible()
        assert page.get_by_text('Pa razmisli još jednom.', exact=True).is_visible()
        assert page.get_by_text('Pa radi na problemu.', exact=True).is_visible()
        page.wait_for_function("document.querySelector('#pa-cube img').complete && document.querySelector('#pa-cube img').naturalWidth > 0")
        assert hashlib.sha256(ctx.request.get(base + '/images/orbital-camel.png').body()).hexdigest() == expected_camel
        assert cube.evaluate("e => getComputedStyle(e).animationName") == 'pa-spin'
        assert cube.locator('.face').count() == 6
        assert cube.locator('.up em').text_content() == 'CPAN'
        assert cube.locator('.down em').text_content() == 'SQL'
        assert cube.locator('.up b').text_content() == 'PERL MODULI'
        assert cube.locator('.down b').text_content() == 'BAZE PODATAKA'
        if not reduced:
            assert cube.evaluate("e => getComputedStyle(e).animationDuration") == '51s'
        assert motion.get_attribute('aria-pressed') == ('true' if reduced else 'false')
        assert page.evaluate('document.documentElement.scrollWidth <= document.documentElement.clientWidth')
        for target in (start, motion):
            box = target.bounding_box()
            assert box and 0 <= box['x'] and box['x'] + box['width'] <= width + 1, (width, box)
        selector.select_option('en')
        assert page.get_by_text('Think first.', exact=True).is_visible()
        assert page.get_by_text('Think twice.', exact=True).is_visible()
        assert page.get_by_text('Solve the problem.', exact=True).is_visible()
        assert start.inner_text().startswith('INITIALIZE CHALLENGE')
        assert cube.locator('.up b').text_content() == 'PERL MODULES'
        assert cube.locator('.down b').text_content() == 'DATABASES'
        assert not any('/js/academy-chess.js' in url for url in requests)
        motion.click()
        assert motion.get_attribute('aria-pressed') == ('false' if reduced else 'true')
        assert motion.inner_text() == ('Pause rotation' if reduced else 'Resume rotation')
        assert ctx.request.get(base + '/Step01', max_redirects=0).status == 302
        start.focus()
        page.keyboard.press('Enter')
        assert orbit.is_hidden() and gate.is_visible()
        page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Attempt 1')")
        assert page.locator('cg-board').is_visible()
        assert ctx.request.get(base + '/Step01', max_redirects=0).status == 302
        results.append({'width': width, 'reduced_motion': reduced, 'result': 'PASS'})
        ctx.close()
    # An animation-script failure must not prevent the real challenge opening.
    ctx = browser.new_context(service_workers='block')
    def without_animation(route):
        url = route.request.url
        return route.abort() if urlsplit(url).netloc != origin or '/js/orbital-entrance.js' in url else route.continue_()
    ctx.route('**/*', without_animation)
    page = ctx.new_page()
    page.goto(base, wait_until='domcontentloaded')
    page.locator('#pa-init').click()
    assert page.locator('#academy-chess-gate').is_visible()
    page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Pokušaj 1')")
    assert page.locator('cg-board').is_visible()
    ctx.close()
    browser.close()
    print(json.dumps({'status': 'PASS', 'viewports': results, 'animation_script_failure': 'PASS'}))
