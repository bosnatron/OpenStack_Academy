"""Regression: trusted language changes retain achievement selection and stored work.

Uses the isolated fictional fixture described in the replay record; no external
network, real accounts, or live instrument/hardware access are involved.
"""
import argparse
import json
import sqlite3
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

p=argparse.ArgumentParser()
p.add_argument('--base-url',required=True)
p.add_argument('--database',required=True)
p.add_argument('--chromium',default='/usr/bin/chromium')
a=p.parse_args();base=a.base_url.rstrip('/');origin=urlsplit(base).netloc
ids=['linux.safe_start','linux.pathfinder','vim.text_editor','tmux.session_manager','lynx.terminal_explorer','perl.first_programs','cpan.module_explorer','git.version_keeper','web.local_server','database.builder','dancer2.web_app_builder']
bs=['Siguran početak','Osnove rada u terminalu','Uređivanje teksta','Upravljanje sesijama','Pregled weba u terminalu','Prvi Perl programi','Istraživač modula','Čuvar verzija','Lokalni web server','Graditelj baze','Graditelj web aplikacije']
en=['Safe Start','Terminal Basics','Text Editor','Session Manager','Terminal Web Browsing','First Perl Programs','Module Explorer','Version Keeper','Local Web Server','Database Builder','Web App Builder']
password='fictional-passphrase-123';cases=[]
def snapshot():
    with sqlite3.connect('file:'+a.database+'?mode=ro',uri=True) as db:
        queries={
          'rubrics':'SELECT * FROM academy_practical_rubrics ORDER BY id',
          'rubric_audit':'SELECT * FROM academy_rubric_audit ORDER BY id',
          'submissions':'SELECT * FROM academy_practical_submissions ORDER BY id',
          'achievements':'SELECT * FROM academy_achievements ORDER BY learner_id,competency_id',
          'medals':'SELECT * FROM academy_achievement_medals ORDER BY learner_id,medal_id',
          'progress':'SELECT * FROM academy_progress ORDER BY learner_id,lesson_id',
          'attempts':'SELECT * FROM assessment_attempts ORDER BY id',
        }
        return {k:db.execute(sql).fetchall() for k,sql in queries.items()}
def new_context(browser,width):
    c=browser.new_context(viewport={'width':width,'height':900},service_workers='block')
    c.route('**/*',lambda r:r.continue_() if urlsplit(r.request.url).netloc==origin else r.abort())
    return c
def admin_signin(c):
    page=c.new_page();page.goto(base+'/academy/admin/sign-in',wait_until='domcontentloaded')
    page.locator('#academy-username').fill('fixture-ceo');page.locator('#academy-password').fill(password)
    page.locator('#academy-login-form button').click();page.wait_for_url(base+'/academy/admin')
    page.wait_for_function("document.querySelector('#rubric-competency').options.length === 11")
    return page
def student_signin(c,username,waiting=False):
    c.add_init_script("sessionStorage.setItem('academy-next-on-failure','mate-three-09tn6')")
    page=c.new_page();page.goto(base,wait_until='domcontentloaded');page.locator('#pa-init').click()
    page.wait_for_function("document.querySelector('#academy-board-status').textContent.includes('Pokušaj 1')")
    for source,target in [('d5','f7'),('e3','e8'),('f1','f8')]:
        box=page.locator('cg-board').bounding_box()
        for sq in (source,target):
            page.mouse.click(box['x']+(ord(sq[0])-ord('a')+.5)*box['width']/8,box['y']+(8-int(sq[1])+.5)*box['height']/8)
        if target!='f8':page.wait_for_timeout(750)
    page.wait_for_selector('#lessons-title',timeout=15000);page.locator('.lesson-next').click();page.wait_for_url(base+'/academy/sign-in')
    page.locator('#academy-username').fill(username);page.locator('#academy-password').fill(password);page.locator('#academy-login-form button').click()
    page.wait_for_url(base+('/academy/waiting' if waiting else '/Step01'));return page
def change(page,language):
    control=page.locator('.academy-language-select');control.focus()
    if control.input_value()!=language:
        page.keyboard.press('End' if language=='en' else 'Home');page.keyboard.press('Enter')
    page.wait_for_function('(expected)=>document.documentElement.lang===expected',arg=language)
