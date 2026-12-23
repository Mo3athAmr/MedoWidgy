#!/usr/bin/env python3
"""يتأكد أن كل نص L("…") في الكود له ترجمة في Resources/en.json.  ‎--list يطبع الناقص."""
import glob, json, sys, os, re
sys.path.insert(0, os.path.dirname(__file__))
from swift_strings import scan, own, AR
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
table = json.load(open('Resources/en.json')) if os.path.exists('Resources/en.json') else {}
ESC = {'n': '\n', 't': '\t', '"': '"', '\\': '\\'}
keys, loose = {}, []
for f in sorted(glob.glob('App/**/*.swift', recursive=True) + glob.glob('Shared/*.swift') + glob.glob('Widget/*.swift')):
    s = open(f).read()
    for it in scan(s):
        t = re.sub(r'\\(["nt\\])', lambda m: ESC[m.group(1)], own(s, it))
        if s[max(0, it[0] - 2):it[0]] == 'L(': keys.setdefault(t, f)
        elif AR.search(t) and not it[2]: loose.append((f, s.count('\n', 0, it[0]) + 1, t))
for raw in ['الطبقات', 'الألوان', 'الخط', 'عربي', 'إنجليزي', 'النظام', 'أفضّل', 'لا تستخدم أبداً', 'الخطوط والأسلوب', 'عني',
            'صحة', 'رياضة', 'يومي', 'إنتاجية', 'خدمات', 'مال', 'طبيعة', 'ثقافة', 'سفر']: keys.setdefault(raw, 'raw')
missing = [k for k in keys if k not in table]
bad = [k for k, v in table.items() if k in keys and '{1}' not in v and k.count('%@') != v.count('%@')]
if '--list' in sys.argv: print(json.dumps(missing, ensure_ascii=False, indent=0))
elif '--loose' in sys.argv: [print(*x) for x in loose]
else:
    for k in missing: print('missing:', keys[k], repr(k))
    for k in bad: print('values differ:', repr(k))
    print(len(keys), 'strings,', len(missing), 'missing')
    sys.exit(1 if missing or bad else 0)
