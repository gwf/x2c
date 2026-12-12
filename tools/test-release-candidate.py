#!/usr/bin/env python3
"""Focused, offline release transport checks. Not an ordinary build gate."""
import argparse
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    'candidate', Path(__file__).with_name('release-candidate.py'))
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)


class StagingAPI(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        path = Path(__file__).resolve().parents[1] / 'etc/release/deploy-staging.py'
        spec = importlib.util.spec_from_file_location('deploy_staging', path)
        cls.deploy = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.deploy)

    def test_transient_blob_failure_retries_with_stderr(self):
        failed = subprocess.CompletedProcess(['gh'], 1, '', 'gh: Bad Gateway (HTTP 502)\n')
        success = subprocess.CompletedProcess(['gh'], 0, '{"sha":"blob"}', '')
        errors = io.StringIO()
        with patch.object(subprocess, 'run', side_effect=[failed, success]), \
             patch.object(self.deploy.time, 'sleep') as sleep, contextlib.redirect_stderr(errors):
            self.assertEqual(self.deploy.api('repos/r/git/blobs', 'POST', {'content': 'x'}),
                             {'sha': 'blob'})
        sleep.assert_called_once_with(1)
        self.assertEqual(errors.getvalue(), failed.stderr)

    def test_retry_bound_and_single_dispatch(self):
        failure = subprocess.CompletedProcess(['gh'], 1, '', 'gh: Bad Gateway (HTTP 502)\n')
        for path, method, count in [('git/blobs', 'POST', 4), ('actions/dispatches', 'POST', 1),
                                    ('git/refs/heads/main', 'PATCH', 1)]:
            with self.subTest(path=path), patch.object(subprocess, 'run', return_value=failure) as run, \
                 patch.object(self.deploy.time, 'sleep'), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(subprocess.CalledProcessError):
                    self.deploy.api('repos/r/' + path, method, {'value': 'x'})
                self.assertEqual(run.call_count, count)


