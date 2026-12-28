/* Interface copy is kept here; lesson text remains in its existing templates. */
(() => {
  'use strict';
  const messages = {
    bs: {
      language: 'Jezik', description: 'Perl Academy: praktično obrazovanje o otvorenim tehnologijama.',
      navigation: 'Navigacija kroz lekcije', main_navigation: 'Glavna navigacija', mascot: 'Pingvin Tux', database_name: 'MariaDB i MySQL', git_name: 'Git i GitHub', previous: '← Prethodno', next: 'Sljedeće →', finish: 'Završi · Početna →',
      next_locked: 'Zaključano dok upitnik ne bude dostupan i položen.', licenses: 'Autorska prava i licence',
      home_label: 'Povratak na početnu stranicu Perl Academy', home: '← Početna stranica Perl Academy',
      chess_section: 'Šahovski izazov za ulazak u Perl Academy', chess_entrance: 'Izazov za ulazak', chess_board: 'Šahovska ploča',
      chess_close: 'Zatvori poruku dobrodošlice i prikaži šahovsku ploču', welcome_title: 'Dobro došli u Perl Academy!',
      welcome_lead: 'Riješite šahovski izazov da dobijete pristup.', welcome_mate: 'Mat u 3 poteza.',
      welcome_help: 'Kliknite na X da otkrijete ploču i počnete.', chess_initial: 'Pronađite mat u tri poteza. Tri pokušaja po zadatku.',
      credit_intro: '♟️ Pokreće Chessground. Posebna zahvalnost programerima i saradnicima', credit_original: 'Originalni README',
      credit_license: 'Licenca', credit_fork: 'Naša verzija', credit_source: 'Izvorni kod Perl Academy',
      hero_eyebrow: 'Obrazovanje o otvorenim tehnologijama', hero_title: 'Učite kroz rad.',
      hero_description: 'Perl Academy nudi praktične lekcije o Linuxu, razvoju softvera, bazama podataka i alatima otvorenog koda.',
      hero_motto: 'TIMTOWTDI — Uz Perl su teški poslovi mogući.', lessons_title: 'Počnite učiti',
      linux_installation: 'Instalacija Linuxa', linux_choose: 'Izaberite Slackware ili Debian',
      linux_commands: 'Linux komande', linux_commands_desc: 'Istražite komandnu liniju', vim_desc: 'Efikasno uređujte tekst', tmux_desc: 'Radite s terminalskim sesijama', lynx_desc: 'Pregledajte web u terminalu',
      apache_desc: 'Upoznajte web servere', database_desc: 'Istražite relacijske baze podataka',
      perl_desc: 'Naučite moćan programski jezik', cpan_desc: 'Otkrijte ekosistem Perl modula',
      dancer_desc: 'Pravite web aplikacije u Perlu', git_desc: 'Pratite i dijelite kod', locked: 'Zaključano',
      choose_distribution: 'Izaberite distribuciju da pogledate vodič za instalaciju.', slackware_desc: 'Otvorite postojeći vodič za instalaciju',
      debian_desc: 'Otvorite vodič za instalaciju', lesson_one: 'Instalacija Linuxa · Lekcija 1', coming_soon: 'Uskoro.',
      debian_preparing: 'Vodič za instalaciju Debiana je u pripremi.',
      error404_title: 'Greška 404 — Perl Academy', error404_heading: 'Greška 404', error404_subtitle: 'Stranica nije pronađena',
      error404_body: 'Tražena stranica nije pronađena.', error500_title: 'Greška 500 — Perl Academy', error500_heading: 'Greška 500',
      error500_subtitle: 'Greška servera', error500_body: 'Nešto nije u redu. Pokušajte ponovo.',
      license_title: 'Autorska prava i licence — Perl Academy',
      chess_start: 'Mat u tri poteza — na potezu je {color}. Pokušaj {count} od 3.',
      chess_reset: 'Pokušaj {count} od 3. Pronađite mat.', chess_retry: 'Iskorištena su tri pokušaja. Nema drugog provjerenog zadatka; pokušajte ponovo.',
      chess_failure_new: '{reason} Iskorištena su tri pokušaja. Učitava se novi nasumični zadatak...',
      chess_failure_used: '{reason} Iskorišten je pokušaj {count} od 3.',
      chess_no_reply: 'Protivnik nema dozvoljen odgovor.', chess_opponent_mate: 'Protivnik vam je zadao mat.',
      chess_ended: 'Partija je završena bez vašeg mata.', chess_no_mate: 'Nema mata u trećem potezu.',
      chess_early_end: 'Partija je završena prije trećeg poteza.', chess_your_move: 'Vaš potez {count} od 3. Pronađite mat.',
      chess_illegal: 'Nedozvoljen potez. Izaberite označeno dozvoljeno polje.',
      chess_solved: 'MAT! Zadatak je riješen u tri poteza ({color}).', chess_thinking: 'Protivnik bira odbrambeni potez...',
      chess_verifying: 'Mat! Provjerava se pristup...', chess_congratulations: 'Čestitamo!', chess_access: 'Pristup odobren',
      chess_welcome: 'Dobro došli u Perl Academy', chess_unlock_failed: 'Mat je potvrđen, ali pristup nije odobren. Osvježite stranicu i pokušajte ponovo.',
      chess_load_failed: 'Šahovski izazov se ne može pokrenuti. Osvježite stranicu.',
      chess_files_failed: 'Lokalne šahovske datoteke se ne mogu učitati. Osvježite stranicu nakon ponovnog pokretanja Perl Academy.',
      orbit_entrance: 'ULAZ • 01', orbit_control: 'KONTROLA MISIJE / PRISTUP',
      orbit_think_first: 'Prvo misli.', orbit_think_twice: 'Pa razmisli još jednom.', orbit_solve: 'Pa radi na problemu.',
      orbit_mate: 'Mat u tri poteza.', orbit_attempts: 'Tri pokušaja.', orbit_initialize: 'RIJEŠI PROBLEM',
      orbit_awaiting: 'Čeka se korisnik.', orbit_logic_module: 'LOGIČKI MODUL / 01', orbit_alignment: 'ORBITALNO PORAVNANJE',
      orbit_cube: 'Rotirajuća trodimenzionalna šahovska kocka', orbit_camel: 'Gravirani dromedar',
      orbit_logic: '01 / LOGIKA', orbit_systems: '04 / SISTEMI', orbit_challenge: '02 / IZAZOV',
      orbit_cube_control: '03 / KONTROLA', orbit_module: 'MODUL / 01', orbit_ready: 'STATUS / SPREMNO',
      orbit_three_moves: 'TRI POTEZA', orbit_think: 'RAZMISLI', orbit_access: 'PRISTUP',
      orbit_modules: '05 / MODULI', orbit_perl_modules: 'PERL MODULI', orbit_data: '06 / PODACI', orbit_databases: 'BAZE PODATAKA',
      orbit_footer: 'ŠAHOVSKI IZAZOV / PRISTUP', orbit_pause: 'Pauziraj rotaciju', orbit_resume: 'Nastavi rotaciju',
      white: 'bijeli', black: 'crni'
    },
    en: {
      language: 'Language', description: 'Perl Academy: practical open-source technology education.',
      navigation: 'Lesson navigation', main_navigation: 'Main navigation', mascot: 'Tux penguin', database_name: 'MariaDB and MySQL', git_name: 'Git and GitHub', previous: '← Previous', next: 'Next →', finish: 'Finish · Home →',
      next_locked: 'Locked until the questionnaire is available and passed.', licenses: 'Copyright and licenses',
      home_label: 'Back to Perl Academy home', home: '← Perl Academy home',
      chess_section: 'Perl Academy chess entrance', chess_entrance: 'Entrance challenge', chess_board: 'Chessground chessboard',
      chess_close: 'Close welcome message and reveal chessboard', welcome_title: 'Welcome to Perl Academy!',
      welcome_lead: 'Solve the chess challenge to earn your access key.', welcome_mate: 'Checkmate in 3 moves.',
      welcome_help: 'Click X to reveal the chessboard and begin.', chess_initial: 'Solve checkmate in three. Three attempts per puzzle.',
      credit_intro: '♟️ Powered by Chessground. Special thanks to the developers and contributors of', credit_original: 'Original README',
      credit_license: 'License', credit_fork: 'Our fork', credit_source: 'Perl Academy source',
      hero_eyebrow: 'Open-source technology education', hero_title: 'Learn by building.',
      hero_description: 'Perl Academy offers practical lessons in Linux, development, databases, and open-source tools.',
      hero_motto: 'TIMTOWTDI — With Perl, hard jobs are possible.', lessons_title: 'Start learning',
      linux_installation: 'Linux installation', linux_choose: 'Choose Slackware or Debian',
      linux_commands: 'Linux commands', linux_commands_desc: 'Explore the command line', vim_desc: 'Edit text efficiently', tmux_desc: 'Work with terminal sessions', lynx_desc: 'Browse the web in a terminal',
      apache_desc: 'Understand web servers', database_desc: 'Explore relational databases',
      perl_desc: 'Learn a powerful programming language', cpan_desc: "Discover Perl's module ecosystem",
      dancer_desc: 'Build web applications in Perl', git_desc: 'Track and share code', locked: 'Locked',
      choose_distribution: 'Choose a distribution to view its installation guide.', slackware_desc: 'Open the existing installation guide',
      debian_desc: 'Open the installation guide', lesson_one: 'Linux installation · Lesson 1', coming_soon: 'Coming soon.',
      debian_preparing: 'The Debian installation guide is being prepared.',
      error404_title: 'Error 404 — Perl Academy', error404_heading: 'Error 404', error404_subtitle: 'Page not found',
      error404_body: 'The page you requested could not be found.', error500_title: 'Error 500 — Perl Academy', error500_heading: 'Error 500',
      error500_subtitle: 'Internal server error', error500_body: 'Something went wrong. Please try again.',
      license_title: 'Copyright and licenses — Perl Academy',
      chess_start: 'Checkmate in three — {color} to move. Attempt {count} of 3.',
      chess_reset: 'Attempt {count} of 3. Find checkmate.', chess_retry: 'Three attempts used. No other verified puzzle available; try again.',
      chess_failure_new: '{reason} Three attempts used. Loading a new random puzzle...',
      chess_failure_used: '{reason} Attempt {count} of 3 used.',
      chess_no_reply: 'No legal opponent reply.', chess_opponent_mate: 'The opponent checkmated you.',
      chess_ended: 'The game ended without your checkmate.', chess_no_mate: 'No checkmate on move three.',
      chess_early_end: 'Game ended before move three.', chess_your_move: 'Your move {count} of 3. Find checkmate.',
      chess_illegal: 'Illegal move. Choose a highlighted legal destination.',
      chess_solved: 'CHECKMATE! Puzzle solved in three {color} moves.', chess_thinking: 'Opponent is choosing a defensive reply...',
      chess_verifying: 'Checkmate! Verifying access...', chess_congratulations: 'Congratulations!', chess_access: 'Access Granted',
      chess_welcome: 'Welcome to Perl Academy', chess_unlock_failed: 'Checkmate confirmed, but access could not be granted. Please refresh and try again.',
      chess_load_failed: 'Unable to start the chess challenge. Please refresh the page.',
      chess_files_failed: 'Unable to load the local chess files. Please refresh after restarting Perl Academy.',
      orbit_entrance: 'ENTRANCE • 01', orbit_control: 'MISSION CONTROL / ACCESS',
      orbit_think_first: 'Think first.', orbit_think_twice: 'Think twice.', orbit_solve: 'Solve the problem.',
      orbit_mate: 'Checkmate in three moves.', orbit_attempts: 'Three attempts.', orbit_initialize: 'INITIALIZE CHALLENGE',
      orbit_awaiting: 'Awaiting operator.', orbit_logic_module: 'LOGIC MODULE / 01', orbit_alignment: 'ORBITAL ALIGNMENT',
      orbit_cube: 'Rotating three-dimensional chess cube', orbit_camel: 'Natural engraved dromedary camel',
      orbit_logic: '01 / LOGIC', orbit_systems: '04 / SYSTEMS', orbit_challenge: '02 / CHALLENGE',
      orbit_cube_control: '03 / CONTROL', orbit_module: 'MODULE / 01', orbit_ready: 'STATUS / READY',
      orbit_three_moves: 'THREE MOVES', orbit_think: 'THINK', orbit_access: 'ACCESS',
      orbit_modules: '05 / MODULES', orbit_perl_modules: 'PERL MODULES', orbit_data: '06 / DATA', orbit_databases: 'DATABASES',
      orbit_footer: 'CHESS CHALLENGE / ACCESS', orbit_pause: 'Pause rotation', orbit_resume: 'Resume rotation',
      white: 'White', black: 'Black'
    }
  };
  const storageKey = 'perl-academy-language';
  let language = 'bs';
  try { const saved = localStorage.getItem(storageKey); if (saved === 'bs' || saved === 'en') language = saved; } catch (_) { /* Storage may be disabled. */ }
  const dynamicText = new Map();
  function t(key, values = {}) {
    const message = messages[language][key] || messages.bs[key] || key;
    return message.replace(/\{(\w+)\}/g, (_, name) => String(values[name] ?? ''));
  }
  function setStatus(node, render) {
    dynamicText.set(node, render);
    node.textContent = render();
  }
  function render() {
    document.documentElement.lang = language;
    document.querySelectorAll('[data-lesson-language]').forEach(node => { node.hidden = node.dataset.lessonLanguage !== language; });
    document.querySelectorAll('[data-i18n]').forEach(node => { node.textContent = t(node.dataset.i18n); });
    document.querySelectorAll('[data-i18n-aria]').forEach(node => { node.setAttribute('aria-label', t(node.dataset.i18nAria)); });
    document.querySelectorAll('[data-i18n-alt]').forEach(node => { node.setAttribute('alt', t(node.dataset.i18nAlt)); });
    document.querySelectorAll('[data-i18n-title]').forEach(node => { node.setAttribute('title', t(node.dataset.i18nTitle)); });
    document.querySelectorAll('[data-i18n-content]').forEach(node => { node.setAttribute('content', t(node.dataset.i18nContent)); });
    document.querySelectorAll('.academy-language-select').forEach(node => { node.value = language; node.disabled = false; });
    for (const [node, draw] of dynamicText) if (node.isConnected) node.textContent = draw();
  }
  function setLanguage(value, persist = true) {
    if (value !== 'bs' && value !== 'en') return;
    language = value;
    if (persist) try { localStorage.setItem(storageKey, value); } catch (_) { /* Continue for this page. */ }
    render();
  }
  window.AcademyI18n = { t, setStatus };
  document.addEventListener('DOMContentLoaded', () => {
    render();
    document.querySelectorAll('.academy-language-select').forEach(node => node.addEventListener('change', () => setLanguage(node.value)));
  });
  window.addEventListener('storage', event => { if (event.key === storageKey) setLanguage(event.newValue === 'en' ? 'en' : 'bs', false); });
})();
