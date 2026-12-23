"""يقرأ كل نص عربي مكتوب في كود Swift، مع التعليقات والتداخل."""
import re
AR = re.compile('[\u0600-\u06ff]')

def scan(s):
    out, i, n = [], 0, len(s)
    def string(i):
        multi = s.startswith('"""', i); q = '"""' if multi else '"'; j = i + len(q); inner = []; holes = []
        while j < n:
            if s[j] == '\\':
                if s[j + 1] == '(':
                    depth, k = 1, j + 2
                    while depth:
                        c = s[k]
                        if c == '"': k, sub = string(k); inner += sub; continue
                        depth += (c == '(') - (c == ')'); k += 1
                    holes.append((j, k)); j = k; continue
                j += 2; continue
            if s.startswith(q, j):
                e = j + len(q); return e, inner + [(i, e, multi, holes)]
            j += 1
        raise SystemExit('unterminated string')
    while i < n:
        if s.startswith('//', i): i = s.find('\n', i); i = n if i < 0 else i; continue
        if s.startswith('/*', i): i = s.index('*/', i) + 2; continue
        if s.startswith('#"', i):
            q = '"""#' if s.startswith('#"""', i) else '"#'; i = s.index(q, i + (4 if q != '"#' else 2)) + len(q); continue
        if s[i] == '/' and re.match(r'/(?![\s/*])[^\n/]+/', s[i:]) and re.search(r'[(=,:]\s*$', s[max(0, i - 12):i]):
            i += re.match(r'/(?:\\.|[^/\n\\])+/', s[i:]).end(); continue
        if s[i] == '"': e, sub = string(i); out += sub; i = e; continue
        i += 1
    return out

def own(s, item):
    """نص القطعة بدون القيم اللي داخلها"""
    a, b, multi, holes = item; q = 3 if multi else 1; at, text = a + q, ''
    for x, y in holes: text += s[at:x] + '%@'; at = y
    return text + s[at:b - q]

def arabic(s): return [x for x in scan(s) if AR.search(own(s, x))]
