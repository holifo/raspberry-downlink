#!/usr/bin/env python3
"""Each satellite's colour for the drawn pictures (v1.12.0, the owner: "treat it as a satellite as
the others"): the same rule as the web panel (webpanel/Lib/Sats.php): by the satellite's place in
the `satellites` setting, else a hash of its name, from one palette. The pictures are dark cards,
so this gives the palette's dark-theme colours.

    colour(name) -> '#rrggbb'

The setting comes from $SATELLITES, else from ~/.raspberry-downlink.conf ($RD1_CONF)."""
import os
import shlex

DARK = ['#a78bfa', '#f472b6', '#2dd4bf', '#fbbf24', '#60a5fa', '#4ade80',
        '#fb923c', '#22d3ee', '#f87171', '#a3e635', '#818cf8', '#e879f9']
_names = None


def names():
  """The satellite names, each once, in the setting's order."""
  global _names
  if _names is None:
    text = os.environ.get('SATELLITES')
    if text is None:
      text = ''
      conf = os.environ.get('RD1_CONF') or os.path.expanduser('~/.raspberry-downlink.conf')
      try:
        with open(conf, encoding='utf-8') as f:
          for line in f:
            if line.startswith('SATELLITES='):
              parts = shlex.split(line.strip()[len('SATELLITES='):])
              text = parts[0] if parts else ''
      except OSError:
        pass
    out = []
    for entry in text.upper().split():
      n = entry.split('@', 1)[0]
      if n and n not in out:
        out.append(n)
    _names = out
  return _names


def index(name):
  n = str(name or '').strip().upper()
  if n in names():
    i = names().index(n)
  else:
    i = 0
    for c in n:
      i = (i * 31 + ord(c)) & 0xFFFFFFFF
  return i % len(DARK)


def colour(name):
  return DARK[index(name)]


if __name__ == '__main__':
  import sys
  for a in sys.argv[1:]:
    print(a, colour(a))
