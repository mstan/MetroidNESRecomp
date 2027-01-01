"""Prepare the Metroid HD 2.1.3 and 2.1.2 cartridge as a second program to compile.

The pack's own patch turns the USA cartridge into a larger one. This applies it
to the builder's ROM inside the build tree, so that players get a compiled game
when they add the pack in Mods. Neither the patched ROM nor the pack is
committed or shipped.
"""
import argparse
import hashlib
import importlib.util
import io
import sys
import zipfile
from pathlib import Path

sys.dont_write_bytecode = True

# The cartridge is its data and board; equivalent headers are common (NES 2.0,
# leftovers in the unused bytes). The pack's patch is applied to this one.
ORIGINAL_HEADER = b'NES\x1a\x08\x00\x10' + bytes(9)
ORIGINAL_SHA1 = 'ecf39ec5a33e6a6f832f03e8ffc61c5d53f4f90b'
PATCH_SHA256 = '08eced01051091b2bdfdbae05765d300986847f3a08a97fe203e6b9e22c817c9'
PATCHED_SHA1 = '5f0b6083a79235c3acc76f2b2fdb3d65c44f1163'


def patches(pack, depth=0):
    """Every IPS in the download: a folder, or a ZIP that may hold more ZIPs."""
    if isinstance(pack, Path) and pack.is_dir():
        for path in sorted(pack.rglob('*')):
            if path.suffix.lower() == '.ips':
                yield path.read_bytes()
        return
    with zipfile.ZipFile(pack) as archive:
        names = archive.namelist()
        for name in names:
            if name.lower().endswith('.ips'):
                yield archive.read(name)
        for name in names:
            if name.lower().endswith('.zip') and depth < 3:
                with archive.open(name) as inner:
                    yield from patches(io.BytesIO(inner.read()), depth + 1)


def prepare(rom, pack, sdk, output):
    if output.exists() and rom.samefile(output):
        raise ValueError('the output must not overwrite the original ROM')
    image = rom.read_bytes()
    if image[:4] == b'NES\x1a':
        image = ORIGINAL_HEADER + image[16:]
    if hashlib.sha1(image).hexdigest() != ORIGINAL_SHA1:
        raise ValueError('the HD program needs the original USA ROM')
    patch = next((p for p in patches(pack) if hashlib.sha256(p).hexdigest() == PATCH_SHA256), None)
    if patch is None:
        raise ValueError(f'no Metroid HD 2.1.3 or 2.1.2 patch in {pack}')
    spec = importlib.util.spec_from_file_location('package_hdpack', sdk/'tools/package_hdpack.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    patched = module.overlay_image(image, patch)
    if hashlib.sha1(patched).hexdigest() != PATCHED_SHA1:
        raise ValueError('the patched cartridge differs from the supported one')
    output.parent.mkdir(parents=True, exist_ok=True)
    if not output.exists() or output.read_bytes() != patched:
        output.write_bytes(patched)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('rom', 'pack', 'sdk', 'out'):
        parser.add_argument('--'+name, type=Path, required=True)
    args = parser.parse_args()
    try:
        prepare(args.rom, args.pack, args.sdk, args.out)
    except (ValueError, OSError, zipfile.BadZipFile) as error:
        sys.exit(f'Metroid HD: {error}')
