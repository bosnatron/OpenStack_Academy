"""Exercise browser lifecycle handling without claiming OS lock detection."""
import argparse, json, time
from pathlib import Path
from urllib.parse import parse_qs
from playwright.sync_api import sync_playwright

parser = argparse.ArgumentParser()
parser.add_argument('--script', default=str(Path(__file__).resolve().parents[2] / 'public/js/academy-study-time.js'))
args = parser.parse_args()
script = Path(args.script).read_text()

with sync_playwright() as playwright:
    browser = playwright.chromium.launch(headless=True, executable_path='/usr/bin/chromium')
    for width in (1440, 390):
        page = browser.new_page(viewport={'width': width, 'height': 900})
        actions = []
        def route(request):
            req = request.request
            if '/activity' in req.url:
                data = parse_qs(req.post_data or '')
                actions.append({key: value[0] for key, value in data.items()})
                request.fulfill(json={'observed_at': 1800000000})
            elif req.url.endswith('.js'):
                request.fulfill(content_type='application/javascript', body=script)
            else:
                request.fulfill(content_type='text/html', body='<meta name="csrf-token" content="fixture"><script src="/study.js" data-lesson-id="1" defer></script>')
        page.route('**/*', route)
        page.clock.install()
        page.goto('http://academy.test/')
        def wait_count(action, count):
            deadline = time.monotonic() + 5
            while sum(x['action'] == action for x in actions) < count and time.monotonic() < deadline:
                page.wait_for_timeout(20)
            assert sum(x['action'] == action for x in actions) == count, actions
        def total(action):
            return sum(x['action'] == action for x in actions)
        wait_count('open', 1)
        # Focus loss models a browser notification, not a claim that every OS lock sends one.
        page.evaluate("window.dispatchEvent(new Event('blur'))")
        wait_count('close', 1)
        page.evaluate("window.dispatchEvent(new Event('focus'))")
        page.clock.run_for(11000)
        assert total('open') == 1 and total('heartbeat') == 0, actions
        page.evaluate("document.dispatchEvent(new Event('pointerdown'))")
        wait_count('open', 2)
        page.evaluate("document.dispatchEvent(new Event('freeze'))")
        wait_count('close', 2)
        page.evaluate("document.dispatchEvent(new Event('pointerdown'))")
        wait_count('open', 3)
        # A long callback gap simulates device sleep / a suspended process.
        page.clock.fast_forward(31000)
        wait_count('close', 3)
        sleep_close = [x for x in actions if x['action'] == 'close'][-1]
        assert int(sleep_close['event_at']) == 1800000000, sleep_close
        page.clock.run_for(11000)
        assert total('open') == 3, actions
        page.evaluate("document.dispatchEvent(new Event('pointerdown'))")
        wait_count('open', 4)
        # Continuous time tests the ordinary five-minute timeout without an interruption.
        page.clock.run_for(301000)
        wait_count('close', 4)
        page.evaluate("document.dispatchEvent(new Event('pointerdown'))")
        wait_count('open', 5)
        page.evaluate("Object.defineProperty(document,'hidden',{configurable:true,value:true});document.dispatchEvent(new Event('visibilitychange'))")
        wait_count('close', 5)
        page.evaluate("Object.defineProperty(document,'hidden',{configurable:true,value:false});document.dispatchEvent(new Event('visibilitychange'))")
        assert total('open') == 5
        page.evaluate("document.dispatchEvent(new Event('pointerdown'))")
        wait_count('open', 6)
        page.evaluate("window.dispatchEvent(new PageTransitionEvent('pageshow',{persisted:true}))")
        wait_count('close', 6)
        page.evaluate("document.dispatchEvent(new Event('pointerdown'))")
        wait_count('open', 7)
        page.evaluate("window.dispatchEvent(new Event('pagehide'))")
        wait_count('close', 7)
        page.close()
        # A close must be sent immediately even when the initial open response
        # has not yet arrived, because the page can disappear before it does.
        early = browser.new_page(viewport={'width': width, 'height': 900})
        early.route('**/*', route)
        early.add_init_script('''window.earlyActions=[];window.fetch=(url,options)=>{
          const action=options.body.get('action');earlyActions.push({action,event_at:options.body.get('event_at')});
          const result={ok:true,json:()=>Promise.resolve({observed_at:1800000000})};
          if(action==='open') return new Promise(resolve=>{window.releaseOpen=()=>resolve(result)});
          return Promise.resolve(result);
        }''')
        early.goto('http://academy.test/')
        early.wait_for_function('window.earlyActions.length === 1')
        early.evaluate("window.dispatchEvent(new Event('blur'))")
        early.wait_for_function('window.earlyActions.length === 2')
        assert early.evaluate('earlyActions') == [{'action':'open','event_at':'0'},{'action':'close','event_at':'0'}]
        early.evaluate('releaseOpen()')
        early.wait_for_timeout(50)
        assert len(early.evaluate('earlyActions')) == 2
        early.close()
        print(json.dumps({'width':width,'focus_freeze_simulated_sleep_idle_visibility_pagehide':'PASS','pending_open_close':'PASS'}), flush=True)
    browser.close()
