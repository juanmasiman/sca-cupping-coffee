#!/usr/bin/env python3
"""Keep the Content-Security-Policy hash for "/" in step with public/index.html.

The cart page (public/index.html) has one inline <script>. Its CSP in
public/_headers allows that script only by its sha256 hash, so ANY edit to
the script (prices, BANCO, copy inside the script) changes the hash and the
browser will refuse to run it until the hash is updated.

  python3 scripts/csp-hash.py          # check: exit 1 if _headers is stale
  python3 scripts/csp-hash.py --write  # update the hash in public/_headers

Run it before every deploy that touches public/index.html.
"""
import base64, hashlib, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
html = (root / 'public/index.html').read_text(encoding='utf-8')
scripts = re.findall(r'<script>(.*?)</script>', html, re.S)
if len(scripts) != 1:
    sys.exit(f'expected 1 inline <script> in index.html, found {len(scripts)}')
h = "'sha256-" + base64.b64encode(hashlib.sha256(scripts[0].encode('utf-8')).digest()).decode() + "'"
hp = root / 'public/_headers'
headers = hp.read_text(encoding='utf-8')
cur = re.search(r"'sha256-[A-Za-z0-9+/=]+'", headers)
if not cur:
    sys.exit('no sha256 hash found in public/_headers')
if cur.group(0) == h:
    print('CSP hash OK', h)
    sys.exit(0)
if '--write' in sys.argv:
    hp.write_text(headers.replace(cur.group(0), h), encoding='utf-8')
    print('CSP hash updated', h)
else:
    print('CSP hash STALE: _headers has', cur.group(0), 'index.html needs', h)
    sys.exit(1)
