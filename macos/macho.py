#!/usr/bin/env python3
"""
Mach-O helpers for the macOS build of ODX.

  fixup: makes binaries relocatable. Copies the (vcpkg) libraries they need
         into SuperBuild/install/lib, rewrites references to @rpath/<name> and
         replaces absolute rpaths with @loader_path relative ones.
  scrub: removes references to the build directory from a staged copy:
         rewrites script shebangs to be relative and overwrites the build
         path in Mach-O strings (__FILE__, build info) with a neutral path
         of the same length. Fails on any other file referencing it.
  sign:  codesigns every Mach-O file in a directory.
"""
import argparse
import os
import shutil
import struct
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

MH_EXECUTE = 0x2
MH_DYLIB = 0x6
MH_BUNDLE = 0x8

THIN_MAGICS = {b'\xcf\xfa\xed\xfe'} # 64bit little endian (arm64)
FAT_MAGICS = {b'\xca\xfe\xba\xbe', b'\xca\xfe\xba\xbf'}

SYSTEM_PREFIXES = ('/usr/lib/', '/System/')


def macho_filetype(path):
    """Returns the Mach-O file type of path, or None if it's not a Mach-O file"""
    if os.path.islink(path) or not os.path.isfile(path) or path.endswith('.class'):
        return None
    try:
        with open(path, 'rb') as f:
            magic = f.read(4)
            if magic in THIN_MAGICS:
                f.seek(12)
                return struct.unpack('<I', f.read(4))[0]
            if magic in FAT_MAGICS:
                nfat = struct.unpack('>I', f.read(4))[0]
                if nfat == 0 or nfat > 16:
                    return None
                is64 = magic == b'\xca\xfe\xba\xbf'
                f.read(8) # cputype, cpusubtype
                offset = struct.unpack('>Q' if is64 else '>I', f.read(8 if is64 else 4))[0]
                f.seek(offset)
                if f.read(4) not in THIN_MAGICS | {b'\xce\xfa\xed\xfe'}:
                    return None
                f.seek(offset + 12)
                return struct.unpack('<I', f.read(4))[0]
    except OSError:
        pass
    return None


def find_macho(root):
    for dirpath, _, filenames in os.walk(root):
        for name in filenames:
            p = os.path.join(dirpath, name)
            ft = macho_filetype(p)
            if ft in (MH_EXECUTE, MH_DYLIB, MH_BUNDLE):
                yield p, ft


def run(cmd):
    return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout


def otool(flag, path):
    # Skip "<file> (architecture arm64):" headers printed for universal binaries
    lines = run(['otool', '-arch', 'arm64', flag, path]).split('\n')
    return [l for l in lines if l.strip() and not l.rstrip().endswith(':')]


def install_name(path):
    out = otool('-D', path)
    return out[0].strip() if out else None


def dependencies(path):
    own_id = install_name(path)
    deps = []
    for line in otool('-L', path):
        dep = line.strip().split(' (compatibility')[0].strip()
        if dep != own_id and dep not in deps:
            deps.append(dep)
    return deps


def rpaths(path):
    result = []
    lines = otool('-l', path)
    for i, line in enumerate(lines):
        if line.strip() == 'cmd LC_RPATH':
            p = lines[i + 2].strip()
            if p.startswith('path '):
                result.append(p[len('path '):].rsplit(' (offset', 1)[0])
    return result


def resolve_rpath_dep(path, dep, rps):
    name = dep[len('@rpath/'):]
    for rp in rps:
        rp = rp.replace('@loader_path', os.path.dirname(path)).replace('@executable_path', os.path.dirname(path))
        if os.path.exists(os.path.join(rp, name)):
            return os.path.normpath(os.path.join(rp, name))
    return None


def fixup(args):
    lib_dir = os.path.abspath(args.lib_dir)
    search_dirs = [lib_dir] + [os.path.abspath(d) for d in args.search_dir]
    roots = [os.path.abspath(r) for r in args.roots]
    errors = []

    def find_lib(name):
        for d in search_dirs:
            p = os.path.join(d, name)
            if os.path.exists(p):
                return p
        return None

    queue = []
    for r in roots:
        queue += [p for p, _ in find_macho(r)]
    seen = set()

    while queue:
        path = queue.pop()
        if path in seen:
            continue
        seen.add(path)

        cmd = []
        ft = macho_filetype(path)
        own_id = install_name(path) if ft == MH_DYLIB else None
        rps = rpaths(path)

        if own_id is not None and os.path.dirname(path) == lib_dir and own_id != '@rpath/' + os.path.basename(path):
            cmd += ['-id', '@rpath/' + os.path.basename(path)]

        needs_lib_rpath = False
        for dep in dependencies(path):
            if dep.startswith(SYSTEM_PREFIXES) or dep.startswith('@loader_path'):
                continue
            if dep.startswith('@executable_path') and not os.path.exists(os.path.join(lib_dir, os.path.basename(dep))):
                # e.g. python's own libpython
                continue
            if 'libpython' in dep:
                errors.append("%s links to %s (extensions must not link libpython)" % (path, dep))
                continue

            if dep.startswith('@rpath/'):
                # Already relative; leave it alone if it resolves within our roots
                resolved = resolve_rpath_dep(path, dep, [r for r in rps if r.startswith('@')])
                if resolved is not None:
                    continue
            name = os.path.basename(dep)
            target = os.path.join(lib_dir, name)

            if not os.path.exists(target):
                src = find_lib(name) or (dep if os.path.isabs(dep) and os.path.exists(dep) else None)
                if src is None:
                    errors.append("%s: cannot find %s" % (path, dep))
                    continue
                print("Copying %s --> %s" % (src, target))
                shutil.copy2(os.path.realpath(src), target)
                os.chmod(target, 0o755)
                queue.append(target)

            if dep != '@rpath/' + name:
                cmd += ['-change', dep, '@rpath/' + name]
            needs_lib_rpath = True

        rel = os.path.relpath(lib_dir, os.path.dirname(path))
        lib_rpath = '@loader_path' if rel == '.' else '@loader_path/' + rel
        for rp in rps:
            if not rp.startswith('@'):
                cmd += ['-delete_rpath', rp]
        if needs_lib_rpath and lib_rpath not in rps:
            cmd += ['-add_rpath', lib_rpath]

        if cmd:
            print("Fixing %s" % path)
            try:
                run(['install_name_tool'] + cmd + [path])
                # Modified binaries need to be re-signed to run on arm64
                run(['codesign', '--force', '--sign', '-', path])
            except subprocess.CalledProcessError as e:
                errors.append("%s: %s" % (path, e.stderr.strip()))

    # Verify: every non-system dependency must resolve within our roots
    for path in sorted(seen):
        rps = rpaths(path)
        for rp in rps:
            if not rp.startswith('@'):
                errors.append("%s: absolute rpath %s" % (path, rp))
        for dep in dependencies(path):
            if dep.startswith(SYSTEM_PREFIXES):
                continue
            if dep.startswith('@rpath/'):
                if resolve_rpath_dep(path, dep, rps) is None:
                    errors.append("%s: unresolved %s" % (path, dep))
            elif dep.startswith(('@loader_path', '@executable_path')):
                base = os.path.dirname(path)
                if not os.path.exists(dep.replace('@loader_path', base).replace('@executable_path', base)):
                    # @executable_path depends on the process; only warn
                    print("Warning: %s: cannot verify %s" % (path, dep))
            else:
                errors.append("%s: absolute dependency %s" % (path, dep))

    if errors:
        print("\n".join(sorted(set(errors))), file=sys.stderr)
        print("%s error(s)" % len(set(errors)), file=sys.stderr)
        sys.exit(1)
    print("Fixed up %s Mach-O files" % len(seen))


