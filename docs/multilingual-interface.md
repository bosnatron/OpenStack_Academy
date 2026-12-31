# Multilingual interface

Bosnian (`bs`) is the default interface; English (`en`) is the other choice. The selector stores the preference as `perl-academy-language` in browser local storage. It updates the current page without reloading, and does not modify the chess session or lesson access. A browser that disables local storage can change language on the current page but cannot retain that choice for future pages. The selector requires JavaScript; otherwise the Bosnian interface remains available.

Interface messages live in `public/js/academy-i18n.js`. Templates use `data-i18n` keys (and the corresponding `data-i18n-aria`, `data-i18n-title`, `data-i18n-alt` and `data-i18n-content` attributes for accessible labels and metadata). Dynamic chess messages use the same catalog. Add corresponding keys for both languages when changing interface copy.

Lesson content remains in its existing templates, separate from the interface catalog. The Linux choice page contains Edin’s approved Bosnian and English introductions in elements marked with `data-lesson-language`; the selector displays the matching version. The Slackware page displays the original Bosnian guide or its English translation using the same selector. Its commands and links are preserved. The original guide currently contains no embedded screenshots. The Debian page displays the approved Bosnian installation guide and its English translation in the same language wrappers; the on-page verification note records the limits of installation and Windows testing. The CEO preview contains tmux and Lynx guides and a Server lesson with Apache and NGINX choices. Later lessons remain locked for students; preparing preview content does not unlock them.

The existing Perl tests and browser scripts can be run against a disposable local installation:

```sh
prove -Ilib -r t
python t/browser/chess_offline.py --base-url http://127.0.0.1:5002 --chromium /usr/bin/chromium
python t/browser/language_switch.py --base-url http://127.0.0.1:5002 --chromium /usr/bin/chromium
```

Start the application on the chosen local port before the browser scripts. They require Playwright and Chromium; adjust the executable path for the local system.
