"""Extract and SHA-256 verify assets/payload.zip & assets/payload.sha256 from an existing release APK."""
from pathlib import Path
import argparse
import hashlib
import zipfile

P = Path(__file__).resolve().parent


def verify_and_extract(apk_path: Path, assets_dir: Path) -> None:
    expected_text = (P / 'config/expected-payload.sha256').read_text(encoding='utf-8')
    expected_map = {
        line.split('  ', 1)[1]: line.split('  ', 1)[0]
        for line in expected_text.splitlines()
        if line.strip()
    }
    if len(expected_map) != 62:
        raise SystemExit(f'Unexpected expected-payload.sha256 count: {len(expected_map)}')

    assets_dir.mkdir(parents=True, exist_ok=True)
    out_zip = assets_dir / 'payload.zip'
    out_sha = assets_dir / 'payload.sha256'

    with zipfile.ZipFile(apk_path, 'r') as apk:
        sha_bytes = apk.read('assets/payload.sha256')
        sha_text = sha_bytes.decode('utf-8').replace('\r\n', '\n')
        if sha_text != expected_text:
            raise SystemExit('APK assets/payload.sha256 does not match config/expected-payload.sha256')

        tmp_zip = out_zip.with_suffix('.zip.tmp')
        with apk.open('assets/payload.zip', 'r') as src, tmp_zip.open('wb') as dst:
            while True:
                chunk = src.read(1024 * 1024)
                if not chunk:
                    break
                dst.write(chunk)

    with zipfile.ZipFile(tmp_zip, 'r') as pz:
        names = set(pz.namelist())
        if names != set(expected_map):
            tmp_zip.unlink(missing_ok=True)
            raise SystemExit('payload.zip file list does not match config/expected-payload.sha256')
        for rel, want in expected_map.items():
            got = hashlib.sha256(pz.read(rel)).hexdigest()
            if got != want:
                tmp_zip.unlink(missing_ok=True)
                raise SystemExit(f'SHA-256 mismatch for {rel}: got {got}, want {want}')

    tmp_zip.replace(out_zip)
    out_sha.write_text(expected_text, encoding='utf-8', newline='\n')
    print(f'Verified and extracted {len(expected_map)} files into {out_zip} ({out_zip.stat().st_size} bytes)')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apk', type=Path, required=True, help='Path to release APK containing assets/payload.zip')
    parser.add_argument('--assets', type=Path, default=P / 'assets', help='Output assets directory')
    args = parser.parse_args()
    verify_and_extract(args.apk.resolve(), args.assets.resolve())


if __name__ == '__main__':
    main()
