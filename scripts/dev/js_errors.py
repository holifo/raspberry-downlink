#!/usr/bin/env python3
"""Open each page of the test copy in a real browser and report script errors (uncaught exceptions
and console errors), so a page that renders but whose script throws (public issue #12: the live panel
stopped at "Waiting for the receiver") fails the test. Used by test_webpanel.sh.

    js_errors.py BASE_URL CHROME PAGE...      exit 1 when a page had an error, 2 when it can't run

Needs the playwright Python package; without it the check is skipped (exit 2)."""
import shutil
import sys

try:
  from playwright.sync_api import sync_playwright
except ImportError:
  sys.exit(2)

# a normal desktop browser's name: the web panel takes "Headless" for a bot (Analytics, likes)
UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36'
# console noise that is not the page's own script failing
IGNORE = ('favicon', 'net::ERR_', 'Failed to load resource', 'WebGL', 'GPU stall', 'three.module')


def main():
  if len(sys.argv) < 4:
    sys.exit(__doc__)
  base, chrome, pages = sys.argv[1], sys.argv[2], sys.argv[3:]
  bad = 0
  with sync_playwright() as p:
    args = ['--no-sandbox', '--use-angle=swiftshader', '--enable-unsafe-swiftshader']
    b = None
    # the test's Chrome (a name on PATH), else playwright's own Chromium
    for exe in [shutil.which(chrome) if chrome else None, None]:
      try:
        b = p.chromium.launch(executable_path=exe, args=args)
        break
      except Exception as e:
        err = str(e).splitlines()[0]
    if b is None:
      print('  (no browser for the script check: %s)' % err)
      sys.exit(2)
    for page in pages:
      ctx = b.new_context(viewport={'width': 1000, 'height': 1100}, user_agent=UA)
      pg = ctx.new_page()
      errs = []
      pg.on('pageerror', lambda e: errs.append('uncaught: %s' % e))
      pg.on('console', lambda m: m.type == 'error' and not any(i in m.text for i in IGNORE)
            and errs.append('console: %s' % m.text[:200]))
      try:
        pg.goto(base + page, wait_until='load', timeout=20000)
        pg.wait_for_timeout(3000)   # the pages' first polls (live panel, map frame) run in this time
      except Exception as e:
        errs.append('load: %s' % str(e).splitlines()[0])
      ctx.close()
      if errs:
        bad = 1
        print('  \033[31mJS  \033[0m  %-36s %s' % (page, errs[0]))
        for e in errs[1:3]:
          print('        %s' % e)
    b.close()
  sys.exit(bad)


if __name__ == '__main__':
  main()
