#!/usr/bin/env python3
"""What to call this machine in the station's texts: "Pi" on a Raspberry Pi, else a short name from
the hardware ("BRIX", "NUC", "OptiPlex 3050"), else "PC". The same file in all three projects.

    machine.py          the name
    machine.py full     maker and model, for the install's summary

MACHINE_ROOT replaces / in the tests."""
import os
import re
import sys

ROOT = os.environ.get('MACHINE_ROOT', '')
FILLER = re.compile(r'o\.?e\.?m|default string|system (product|manufacturer|version)|not (specified|applicable|available)|'
                    r'^(none|n/?a|unknown|undefined|invalid|empty|all series|0+|x+|-+|\.+)$|to be filled|virtual|qemu|kvm|vmware|bochs', re.I)


def _read(path):
    try:
        with open(ROOT + path, errors='replace') as f:
            s = re.sub(r'[^A-Za-z0-9 ._+()/-]', ' ', f.read().replace('\0', ''))
    except OSError:
        return ''
    s = ' '.join(s.split())[:80]
    return '' if FILLER.search(s) else s


def _hw():
    board = _read('/proc/device-tree/model')
    dmi = '/sys/class/dmi/id/'
    return board, _read(dmi + 'sys_vendor'), _read(dmi + 'product_name'), _read(dmi + 'product_version')


def _short(name):
    """A name people would use: at least one word with a small letter, or a known brand; not a part number."""
    name = re.sub(r'\(.*?\)', '', name).strip()
    return name if 3 <= len(name) <= 26 and re.search(r'[A-Z]?[a-z]{2}', name) else ''


def name():
    board, vendor, product, version = _hw()
    if board.startswith('Raspberry Pi'):
        return 'Pi'
    if board:
        return _short(board) or 'PC'
    if vendor.upper().startswith('GIGABYTE') and product.upper().startswith('GB-B'):
        return 'BRIX'
    if re.match(r'NUC', product, re.I) and vendor.upper().startswith(('INTEL', 'ASUS')):
        return 'NUC'
    if vendor.upper() == 'LENOVO':           # its product name is a part number, the version the name
        return _short(version) or 'PC'
    return (_short(product) if vendor else '') or 'PC'          # no vendor: a virtual or nameless machine


def full():
    board, vendor, product, version = _hw()
    if board:
        return board
    if vendor.upper() == 'LENOVO' and version:
        product = '%s (%s)' % (version, product) if product else version
    if vendor and product.upper().startswith(vendor.upper()):
        vendor = ''
    return ' '.join(x for x in (vendor, product) if x) or 'PC'


def fill(text):
    """{machine} in a text, replaced."""
    return text.replace('{machine}', name()) if '{machine}' in text else text


if __name__ == '__main__':
    print(full() if sys.argv[1:] == ['full'] else name())
