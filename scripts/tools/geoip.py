#!/usr/bin/env python3
"""Country of a web panel visitor (v2.19.0, Admin > Analytics).

Builds a small SQLite table of address ranges -> ISO country code from DB-IP's free "IP to
Country Lite" database (CC BY 4.0, https://db-ip.com, updated monthly), so the web panel can look
a visitor's country up on the Pi: no address is sent anywhere, and only the two-letter code is
kept with a page view (Lib\\Analytics).

  geoip.py update OUT.sqlite [CSV ...]   download (this month's, else last month's; jsDelivr's
                                          npm copy as a fallback) or read the given CSV(.gz) files
  geoip.py lookup OUT.sqlite ADDRESS      print the country code (test)

Tables: v4(s INTEGER PRIMARY KEY, e INTEGER, cc) and v6(s BLOB PRIMARY KEY, e BLOB, cc) with
IPv6 as its 16 bytes, so byte order is address order. Written to a temporary file and moved
into place. Exit 1 when nothing could be read (the old table stays).
"""
import csv
import datetime
import gzip
import io
import ipaddress
import os
import sqlite3
import sys
import urllib.request

UA = 'Raspberry-Downlink (https://github.com/holifo/raspberry-downlink)'
DBIP = 'https://download.db-ip.com/free/dbip-country-lite-%s.csv.gz'
NPM = ['https://cdn.jsdelivr.net/npm/@ip-location-db/dbip-country/dbip-country-ipv4.csv',
       'https://cdn.jsdelivr.net/npm/@ip-location-db/dbip-country/dbip-country-ipv6.csv']


def fetch(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
    if url.endswith('.gz') or data[:2] == b'\x1f\x8b':
        data = gzip.decompress(data)
    return data.decode('utf-8', 'replace')


def download():
    today = datetime.date.today()
    first = today.replace(day=1)
    months = [today.strftime('%Y-%m'), (first - datetime.timedelta(days=1)).strftime('%Y-%m')]
    for m in months:
        try:
            return [fetch(DBIP % m)], 'db-ip.com ' + m
        except Exception as e:
            print('geoip: %s: %s' % (DBIP % m, e), file=sys.stderr)
    try:
        return [fetch(u) for u in NPM], 'db-ip.com (jsDelivr copy)'
    except Exception as e:
        print('geoip: jsDelivr: %s' % e, file=sys.stderr)
    return [], None


def rows(texts):
    for text in texts:
        for r in csv.reader(io.StringIO(text)):
            if len(r) < 3 or len(r[2]) != 2 or not r[2].isalpha():
                continue
            try:
                a, b = ipaddress.ip_address(r[0].strip()), ipaddress.ip_address(r[1].strip())
            except ValueError:
                continue
            yield a, b, r[2].upper()


def build(out, texts, source):
    tmp = out + '.tmp'
    if os.path.exists(tmp):
        os.unlink(tmp)
    con = sqlite3.connect(tmp)
    con.executescript('CREATE TABLE v4 (s INTEGER PRIMARY KEY, e INTEGER NOT NULL, cc TEXT NOT NULL) WITHOUT ROWID;'
                      'CREATE TABLE v6 (s BLOB PRIMARY KEY, e BLOB NOT NULL, cc TEXT NOT NULL) WITHOUT ROWID;'
                      'CREATE TABLE info (k TEXT PRIMARY KEY, v TEXT);')
    n4 = n6 = 0
    for a, b, cc in rows(texts):
        if a.version == 4:
            con.execute('INSERT OR REPLACE INTO v4 VALUES (?,?,?)', (int(a), int(b), cc))
            n4 += 1
        else:
            con.execute('INSERT OR REPLACE INTO v6 VALUES (?,?,?)', (a.packed, b.packed, cc))
            n6 += 1
    if n4 + n6 == 0:
        con.close()
        os.unlink(tmp)
        return 0
    con.executemany('INSERT INTO info VALUES (?,?)', [('source', source), ('made', datetime.datetime.now().isoformat(timespec='seconds')),
                                                      ('v4', str(n4)), ('v6', str(n6))])
    con.commit()
    con.execute('VACUUM')
    con.close()
    os.chmod(tmp, 0o644)
    os.replace(tmp, out)
    return n4 + n6


def lookup(db, addr):
    try:
        ip = ipaddress.ip_address(addr)
    except ValueError:
        return None
    if ip.version == 6 and ip.ipv4_mapped:
        ip = ip.ipv4_mapped
    con = sqlite3.connect(db)
    if ip.version == 4:
        r = con.execute('SELECT e, cc FROM v4 WHERE s <= ? ORDER BY s DESC LIMIT 1', (int(ip),)).fetchone()
        ok = r and int(ip) <= r[0]
    else:
        k = ip.packed
        r = con.execute('SELECT e, cc FROM v6 WHERE s <= ? ORDER BY s DESC LIMIT 1', (k,)).fetchone()
        ok = r and k <= r[0]
    return r[1] if ok else None


def main():
    a = sys.argv[1:]
    if len(a) >= 2 and a[0] == 'update':
        if len(a) > 2:
            texts = []
            for f in a[2:]:
                with open(f, 'rb') as fh:
                    data = fh.read()
                texts.append((gzip.decompress(data) if data[:2] == b'\x1f\x8b' else data).decode('utf-8', 'replace'))
            source = 'db-ip.com (local file)'
        else:
            texts, source = download()
        n = build(a[1], texts, source) if texts else 0
        if not n:
            print('geoip: nothing read, the old table stays', file=sys.stderr)
            return 1
        print('%d ranges from %s' % (n, source))
        return 0
    if len(a) == 3 and a[0] == 'lookup':
        print(lookup(a[1], a[2]) or '-')
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main())
