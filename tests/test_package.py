"""Release boundary tests. Fixtures never load a DLL or access an installed game."""
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('mod_packaging', ROOT/'tools/package.py')
packaging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(packaging)


class PackagingTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='pinned-backpacks-package-')
        self.addCleanup(self.temporary.cleanup)
        self.workspace = Path(self.temporary.name)
        self.root = self.workspace/'checkout'
        shutil.copytree(ROOT, self.root, ignore=shutil.ignore_patterns(
            '.git', 'dist', 'vendor', '__pycache__', '.test-output'))
        self.output = self.workspace/'artifacts'

    def fake_loader(self, *, duplicate=False, invalid_pe=False):
        header = bytearray(128)
        header[:2] = b'MZ'
        header[60:64] = (64).to_bytes(4, 'little')
        header[64:70] = b'PE\0\0\x64\x86'
        if invalid_pe:
            header[68:70] = b'\x4c\x01'  # Synthetic x86 fixture, never executed.
        archive = self.workspace/'loader-fixture.zip'
        with zipfile.ZipFile(archive, 'w') as package:
            package.writestr('dwmapi.dll', header)
            package.writestr('ue4ss/UE4SS.dll', header)
            package.writestr('ue4ss/LICENSE', b'Fixture license; not a real upstream binary')
            if duplicate:
                import warnings
                with warnings.catch_warnings():
                    warnings.simplefilter('ignore', UserWarning)
                    package.writestr('dwmapi.dll', header)
        metadata_path = self.root/'mod.json'
        metadata = json.loads(metadata_path.read_text(encoding='utf-8'))
        metadata['ue4ss']['archive_sha256'] = packaging.sha256(archive.read_bytes())
        metadata_path.write_text(json.dumps(metadata), encoding='utf-8')
        return archive

    def test_mod_only_has_no_shared_loader_files(self):
        archive, = packaging.build(self.root, self.output)
        document = packaging.verify_archive(archive)
        with zipfile.ZipFile(archive) as package:
            names = set(package.namelist())
            self.assertFalse(any(name.endswith('.dll') for name in names))
            self.assertNotIn('Win64/ue4ss/Mods/mods.txt', names)
            self.assertNotIn('Win64/ue4ss/UE4SS-settings.ini', names)
            for name in packaging.SCRIPTS:
                self.assertEqual(package.read(packaging.MOD_PREFIX+name),
                    (self.root/'src/PinnedBackpacks/Scripts'/name).read_bytes())
        self.assertEqual(document['variant'], 'mod-only')

    def test_bundle_has_loader_notices_and_only_this_mod_enabled(self):
        artifacts = packaging.build(self.root, self.output, self.fake_loader())
        self.assertEqual(len(artifacts), 2)
        with zipfile.ZipFile(artifacts[1]) as package:
            self.assertEqual(package.read('Win64/ue4ss/Mods/mods.txt'), b'PinnedBackpacks : 1\n')
            self.assertIn('Win64/ue4ss/LICENSE', package.namelist())
            self.assertIn('third-party/UE4SS-LICENSE', package.namelist())
            self.assertNotIn('PinnedBackpacksProbe', '\n'.join(package.namelist()))
        self.assertEqual(packaging.verify_archive(artifacts[1])['variant'], 'with-ue4ss')

    def test_wrong_dependency_hash_produces_no_partial_release(self):
        bad = self.workspace/'untrusted.zip'; bad.write_bytes(b'not the pinned archive')
        with self.assertRaisesRegex(ValueError, 'SHA-256'):
            packaging.build(self.root, self.output, bad)
        self.assertFalse(self.output.exists())

    def test_duplicate_upstream_member_is_rejected(self):
        archive = self.fake_loader(duplicate=True)
        with self.assertRaisesRegex(ValueError, 'duplicate'):
            packaging.build(self.root, self.output, archive)
        self.assertFalse(self.output.exists())

    def test_wrong_binary_architecture_is_rejected(self):
        archive = self.fake_loader(invalid_pe=True)
        with self.assertRaisesRegex(ValueError, 'x64'):
            packaging.build(self.root, self.output, archive)

    def test_archive_names_cannot_escape_the_installation(self):
        for name in ('../save.sav', '/absolute.txt', 'Win64/../../outside',
                     'drive:injection', 'Win64\\bad.lua'):
            with self.subTest(name=name), self.assertRaises(ValueError):
                packaging.check_payload({name: b'fixture'})

    def test_saves_dumps_and_game_executables_are_rejected(self):
        for suffix in ('.sav', '.jmap', '.usmap', '.log', '.dmp', '.exe', '.pak'):
            with self.subTest(suffix=suffix), self.assertRaises(ValueError):
                packaging.check_payload({'private'+suffix: b'fixture'})

    def test_machine_specific_paths_are_rejected(self):
        private_path = chr(67) + ':/' + 'Users/' + 'Example/private-file'
        with self.assertRaisesRegex(ValueError, 'Machine-specific'):
            packaging.check_payload({'README.md': private_path.encode()})

    def test_unknown_source_files_are_not_accidentally_shipped(self):
        private = self.root/'src/PinnedBackpacks/Scripts/private.sav'
        private.write_bytes(b'fixture save')
        archive, = packaging.build(self.root, self.output)
        with zipfile.ZipFile(archive) as package:
            self.assertFalse(any(name.endswith('.sav') for name in package.namelist()))

    def test_tampering_is_detected(self):
        archive, = packaging.build(self.root, self.output)
        with zipfile.ZipFile(archive) as package:
            contents = {name: package.read(name) for name in package.namelist()}
        contents['LICENSE'] = b'modified fixture'
        with zipfile.ZipFile(archive, 'w') as package:
            for name, data in contents.items(): package.writestr(name, data)
        with self.assertRaisesRegex(ValueError, 'hash/size'):
            packaging.verify_archive(archive)

    def test_repeat_builds_have_identical_bytes_and_valid_checksums(self):
        first, = packaging.build(self.root, self.output)
        before = first.read_bytes()
        second, = packaging.build(self.root, self.output)
        self.assertEqual(before, second.read_bytes())
        expected = packaging.sha256(before) + '  ' + first.name + '\n'
        self.assertEqual((self.output/'SHA256SUMS.txt').read_text(), expected)

    def test_cli_works_from_a_checkout_outside_the_game_directory(self):
        result = subprocess.run([sys.executable, str(self.root/'tools/package.py')],
                                cwd=self.workspace, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        archive = self.root/'dist/PinnedBackpacks-1.0.1-mod-only.zip'
        self.assertEqual(packaging.verify_archive(archive)['mod_version'], '1.0.1')


if __name__ == '__main__':
    unittest.main()
