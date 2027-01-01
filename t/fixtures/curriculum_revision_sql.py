"""Replay bilingual UPDATE exercises in a disposable socket-only MariaDB."""
import html, os, pathlib, re, subprocess, tempfile, time
repo=pathlib.Path(os.environ['ACADEMY_REPO']);tools=pathlib.Path('/workspace/work/academy-lessons/tools')
with tempfile.TemporaryDirectory(prefix='sql-revision-',dir='/workspace/work') as temp:
    run=pathlib.Path(temp);data=run/'data';(data/'mysql').mkdir(parents=True);(run/'tmp').mkdir();sock=run/'maria.sock'
    env={**os.environ,'LD_LIBRARY_PATH':str(tools/'usr/lib/x86_64-linux-gnu')}
    args=[str(tools/'usr/sbin/mariadbd'),'--no-defaults','--datadir='+str(data),'--lc-messages-dir='+str(tools/'usr/share/mariadb'),'--skip-grant-tables','--skip-networking','--socket='+str(sock),'--pid-file='+str(run/'maria.pid'),'--tmpdir='+str(run/'tmp'),'--skip-innodb','--default-storage-engine=MyISAM','--skip-log-bin','--console']
    log=(run/'server.log').open('wb');proc=subprocess.Popen(args,stdout=log,stderr=subprocess.STDOUT,env=env)
    def call(sql):return subprocess.run([str(tools/'usr/bin/mariadb'),'--no-defaults','--protocol=socket','--socket='+str(sock),'--batch'],input=sql,text=True,capture_output=True)
    try:
        for _ in range(150):
            if proc.poll() is not None:raise RuntimeError('isolated MariaDB stopped')
            if sock.exists() and call('SELECT 1;\nquit\n').returncode==0:break
            time.sleep(.1)
        else:raise RuntimeError('isolated socket not ready')
        text=(repo/'views/MariaDBGuide.tt').read_text()
        for lang in ('bs','en'):
            a=text.index('data-lesson-language="'+lang+'"');b=text.index('</section>',a)
            blocks=[html.unescape(x) for x in re.findall(r'<pre><code>(.*?)</code></pre>',text[a:b],re.S)]
            commands=[x for x in blocks if x.startswith(('SHOW DATABASES;','CREATE DATABASE','USE academy_practice;','CREATE TABLE','INSERT INTO','SELECT id','UPDATE '))]
            result=call('\n'.join(commands)+'\nquit\n');assert result.returncode==0,result.stderr
            assert ('Izmijenjena biljeska' if lang=='bs' else 'Updated note') in result.stdout,result.stdout
            print(lang,'MariaDB create, insert, retrieve, update and verify PASS',flush=True)
            result=call('DROP DATABASE academy_practice;\nquit\n');assert result.returncode==0,result.stderr
    finally:proc.terminate();proc.wait(timeout=10);log.close()
