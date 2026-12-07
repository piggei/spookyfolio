#!/usr/bin/env python3
"""Reserve an Android versionCode using an append-only remote Git ref."""
import argparse
import os
import re
import subprocess
import sys
import time
import uuid

REF = 'refs/heads/build-state/android'
FILE = 'last-build.txt'
MAX_BUILD = 2_100_000_000
MIN_BUILD = 39


class CounterError(Exception):
    pass


def git(*args, data=None, check=True, env=None):
    result = subprocess.run(['git', *args], input=data, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            env=env)
    if check and result.returncode:
        raise CounterError(f'git {args[0]} failed: {result.stderr.strip()}')
    return result


def remote_head(remote):
    result = git('ls-remote', '--refs', remote, REF)
    lines = result.stdout.splitlines()
    if not lines:
        return None
    if len(lines) != 1:
        raise CounterError('Unexpected remote ref response')
    sha, ref = lines[0].split('\t')
    if ref != REF or not re.fullmatch(r'[0-9a-f]{40,64}', sha):
        raise CounterError('Invalid remote ref response')
    return sha


def read_state(sha):
    tree = git('ls-tree', sha).stdout.splitlines()
    if len(tree) != 1 or not re.fullmatch(
            r'100644 blob [0-9a-f]{40,64}\t' + re.escape(FILE), tree[0]):
        raise CounterError('Unexpected state tree')
    value = git('show', f'{sha}:{FILE}').stdout
    if not re.fullmatch(r'[1-9][0-9]{0,9}\n', value):
        raise CounterError('Invalid counter format')
    number = int(value)
    if not MIN_BUILD <= number <= MAX_BUILD:
        raise CounterError('Counter outside allowed range')
    return number


def commit_state(number, parent=None):
    blob = git('hash-object', '-w', '--stdin', data=f'{number}\n').stdout.strip()
    tree = git('mktree', data=f'100644 blob {blob}\t{FILE}\n').stdout.strip()
    env = dict(os.environ, GIT_AUTHOR_NAME='Spookyfolio build allocator',
               GIT_AUTHOR_EMAIL='build-allocator@spookyfolio.invalid',
               GIT_COMMITTER_NAME='Spookyfolio build allocator',
               GIT_COMMITTER_EMAIL='build-allocator@spookyfolio.invalid')
    args = ['commit-tree', tree]
    if parent:
        args += ['-p', parent]
    args += ['-m', f'android build counter: {number}', '-m',
             f'Reservation-ID: {uuid.uuid4().hex}']
    return git(*args, env=env).stdout.strip()


def push(remote, sha):
    return git('push', '--porcelain', remote, f'{sha}:{REF}', check=False)


def reserve(remote, initialize, attempts):
    git('rev-parse', '--git-dir')
    # Ensure read and write resolve to the same single configured repository.
    fetch_urls = git('remote', 'get-url', '--all', remote).stdout.splitlines()
    push_urls = git('remote', 'get-url', '--push', '--all', remote).stdout.splitlines()
    if len(fetch_urls) != 1 or fetch_urls != push_urls:
        raise CounterError('Remote must have one identical fetch and push URL')
    temp = f'refs/spookyfolio-counter/{uuid.uuid4().hex}'
    try:
        if initialize is not None:
            if remote_head(remote) is not None:
                raise CounterError('Counter already exists; initialization refused')
            sha = commit_state(initialize)
            result = push(remote, sha)
            if result.returncode:
                raise CounterError('Initialization not confirmed; inspect remote state')
            print(f'Initialized counter at {initialize}', file=sys.stderr)
            return
        for attempt in range(attempts):
            before = remote_head(remote)
            if before is None:
                raise CounterError('Counter not initialized; refusing to build')
            git('fetch', '--no-tags', '--no-write-fetch-head', remote, f'+{REF}:{temp}')
            parent = git('rev-parse', temp).stdout.strip()
            last = read_state(parent)
            if last >= MAX_BUILD:
                raise CounterError('Android versionCode limit reached')
            number = last + 1
            sha = commit_state(number, parent)
            result = push(remote, sha)
            if not result.returncode:
                print(number)
                return
            after = remote_head(remote)
            if after is None or after == parent:
                raise CounterError('Reservation failed without a confirmed concurrent update: '
                                   + result.stderr.strip())
            # Never reuse a possibly consumed number after an ambiguous push.
            print('Concurrent or ambiguous update; retrying reservation', file=sys.stderr)
            time.sleep(min(0.25 * (attempt + 1), 2))
        raise CounterError('Reservation retry limit reached')
    finally:
        git('update-ref', '-d', temp, check=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--remote', default='origin')
    parser.add_argument('--initialize', type=int, metavar='LAST_USED')
    parser.add_argument('--attempts', type=int, default=8)
    args = parser.parse_args()
    if args.initialize is not None and not MIN_BUILD <= args.initialize <= MAX_BUILD:
        parser.error('Invalid initial counter')
    if not 1 <= args.attempts <= 30:
        parser.error('Attempts must be between 1 and 30')
    try:
        reserve(args.remote, args.initialize, args.attempts)
    except (CounterError, OSError, ValueError) as exc:
        print(f'STOP: {exc}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
