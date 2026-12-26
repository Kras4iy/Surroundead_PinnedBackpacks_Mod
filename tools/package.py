"""Offline release packager. Reads sources/ZIP data; never runs or installs UE4SS."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ('main.lua', 'pinned_runtime.lua', 'pin_state.lua', 'state_store.lua')
DOCS = ('README.md', 'README.uk.md', 'DEVELOPMENT.md', 'CHANGELOG.md', 'LICENSE',
        'mod.json', 'third-party/NOTICE.md', 'third-party/UE4SS-LICENSE')
MOD_PREFIX = 'Win64/ue4ss/Mods/PinnedBackpacks/Scripts/'
LOADER_MEMBERS = ('dwmapi.dll', 'ue4ss/UE4SS.dll', 'ue4ss/LICENSE')
MAX_MEMBER_SIZE = 32 * 1024 * 1024


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def read_file(root: Path, relative: str) -> bytes:
    path = root / relative
    if path.is_symlink() or not path.resolve().is_relative_to(root.resolve()):
        raise ValueError('Linked or escaping source: ' + relative)
    return path.read_bytes()


def check_payload(payload: dict[str, bytes]) -> None:
    for name, content in payload.items():
        parts = PurePosixPath(name)
        if (parts.is_absolute() or '..' in parts.parts or ':' in name or '\\' in name
                or not name or parts.as_posix() != name):
            raise ValueError('Unsafe archive path: ' + name)
        lower = name.lower()
        if lower.endswith(('.sav', '.jmap', '.usmap', '.log', '.dmp', '.exe', '.pak')):
            raise ValueError('Private/game data is not a release asset: ' + name)
        if lower.endswith('.dll'):
            if name not in {'Win64/dwmapi.dll', 'Win64/ue4ss/UE4SS.dll'}:
                raise ValueError('Unexpected binary: ' + name)
            continue
        text = content.decode('utf-8-sig')
        if re.search(r'(?i)\b[A-Z]:[\\/](?:Users|SteamLibrary|Games)[\\/]', text):
            raise ValueError('Machine-specific path in ' + name)
        if re.search(r'PinnedBackpacks_Test_\d+', text):
            raise ValueError('Local test-save identifier in ' + name)
        if '\ufffd' in text:
            raise ValueError('Invalid/replacement text character in ' + name)


def validate_pe(content: bytes) -> None:
    if len(content) < 64 or content[:2] != b'MZ':
        raise ValueError('Not a PE binary')
    offset = int.from_bytes(content[60:64], 'little')
    if content[offset:offset + 6] != b'PE\0\0\x64\x86':
        raise ValueError('Not a Windows x64 PE binary')


def loader_payload(archive: Path, expected_sha256: str) -> dict[str, bytes]:
    if sha256(archive.read_bytes()) != expected_sha256:
        raise ValueError('UE4SS archive SHA-256 mismatch; nothing was packaged')
    payload = {}
    with zipfile.ZipFile(archive) as package:
        for name in LOADER_MEMBERS:
            if package.namelist().count(name) != 1:
                raise ValueError('Missing or duplicate UE4SS archive member: ' + name)
            member = package.getinfo(name)
            if member.is_dir() or member.file_size > MAX_MEMBER_SIZE:
                raise ValueError('Unexpected UE4SS archive member size: ' + name)
            content = package.read(name)  # Also checks the member's CRC.
            if name.endswith('.dll'):
                validate_pe(content)
            payload['Win64/' + name] = content
    return payload


def manifest(meta: dict, variant: str, payload: dict[str, bytes]) -> dict:
    return {
        'schema_version': 1, 'mod_id': meta['id'], 'mod_version': meta['version'],
        'variant': variant, 'tested_steam_build': meta['tested_steam_build'],
        'tested_executable_sha256': meta['tested_executable_sha256'],
        'ue4ss_version': meta['ue4ss']['version'],
        'files': [{'path': name, 'sha256': sha256(data), 'bytes': len(data)}
                  for name, data in sorted(payload.items())],
    }


def write_archive(destination: Path, payload: dict[str, bytes]) -> None:
    check_payload(payload)
    if destination.is_symlink():
        raise ValueError('Refusing linked output archive')
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(dir=destination.parent, suffix='.zip.tmp', delete=False) as stream:
            temporary = Path(stream.name)
        with zipfile.ZipFile(temporary, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as package:
            for name, content in sorted(payload.items()):
                entry = zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
                entry.create_system = 3
                entry.external_attr = 0o100644 << 16
                entry.compress_type = zipfile.ZIP_DEFLATED
                package.writestr(entry, content, compresslevel=9)
        verify_archive(temporary)
        temporary.replace(destination)
    finally:
        if temporary is not None and temporary.exists():
            temporary.unlink()


def verify_archive(archive: Path) -> dict:
    with zipfile.ZipFile(archive) as package:
        names = package.namelist()
        if len(names) != len(set(names)) or package.testzip() is not None:
            raise ValueError('Duplicate members or damaged release archive')
        document = json.loads(package.read('manifest.json'))
        entries = document['files']
        declared = [entry['path'] for entry in entries]
        if len(declared) != len(set(declared)) or set(names) != set(declared) | {'manifest.json'}:
            raise ValueError('Manifest file list differs from archive')
        payload = {name: package.read(name) for name in names}
        check_payload(payload)
        for entry in entries:
            content = payload[entry['path']]
            if len(content) != entry['bytes'] or sha256(content) != entry['sha256']:
                raise ValueError('Manifest hash/size mismatch: ' + entry['path'])
        required = {MOD_PREFIX + name for name in SCRIPTS} | set(DOCS) | {'manifest.json'}
        variant = document['variant']
        if variant == 'with-ue4ss':
            required |= {'Win64/' + name for name in LOADER_MEMBERS}
            required |= {'Win64/ue4ss/UE4SS-settings.ini', 'Win64/ue4ss/Mods/mods.txt'}
        elif variant != 'mod-only':
            raise ValueError('Unknown package variant')
        if set(names) != required:
            raise ValueError('Unexpected release contents for ' + variant)
        return document


def build(root: Path, output: Path, ue4ss_zip: Path | None = None) -> list[Path]:
    meta = json.loads(read_file(root, 'mod.json'))
    if meta['id'] != 'PinnedBackpacks' or not re.fullmatch(r'\d+\.\d+\.\d+', meta['version']):
        raise ValueError('Unexpected mod ID or version')
    base = {name: read_file(root, name) for name in DOCS}
    for name in SCRIPTS:
        base[MOD_PREFIX + name] = read_file(root, 'src/PinnedBackpacks/Scripts/' + name)
    check_payload(base)
    variants = {'mod-only': base}
    if ue4ss_zip is not None:
        full = dict(base)
        full.update(loader_payload(ue4ss_zip, meta['ue4ss']['archive_sha256']))
        full['Win64/ue4ss/UE4SS-settings.ini'] = read_file(root, 'packaging/UE4SS-settings.ini')
        full['Win64/ue4ss/Mods/mods.txt'] = b'PinnedBackpacks : 1\n'
        check_payload(full)
        variants['with-ue4ss'] = full
    # All source/dependency checks happen before producing any release file.
    if output.is_symlink():
        raise ValueError('Refusing linked output directory')
    output.mkdir(parents=True, exist_ok=True)
    checksum_path = output / 'SHA256SUMS.txt'
    if checksum_path.is_symlink():
        raise ValueError('Refusing linked checksum file')
    results = []
    for variant, source in variants.items():
        payload = dict(source)
        payload['manifest.json'] = (json.dumps(manifest(meta, variant, source), indent=2) + '\n').encode('utf-8')
        archive = output / f"PinnedBackpacks-{meta['version']}-{variant}.zip"
        write_archive(archive, payload)
        results.append(archive)
    checksums = ''.join(f'{sha256(path.read_bytes())}  {path.name}\n' for path in results)
    checksum_path.write_text(checksums, encoding='ascii', newline='\n')
    return results


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ue4ss-zip', type=Path, help='Existing official UE4SS ZIP; also builds the full bundle')
    parser.add_argument('--output', type=Path, default=ROOT / 'dist', help='Release output directory')
    parser.add_argument('--verify', type=Path, help='Verify an existing release ZIP without building')
    args = parser.parse_args()
    if args.verify:
        result = verify_archive(args.verify)
        print(f"Verified {result['mod_id']} {result['mod_version']} ({result['variant']})")
    else:
        for path in build(ROOT, args.output, args.ue4ss_zip):
            print(path)
        print(args.output / 'SHA256SUMS.txt')


if __name__ == '__main__':
    main()