# Same as pip's launcher for long interpreter paths, but relative to the script
SHEBANG_TRAMPOLINE = (b'#!/bin/sh\n'
                      b'\'\'\'exec\' "$(dirname -- "$(realpath -- "$0")")/%s" "$0" "$@"\n'
                      b'\' \'\'\'\n')


def scrub(args):
    root = os.path.abspath(args.root)
    prefix = os.path.abspath(args.prefix).encode()
    neutral = b'/odx-build'
    if len(prefix) < len(neutral):
        sys.exit("Build prefix %s is too short" % prefix.decode())
    neutral += b'/' * (len(prefix) - len(neutral))

    errors = []
    scripts = binaries = 0
    for dirpath, _, filenames in os.walk(root):
        for name in filenames:
            p = os.path.join(dirpath, name)
            if name.endswith('.pyc'):
                errors.append("%s: compiled Python file" % p)
                continue
            if os.path.islink(p) or not os.path.isfile(p):
                continue
            with open(p, 'rb') as f:
                data = f.read()
            if prefix not in data:
                continue

            if macho_filetype(p) is not None:
                data = data.replace(prefix, neutral)
                binaries += 1
            elif data.startswith(b'#!' + prefix):
                # Python entry points (pip): run the interpreter in the script's directory
                shebang, _, body = data.partition(b'\n')
                interpreter = os.path.basename(shebang[2:].strip())
                if b' ' in interpreter or prefix in body or \
                   not os.path.isfile(os.path.join(dirpath, interpreter.decode())):
                    errors.append("%s: unsupported shebang %s" % (p, shebang.decode()))
                    continue
                data = SHEBANG_TRAMPOLINE % interpreter + body
                scripts += 1
            else:
                errors.append("%s: references %s" % (p, prefix.decode()))
                continue

            mode = os.stat(p).st_mode
            os.chmod(p, mode | 0o200)
            with open(p, 'wb') as f:
                f.write(data)
            os.chmod(p, mode)

    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("Scrubbed %s scripts and %s Mach-O files" % (scripts, binaries))


def sign(args):
    files = list(find_macho(args.root))

    def sign_file(item):
        path, ft = item
        cmd = ['codesign', '--force', '--timestamp', '--options', 'runtime', '--sign', args.identity]
        if ft == MH_EXECUTE and args.entitlements:
            cmd += ['--entitlements', args.entitlements]
        if args.identity == '-':
            cmd.remove('--timestamp')
        try:
            run(cmd + [path])
        except subprocess.CalledProcessError as e:
            return "%s: %s" % (path, e.stderr.strip())

    with ThreadPoolExecutor(max_workers=os.cpu_count()) as pool:
        errors = [e for e in pool.map(sign_file, files) if e]

    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    print("Signed %s Mach-O files" % len(files))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Mach-O helpers for ODX')
    sub = parser.add_subparsers(dest='action', required=True)

    p = sub.add_parser('fixup')
    p.add_argument('--lib-dir', required=True, help='Directory where shared libraries are collected')
    p.add_argument('--search-dir', action='append', default=[], help='Additional directories to search for libraries')
    p.add_argument('roots', nargs='+', help='Directories to scan for Mach-O files')
    p.set_defaults(func=fixup)

    p = sub.add_parser('scrub')
    p.add_argument('--prefix', required=True, help='Build directory to remove references to')
    p.add_argument('root')
    p.set_defaults(func=scrub)

    p = sub.add_parser('sign')
    p.add_argument('--identity', required=True, help='Codesign identity ("-" for ad-hoc)')
    p.add_argument('--entitlements', help='Entitlements for executables')
    p.add_argument('root')
    p.set_defaults(func=sign)

    args = parser.parse_args()
    args.func(args)
