#!/usr/bin/env python3
"""Select a successful qualification artifact and verify it before promotion."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

MIN_BUILD = 39
MAX_BUILD = 2_100_000_000
PACKAGE = 'io.github.piggei.spookyfolio'
CERT = '4123c8817e23238caf8cda29d0477cdee68f27c86cedffa9910df503313b16c9'
ARCHITECTURES = 'armeabi-v7a,arm64-v8a,x86_64'
VERSION_RE = r'[0-9]+\.[0-9]+\.[0-9]+'
NUMBER_RE = r'[1-9][0-9]{0,9}'
APK_RE = re.compile(r'spookyfolio-(' + VERSION_RE + r')-(' + NUMBER_RE + r')-android-universal\.apk')
SHA_RE = r'[0-9a-f]{64}'
MANIFEST_KEYS = {'applicationId', 'version', 'versionCode', 'commit',
                 'certificateSha256', 'apk', 'apkSha256', 'architectures'}


class PromotionError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise PromotionError(message)


def github_api(endpoint, paginate=False):
    command = ['gh', 'api']
    if paginate:
        command += ['--paginate', '--slurp']
    command.append(endpoint)
    return json.loads(subprocess.check_output(command, text=True))


def validate_run(run, workflow_id, repo, run_id, current_run):
    require(str(run.get('id')) == str(run_id), 'Qualification run ID mismatch')
    require(str(run_id) != str(current_run), 'Cannot promote the current run')
    require(run.get('workflow_id') == workflow_id, 'Unexpected qualification workflow')
    require(run.get('event') == 'workflow_dispatch', 'Unexpected qualification event')
    require(run.get('head_branch') == 'main', 'Qualification was not dispatched from main')
    for key in ('repository', 'head_repository'):
        source = run.get(key) or {}
        require(source.get('full_name', '').lower() == repo.lower(),
                f'Unexpected qualification {key}')
    require(run.get('status') == 'completed' and run.get('conclusion') == 'success',
            'Qualification must have completed successfully')
    require(re.fullmatch(r'[0-9a-f]{40}', run.get('head_sha', '')),
            'Invalid qualification workflow revision')
    attempt = run.get('run_attempt')
    require(type(attempt) is int and attempt > 0, 'Invalid qualification attempt')
    return f'spookyfolio-qualified-{run_id}-{attempt}'


def validate_artifact(data, name, run_id):
    artifacts = data.get('artifacts', [])
    require(data.get('total_count') == 1 and len(artifacts) == 1,
            'Expected one immutable qualification artifact')
    artifact = artifacts[0]
    require(artifact.get('name') == name, 'Qualification artifact name mismatch')
    require(artifact.get('expired') is False, 'Qualification artifact has expired')
    require(type(artifact.get('id')) is int and artifact['id'] > 0,
            'Invalid artifact ID')
    require(type(artifact.get('size_in_bytes')) is int and artifact['size_in_bytes'] > 0,
            'Empty qualification artifact')
    # The endpoint is scoped to the requested run; check the redundant field if present.
    if artifact.get('workflow_run') is not None:
        require(str(artifact['workflow_run'].get('id')) == str(run_id),
                'Artifact belongs to a different run')
    return artifact['id']


def emit_output(name, value):
    with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as output:
        output.write(f'{name}={value}\n')


def select():
    repo = os.environ['GITHUB_REPOSITORY']
    run_id = os.environ['QUALIFICATION_RUN_ID']
    require(re.fullmatch(r'[1-9][0-9]*', run_id), 'Invalid qualification run ID')
    base = f'repos/{repo}/actions'
    workflow = github_api(f'{base}/workflows/android-release.yml')
    run = github_api(f'{base}/runs/{run_id}')
    name = validate_run(run, workflow['id'], repo, run_id, os.environ['GITHUB_RUN_ID'])
    # A successful run from a rewritten/untrusted main history is not sufficient.
    subprocess.run(['git', 'merge-base', '--is-ancestor', run['head_sha'], 'origin/main'],
                   check=True)
    data = github_api(f'{base}/runs/{run_id}/artifacts?name={name}&per_page=100')
    artifact_id = validate_artifact(data, name, run_id)
    emit_output('artifact_id', artifact_id)
    print(f'Qualified run {run_id}, attempt {run["run_attempt"]}, artifact {artifact_id}')


def read_manifest(path):
    values = {}
    for line in path.read_text(encoding='utf-8').splitlines():
        key, sep, value = line.partition('=')
        require(sep and key in MANIFEST_KEYS and key not in values and value,
                'Invalid or duplicate release manifest field')
        values[key] = value
    require(values.keys() == MANIFEST_KEYS, 'Incomplete release manifest')
    return values


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def regular_file(path):
    return path.is_file() and not path.is_symlink() and path.stat().st_size > 0


def verify_files(dist, commit, version, approved_sha):
    require(re.fullmatch(r'[0-9a-f]{40}', commit), 'Invalid expected commit')
    require(re.fullmatch(VERSION_RE, version), 'Invalid expected version')
    approved_sha = approved_sha.lower()
    require(re.fullmatch(SHA_RE, approved_sha), 'Invalid approved APK SHA-256')
    require(dist.is_dir() and not dist.is_symlink(), 'Missing artifact directory')
    manifest_path = dist / 'release-manifest.txt'
    require(regular_file(manifest_path), 'Missing or invalid release manifest')
    manifest = read_manifest(manifest_path)
    for key, expected in (('applicationId', PACKAGE), ('commit', commit),
                          ('version', version), ('certificateSha256', CERT),
                          ('architectures', ARCHITECTURES), ('apkSha256', approved_sha)):
        require(manifest[key] == expected, f'Release manifest mismatch: {key}')
    number = manifest['versionCode']
    require(re.fullmatch(NUMBER_RE, number) and MIN_BUILD < int(number) <= MAX_BUILD,
            'Invalid allocated build number')
    name = f'spookyfolio-{version}-{number}-android-universal.apk'
    require(manifest['apk'] == name, 'Unexpected APK filename')
    expected_files = {name, f'{name}.sha256', 'release-manifest.txt', 'release-notes.md'}
    require({p.name for p in dist.iterdir()} == expected_files,
            'Unexpected files in qualification artifact')
    require(all(regular_file(dist / name) for name in expected_files),
            'Artifact contains missing, empty or non-regular files')
    apk = dist / name
    require(digest(apk) == approved_sha, 'APK differs from the device-tested SHA-256')
    checksum = (dist / f'{name}.sha256').read_text(encoding='utf-8')
    require(checksum == f'{approved_sha}  {name}\n', 'APK checksum file mismatch')
    return manifest


def published_floor(pages):
    """Never promote a production versionCode below an already uploaded one."""
    floor = MIN_BUILD
    require(isinstance(pages, list) and all(isinstance(p, list) for p in pages),
            'Unexpected GitHub releases response')
    for page in pages:
        for release in page:
            for asset in release['assets']:
                name = asset['name']
                if not name.endswith('-android-universal.apk'):
                    continue
                match = APK_RE.fullmatch(name)
                require(match, 'Unrecognized production APK naming; inspect release history')
                number = int(match.group(2))
                require(0 < number <= MAX_BUILD, 'Invalid published Android versionCode')
                floor = max(floor, number)
    return floor


def verify():
    dist = Path('dist').resolve()
    require(not Path('dist').is_symlink(), 'Unexpected artifact directory symlink')
    commit = os.environ['EXPECTED_COMMIT']
    version = os.environ['EXPECTED_VERSION']
    manifest = verify_files(dist, commit, version, os.environ['QUALIFIED_APK_SHA256'])
    name = manifest['apk']
    # Reuse the production verifier to inspect the APK, not merely its manifest.
    # Work in a fresh temporary directory: never rewrite the qualified artifact.
    verifier = Path(__file__).resolve().with_name('verify-android-release.sh')
    with tempfile.TemporaryDirectory(prefix='spookyfolio-promotion-') as tmp:
        subprocess.run(['bash', str(verifier), str(dist / name), version,
                        manifest['versionCode'], commit, CERT], cwd=tmp, check=True)
        checked = Path(tmp) / 'dist'
        require(read_manifest(checked / 'release-manifest.txt') == manifest,
                'Reverified APK manifest does not match qualification')
        require(digest(checked / name) == manifest['apkSha256'],
                'Reverified APK checksum mismatch')
    repo = os.environ['GITHUB_REPOSITORY']
    floor = published_floor(github_api(f'repos/{repo}/releases?per_page=100', paginate=True))
    require(int(manifest['versionCode']) > floor,
            f'Build {manifest["versionCode"]} is not newer than published build {floor}')
    emit_output('apk', name)
    print(f'OK: tested APK {name}, SHA-256 {manifest["apkSha256"]}')


def main():
    try:
        require(len(sys.argv) == 2 and sys.argv[1] in ('select', 'verify'),
                'Usage: android-promotion.py select|verify')
        {'select': select, 'verify': verify}[sys.argv[1]]()
    except (PromotionError, OSError, ValueError, KeyError, TypeError,
            subprocess.CalledProcessError) as exc:
        print(f'STOP: {exc}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