class Candidates(unittest.TestCase):
    verifier = Path(__file__).resolve().parents[1] / 'etc/release/verify-live.py'

    def test_live_verifier_starts_outside_tools_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            result = subprocess.run([sys.executable, '-I', str(self.verifier), '--help'],
                                    cwd=directory, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('--identity', result.stdout)

    def test_live_app_packaging_by_release_version(self):
        spec = importlib.util.spec_from_file_location('live', self.verifier)
        live = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(live)
        prefix = self.directory
        live.verify_app_packaging(prefix, '0.9.0')
        live.verify_app_packaging(prefix, '0.16.3')
        tool = prefix / 'bin/x2c-app-package'
        support = prefix / 'etc/app-support.js'
        tool.parent.mkdir()
        support.parent.mkdir()
        tool.write_text('#!/bin/sh\ntest "$*" = --help\n')
        tool.chmod(0o755)
        with self.assertRaises(AssertionError):
            live.verify_app_packaging(prefix, '0.17.0')
        support.touch()
        live.verify_app_packaging(prefix, '0.17.0')
        tool.unlink()
        with self.assertRaises(FileNotFoundError):
            live.verify_app_packaging(prefix, '0.17.0')

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.candidate = self.directory / 'candidate'
        self.candidate.mkdir()
        self.manifest = {
            'schema': 1, 'source_repository': 'gwf/x2c',
            'source_sha': 'a' * 40, 'workflow_sha': 'b' * 40,
            'version': '1.2.3', 'run_id': '123', 'attempt': '1',
            'identity': 'candidate-' + 'a' * 40 + '-123-1'}
        rows = ['# x2c package index for x2c 1.2.3',
                '# name version kind platform url sha256']
        for name in sorted(c.inventory('1.2.3')):
            path = self.candidate / name
            if not name.endswith('.sha256'):
                path.write_bytes(name.encode())
        for name in sorted(c.inventory('1.2.3')):
            path = self.candidate / name
            if name.endswith('.sha256'):
                archive = name.removesuffix('.sha256')
                path.write_text(c.digest(self.candidate / archive) + '  ' + archive + '\n')
            if name.endswith('-native.tar.gz'):
                pkg, platform = name.removesuffix('-native.tar.gz').split('-', 1)
                rows.append(f'{pkg} 1 bundle {platform} '
                            f'{c.base(self.manifest, "staging")}/{name} {c.digest(path)}')
        text = '\n'.join(rows) + '\n'
        (self.candidate / 'index-staging.txt').write_text(text)
        (self.candidate / 'index-production.txt').write_text(c.index_variant(
            text, c.base(self.manifest, 'staging'), c.base(self.manifest, 'production')))
        self.freeze()

    def freeze(self):
        self.manifest['assets'] = {
            p.name: {'sha256': c.digest(p), 'size': p.stat().st_size}
            for p in sorted(self.candidate.iterdir()) if p.name != 'candidate.json'}
        (self.candidate / 'candidate.json').write_text(json.dumps(self.manifest))

    def sites(self):
        for destination in c.SITES:
            site = self.directory / destination
            site.mkdir()
            (site / 'index.html').write_text('<html>selected source</html>')
            installer = Path(__file__).resolve().parents[1] / 'site/public/install.sh'
            (site / 'install.sh').write_text(installer.read_text())
            c.site(argparse.Namespace(candidate=self.candidate,
                                      destination=destination, site_dir=site))

    def test_complete_candidate_and_promotion_bytes(self):
        self.assertEqual(c.verify(self.candidate)['identity'], self.manifest['identity'])
        self.sites()
        c.receipt(argparse.Namespace(candidate=self.candidate, destination='staging',
                                    run_url='https://github.com/gwf/x2c/actions/runs/123'))
        _, files = c.assets(self.candidate, 'production')
        self.assertEqual(c.digest(files['x2c-1.2.3-linux-x86_64.tar.gz']),
                         self.manifest['assets']['x2c-1.2.3-linux-x86_64.tar.gz']['sha256'])
        self.assertIn('/v1.2.3/', files['index.txt'].read_text())
        staging = (self.directory / 'staging/install.sh').read_text()
        self.assertIn('${release_tag:-' + self.manifest['identity'] + '}', staging)
        self.assertIn('gwf/x2c-staging/releases/download', staging)

    def test_missing_archive_blocks_promotion(self):
        (self.candidate / 'torch-linux-x86_64-native.tar.gz').unlink()
        with self.assertRaisesRegex(ValueError, 'missing regular asset'):
            c.verify(self.candidate)

    def test_book_pdf_is_preserved_in_sites_and_release(self):
        book = self.candidate / 'x2c-book.pdf'
        book.write_bytes(b'%PDF-1.7\nrelease book\n%%EOF\n')
        self.freeze()
        self.sites()
        c.receipt(argparse.Namespace(candidate=self.candidate, destination='staging',
                                    run_url='https://github.com/gwf/x2c/actions/runs/123'))
        for destination in c.SITES:
            _, files = c.assets(self.candidate, destination)
            self.assertEqual(files['x2c-book.pdf'].read_bytes(), book.read_bytes())
            self.assertEqual((self.directory / destination / 'x2c-book.pdf').read_bytes(),
                             book.read_bytes())
        book.write_bytes(b'changed book')
        with self.assertRaisesRegex(ValueError, 'mismatch'):
            c.verify(self.candidate)

    def test_same_version_changed_bytes_are_not_accepted(self):
        (self.candidate / 'x2c-1.2.3-linux-x86_64.tar.gz').write_bytes(b'other candidate')
        with self.assertRaisesRegex(ValueError, 'mismatch'):
            c.verify(self.candidate)

    def test_wrong_candidate_selection(self):
        with self.assertRaisesRegex(ValueError, 'selected candidate'):
            c.verify(self.candidate, expected_identity='candidate-' + 'a' * 40 + '-124-1')

    def test_production_fallback_index_rejected(self):
        path = self.candidate / 'index-staging.txt'
        path.write_text(path.read_text().replace('gwf/x2c-staging', 'gwf/x2c'))
        self.freeze()
        with self.assertRaisesRegex(ValueError, 'index URL'):
            c.verify(self.candidate)

    def test_missing_matrix_in_manifest_rejected(self):
        del self.manifest['assets']['blis-linux-aarch64-native.tar.gz']
        (self.candidate / 'candidate.json').write_text(json.dumps(self.manifest))
        with self.assertRaisesRegex(ValueError, 'complete release matrix'):
            c.verify(self.candidate)

    def test_unsafe_manifest_name_rejected(self):
        self.manifest['assets']['../escape'] = {'size': 0, 'sha256': ''}
        (self.candidate / 'candidate.json').write_text(json.dumps(self.manifest))
        with self.assertRaisesRegex(ValueError, 'unsafe asset'):
            c.verify(self.candidate)

    def test_site_cannot_be_replaced_after_verification(self):
        self.sites()
        with self.assertRaisesRegex(ValueError, 'already frozen'):
            c.site(argparse.Namespace(candidate=self.candidate,
                                      destination='staging', site_dir=self.directory / 'staging'))
        (self.candidate / 'site-staging.tar.gz').write_bytes(b'different site')
        with self.assertRaisesRegex(ValueError, 'site receipt mismatch'):
            c.verify(self.candidate)

    def test_pages_extracts_only_the_retained_site(self):
        self.sites()
        retained = self.directory / 'retained'
        retained.mkdir()
        for name in ('site-production.tar.gz', 'site-production.json',
                     'candidate.json'):
            (retained / name).write_bytes((self.candidate / name).read_bytes())
        public = self.directory / 'public'
        args = argparse.Namespace(candidate=retained,
                                  destination='production', output=public)
        c.extract(args)
        self.assertEqual((public / 'x2c-version.txt').read_text(), '1.2.3\n')
        (retained / 'site-production.tar.gz').write_bytes(b'different site')
        with self.assertRaisesRegex(ValueError, 'site receipt mismatch'):
            c.extract(args)

    def test_self_consistent_replacement_needs_signed_attestation(self):
        name = 'x2c-1.2.3-linux-x86_64.tar.gz'
        (self.candidate / name).write_bytes(b'substituted candidate')
        (self.candidate / (name + '.sha256')).write_text(
            c.digest(self.candidate / name) + '  ' + name + '\n')
        self.freeze()
        self.sites()
        c.receipt(argparse.Namespace(candidate=self.candidate, destination='staging',
            run_url='https://github.com/gwf/x2c/actions/runs/456', attempt='1'))
        error = subprocess.CalledProcessError(1, ['gh', 'attestation', 'verify'])
        with patch.object(c, 'run', side_effect=error):
            with self.assertRaises(subprocess.CalledProcessError):
                c.verify(self.candidate, require_staging=True)

    def test_receipt_retry_preserves_attempts(self):
        self.sites()
        for attempt in ('1', '2'):
            c.receipt(argparse.Namespace(candidate=self.candidate, destination='staging',
                run_url='https://github.com/gwf/x2c/actions/runs/456', attempt=attempt))
        self.assertEqual(len(c.receipts(self.candidate, 'staging')), 2)

    def test_staging_proof_checks_each_attested_manifest(self):
        self.sites()
        with patch.object(c, 'run', return_value='') as run:
            c.proof(self.candidate, 'staging')
        self.assertEqual(run.call_count, 3)
        self.assertEqual(
            [Path(call.args[3]).name for call in run.call_args_list],
            ['candidate.json', 'site-staging.json', 'site-production.json'])
        for call in run.call_args_list:
            self.assertEqual(call.args[:3], ('gh', 'attestation', 'verify'))
            self.assertEqual(call.args[call.args.index('--repo') + 1], 'gwf/x2c')
            self.assertEqual(call.args[call.args.index('--signer-workflow') + 1],
                             'gwf/x2c/.github/workflows/stage.yml@refs/heads/dev')

    def test_restore_proof_never_requires_or_changes_main(self):
        self.sites()
        c.receipt(argparse.Namespace(candidate=self.candidate, destination='production',
            run_url='https://github.com/gwf/x2c/actions/runs/789', attempt='1'))
        with patch.object(c, 'run', return_value=json.dumps({
                'conclusion': 'success', 'event': 'workflow_dispatch',
                'path': '.github/workflows/promote.yml'})) as run:
            c.proof(self.candidate, 'production')
        self.assertEqual(run.call_count, 1)
        self.assertIn('/actions/runs/789/attempts/1', run.call_args.args[-1])

    def test_conflicting_upload_is_never_clobbered(self):
        self.sites()
        name = 'x2c-1.2.3-darwin-arm64.tar.gz'
        calls = []
        def fake_run(*args, **kwargs):
            calls.append(args)
            if args[:3] == ('gh', 'release', 'view'):
                return json.dumps({'assets': [{'name': name}, {'name': 'candidate.json'}]})
            if args[:3] == ('gh', 'release', 'download'):
                selected = args[args.index('--pattern') + 1]
                if selected == 'candidate.json':
                    (Path(args[-1]) / selected).write_bytes(
                        (self.candidate / selected).read_bytes())
                else:
                    (Path(args[-1]) / selected).write_bytes(b'conflicting existing bytes')
            return ''
        with patch.object(c, 'run', side_effect=fake_run), \
                patch.object(c.subprocess, 'run') as probe:
            probe.return_value.returncode = 0
            with self.assertRaisesRegex(ValueError, 'refusing to replace published asset'):
                c.publish(argparse.Namespace(candidate=self.candidate,
                          repository='gwf/x2c-staging', destination='staging'))
        self.assertFalse(any('--clobber' in call for call in calls))
        self.assertFalse(any(call[:3] == ('gh', 'release', 'edit') for call in calls))

    def created_release(self, destination, repository):
        self.sites()
        calls = []
        def fake_run(*args, **kwargs):
            calls.append(args)
            if args[:3] == ('gh', 'release', 'view'):
                raise ValueError('stop after create')
            return ''
        with patch.object(c, 'run', side_effect=fake_run), \
                patch.object(c, 'guard'), \
                patch.object(c, 'verify', return_value=self.manifest), \
                patch.object(c.subprocess, 'run') as probe:
            probe.return_value.returncode = 1
            with self.assertRaisesRegex(ValueError, 'stop after create'):
                c.publish(argparse.Namespace(candidate=self.candidate,
                          repository=repository, destination=destination))
        return calls[0]

    def test_production_release_is_titled_with_the_version(self):
        create = self.created_release('production', 'gwf/x2c')
        self.assertEqual(create[3], 'v1.2.3')
        self.assertEqual(create[create.index('--title') + 1], 'x2c 1.2.3')
        notes = create[create.index('--notes') + 1]
        self.assertIn('https://x2c-lang.dev/docs/reference/release-notes.html', notes)
        self.assertIn('install.sh | sh -s -- --version 1.2.3', notes)
        self.assertIn('Source gwf/x2c@', notes)

    def test_staging_release_is_titled_with_its_tag(self):
        create = self.created_release('staging', 'gwf/x2c-staging')
        tag = self.manifest['identity']
        self.assertEqual(create[3], tag)
        self.assertEqual(create[create.index('--title') + 1], tag)
        self.assertTrue(create[create.index('--notes') + 1].startswith('Source gwf/x2c@'))


if __name__ == '__main__':
    unittest.main()
