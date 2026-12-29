"""Run the unchanged chess browser checks against the CSRF-enabled fixture.

Every direct test POST is first checked without a token, then repeated with the
token delivered by the application. The original test still checks redirects.
"""
import re
import runpy
import sys
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import APIRequestContext

original_post = APIRequestContext.post
original_get = APIRequestContext.get


def post_with_csrf(self, url, **kwargs):
    blocked = original_post(self, url, **kwargs)
    assert blocked.status == 403, ('missing CSRF token', url, blocked.status)
    parts = urlsplit(url)
    page = original_get(self, f'{parts.scheme}://{parts.netloc}/')
    assert page.status == 200, ('CSRF token page', page.status)
    match = re.search(r'<meta name="csrf-token" content="([^"]+)"', page.text())
    assert match, 'CSRF token missing from application page'
    headers = dict(kwargs.pop('headers', {}))
    headers['X-CSRF-Token'] = match.group(1)
    return original_post(self, url, headers=headers, **kwargs)


APIRequestContext.post = post_with_csrf
source = Path(__file__).with_name('chess_offline.py')
sys.argv[0] = str(source)
runpy.run_path(str(source), run_name='__main__')
