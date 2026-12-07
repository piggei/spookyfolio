#!/usr/bin/env python3
import concurrent.futures
import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).with_name('reserve-android-build.py').resolve()


class CounterTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = pathlib.Path(self.tmp.name)
        self.remote = root / 'remote.git'
        self.clients = [root / f'client-{i}' for i in range(5)]
        subprocess.run(['git', 'init', '--bare', '-q', str(self.remote)], check=True)
        for client in self.clients:
            subprocess.run(['git', 'init', '-q', str(client)], check=True)
            self.git(client, 'remote', 'add', 'origin', str(self.remote))

    def git(self, cwd, *args):
        return subprocess.check_output(['git', *args], cwd=cwd, text=True).strip()

    def invoke(self, i=0, *args):
        return subprocess.run([sys.executable, str(SCRIPT), *args], cwd=self.clients[i],
                              capture_output=True, text=True)

    def init(self):
        result = self.invoke(0, '--initialize', '39')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_missing_ref_and_duplicate_init(self):
        self.assertNotEqual(self.invoke().returncode, 0)
        self.init()
        self.assertNotEqual(self.invoke(0, '--initialize', '39').returncode, 0)
        self.assertEqual(self.invoke().stdout.strip(), '40')
        self.assertEqual(self.invoke().stdout.strip(), '41')

    def test_concurrent_reservations(self):
        self.init()
        with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
            results = list(pool.map(self.invoke, range(5)))
        for result in results:
            self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(sorted(int(r.stdout) for r in results), list(range(40, 45)))
        self.assertEqual(self.git(self.remote, 'rev-list', '--count', 'build-state/android'), '6')
        self.assertEqual(self.git(self.remote, 'show', 'build-state/android:last-build.txt'), '44')
        for client in self.clients:
            self.assertEqual(self.git(client, 'for-each-ref', 'refs/spookyfolio-counter'), '')

    def test_exhausted(self):
        self.assertEqual(self.invoke(0, '--initialize', '2100000000').returncode, 0)
        self.assertNotEqual(self.invoke().returncode, 0)

    def test_mismatched_remote(self):
        self.init()
        self.git(self.clients[0], 'remote', 'set-url', '--push', 'origin', '/nonexistent')
        self.assertNotEqual(self.invoke().returncode, 0)


if __name__ == '__main__':
    unittest.main()
