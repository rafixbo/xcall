#!/usr/bin/env python3
"""Generate a MSVC .def file from a DLL's PE export table.

Usage: gen_import_lib.py <dll-path> <def-path>

Reads the DLL's export directory directly (no dumpbin text parsing)
and writes:
    LIBRARY <dll-base-name>
    EXPORTS
    <name>
    ...

Only undecorated C names are included (C++ mangled names starting with
'?' are skipped). Exits non-zero if fewer than 100 exports are found.

Why this exists: the Linphone app installer ships x64 DLLs but no .lib
files, so CI generates MSVC import libs with lib.exe from a .def file.
Parsing `dumpbin /exports` text turned out to be unreliable in the CI
script (two runs produced 0 matches with two different parsers), while
reading the PE export table is deterministic. This script is also used
for local Windows builds (see plugins/xcall_linphone/README.md).
"""
import re
import struct
import sys

NAME_RE = re.compile(r'^[A-Za-z_][A-Za-z0-9_]*$')


def read_exports(path):
    with open(path, 'rb') as f:
        d = f.read()
    if d[:2] != b'MZ':
        raise ValueError(f'{path}: not a PE file')
    pe = struct.unpack('<I', d[0x3c:0x40])[0]
    if d[pe:pe + 4] != b'PE\0\0':
        raise ValueError(f'{path}: bad PE signature')
    nsec = struct.unpack('<H', d[pe + 6:pe + 8])[0]
    opt = pe + 24
    magic = struct.unpack('<H', d[opt:opt + 2])[0]
    # Data directory starts at offset 96 (PE32) or 112 (PE32+).
    dd_off = opt + (96 if magic == 0x10b else 112)
    exp_rva, _exp_size = struct.unpack('<II', d[dd_off:dd_off + 8])
    if exp_rva == 0:
        return []
    secs = []
    sec_off = dd_off + 16 * 8
    for i in range(nsec):
        s = d[sec_off + i * 40: sec_off + (i + 1) * 40]
        va, vsz, raw, rsz = struct.unpack('<IIII', s[12:28])
        secs.append((va, vsz, raw, rsz))

    def r2o(rva):
        for va, vsz, raw, rsz in secs:
            if va <= rva < va + max(vsz, rsz):
                return raw + (rva - va)
        raise ValueError(f'RVA {rva:#x} not in any section')

    o = r2o(exp_rva)
    flds = struct.unpack('<IIHHIIIIIII', d[o:o + 40])
    n_names, addr_names = flds[7], flds[9]
    base = r2o(addr_names)
    names = []
    for i in range(n_names):
        no = r2o(struct.unpack('<I', d[base + 4 * i: base + 4 * i + 4])[0])
        end = d.index(b'\x00', no)
        names.append(d[no:end].decode('utf-8', 'replace'))
    return names


def main():
    if len(sys.argv) != 3:
        print('usage: gen_import_lib.py <dll-path> <def-path>',
              file=sys.stderr)
        return 2
    dll, def_path = sys.argv[1], sys.argv[2]
    names = [n for n in read_exports(dll) if NAME_RE.match(n)]
    print(f'{dll}: {len(names)} C exports')
    if len(names) < 100:
        print(f'ERROR: only {len(names)} exports — refusing to write '
              f'an empty .def', file=sys.stderr)
        return 1
    libname = dll.replace('\\', '/').rsplit('/', 1)[-1]
    if libname.lower().endswith('.dll'):
        libname = libname[:-4]
    # Dedupe (preserve order) — a duplicate export makes lib.exe fail.
    # CRLF line endings: MSVC tools expect them in .def files.
    seen = set()
    unique = []
    for n in names:
        if n not in seen:
            seen.add(n)
            unique.append(n)
    with open(def_path, 'w', encoding='ascii', newline='\r\n') as f:
        f.write(f'LIBRARY {libname}\nEXPORTS\n')
        for n in unique:
            f.write(n + '\n')
    print(f'wrote {def_path} ({len(unique)} exports)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
