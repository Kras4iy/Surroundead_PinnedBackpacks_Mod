"""Run the standalone suite using an already installed Lua interpreter."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lua', help='Path to an existing Lua 5.3/5.4 interpreter')
    args = parser.parse_args()
    executable = args.lua or shutil.which('lua') or shutil.which('lua54') or shutil.which('lua53')
    if not executable:
        parser.exit(2, 'Lua 5.3/5.4 was not found. Nothing was installed or executed.\n')
    with tempfile.TemporaryDirectory(prefix='pinned-backpacks-tests-') as directory:
        result = subprocess.run([executable, str(ROOT/'tests/run.lua'), str(ROOT),
                                 str(Path(directory)/'fixture.json')], cwd=ROOT)
    raise SystemExit(result.returncode)


if __name__ == '__main__':
    main()
