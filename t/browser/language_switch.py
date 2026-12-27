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
    assert page.locator('#pa-orbit').is_visible() and page.locator('#academy-chess-gate').is_hidden()
    assert page.get_by_text('Prvo razmisli.', exact=True).is_visible()
    selector.select_option('en')
    assert page.get_by_text('Think first.', exact=True).is_visible()
    assert page.get_by_text('Think twice.', exact=True).is_visible()
    assert page.get_by_text('Solve the problem.', exact=True).is_visible()
    selector.select_option('bs')
    page.locator('#pa-init').click()
    assert page.locator('#pa-orbit').is_hidden() and page.locator('#academy-chess-gate').is_visible()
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
    assert page.locator('.lesson-list .lesson-locked').count() == 10
    titles = page.locator('.lesson-list li strong').all_inner_texts()
    assert titles.index('tmux') == titles.index('Vim') + 1
    assert titles.index('Lynx') == titles.index('tmux') + 1
    assert page.locator('.lesson-locked').filter(has=page.get_by_text('tmux', exact=True)).count() == 1
    assert page.locator('.lesson-locked').filter(has=page.get_by_text('Lynx', exact=True)).count() == 1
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
        'Moj vodič za instalaciju Slackwarea prvi put je pripremljen 2016. godine. Slackware je i dalje moja omiljena Linux distribucija. Debian je također moćna i svestrana Linux distribucija koju preferiraju i mnogi vrlo iskusni korisnici Linuxa.',
        'Izaberite distribuciju koja vam najviše odgovara. Oba izbora vode vas do sljedeće lekcije.',
        '— Edin, PerlAcademy',
    ]
    assert page.locator('button.lesson-next').is_disabled()
    page.evaluate('window.languageTestMarker = 43')
    selector.select_option('en')
    assert page.evaluate('window.languageTestMarker') == 43
    assert en_intro.is_visible() and bs_intro.is_hidden()
    assert en_intro.locator('p').all_inner_texts() == [
        'My Slackware installation guide was originally prepared in 2016. Slackware remains my personal favourite Linux distribution. Debian is also a powerful and versatile Linux distribution preferred by many highly experienced Linux users.',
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
    bs_guide = page.locator('[data-lesson-language="bs"]')
    en_guide = page.locator('[data-lesson-language="en"]')
    assert en_guide.is_visible() and bs_guide.is_hidden()
    assert page.get_by_text('Creating new partitions', exact=True).is_visible()
    # Keep every original structural element, link, image and input in order.
    structure = '(nodes) => nodes.map(n => [n.tagName, n.getAttribute("href"), n.getAttribute("src"), n.getAttribute("type"), n.getAttribute("value")])'
    assert bs_guide.locator('*').evaluate_all(structure) == en_guide.locator('*').evaluate_all(structure)
    commands_and_prompts = [
        'fdisk -l', 'fdisk dev/hda', 'dev/hda', 'dev/hdb', 'dev/sda', 'dev/sdb',
        'dev/sdb2', 'Command (m for help):', 'Partition number(1-4)',
        'd(Enter) 1(Enter)', 'd(Enter) 2(Enter)', 'n(Enter)', '3(Enter)',
        '+10GB', '+1GB', '+2GB', '+500MB', 'Command (m for help):t',
        'Partition number:2', 'Hex code: 82', '/home', 'Install from CD - DVD',
        'Install everything', 'make USB boot', 'Install LILO', 'KDE Desktop Environment',
        'Set root password', 'setup', 'reboot',
    ]
    original_text = bs_guide.text_content()
    translated_text = en_guide.inner_text()
    for command in commands_and_prompts:
        assert original_text.count(command) > 0
        assert original_text.count(command) == translated_text.count(command), command
    original_images = bs_guide.locator('img').evaluate_all('(items) => items.map(i => i.getAttribute("src"))')
    translated_images = en_guide.locator('img').evaluate_all('(items) => items.map(i => i.getAttribute("src"))')
    assert original_images == translated_images
    assert selector.input_value() == 'en' and page.locator('button.lesson-next').is_disabled()
    page.reload(wait_until='domcontentloaded')
    assert selector.input_value() == 'en' and en_guide.is_visible() and bs_guide.is_hidden()
    page.evaluate('window.guideMarker = 44')
    selector.select_option('bs')
    assert page.evaluate('window.guideMarker') == 44
    assert bs_guide.is_visible() and en_guide.is_hidden()
    assert page.get_by_text('Kreiranje novih particija', exact=True).is_visible()
    assert page.locator('button.lesson-next').is_disabled()
    selector.select_option('en')
    assert en_guide.is_visible() and bs_guide.is_hidden()
    page.goto(base + '/Step01/debian', wait_until='domcontentloaded')
    assert page.get_by_role('heading', name='Installing Debian 13 without a graphical desktop').is_visible()
    assert page.evaluate("Number(getComputedStyle(document.querySelector('#main-content')).zIndex) > Number(getComputedStyle(document.querySelector('.slackware-penguin')).zIndex)")
    assert page.evaluate('document.documentElement.scrollWidth <= document.documentElement.clientWidth')
    assert page.locator('[data-lesson-language="bs"]').is_hidden()
    assert page.get_by_text('Verification note', exact=True).is_visible()
    selector.select_option('bs')
    assert page.get_by_role('heading', name='Instalacija Debiana 13 bez grafičkog okruženja').is_visible()
    assert page.locator('[data-lesson-language="en"]').is_hidden()
    assert page.get_by_text('Napomena o provjeri', exact=True).is_visible()
    for command in ('cat /etc/debian_version', 'setterm --foreground green', 'setterm --foreground red', 'setterm --foreground default'):
        assert page.locator('[data-lesson-language="bs"] code').get_by_text(command, exact=True).count() == 1
        assert page.locator('[data-lesson-language="en"] code').get_by_text(command, exact=True).count() == 1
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
        'English persistence', 'Bosnian and English lesson navigation', 'ten locked lessons',
        'disabled Next', 'both lesson paths', 'license and error pages', 'cross-tab preference',
        'invalid preference fallback'], 'viewport': '390x900', 'external_network': 'blocked'}))
