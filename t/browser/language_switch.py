"""Exercise language preference and lesson locks on a disposable local server.

python t/browser/language_switch.py --base-url http://127.0.0.1:5002 --chromium /usr/bin/chromium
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
    opts = {'headless': True}
    if args.chromium:
        opts['executable_path'] = args.chromium
    browser = pw.chromium.launch(**opts)
    context = browser.new_context(viewport={'width': 390, 'height': 900}, service_workers='block')
    context.add_init_script("sessionStorage.setItem('academy-next-on-failure','mate-three-09tn6')")
    context.route('**/*', lambda route: route.continue_() if urlsplit(route.request.url).netloc == origin else route.abort())
    page = context.new_page()
    page.goto(base, wait_until='domcontentloaded')
    selector = page.locator('.academy-language-select')
    assert selector.count() == 1 and selector.input_value() == 'bs'
    assert page.locator('html').get_attribute('lang') == 'bs'
    assert page.get_by_role('heading', name='Dobro došli u Perl Academy!').is_visible()
    page.locator('#academy-welcome-close').click()
    page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Pokušaj 1 od 3')")
    page.evaluate('window.languageTestMarker = 42')
    def move(source, target):
        box = page.locator('cg-board').bounding_box()
        for square in (source, target):
            page.mouse.click(box['x'] + (ord(square[0]) - ord('a') + .5) * box['width'] / 8,
                             box['y'] + (8 - int(square[1]) + .5) * box['height'] / 8)
    move('d5', 'f7')
    page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Vaš potez 2')")
    selector.select_option('en')
    assert page.evaluate('window.languageTestMarker') == 42, 'language change reloaded the chess page'
    assert page.locator('html').get_attribute('lang') == 'en'
    assert 'Your move 2 of 3' in page.locator('#academy-board-status').inner_text()
    move('e3', 'e8')
    page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Your move 3')")
    move('f1', 'f8')
    page.wait_for_selector('#lessons-title', timeout=15000)
    assert page.get_by_role('heading', name='Start learning').is_visible()
    assert page.locator('.lesson-list .lesson-locked').count() == 8
    assert selector.input_value() == 'en'
    page.reload(wait_until='domcontentloaded')
    assert selector.input_value() == 'en' and page.locator('#lessons-title').is_visible()
    selector.select_option('bs')
    assert page.get_by_role('heading', name='Počnite učiti').is_visible()
    page.locator('.lesson-next').click()
    page.wait_for_url(base + '/Step01')
    assert selector.input_value() == 'bs'
    assert page.get_by_role('heading', name='Instalacija Linuxa').is_visible()
    bs_intro = page.locator('.linux-introduction[lang="bs"]')
    en_intro = page.locator('.linux-introduction[lang="en"]')
    assert bs_intro.is_visible() and en_intro.is_hidden()
    assert bs_intro.locator('p').all_inner_texts() == [
        'Moj vodič za instalaciju Slackwarea prvi put je pripremljen 2016. godine. Slackware je i dalje moja omiljena Linux distribucija. Ipak, mnogi preporučuju Debian kao dobar početak za one koji se prvi put susreću s Linuxom.',
        'Izaberite distribuciju koja vam najviše odgovara. Oba izbora vode vas do sljedeće lekcije.',
        '— Edin, PerlAcademy',
    ]
    assert page.locator('button.lesson-next').is_disabled()
    page.evaluate('window.languageTestMarker = 43')
    selector.select_option('en')
    assert page.evaluate('window.languageTestMarker') == 43
    assert en_intro.is_visible() and bs_intro.is_hidden()
    assert en_intro.locator('p').all_inner_texts() == [
        'My Slackware installation guide was originally prepared in 2016. Slackware remains my personal favourite Linux distribution. However, many people recommend Debian as a starting point for newcomers to Linux.',
        'Choose whichever distribution suits you best. Both paths will take you to the next lesson.',
        '— Edin, PerlAcademy',
    ]
    page.reload(wait_until='domcontentloaded')
    assert selector.input_value() == 'en' and en_intro.is_visible() and bs_intro.is_hidden()
    selector.select_option('bs')
    assert bs_intro.is_visible() and en_intro.is_hidden()
    selector.select_option('en')
    assert page.get_by_role('heading', name='Linux installation').is_visible()
    assert page.locator('button.lesson-next').is_disabled()
    page.locator('a.linux-choice-slackware').click()
    page.wait_for_url(base + '/Step01/slackware')
    assert page.get_by_text('Kreiranje novih particija', exact=True).is_visible()
    assert selector.input_value() == 'en' and page.locator('button.lesson-next').is_disabled()
    page.goto(base + '/Step01/debian', wait_until='domcontentloaded')
    assert page.get_by_text('Coming soon.', exact=True).is_visible()
    selector.select_option('bs')
    assert page.get_by_text('Uskoro.', exact=True).is_visible()
    assert page.locator('button.lesson-next').is_disabled()
    for n in range(2, 10):
        assert context.request.get(base + f'/Step{n:02}', max_redirects=0).status == 302
    for path in ('/license.html', '/this-page-does-not-exist', '/500.html'):
        response = page.goto(base + path, wait_until='domcontentloaded')
        assert response.status == (404 if path == '/this-page-does-not-exist' else 200)
        assert selector.count() == 1 and selector.input_value() == 'bs', path
        selector.select_option('en')
        assert page.locator('html').get_attribute('lang') == 'en'
        selector.select_option('bs')
    # Other same-origin tabs track a stored selection without reloading.
    other = context.new_page()
    other.goto(base, wait_until='domcontentloaded')
    other.evaluate('window.languageTestMarker = 99')
    selector.select_option('en')
    other.wait_for_function("document.documentElement.lang === 'en'")
    assert other.evaluate('window.languageTestMarker') == 99
    other.close()
    page.evaluate("localStorage.setItem('perl-academy-language', 'invalid')")
    page.reload(wait_until='domcontentloaded')
    assert selector.input_value() == 'bs'
    context.close()
    browser.close()
    print(json.dumps({'status': 'PASS', 'checks': ['Bosnian default', 'mid-game change without reload',
        'English persistence', 'Bosnian and English lesson navigation', 'eight locked lessons',
        'disabled Next', 'both lesson paths', 'license and error pages', 'cross-tab preference',
        'invalid preference fallback'], 'viewport': '390x900', 'external_network': 'blocked'}))
