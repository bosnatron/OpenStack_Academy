"""Exercise changed examples only in disposable /workspace fixtures."""
import html, os, pathlib, pexpect, re, socket, subprocess, tempfile, time, urllib.request
from pygments import lex
from pygments.lexers import PerlLexer
from pygments.token import Comment

repo=pathlib.Path(os.environ['ACADEMY_REPO'])
tools=pathlib.Path('/workspace/work/academy-lessons/tools')
env={**os.environ,'PERL5LIB':'/workspace/work/perl-academy-deps/lib/perl5','TERM':'xterm'}
def blocks(name,lang):
    text=(repo/'views'/name).read_text();a=text.index('data-lesson-language="'+lang+'"');b=text.index('</section>',a)
    return [html.unescape(re.sub(r'<[^>]+>','',x)) for x in re.findall(r'<pre(?:\s[^>]*)?><code(?:\s[^>]*)?>(.*?)</code></pre>',text[a:b],re.S)]

with tempfile.TemporaryDirectory(prefix='curriculum-examples-',dir='/workspace/work') as temp:
    home=pathlib.Path(temp);env.update(HOME=str(home),TMPDIR=str(home))
    for lang in ('bs','en'):
        code=next(x for x in blocks('Step08.tt',lang) if x.startswith('use strict;'))+'\n'
        comments=[v.strip() for t,v in lex(code,PerlLexer()) if t in Comment and v.strip().startswith('#')]
        assert len(comments)==len(code.splitlines()) and all(len(c.lstrip('# ').strip())>=8 for c in comments)
        app=home/('app-'+lang+'.pl');app.write_text(code)
        subprocess.run(['perl','-c',str(app)],env=env,check=True,capture_output=True)
        with socket.socket() as check: assert check.connect_ex(('127.0.0.1',5010))!=0,'practice port occupied'
        proc=subprocess.Popen(['perl',str(app)],cwd=home,env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        try:
            for _ in range(100):
                if proc.poll() is not None:raise RuntimeError('Dancer application stopped')
                try:body=urllib.request.urlopen('http://127.0.0.1:5010/',timeout=1).read().decode();break
                except OSError:time.sleep(.1)
            else:raise RuntimeError('Dancer did not start')
            assert body==('Dobrodosli!' if lang=='bs' else 'Welcome!')
            about=urllib.request.urlopen('http://127.0.0.1:5010/about',timeout=1).read().decode()
            assert about==('O PerlAcademy' if lang=='bs' else 'About PerlAcademy') and about!=body
            print(lang,'Dancer two commented routes and responses PASS',flush=True)
        finally:proc.terminate();proc.wait(timeout=10)
    tmux=str(tools/'usr/bin/tmux');server='curriculum-revision-fixture'
    child=pexpect.spawn(tmux,['-L',server,'-f','/dev/null','new','-s','study'],env=env,cwd=str(home),encoding='utf-8',timeout=15)
    def panes():return subprocess.check_output([tmux,'-L',server,'list-panes','-t','study','-F','#{pane_id} #{pane_current_command}'],env=env,text=True).splitlines()
    try:
        time.sleep(.4);child.sendcontrol('b');child.send('%');time.sleep(.3)
        child.sendcontrol('b');child.send('"');time.sleep(.3)
        child.sendcontrol('b');child.send('\x1b[D');time.sleep(.3)
        child.sendcontrol('b');child.send('"');time.sleep(.3)
        assert len(panes())==4,panes()
        child.send('sleep 300\r');time.sleep(.4);assert any('sleep' in x for x in panes()),panes()
        before=panes();child.sendcontrol('b');child.send('d');child.expect(pexpect.EOF)
        assert panes()==before,'detaching changed panes or stopped work'
        child=pexpect.spawn(tmux,['-L',server,'attach','-t','study'],env=env,cwd=str(home),encoding='utf-8',timeout=15)
        time.sleep(.4);assert panes()==before,'reattaching changed panes or stopped work'
        child.sendcontrol('b');child.send('d');child.expect(pexpect.EOF)
        print('tmux four panes, detach, reattach and running work PASS',flush=True)
    finally:subprocess.run([tmux,'-L',server,'kill-server'],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
