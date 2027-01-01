"""Replay both MySQL SQL lessons against an isolated socket-only server.

ACADEMY_MYSQL_TOOLS points to extracted, verified Oracle MySQL 8.4.13.1
packages. Nothing is installed into the host and no system service is used.
"""
import html, os, pathlib, re, subprocess, tempfile, time
repo=pathlib.Path(os.environ['ACADEMY_REPO']);tools=pathlib.Path(os.environ['ACADEMY_MYSQL_TOOLS']);usr=tools/'usr'
server=usr/'sbin/mysqld';client=usr/'bin/mysql';plugins=usr/'lib/mysql/plugin';messages=usr/'share/mysql-8.4'
env={**os.environ,'LD_LIBRARY_PATH':'/workspace/work/academy-lessons/tools/usr/lib/x86_64-linux-gnu'}
with tempfile.TemporaryDirectory(prefix='mysql-revision-',dir='/workspace/work') as temp:
    root=pathlib.Path(temp);data=root/'data';data.mkdir();sock=root/'mysql.sock';log=(root/'server.log').open('wb')
    common=['--no-defaults','--basedir='+str(usr),'--datadir='+str(data),'--lc-messages-dir='+str(messages),'--plugin-dir='+str(plugins)]
    subprocess.run([str(server),*common,'--initialize-insecure'],env=env,stdout=log,stderr=subprocess.STDOUT,check=True)
    proc=subprocess.Popen([str(server),*common,'--socket='+str(sock),'--pid-file='+str(root/'server.pid'),'--secure-file-priv=NULL','--skip-networking','--mysqlx=OFF'],env=env,stdout=log,stderr=subprocess.STDOUT)
    def call(sql):return subprocess.run([str(client),'--no-defaults','--protocol=socket','--socket='+str(sock),'-u','root','--batch'],input=sql,text=True,capture_output=True,env=env)
    try:
        for _ in range(200):
            if proc.poll() is not None:raise RuntimeError('isolated MySQL stopped')
            if sock.exists() and call('SELECT 1;\n').returncode==0:break
            time.sleep(.1)
        else:raise RuntimeError('isolated MySQL socket did not start')
        text=(repo/'views/MySQLGuide.tt').read_text()
        for lang in ('bs','en'):
            a=text.index('data-lesson-language="'+lang+'"');b=text.index('</section>',a)
            blocks=[html.unescape(x) for x in re.findall(r'<pre><code>(.*?)</code></pre>',text[a:b],re.S)]
            commands=[x for x in blocks if x.startswith(('SHOW DATABASES;','CREATE TABLE','UPDATE '))]
            result=call('\n'.join(commands)+'\n');assert result.returncode==0,result.stderr
            assert ('Izmijenjena biljeska' if lang=='bs' else 'Updated note') in result.stdout,result.stdout
            print(lang,'MySQL create, insert, retrieve, update and verify PASS',flush=True)
            result=call('DROP DATABASE academy_practice;\n');assert result.returncode==0,result.stderr
        result=call('SHUTDOWN;\n');assert result.returncode==0,result.stderr;proc.wait(timeout=20)
    finally:
        if proc.poll() is None:proc.terminate();proc.wait(timeout=20)
        log.close()
