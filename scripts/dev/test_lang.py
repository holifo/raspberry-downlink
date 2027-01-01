#!/usr/bin/env python3
# Every text a page asks for by name, lang['key'], is in each of the eight translations. Scripts ask with tr('key', 'English'). English may
# leave it out: the page has it after |default. Found in v1.23.0: v1.3.0's clean-up had dropped about a hundred
# texts that were still used, so every language showed parts of the Passes page in English.
import glob
import os
import re
import sys

WEB = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'webpanel')
used = set()
for top in ('App', 'Lib', 'public/assets/js'):
    for root, _dirs, files in os.walk(os.path.join(WEB, top)):
        if os.path.basename(root) == 'Lang':
            continue
        for f in files:
            if f.endswith(('.html', '.php', '.js')):
                text = open(os.path.join(root, f), encoding='utf-8').read()
                used.update(re.findall(r"""\blang\[['"]([a-z0-9_]+)['"]\]""", text))
                # scripts: tr('key', 'the English text')
                used.update(re.findall(r"""\b(?:tr|T)\('([a-z0-9_]+)',\s*['"]""", text))
used.discard('key')   # the example in base.html's comment
bad = 0
for code in ('de', 'fr', 'it', 'es', 'gr', 'cn', 'hi', 'ar'):
    path = glob.glob(os.path.join(WEB, 'App', 'Lang', code + '.php'))[0]
    have = set(re.findall(r'^\s*[\'"]([a-z0-9_]+)[\'"]\s*=>', open(path, encoding='utf-8').read(), re.M))
    missing = sorted(used - have)
    if missing:
        bad += 1
        print('FAIL %s: %d texts missing: %s' % (code, len(missing), ' '.join(missing[:20])))
print('%d texts used by name, %s' % (len(used), 'in every language' if not bad else 'missing in %d languages' % bad))
sys.exit(1 if bad else 0)