def options(page,language,selected):
    labels=en if language=='en' else bs
    page.wait_for_function('([labels,ids,selected])=>{let s=document.querySelector("#rubric-competency");return s && s.value===selected && JSON.stringify([...s.options].map(o=>o.textContent))===JSON.stringify(labels) && JSON.stringify([...s.options].map(o=>o.value))===JSON.stringify(ids)}',arg=[labels,ids,selected],timeout=5000)
def headings(page,language):
    labels=en if language=='en' else bs
    page.wait_for_function('(expected)=>JSON.stringify([...document.querySelectorAll("#achievement-list section h3")].map(e=>e.textContent))===JSON.stringify(expected)',arg=labels,timeout=5000)

before=snapshot()
assert len(before['achievements'])>=1 and len(before['rubrics'])>=2,'fictional saved award and draft must exist'
with sync_playwright() as pw:
    browser=pw.chromium.launch(headless=True,executable_path=a.chromium)
    for width in (1440,390):
        ctx=new_context(browser,width);page=admin_signin(ctx);change(page,'bs');options(page,'bs',ids[0])
        for competency in ids:
            page.locator('#rubric-competency').select_option(competency)
            change(page,'en');options(page,'en',competency)
            change(page,'bs');options(page,'bs',competency)
        draft=page.locator('#rubric-list section').filter(has_text='Fiktivni Git nacrt')
        draft.get_by_role('button',name='Uredi pitanje').click();assert page.locator('#rubric-competency').is_disabled()
        page.locator('#rubric-bs').fill('Nesačuvana lokalna izmjena')
        page.locator('#rubric-en').fill('Unsaved local change')
        change(page,'en');options(page,'en','git.version_keeper')
        assert page.locator('#rubric-bs').input_value()=='Nesačuvana lokalna izmjena'
        assert page.locator('#rubric-en').input_value()=='Unsaved local change'
        assert page.locator('#rubric-competency').is_disabled()
        change(page,'bs');options(page,'bs','git.version_keeper')
        other=ctx.new_page();other.goto(base+'/academy/admin');other.wait_for_function("document.querySelector('#rubric-competency').options.length===11")
        change(other,'en');page.wait_for_function("document.documentElement.lang==='en'");options(page,'en','git.version_keeper')
        assert page.locator('#rubric-bs').input_value()=='Nesačuvana lokalna izmjena'
        change(other,'bs');page.wait_for_function("document.documentElement.lang==='bs'");options(page,'bs','git.version_keeper')
        ctx.close();cases.append({'width':width,'role':'CEO','labels':11,'directions':'both','draft_and_cross_tab':'PASS'})
        c=new_context(browser,width);student=student_signin(c,'fixture-student-one');student.goto(base+'/academy/achievements');student.wait_for_selector('#achievement-list section h3');headings(student,'bs')
        change(student,'en');headings(student,'en');assert 'Earned' in student.locator('#achievement-list section').first.inner_text()
        change(student,'bs');headings(student,'bs');assert 'Stečeno' in student.locator('#achievement-list section').first.inner_text();c.close()
        cases.append({'width':width,'role':'learner','labels':11,'directions':'both','earned_state':'PASS'})
        c=new_context(browser,width);teacher=student_signin(c,'fixture-professor',waiting=True);teacher.goto(base+'/academy/professor');teacher.wait_for_function("document.querySelector('#professor-class').options.length>1")
        teacher.locator('#professor-class').select_option('10');teacher.locator('#practical-refresh').click();teacher.wait_for_function("document.querySelector('#practical-list').textContent.includes('Fiktivni kriteriji čuvaju tekst')")
        change(teacher,'en');teacher.wait_for_function("document.querySelector('#practical-list').textContent.includes('Fictional criteria preserve the text')");assert teacher.locator('#professor-class').input_value()=='10'
        change(teacher,'bs');teacher.wait_for_function("document.querySelector('#practical-list').textContent.includes('Fiktivni kriteriji čuvaju tekst')");assert teacher.locator('#professor-class').input_value()=='10';c.close()
        cases.append({'width':width,'role':'professor','criteria':'both languages','selection':'PASS'})
    browser.close()
assert snapshot()==before,'language changes must not modify saved criteria, awards, attempts or progress'
print(json.dumps({'result':'PASS','cases':cases,'database_unchanged':True,'accounts':'fictional','external_network':'blocked'},ensure_ascii=False))
