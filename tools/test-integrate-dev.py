#!/usr/bin/env python3
"""Optional offline integration probes; never part of a Make gate.

Run tools/test-integrate-dev.py. Every remote, PR, gate and compiler operation
is disposable or stubbed. Git's real merges, ancestry and pushes are retained.
"""
from __future__ import annotations

import argparse
import datetime as dt
import fcntl
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

TOOL_ROOT = Path(__file__).resolve().parent.parent

GH = r'''#!/usr/bin/env python3
import json, os, re, subprocess, sys, time
from pathlib import Path
path = Path(os.environ['PROBE_STATE'])
s = json.loads(path.read_text())
a = sys.argv[1:]
blocking = os.environ.get('PROBE_GH_BLOCK')
if blocking and any(blocking in arg for arg in a):
    with Path(os.environ['PROBE_BLOCK_TRACE']).open('a') as trace:
        trace.write('gh ' + blocking + '\n')
    if os.environ.get('PROBE_BLOCK_CHILD'):
        subprocess.Popen([sys.executable,'-c','import time; time.sleep(2)'])
    time.sleep(2)
if os.environ.get('PROBE_IO_DELAY'):
    time.sleep(float(os.environ['PROBE_IO_DELAY']))
s.setdefault('gh_calls', []).append(a)
def done(value):
    path.write_text(json.dumps(s))
    print(json.dumps([value] if '--slurp' in a else value))
    sys.exit(0)
if a[:2] == ['repo', 'view']:
    path.write_text(json.dumps(s))
    print('fixture/x2c' if '--jq' in a else json.dumps({'nameWithOwner':'fixture/x2c'}))
    sys.exit(0)
if not a or a[0] != 'api':
    sys.exit('unexpected gh command: ' + repr(a))
method = 'GET'
for flag in ('--method', '-X'):
    if flag in a: method = a[a.index(flag)+1]
endpoint = next(x for x in a[1:] if x.startswith('repos/'))
body = {}
if '--input' in a:
    input_file = a[a.index('--input')+1]
    body = json.loads(sys.stdin.read() if input_file == '-' else Path(input_file).read_text())
for i, arg in enumerate(a[:-1]):
    if arg in ('-f','-F','--field','--raw-field'):
        key, value = a[i+1].split('=',1)
        if key == 'labels[]': body.setdefault('labels',[]).append(value)
        else: body[key] = value
        if method == 'GET': method = 'POST'
m = re.search(r'/(?:pulls|issues)/(\d+)', endpoint)
pr = s['pulls'].get(m.group(1)) if m else None
if '/events' in endpoint or '/timeline' in endpoint:
    done(pr.get('events',[]) if pr else [])
if '/labels' in endpoint:
    if endpoint.rstrip('/').endswith('/labels'):
        if method == 'GET': done(pr['labels'] if pr else [])
        if pr:
            for label in body.get('labels',[]):
                if not any(x['name'] == label for x in pr['labels']):
                    pr['labels'].append({'name':label})
                    pr.setdefault('events',[]).append({'event':'labeled','label':{'name':label},'created_at':'2026-01-01T00:00:00Z'})
        done(pr['labels'] if pr else body)
    if method == 'DELETE' and pr:
        label = endpoint.rsplit('/',1)[-1]
        pr['labels'] = [x for x in pr['labels'] if x['name'] != label]
    done({})
if '/pulls' in endpoint:
    if pr:
        if method in ('PATCH','POST'): pr.update(body)
        done(pr)
    done([p for p in s['pulls'].values() if p['state']=='open' and p['base']['ref']=='dev'])
if '/issues' in endpoint and pr:
    if method == 'PATCH': pr.update(body)
    done(pr)
sys.exit('unexpected gh endpoint: ' + endpoint)
'''

GATE = r'''#!/usr/bin/env python3
import hashlib, importlib.util, json, os, subprocess, sys
from pathlib import Path
# integrate-dev imports gate-state's documentation rule from this file;
# serve the implementation under test.
spec = importlib.util.spec_from_file_location('gate_state', os.environ['PROBE_GATE_STATE'])
real = importlib.util.module_from_spec(spec)
spec.loader.exec_module(real)
documentation = real.documentation
def identity(root):
    names = subprocess.check_output(['git','ls-files','-co','--exclude-standard','-z']).split(b'\0')
    h = hashlib.sha256()
    for name in sorted(set(names)):
        if not name: continue
        f = root / os.fsdecode(name)
        h.update(name)
        h.update(str(f.stat().st_mode).encode())
        h.update(f.read_bytes())
    return h.hexdigest()
def main():
    root = Path.cwd()
    p = Path(os.environ['PROBE_STATE'])
    s = json.loads(p.read_text())
    receipt = root / 'debug' / 'probe-receipt.json'
    command, target = sys.argv[1:3]
    if command == 'check':
        sys.exit(0 if receipt.exists() and json.loads(receipt.read_text()) == {'target':target,'identity':identity(root)} else 1)
    if receipt.exists() and json.loads(receipt.read_text()) == {'target':target,'identity':identity(root)}:
        print('valid'); sys.exit(0)
    s.setdefault('gates',[]).append({'target':target,'root':str(root)})
    mode = s.get('gate_failure')
    if target == 'agent-pr-check':
        files = sorted((root/'src').glob('*.x'))
        (root/'bootstrap'/'src'/'compiled.c').write_text('generated: ' + '|'.join(f.read_text() for f in files))
        if s.get('module_header'):
            header = root/'bootstrap'/'src'/'module'/'module.h'
            header.parent.mkdir(exist_ok=True)
            header.write_text('generated forwarding header\n')
    if s.get('advance_on_gate'):
        subprocess.check_call(['git','--git-dir',s['remote'],'update-ref','refs/heads/dev',s.pop('advance_on_gate')])
    if mode == 'ordinary' or mode == 'bootstrap_once':
        if mode == 'bootstrap_once': s.pop('gate_failure')
        p.write_text(json.dumps(s))
        print(s.get('gate_error', '[stage-diff-0] Error')
              if mode == 'bootstrap_once' else 'fixture test failure')
        sys.exit(1)
    if s.get('authored_mutation'):
        (root/'src'/'surprise.x').write_text('unreviewed mutation\n')
    receipt.parent.mkdir(exist_ok=True)
    receipt.write_text(json.dumps({'target':target,'identity':identity(root)}))
    p.write_text(json.dumps(s))
    print('valid')
if __name__ == '__main__':
    main()
'''

MAKE = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
p=Path(os.environ['PROBE_STATE']); s=json.loads(p.read_text())
s.setdefault('makes',[]).append({'args':sys.argv[1:],'root':str(Path.cwd())})
p.write_text(json.dumps(s))
if 'doc-generate' in sys.argv:
    for name in ('llms.txt','llms-full.txt'):
        path=Path('site/public')/name; path.parent.mkdir(parents=True,exist_ok=True)
        path.write_text('generated documentation\n')
if 'build-safe' in sys.argv or 'build' in sys.argv:
    binary=Path('builds/0/x2c'); binary.parent.mkdir(parents=True,exist_ok=True)
    binary.write_text('#!/bin/sh\nexit 0\n'); binary.chmod(0o755)
'''


class IntegrationProbe(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='x2c-integration-probe-')
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name)
        self.root = self.directory / 'plain-checkout'
        self.remote = self.directory / 'remote.git'
        self.bin = self.directory / 'bin'
        self.bin.mkdir()
        self.state_path = self.directory / 'github.json'
        self.state_path.write_text(json.dumps({'pulls':{},'remote':str(self.remote)}))
        self.env = dict(os.environ, PATH=str(self.bin)+os.pathsep+os.environ['PATH'],
                        PROBE_STATE=str(self.state_path), GIT_TERMINAL_PROMPT='0',
                        PROBE_GATE_STATE=str(TOOL_ROOT/'tools'/'gate-state.py'),
                        GIT_AUTHOR_NAME='Fixture', GIT_AUTHOR_EMAIL='fixture@example.invalid',
                        GIT_COMMITTER_NAME='Fixture', GIT_COMMITTER_EMAIL='fixture@example.invalid')
        self.write(self.bin/'gh', GH, executable=True)
        self.write(self.bin/'make', MAKE, executable=True)
        git_binary = shutil.which('git')
        git_wrapper = ('#!/usr/bin/env python3\n'
                       'import json, os, sys, time\nfrom pathlib import Path\n'
                       "blocking=os.environ.get('PROBE_GIT_BLOCK')\n"
                       "if blocking and blocking in sys.argv[1:]:\n"
                       "    with Path(os.environ['PROBE_BLOCK_TRACE']).open('a') as trace: trace.write('git '+blocking+'\\n')\n"
                       "    time.sleep(2)\n"
                       "p=Path(os.environ['PROBE_STATE']); s=json.loads(p.read_text())\n"
                       "s.setdefault('git_calls',[]).append(sys.argv[1:])\n"
                       'p.write_text(json.dumps(s))\n'
                       f'os.execv({git_binary!r}, [{git_binary!r}, *sys.argv[1:]])\n')
        self.write(self.bin/'git', git_wrapper, executable=True)
        self.command(['git','init','--bare',str(self.remote)], cwd=self.directory)
        self.command(['git','init','-b','dev',str(self.root)], cwd=self.directory)
        self.git('config','user.name','Fixture')
        self.git('config','user.email','fixture@example.invalid')
        self.git('remote','add','origin',str(self.remote))
        for name in ('integrate-dev.py','agent_context.py','land-dev','hooks/pre-push'):
            source = TOOL_ROOT/'tools'/name
            self.assertTrue(source.exists(), f'missing implementation tool: {source}')
            dest = self.root/'tools'/name
            dest.parent.mkdir(parents=True,exist_ok=True)
            shutil.copy2(source,dest)
        self.write(self.root/'tools'/'gate-state.py',GATE,executable=True)
        shutil.copy2(TOOL_ROOT/'.gitignore',self.root/'.gitignore')
        self.write(self.root/'src'/'baseline.x','baseline\n')
        self.write(self.root/'bootstrap'/'src'/'compiled.c','seed\n')
        self.write(self.root/'docs'/'guide.md','old guide\n')
        (self.root/'include').mkdir()
        shutil.copy2(TOOL_ROOT/'include'/'.gitignore',
                     self.root/'include'/'.gitignore')
        self.git('add','.')
        self.git('commit','-qm','fixture baseline')
        self.base = self.git('rev-parse','HEAD').stdout.strip()
        self.git('push','-q','origin','HEAD:refs/heads/dev')
        self.cli('context','--role','integrator','--delivery','direct')

    @staticmethod
    def write(path, content, executable=False):
        path.parent.mkdir(parents=True,exist_ok=True)
        path.write_text(content)
        if executable: path.chmod(0o755)

    def command(self,args,cwd=None,ok=True,input=None):
        result=subprocess.run(args,cwd=cwd or self.root,env=self.env,input=input,
                              text=True,capture_output=True,timeout=30)
        if ok: self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        return result

    def git(self,*args,ok=True,cwd=None):
        return self.command(['git',*args],cwd=cwd,ok=ok)

    def cli(self,*args,ok=True):
        return self.command([sys.executable,str(self.root/'tools'/'integrate-dev.py'),
                         '--root',str(self.root),*map(str,args)],ok=ok)

    def state(self,**changes):
        value=json.loads(self.state_path.read_text())
        if changes:
            value.update(changes)
            self.state_path.write_text(json.dumps(value))
        return value

    def pr(self,number,path=None,content=None,base=None,depends=(),ready=True,
           contact=None):
        self.git('checkout','-q','-B',f'work-{number}',base or self.base)
        self.write(self.root/(path or f'src/change-{number}.x'),content or f'change {number}\n')
        self.git('add','.')
        self.git('commit','-qm',f'fixture change {number}')
        head=self.git('rev-parse','HEAD').stdout.strip()
        self.git('push','-q','origin',f'HEAD:refs/pull/{number}/head')
        self.git('checkout','-q','dev')
        metadata={'version':1,'base':base or self.base,'head':head,
                  'dependencies':[{'pr':n,'head':h} for n,h in depends],
                  'evidence':[{'command':'fixture focused check','result':'passes'}],'notes':''}
        if contact is not None: metadata['contact']=contact
        body='Authored explanation.\n<!-- x2c-integration:start -->\n```json\n'+json.dumps(metadata)+'\n```\n<!-- x2c-integration:end -->\n'
        pull={'number':number,'state':'open','draft':False,'body':body,
              'html_url':f'https://example.invalid/fixture/x2c/pull/{number}',
              'head':{'sha':head,'ref':f'work-{number}','repo':{'full_name':'fixture/x2c'}},
              'base':{'sha':self.base,'ref':'dev','repo':{'full_name':'fixture/x2c'}},
              'labels':[{'name':'integration-ready'}] if ready else [],
              'events':[{'event':'labeled','label':{'name':'integration-ready'},
                         'created_at':'2026-01-01T00:00:00Z'}] if ready else []}
        s=self.state(); s['pulls'][str(number)]=pull
        self.state_path.write_text(json.dumps(s))
        return head

    def record(self,batch=None):
        paths=sorted((self.root/'debug'/'integration').glob('*/batch.json'))
        self.assertTrue(paths,'prepare must retain a batch record')
        for path in paths:
            value=json.loads(path.read_text())
            if batch is None or value['id']==batch:
                return {**value,'_path':str(path)}
        self.fail(f'missing batch record: {batch}')

    def prepare(self,*args):
        result=self.cli('prepare','--flush',*args)
        record=json.loads(result.stdout)
        self.assertEqual(record['state'],'review',result.stdout)
        return record['id']

    def checkout(self,record):
        return Path(record['worktree'])

    def tip(self):
        return self.git('--git-dir',str(self.remote),'rev-parse','refs/heads/dev').stdout.strip()

    def assert_ancestor(self,revision):
        self.git('--git-dir',str(self.remote),'merge-base','--is-ancestor',revision,self.tip())

    def land(self,batch):
        result=self.cli('land',batch)
        value=json.loads(result.stdout)
        if value['state'] != 'gated':
            logs='\n'.join(Path(a['log']).read_text() for a in value['attempts'])
            self.fail(result.stdout+'\n'+logs)
        result=self.cli('land',batch,'--publish')
        self.assertEqual(json.loads(result.stdout)['state'],'landed',result.stdout)

    def exclusions(self, *numbers):
        path = self.root / 'debug' / 'exclusions.json'
        pulls = self.state()['pulls']
        entries = []
        for item in numbers:
            number, head = item if isinstance(item, tuple) else (
                item, pulls[str(item)]['head']['sha'])
            entries.append({'number': number, 'head': head,
                            'reason': f'fixture reproduced blocker in PR {number}'})
        self.write(path, json.dumps(entries))
        return str(path)

    def test_gate_requires_complete_selection_including_late_arrivals(self):
        self.pr(1)
        batch = self.prepare()
        self.pr(2)
        result = self.cli('land', batch, ok=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('exclusions', result.stderr)
        self.assertEqual(self.state().get('gates', []), [])
        self.assertEqual(self.state().get('makes', []), [])
        decision = self.record(batch)['selection']
        self.assertEqual([e['number'] for e in decision['excluded']], [2])
        self.cli('land', batch, '--exclude-file', self.exclusions(2))
        self.assertEqual(self.record(batch)['state'], 'gated')
        self.pr(3)
        self.cli('land', batch)
        self.cli('land', batch, '--publish')
        self.assertEqual(len(self.state()['gates']), 1)

    def test_selection_cannot_hide_parked_peers_or_use_stale_exclusions(self):
        self.pr(1)
        parked = self.prepare()
        self.cli('park', parked)
        self.pr(2)
        batch = self.prepare()
        self.assertNotEqual(self.cli('land', batch, ok=False).returncode, 0)
        self.assertEqual(self.state().get('gates', []), [])
        path = self.exclusions(1)
        values = json.loads(Path(path).read_text())
        values[0]['head'] = '0' * 40
        self.write(Path(path), json.dumps(values))
        self.assertNotEqual(self.cli('land', batch, '--exclude-file', path,
                                    ok=False).returncode, 0)
        self.cli('land', batch, '--exclude-file', self.exclusions(1))
        self.assertEqual(self.record(batch)['state'], 'gated')

    def test_release_requires_whole_unaffected_set_and_dependency_closure(self):
        first = self.pr(1)
        self.pr(2, base=first, depends=[(1, first)])
        self.pr(3)
        batch = self.prepare()
        self.cli('park', batch)
        before = self.record(batch)
        self.assertNotEqual(self.cli('release', batch, '--prs', 1,
                                    ok=False).returncode, 0)
        self.assertEqual(self.record(batch), before)
        self.assertNotEqual(self.cli('release', batch, '--prs', 2, 3,
                                    '--exclude-file', self.exclusions(1),
                                    ok=False).returncode, 0)
        self.cli('release', batch, '--prs', 1, 2,
                 '--exclude-file', self.exclusions(3))
        self.pr(4)
        combined = self.prepare()
        self.assertEqual([e['number'] for e in self.record(combined)['prs']], [1, 2, 4])
        self.land(combined)
        self.assertEqual(len(self.state()['gates']), 1)

    def test_post_gate_commit_failure_recovers_without_build_or_receipt(self):
        self.pr(1)
        batch = self.prepare()
        candidate = self.checkout(self.record(batch))
        helper = candidate / 'tools' / 'land-dev'
        helper.write_text(helper.read_text().replace(
            'import sys\n', 'import sys\nif "--recover-reviewed" in sys.argv: sys.exit(2)\n'))
        self.git('add', 'tools/land-dev', cwd=candidate)
        self.git('commit', '-qm', 'fixture older candidate helper', cwd=candidate)
        hooks = self.directory / 'commit-hooks'
        hooks.mkdir()
        shutil.copy2(candidate / 'tools' / 'hooks' / 'pre-push', hooks / 'pre-push')
        hook = hooks / 'pre-commit'
        self.write(hook, '#!/bin/sh\nif git diff --cached --name-only | '
                   'grep -q bootstrap; then exit 1; fi\n', executable=True)
        self.git('config', 'core.hooksPath', str(hooks))
        failed = self.cli('land', batch, ok=False)
        self.assertNotEqual(failed.returncode, 0)
        self.assertEqual(self.record(batch)['state'], 'needs-attention')
        self.assertFalse((candidate / 'debug' / 'land-dev-review.json').exists())
        before = self.state()
        hook.unlink()
        self.cli('land', batch)
        self.assertEqual(self.record(batch)['state'], 'gated')
        self.assertEqual(self.state()['makes'], before['makes'])
        self.assertEqual(self.state()['gates'], before['gates'])
        self.cli('land', batch, '--publish')

    def test_retirement_is_explicit_and_preserves_records_and_proof(self):
        self.pr(1)
        batch = self.prepare()
        self.assertNotEqual(self.cli('retire', batch, '--reason', 'complete',
                                    ok=False).returncode, 0)
        self.land(batch)
        record = self.record(batch)
        candidate = self.checkout(record)
        self.cli('retire', batch, '--reason', 'published')
        self.assertTrue(candidate.exists())
        self.cli('retire', batch, '--reason', 'published', '--apply')
        self.assertFalse(candidate.exists())
        self.assertTrue(Path(record['_path']).exists())
        self.assertTrue((Path(record['_path']).parent / 'candidate.bundle').exists())
        self.assertTrue((Path(record['_path']).parent / 'retained-debug' /
                         'land-dev-review.json').exists())
        self.assertTrue(self.record(batch)['retired_at'])
        self.assertEqual(len(self.state()['gates']), 1)

    def test_retirement_accepts_real_build_products(self):
        self.pr(1)
        batch = self.prepare()
        self.land(batch)
        candidate = self.checkout(self.record(batch))
        for name in ('bootstrap/src/compiled.o', 'bootstrap/lib/libx2c.a',
                     'bootstrap/src/x2c', 'bin/x2c-bootstrap',
                     'bin/x2c-codex_test', 'bin/x2c-feature+test',
                     'bin/x2c-feature@test', 'unittest/test-all',
                     'unittest/build/test-all.o',
                     'unittest/build/source "quote\\ and space/test.x',
                     'examples/build/foreach/foreach',
                     'examples/packages/greet/builds/libgreet.a'):
            self.write(candidate / name, 'generated build product\n')
        (candidate / 'bin/x2c').symlink_to('x2c-feature+test')
        self.write(candidate / 'lib/example.x', 'runtime source\n')
        self.write(candidate / 'bootstrap/lib/example.h', 'header\n')
        self.git('add', 'lib/example.x', 'bootstrap/lib/example.h', cwd=candidate)
        self.git('commit', '-qm', 'fixture runtime header', cwd=candidate)
        self.git('push', 'origin', 'HEAD:refs/heads/dev', cwd=candidate)
        for name, target in (
                ('example.x', '../../lib/example.x'),
                ('example.h', '../../builds/0/lib/example.h')):
            link = candidate / 'include/x2c' / name
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(target)
        self.cli('retire', batch, '--reason', 'published', '--apply')
        self.assertFalse(candidate.exists())

    def test_retirement_preserves_unexpected_build_tree_files_and_links(self):
        self.pr(1)
        batch = self.prepare()
        self.land(batch)
        candidate = self.checkout(self.record(batch))
        self.write(candidate / 'bin/x2c-feature+test', 'generated compiler\n')
        self.write(self.root / '.git' / 'info' / 'exclude', 'bin/private-note\n')
        for name, target in (('bootstrap/src/private.o', None),
                             ('include/x2c/private.h', '../../private-note'),
                             ('bin/x2c', '../private-note'),
                             ('bin/x2c', '../bin/x2c-feature+test'),
                             ('bin/private-note', None)):
            path = candidate / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if target:
                path.symlink_to(target)
            else:
                path.write_text('unrelated ignored file\n')
            result = self.cli('retire', batch, '--reason', 'done',
                              '--apply', ok=False)
            self.assertIn('ignored files', result.stderr)
            self.assertTrue(candidate.exists())
            path.unlink()

    def test_retirement_refuses_unique_repairs_and_unclassified_ignored_files(self):
        self.pr(1)
        batch = self.prepare()
        self.land(batch)
        candidate = self.checkout(self.record(batch))
        self.write(self.root / '.git' / 'info' / 'exclude', 'private-note\n')
        self.write(candidate / 'private-note', 'retained personal note\n')
        result = self.cli('retire', batch, '--reason', 'done', '--apply', ok=False)
        self.assertIn('ignored files', result.stderr)
        (candidate / 'private-note').unlink()
        self.write(candidate / 'src' / 'repair.x', 'unpublished repair\n')
        self.git('add', '.', cwd=candidate)
        self.git('commit', '-qm', 'fixture private repair', cwd=candidate)
        result = self.cli('retire', batch, '--reason', 'done', '--apply', ok=False)
        self.assertIn('unique unpublished', result.stderr)
        self.assertTrue(candidate.exists())

    def test_superseded_failure_retires_only_after_explicit_history_archival(self):
        self.pr(1)
        failed = self.prepare()
        candidate = self.checkout(self.record(failed))
        self.write(candidate / 'src' / 'repair.x', 'unique failed-candidate repair\n')
        self.git('add', '.', cwd=candidate)
        self.git('commit', '-qm', 'fixture retained repair', cwd=candidate)
        repair = self.git('rev-parse', 'HEAD', cwd=candidate).stdout.strip()
        self.cli('park', failed)
        # Emulate GitHub replacing the PR ref after an author rewrites its branch.
        self.git('--git-dir', str(self.remote), 'update-ref', '-d', 'refs/pull/1/head')
        self.pr(1, content='replacement implementation\n')
        replacement = self.prepare()
        self.land(replacement)
        arguments = ['retire', failed, '--reason', 'superseded by repaired submission',
                     '--replacement', replacement, '--apply']
        self.assertNotEqual(self.cli(*arguments, ok=False).returncode, 0)
        self.cli(*arguments, '--archive-repairs')
        self.assertFalse(candidate.exists())
        record = self.record(failed)
        bundle = Path(record['_path']).parent / 'candidate.bundle'
        archived = self.directory / 'archived-candidate'
        self.command(['git', 'clone', '--branch', record['branch'], str(bundle),
                      str(archived)], cwd=self.directory)
        self.assertEqual(self.git('rev-parse', 'HEAD', cwd=archived).stdout.strip(), repair)
        self.assertTrue((archived / 'src' / 'repair.x').exists())

    def test_malformed_exclusions_fail_without_traceback_or_gate(self):
        self.pr(1)
        batch = self.prepare()
        path = self.root / 'debug' / 'invalid-exclusions.json'
        self.write(path, '[null]')
        result = self.cli('land', batch, '--exclude-file', path, ok=False)
        self.assertIn('each exclusion', result.stderr)
        self.assertNotIn('Traceback', result.stderr)
        self.assertEqual(self.state().get('gates', []), [])

    def test_context_preserves_conflicting_hooks_path(self):
        self.git('config','core.hooksPath','custom-hooks')
        result=self.cli('context','--role','individual','--delivery','direct',
                        ok=False)
        self.assertEqual(result.returncode,1,result.stdout+result.stderr)
        self.assertIn('conflicting core.hooksPath',result.stderr)
        self.assertEqual(self.git('config','--get','core.hooksPath').stdout.strip(),
                         'custom-hooks')

    def test_context_accepts_shared_hook_and_uses_pushing_worktree_policy(self):
        shared=self.directory/'common-hooks'
        shared.mkdir()
        hook=shared/'pre-push'
        shutil.copy2(self.root/'tools'/'hooks'/'pre-push',hook)
        self.git('config','core.hooksPath',str(shared))
        self.cli('context','--role','worker','--delivery','private')
        self.assertEqual(self.git('config','--get','core.hooksPath').stdout.strip(),
                         str(shared))
        result=self.command([str(hook)],input=(
            f'refs/heads/work {self.base} refs/heads/dev {self.base}\n'),ok=False)
        self.assertEqual(result.returncode,1,result.stderr)
        self.cli('context','--role','orchestrator','--delivery','direct')
        result=self.command([str(hook)],input=(
            f'refs/heads/work {self.base} refs/heads/dev {self.base}\n'))
        self.assertEqual(result.returncode,0,result.stderr)

    def test_context_refuses_changed_or_nonexecutable_shared_hook(self):
        shared=self.directory/'common-hooks'
        shared.mkdir()
        hook=shared/'pre-push'
        original=(self.root/'tools'/'hooks'/'pre-push').read_text()
        self.git('config','core.hooksPath',str(shared))
        for body,mode in [(original+'exit 0\n',0o755),(original,0o644)]:
            with self.subTest(mode=mode):
                hook.write_text(body)
                hook.chmod(mode)
                result=self.cli('context','--role','worker','--delivery','private',
                                ok=False)
                self.assertEqual(result.returncode,1,result.stdout+result.stderr)
                self.assertIn('conflicting core.hooksPath',result.stderr)
                self.assertEqual(
                    self.git('config','--get','core.hooksPath').stdout.strip(),
                    str(shared))

    def test_submit_preserves_prose_and_refreshes_readiness(self):
        head=self.pr(1)
        self.git('checkout','-q','work-1')
        self.cli('context','--role','individual','--delivery','pr')
        evidence=self.root/'debug'/'evidence.json'
        self.write(evidence,json.dumps([{'command':'specific fixture check','result':'passes'}]))
        self.cli('submit','--pr','1','--base',self.base,'--evidence-file',evidence)
        state=self.state(); pull=state['pulls']['1']
        self.assertTrue(pull['body'].startswith('Authored explanation.'))
        self.assertEqual(pull['body'].count('<!-- x2c-integration:start -->'),1)
        self.assertIn(head,pull['body'])
        self.assertNotIn('"contact"',pull['body'])
        self.assertEqual(pull['labels'],[{'name':'integration-ready'}])
        calls=state['gh_calls']
        delete=next(i for i,c in enumerate(calls) if 'DELETE' in c)
        patch=next(i for i,c in enumerate(calls) if 'PATCH' in c)
        add=max(i for i,c in enumerate(calls) if 'POST' in c)
        self.assertLess(delete,patch); self.assertLess(patch,add)
        self.assertEqual(state.get('gates',[]),[])

    def test_submit_reads_replaces_and_removes_optional_contact(self):
        head=self.pr(1)
        self.git('checkout','-q','work-1')
        self.cli('context','--role','individual','--delivery','pr')
        evidence=self.root/'debug'/'evidence.json'
        self.write(evidence,json.dumps([{'command':'focused check','result':'pass'}]))
        contact_file=self.root/'debug'/'contact.json'
        contacts=[{'transport':'postbag','bag':'x2c-audit','peer':'author-one'},
                  {'transport':'postbag','bag':'b123456789012345','peer':'a'},
                  None]
        for contact in contacts:
            with self.subTest(contact=contact):
                arguments=['submit','--pr','1','--base',self.base,
                           '--evidence-file',evidence]
                if contact is not None:
                    self.write(contact_file,json.dumps(contact))
                    arguments.extend(['--contact-file',contact_file])
                self.cli(*arguments)
                status=json.loads(self.cli('status').stdout)
                entry=status['ready'][0]
                self.assertEqual(entry['head'],head)
                self.assertEqual(entry.get('contact'),contact)
                if contact is None: self.assertNotIn('contact',entry)
                pull=self.state()['pulls']['1']
                self.assertEqual(pull['labels'],[{'name':'integration-ready'}])
                self.assertTrue(pull['body'].startswith('Authored explanation.'))
        self.assertEqual(self.state().get('gates',[]),[])
        context=json.loads((self.root/'debug'/'agent-context.json').read_text())
        self.assertEqual(context,{'role':'individual','delivery':'pr'})

    def test_malformed_contact_is_rejected_before_remote_mutation(self):
        self.pr(1)
        self.git('checkout','-q','work-1')
        self.cli('context','--role','individual','--delivery','pr')
        evidence=self.root/'debug'/'evidence.json'
        self.write(evidence,json.dumps([{'command':'focused check','result':'pass'}]))
        contact_file=self.root/'debug'/'contact.json'
        valid={'transport':'postbag','bag':'x2c-audit','peer':'author-one'}
        invalid=[None,[],{}, {**valid,'transport':'other'},
                 {'transport':'postbag','bag':'x2c-audit'}]
        for name in ('','A','1author','a'*17,'a_b','a.b','a/b','a\n',123):
            invalid.append({**valid,'peer':name})
            invalid.append({**valid,'bag':name})
        for field in ('token','secret','socket','session_id','session_link'):
            invalid.append({**valid,field:'must not be published'})
        original=self.state()
        for contact in invalid:
            with self.subTest(contact=contact):
                self.write(contact_file,json.dumps(contact))
                result=self.cli('submit','--pr','1','--base',self.base,
                                '--evidence-file',evidence,
                                '--contact-file',contact_file,ok=False)
                self.assertEqual(result.returncode,1,result.stdout+result.stderr)
                state=self.state()
                self.assertEqual(state['pulls'],original['pulls'])
                self.assertEqual(state.get('gh_calls'),original.get('gh_calls'))
                self.assertNotIn('must not be published',result.stdout+result.stderr)

    def test_prepare_and_park_keep_pinned_contact_and_reason(self):
        contact={'transport':'postbag','bag':'x2c-audit','peer':'author-one'}
        head=self.pr(1,contact=contact)
        batch=self.prepare()
        original=self.record(batch)
        self.assertEqual(original['prs'][0]['contact'],contact)
        self.cli('park',batch,'--reason','reproduce the authored regression')
        parked=self.record(batch)
        self.assertEqual(parked['state'],'parked')
        self.assertEqual(parked['reason'],'reproduce the authored regression')
        self.assertEqual(parked['prs'][0]['head'],head)
        self.assertEqual(parked['prs'][0]['contact'],contact)
        self.assertEqual(parked['worktree'],original['worktree'])
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(self.state().get('gates',[]),[])

    def test_malformed_contact_metadata_does_not_block_older_submissions(self):
        self.pr(1,contact={'transport':'postbag','bag':'bad/name','peer':'author'})
        head=self.pr(2)
        status=json.loads(self.cli('status').stdout)
        self.assertEqual([entry['number'] for entry in status['ready']],[2])
        self.assertEqual(status['ready'][0]['head'],head)
        self.assertNotIn('contact',status['ready'][0])
        self.assertEqual(status['pending'][0]['number'],1)
        self.assertIn('contact names',status['pending'][0]['reason'])
        record=self.record(self.prepare())
        self.assertEqual([entry['number'] for entry in record['prs']],[2])

    def test_submission_notes_are_ignored_but_authored_files_are_not(self):
        self.pr(1)
        self.git('checkout','-q','work-1')
        self.cli('context','--role','individual','--delivery','pr')
        evidence=self.root/'.context'/'submission'/'evidence.json'
        self.write(evidence,json.dumps([{'command':'focused check','result':'pass'}]))
        self.cli('submit','--pr','1','--base',self.base,'--evidence-file',evidence)
        self.write(self.root/'src'/'unreviewed.x','new source\n')
        result=self.cli('submit','--pr','1','--base',self.base,
                        '--evidence-file',evidence,ok=False)
        self.assertEqual(result.returncode,1,result.stdout+result.stderr)
        self.assertIn('commit the authored changes',result.stderr)

    def test_submission_during_gate_keeps_integration_owner_lock(self):
        head=self.pr(1,ready=False)
        submitting=self.directory/'independent-pr-worktree'
        self.git('worktree','add',str(submitting),'work-1')
        tool=submitting/'tools'/'integrate-dev.py'
        self.command([sys.executable,str(tool),'--root',str(submitting),
                      'context','--role','individual','--delivery','pr'],
                     cwd=submitting)
        evidence=submitting/'debug'/'evidence.json'
        self.write(evidence,json.dumps([{'command':'focused check','result':'passed'}]))
        lock=self.root/'.git'/'integration.lock'
        with lock.open('a+') as holder:
            fcntl.flock(holder,fcntl.LOCK_EX|fcntl.LOCK_NB)
            holder.write(str(os.getpid())); holder.flush()
            submitted=self.command(
                [sys.executable,str(tool),'--root',str(submitting),'submit',
                 '--pr','1','--base',self.base,'--evidence-file',str(evidence)],
                cwd=submitting,ok=False)
            self.assertEqual(submitted.returncode,0,
                             submitted.stdout+submitted.stderr)
            self.assertEqual(json.loads(submitted.stdout)['head'],head)
            second=self.cli('prepare','--flush',ok=False)
            self.assertNotEqual(second.returncode,0)
            self.assertIn('another coordinator command is active',second.stderr)
        self.assertEqual(self.state()['pulls']['1']['labels'],
                         [{'name':'integration-ready'}])
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(self.state().get('gates',[]),[])

    def test_malformed_metadata_does_not_block_good_ready_work(self):
        self.pr(1); bad_evidence_head=self.pr(2); self.pr(3)
        state=self.state()
        invalid=[[], {'version':1,'base':self.base,'head':bad_evidence_head,
                      'dependencies':[],'evidence':['invalid evidence'],'notes':''}]
        for number,value in zip(('1','2'),invalid):
            state['pulls'][number]['body']=(
                '<!-- x2c-integration:start -->\n```json\n'+json.dumps(value)+
                '\n```\n<!-- x2c-integration:end -->')
        self.state_path.write_text(json.dumps(state))
        status=json.loads(self.cli('status').stdout)
        self.assertEqual([p['number'] for p in status['ready']],[3])
        self.assertEqual({p['number'] for p in status['pending']},{1,2})
        batch=self.prepare()
        self.assertEqual([p['number'] for p in self.record(batch)['prs']],[3])
        self.assertEqual(self.state().get('gates',[]),[])

    def test_explicit_selection_fails_atomically_for_missing_or_held_pr(self):
        self.pr(1); self.pr(2)
        state=self.state(); state['pulls']['2']['draft']=True
        self.state_path.write_text(json.dumps(state))
        for unavailable in ('99','2'):
            with self.subTest(unavailable=unavailable):
                result=self.cli('prepare','--flush','--prs','1',unavailable,ok=False)
                self.assertNotEqual(result.returncode,0)
                self.assertIn('explicit batch cannot be assembled',result.stderr)
                status=json.loads(self.cli('status').stdout)
                self.assertIsNone(status['active'])
                self.assertEqual(status['batches'],[])
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(self.state().get('gates',[]),[])

    def test_collection_uses_oldest_submission_before_dependency_ordering(self):
        dependency=self.pr(1)
        self.pr(2,base=dependency,depends=[(1,dependency)])
        state=self.state()
        state['pulls']['1']['events'][0]['created_at']=(
            dt.datetime.now(dt.timezone.utc).isoformat())
        self.state_path.write_text(json.dumps(state))
        result=json.loads(self.cli('prepare','--window','300').stdout)
        self.assertEqual(result.get('state'),'review',result)
        self.assertEqual([p['number'] for p in result['prs']],[1,2])
        self.assertEqual(self.state().get('gates',[]),[])

    def test_missing_dependency_waits_without_creating_candidate(self):
        self.pr(1,depends=[(99,'0'*40)])
        result=json.loads(self.cli('prepare','--flush').stdout)
        self.assertEqual(result['ready'],[])
        self.assertIn('dependency',result['pending'][0]['reason'])
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(self.state().get('gates',[]),[])

    def test_conflict_preserves_candidate_and_requires_resolution(self):
        self.pr(1,'src/shared.x','first intent\n')
        self.pr(2,'src/shared.x','second intent\n')
        record=json.loads(self.cli('prepare','--flush').stdout)
        self.assertEqual(record['state'],'needs-attention')
        candidate=Path(record['worktree'])
        self.assertTrue(self.git('rev-parse','--verify','MERGE_HEAD',cwd=candidate).stdout)
        self.assertIn('<<<<<<<',(candidate/'src/shared.x').read_text())
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(self.state().get('gates',[]),[])
        self.assertNotEqual(self.cli('land',record['id'],ok=False).returncode,0)

    def test_upstream_changes_during_gate_never_pushes(self):
        self.pr(1); batch=self.prepare()
        self.git('checkout','-q','-B','external',self.base)
        self.write(self.root/'src/external.x','outside change\n')
        self.git('add','.'); self.git('commit','-qm','fixture outside advance')
        advance=self.git('rev-parse','HEAD').stdout.strip()
        self.git('push','-q','origin','HEAD:refs/heads/external')
        self.git('checkout','-q','dev')
        self.state(advance_on_gate=advance)
        result=json.loads(self.cli('land',batch).stdout)
        self.assertIn(result['state'],{'gated','needs-attention'})
        result=json.loads(self.cli('land',batch,'--publish').stdout)
        self.assertEqual(result['state'],'review')
        self.assertEqual(self.tip(),advance)
        self.assertEqual(len(self.state()['gates']),1)

    def test_land_checks_frozen_prs_with_one_paginated_snapshot(self):
        for number in range(1, 7):
            self.pr(number)
        batch=self.prepare()
        record=json.loads(self.cli('status').stdout)['active']
        self.assertEqual(len(record['prs']),6)
        before=len(self.state().get('gh_calls',[]))
        self.cli('land',batch)
        calls=self.state()['gh_calls'][before:]
        pulls=[call for call in calls if any('/pulls' in arg for arg in call)]
        self.assertEqual(len(pulls),1,pulls)
        self.assertIn('repos/fixture/x2c/pulls?state=open&base=dev&per_page=100',
                      pulls[0])
        self.assertIn('--paginate',pulls[0])
        self.assertIn('--slurp',pulls[0])
        self.assertEqual(len(self.state()['gates']),1)

    def test_snapshot_rejects_no_longer_eligible_frozen_pr(self):
        self.pr(1); batch=self.prepare(); original=self.state()
        for change in ('closed','base','draft','label','head'):
            with self.subTest(change=change):
                state=json.loads(json.dumps(original))
                pull=state['pulls']['1']
                if change=='closed': pull['state']='closed'
                elif change=='base': pull['base']['ref']='main'
                elif change=='draft': pull['draft']=True
                elif change=='label': pull['labels']=[]
                else: pull['head']['sha']='0'*40
                self.state_path.write_text(json.dumps(state))
                result=self.cli('land',batch,ok=False)
                self.assertNotEqual(result.returncode,0,result.stdout+result.stderr)
                self.assertEqual(self.state().get('gates',[]),[])
                self.assertEqual(self.tip(),self.base)

    def test_multi_pr_one_gate_includes_generated_output(self):
        heads=[self.pr(1),self.pr(2)]
        batch=self.prepare(); self.land(batch)
        for head in heads: self.assert_ancestor(head)
        self.assertEqual(len(self.state().get('gates',[])),1)
        generated=self.git('--git-dir',str(self.remote),'show','dev:bootstrap/src/compiled.c').stdout
        self.assertIn('change 1',generated); self.assertIn('change 2',generated)
        self.assertFalse(any(p['labels'] for p in self.state()['pulls'].values()))

    def test_nested_bootstrap_header_is_generated_output(self):
        self.pr(1); self.state(module_header=True)
        batch=self.prepare(); self.land(batch)
        header=self.git('--git-dir',str(self.remote),'show',
                        'dev:bootstrap/src/module/module.h').stdout
        self.assertEqual(header,'generated forwarding header\n')

    def test_mixed_and_unknown_documentation_paths_use_code_gate(self):
        self.pr(1,'docs/guide.md','new guide\n')
        self.pr(2,'docs/checker.sh','echo executable documentation helper\n')
        batch=self.prepare(); self.land(batch)
        self.assertEqual([g['target'] for g in self.state()['gates']],['agent-pr-check'])

    def test_documentation_batch_uses_only_doc_gate(self):
        head=self.pr(1,'docs/guide.md','new guide\n')
        batch=self.prepare(); self.land(batch)
        self.assert_ancestor(head)
        self.assertEqual([g['target'] for g in self.state()['gates']],['doc-check'])

    def test_gate_selection_uses_gate_state_documentation_rule(self):
        self.pr(1,'examples/README.md','new example notes\n')
        batch=self.prepare(); self.land(batch)
        self.assertEqual([g['target'] for g in self.state()['gates']],['doc-check'])

    def test_website_source_uses_doc_gate(self):
        self.pr(1,'site/src/pages/index.astro','new landing page\n')
        batch=self.prepare(); self.land(batch)
        self.assertEqual([g['target'] for g in self.state()['gates']],['doc-check'])

    def test_site_installer_uses_code_gate(self):
        self.pr(1,'site/public/install.sh','echo installer\n')
        batch=self.prepare(); self.land(batch)
        self.assertEqual([g['target'] for g in self.state()['gates']],['agent-pr-check'])

    def test_command_markdown_fixture_uses_code_gate(self):
        self.pr(1,'commands/bind/tests/expected/README.md','new fixture\n')
        batch=self.prepare(); self.land(batch)
        self.assertEqual([g['target'] for g in self.state()['gates']],['agent-pr-check'])

    def test_generated_llms_text_uses_doc_generation_and_doc_gate(self):
        self.pr(1,'site/public/llms.txt','stale generated documentation\n')
        batch=self.prepare(); self.land(batch)
        state=self.state()
        self.assertEqual([g['target'] for g in state['gates']],['doc-check'])
        self.assertTrue(any('doc-generate' in call['args']
                            for call in state['makes']))
        generated=self.git('--git-dir',str(self.remote),
                           'show','dev:site/public/llms.txt').stdout
        self.assertEqual(generated,'generated documentation\n')

    def test_success_clears_failure_reason_and_keeps_attempt_history(self):
        self.pr(1); self.state(gate_failure='ordinary')
        batch=self.prepare()
        failed=self.cli('land',batch,ok=False)
        failure=json.loads(failed.stdout)
        self.assertEqual(failure['state'],'needs-attention')
        old_reason=failure['reason']
        candidate=Path(failure['worktree'])
        self.git('checkout','--','bootstrap/src/compiled.c',cwd=candidate)
        self.state(gate_failure=None)
        gated=json.loads(self.cli('land',batch).stdout)
        self.assertEqual(gated['state'],'gated')
        self.assertNotIn('reason',gated)
        self.assertTrue(old_reason)
        self.assertEqual([attempt['returncode'] for attempt in gated['attempts']],
                         [1,0])
        candidate=Path(gated['worktree'])
        self.git('push','-q','origin','HEAD:refs/heads/dev',cwd=candidate)
        landed=json.loads(self.cli('land',batch,'--publish').stdout)
        self.assertEqual(landed['state'],'landed')
        self.assertNotIn('reason',landed)
        self.assertEqual(len(landed['attempts']),2)

    def test_publication_lock_rejects_legacy_directory_without_removing_it(self):
        common=self.directory/'legacy-git-common'
        lock=common/'land-dev.lock'; lock.mkdir(parents=True)
        pid=lock/'pid'; pid.write_text('99999999\n')
        script=TOOL_ROOT/'tools'/'land-dev'
        sys.path.insert(0,str(TOOL_ROOT/'tools'))
        from agent_context import load_script
        module=load_script(script,'land_dev_probe')
        module.git=lambda *args: str(common)
        with self.assertRaisesRegex(ValueError,'legacy publication lock'):
            module.acquire_lock()
        self.assertEqual(pid.read_text(),'99999999\n')

    def test_publication_lock_excludes_a_second_process_and_releases_on_exit(self):
        common=self.directory/'lock-git-common'; common.mkdir()
        script=TOOL_ROOT/'tools'/'land-dev'
        child=r'''import importlib.machinery, importlib.util, sys, time
from pathlib import Path
sys.path.insert(0,str(Path(sys.argv[1]).parent))
loader=importlib.machinery.SourceFileLoader('land_dev_probe',sys.argv[1])
spec=importlib.util.spec_from_loader('land_dev_probe',loader)
module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
module.git=lambda *args: sys.argv[2]
lock=module.acquire_lock()
print('acquired',flush=True)
time.sleep(float(sys.argv[3]))
if hasattr(lock,'close'): lock.close()
'''
        holder=subprocess.Popen([sys.executable,'-c',child,str(script),
                                 str(common),'30'],stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE,text=True)
        self.addCleanup(lambda: holder.poll() is None and holder.terminate())
        try:
            self.assertEqual(holder.stdout.readline().strip(),'acquired')
            started=time.monotonic()
            waiter=subprocess.run([sys.executable,'-c',child,str(script),
                                   str(common),'0'],capture_output=True,text=True,
                                  timeout=2)
            self.assertLess(time.monotonic()-started,2)
            self.assertNotEqual(waiter.returncode,0,waiter.stdout+waiter.stderr)
            self.assertIn('another publisher is active',waiter.stderr)
        finally:
            holder.terminate(); holder.wait(timeout=5)
            holder.stdout.close(); holder.stderr.close()
        released=subprocess.run([sys.executable,'-c',child,str(script),
                                 str(common),'0'],capture_output=True,text=True,
                                timeout=2)
        self.assertEqual(released.returncode,0,released.stdout+released.stderr)

    def test_gate_failure_never_pushes(self):
        self.pr(1); self.state(gate_failure='ordinary')
        batch=self.prepare()
        result=self.cli('land',batch,ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(json.loads(result.stdout)['state'],'needs-attention')
        self.assertEqual(self.tip(),self.base)
        self.assertNotEqual(self.cli('land',batch,'--publish',ok=False).returncode,0)
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(len(self.state().get('gates',[])),1)

    def test_publish_failure_keeps_attempt_and_signals_error(self):
        self.pr(1)
        batch = self.prepare()
        self.cli('land', batch)
        hook = self.remote / 'hooks' / 'pre-receive'
        self.write(hook, '#!/bin/sh\nexit 1\n', executable=True)
        failed = self.cli('land', batch, '--publish', ok=False)
        self.assertNotEqual(failed.returncode, 0)
        record = json.loads(failed.stdout)
        self.assertEqual(record['state'], 'needs-attention')
        self.assertEqual(record['attempts'], self.record(batch)['attempts'])
        self.assertEqual(record['attempts'][-1]['phase'], 'publish')
        self.assertNotEqual(record['attempts'][-1]['returncode'], 0)
        self.assertEqual(self.tip(), self.base)

    def test_direct_review_pins_generated_changes_and_reuses_gate(self):
        self.cli('context', '--role', 'orchestrator', '--delivery', 'direct')
        land = [str(self.root / 'tools' / 'land-dev'), '--expected-dev', self.base]
        self.command([*land, '--review-stop', 'refresh fixture'])
        self.assertEqual(self.tip(), self.base)
        review = json.loads((self.root / 'debug' / 'land-dev-review.json').read_text())
        self.assertEqual(review['upstream'], self.base)
        self.assertNotEqual(review['candidate'], self.base)
        self.command([*land, '--publish-reviewed', review['candidate']])
        self.assertEqual(self.tip(), review['candidate'])
        self.assertEqual(len(self.state()['gates']), 1)

    def test_bootstrap_second_round_is_bounded(self):
        self.pr(1); self.state(gate_failure='bootstrap_once')
        batch=self.prepare(); self.land(batch)
        self.assertEqual(len(self.state()['gates']),2)

    def test_bootstrap_second_round_accepts_make4_target_location(self):
        self.pr(1)
        self.state(gate_failure='bootstrap_once',
                   gate_error='make[1]: *** [Makefile:6: stage-diff-0] Error 1')
        batch=self.prepare(); self.land(batch)
        self.assertEqual(len(self.state()['gates']),2)

    def test_changed_head_and_withdrawal_stop_before_push(self):
        for change in ('head','label'):
            with self.subTest(change=change):
                if change=='label':
                    self.cli('park',batch)
                    self.pr(2)
                    batch=self.prepare('--prs','2')
                else:
                    self.pr(1); batch=self.prepare()
                self.cli('land',batch)
                s=self.state(); number='1' if change=='head' else '2'
                if change=='head': s['pulls'][number]['head']['sha']='0'*40
                else: s['pulls'][number]['labels']=[]
                self.state_path.write_text(json.dumps(s))
                self.assertNotEqual(self.cli('land',batch,'--publish',ok=False).returncode,0)
                self.assertEqual(self.tip(),self.base)

    def test_dependencies_preserve_pinned_ancestry(self):
        first=self.pr(1)
        second=self.pr(2,base=first,depends=[(1,first)])
        batch=self.prepare(); self.land(batch)
        self.assert_ancestor(first); self.assert_ancestor(second)
        self.assertEqual(len(self.state()['gates']),1)

    def test_parked_revisions_are_held(self):
        self.pr(1); batch=self.prepare(); self.cli('park',batch)
        self.pr(2); another=self.prepare()
        record=self.record(another)
        candidate=self.checkout(record)
        first=self.state()['pulls']['1']['head']['sha']
        self.assertNotEqual(self.git('merge-base','--is-ancestor',first,'HEAD',cwd=candidate,ok=False).returncode,0)

    def test_release_unchanged_peer_after_another_head_moves(self):
        first=self.pr(1); second=self.pr(2); batch=self.prepare()
        self.cli('park',batch); before=self.record(batch)
        self.pr(2,content='updated change 2\n',base=second)
        self.assertNotEqual(self.cli('prepare','--retry',batch,ok=False).returncode,0)
        status=json.loads(self.cli('status').stdout)
        self.assertIn(1,[p['number'] for p in status['pending']])
        self.cli('release',batch,'--prs',1,'--reason','peer resubmitted',
                 '--exclude-file',self.exclusions((2,second)))
        released=self.record(batch)
        for key in ('prs','worktree','candidate','attempts'):
            self.assertEqual(released[key],before[key])
        self.assertEqual(released['released_prs'][0]['head'],first)
        self.assertEqual(released['released_prs'][0]['reason'],'peer resubmitted')
        self.cli('release',batch,'--prs',1,'--exclude-file',self.exclusions((2,second)))
        self.assertEqual(self.record(batch),released)
        self.assertNotEqual(self.cli('prepare','--retry',batch,ok=False).returncode,0)
        fresh=self.prepare('--prs',1,2)
        self.assertNotEqual(fresh,batch)
        self.assertEqual([p['number'] for p in self.record(fresh)['prs']],[1,2])
        self.assertEqual(self.state().get('gates',[]),[])
        self.assertEqual(self.tip(),self.base)

    def test_release_rejects_active_or_unknown_selection_atomically(self):
        self.pr(1); self.pr(2); batch=self.prepare(); before=self.record(batch)
        self.assertNotEqual(self.cli('release',batch,'--prs',1,ok=False).returncode,0)
        self.assertEqual(self.record(batch),before)
        self.cli('park',batch); before=self.record(batch)
        self.assertNotEqual(self.cli('release',batch,'--prs',1,99,ok=False).returncode,0)
        self.assertEqual(self.record(batch),before)
        self.cli('release',batch,'--prs',1,'--exclude-file',self.exclusions(2))
        status=json.loads(self.cli('status').stdout)
        self.assertEqual([p['number'] for p in status['ready']],[1])
        self.assertEqual([p['number'] for p in status['pending']],[2])

    def test_retry_preserves_candidate_repairs_and_frozen_prs(self):
        self.pr(1); batch=self.prepare()
        original=self.record(batch); candidate=self.checkout(original)
        self.write(candidate/'src/repair.x','candidate-local repair\n')
        self.git('add','.',cwd=candidate)
        self.git('commit','-qm','fixture integration repair',cwd=candidate)
        repaired=self.git('rev-parse','HEAD',cwd=candidate).stdout.strip()
        self.cli('park',batch)
        self.pr(2)
        retried=self.prepare('--retry',batch)
        record=self.record(retried)
        self.assertEqual(retried,batch)
        self.assertEqual(record['worktree'],original['worktree'])
        self.assertEqual(record['prs'],original['prs'])
        self.assertEqual(record['candidate'],repaired)
        self.assertEqual(record['attempts'],original['attempts'])
        self.assertEqual(len(list((self.root/'debug'/'integration').glob(
            '*/batch.json'))),1)
        self.cli('park',batch)
        status=json.loads(self.cli('status').stdout)
        self.assertEqual([p['number'] for p in status['ready']],[2])
        self.assertEqual([p['number'] for p in status['pending']],[1])
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(self.state().get('gates',[]),[])

    def test_retry_does_not_release_holds_with_another_active_batch(self):
        self.pr(1); parked=self.prepare(); self.cli('park',parked)
        self.pr(2); active=self.prepare()
        before=self.record(parked)
        result=self.cli('prepare','--retry',parked,ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertIn('active batch',result.stderr)
        self.assertEqual(self.record(parked),before)
        status=json.loads(self.cli('status').stdout)
        self.assertEqual(status['active']['id'],active)
        self.assertIn(1,[p['number'] for p in status['pending']])

    def test_retry_rejects_changed_or_withdrawn_pr_atomically(self):
        self.pr(1); batch=self.prepare(); self.cli('park',batch)
        before=self.record(batch); original=self.state()
        for change in ('head','label'):
            with self.subTest(change=change):
                state=json.loads(json.dumps(original))
                if change=='head': state['pulls']['1']['head']['sha']='0'*40
                else: state['pulls']['1']['labels']=[]
                self.state_path.write_text(json.dumps(state))
                result=self.cli('prepare','--retry',batch,ok=False)
                self.assertNotEqual(result.returncode,0)
                self.assertEqual(self.record(batch),before)
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(self.state().get('gates',[]),[])

    def test_retry_rejects_different_explicit_selection(self):
        self.pr(1); batch=self.prepare(); self.cli('park',batch)
        self.pr(2); before=self.record(batch)
        result=self.cli('prepare','--retry',batch,'--prs','1','2',ok=False)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(self.record(batch),before)
        self.assertEqual(self.prepare('--retry',batch,'--prs','1'),batch)

    def test_upstream_advancement_requires_new_review(self):
        self.pr(1); batch=self.prepare()
        self.git('checkout','-q','-B','external',self.base)
        self.write(self.root/'src/external.x','outside change\n')
        self.git('add','.'); self.git('commit','-qm','fixture outside advance')
        advanced=self.git('rev-parse','HEAD').stdout.strip()
        self.git('push','-q','origin','HEAD:refs/heads/dev')
        self.git('checkout','-q','dev')
        before=len(self.state().get('gh_calls',[]))
        result=self.cli('land',batch,ok=False)
        self.assertEqual(json.loads(result.stdout)['state'],'review')
        self.assertIn('dev advanced',json.loads(result.stdout)['reason'])
        calls=self.state().get('gh_calls',[])[before:]
        self.assertFalse(any('/pulls' in arg for call in calls for arg in call),
                         calls)
        self.assertEqual(self.tip(),advanced)
        self.assertEqual(self.state().get('gates',[]),[])

    def test_crash_after_push_reconciles_without_repeating_work(self):
        head=self.pr(1); batch=self.prepare(); self.cli('land',batch)
        candidate=self.checkout(self.record(batch))
        self.git('push','-q','origin','HEAD:refs/heads/dev',cwd=candidate)
        before=self.state()
        pushes=sum('push' in call for call in before['git_calls'])
        gates=len(before['gates'])
        landed=self.tip()
        self.cli('land',batch,'--publish')
        self.assertEqual(self.tip(),landed)
        self.assert_ancestor(head)
        after=self.state()
        self.assertEqual(sum('push' in call for call in after['git_calls']),pushes)
        self.assertEqual(len(after['gates']),gates)

    def test_generated_conflict_can_resume_after_owner_resolution(self):
        heads=[self.pr(1,'bootstrap/src/compiled.c','first generated output\n'),
               self.pr(2,'bootstrap/src/compiled.c','second generated output\n')]
        record=json.loads(self.cli('prepare','--flush').stdout)
        self.assertEqual(record['state'],'needs-attention')
        candidate=Path(record['worktree'])
        self.write(candidate/'bootstrap/src/compiled.c','fixture regenerated seed\n')
        self.git('add','bootstrap/src/compiled.c',cwd=candidate)
        self.git('commit','-qm','resolve generated output from owner',cwd=candidate)
        batch=self.prepare(); self.land(batch)
        for head in heads: self.assert_ancestor(head)
        self.assertEqual(len(self.state()['gates']),1)
        generated=self.git('--git-dir',str(self.remote),'show','dev:bootstrap/src/compiled.c').stdout
        self.assertEqual(generated,'generated: baseline\n')

    def test_gate_cannot_silently_commit_unexpected_authored_changes(self):
        self.pr(1); self.state(authored_mutation=True)
        batch=self.prepare()
        failed=self.cli('land',batch,ok=False)
        self.assertNotEqual(failed.returncode,0)
        result=json.loads(failed.stdout)
        self.assertEqual(result['state'],'needs-attention')
        self.assertEqual(self.tip(),self.base)
        candidate=self.checkout(result)
        self.assertTrue((candidate/'src/surprise.x').exists())

    def test_completed_gate_recovery_runs_no_make_work(self):
        self.pr(1); batch=self.prepare(); self.cli('land',batch)
        record=self.record(batch)
        self.assertEqual(record['state'],'gated')
        candidate=self.checkout(record)
        helper_review=candidate/'debug'/'land-dev-review.json'
        self.assertTrue(helper_review.is_file())
        reviewed_artifacts=helper_review.read_text()
        before=self.state()
        path=Path(record.pop('_path'))
        record['state']='gating'; record.pop('gated',None)
        path.write_text(json.dumps(record))
        recovered=json.loads(self.cli('land',batch).stdout)
        self.assertEqual(recovered['state'],'gated')
        self.assertNotIn('reason',recovered)
        self.assertEqual(len(recovered['attempts']),len(record['attempts']))
        self.assertEqual(helper_review.read_text(),reviewed_artifacts)
        after=self.state()
        self.assertEqual(after['makes'],before['makes'])
        self.assertEqual(after['gates'],before['gates'])
        self.assertEqual(self.tip(),self.base)
        self.cli('land',batch,'--publish')
        self.assertEqual(len(self.state()['gates']),1)

    def test_wait_expiry_survives_a_process_that_exits_before_the_kill(self):
        import importlib.util
        spec=importlib.util.spec_from_file_location(
            'integrate_dev',TOOL_ROOT/'tools'/'integrate-dev.py')
        tool=importlib.util.module_from_spec(spec)
        sys.path.insert(0,str(TOOL_ROOT/'tools'))
        try: spec.loader.exec_module(tool)
        finally: sys.path.pop(0)
        kill=os.killpg
        def late_kill(group,number):
            time.sleep(0.5)
            kill(group,number)
        tool.os.killpg=late_kill
        try:
            with self.assertRaises(tool.WaitExpired):
                tool.command(['sleep','0.2'],self.root,
                             deadline=time.monotonic()+0.05)
        finally:
            tool.os.killpg=kill

    def test_wait_budget_bounds_git_and_gh_io(self):
        self.pr(1)
        for variable, value in [('PROBE_GIT_BLOCK','rev-parse'),
                                ('PROBE_GIT_BLOCK','fetch'),
                                ('PROBE_GH_BLOCK','repo'),
                                ('PROBE_GH_BLOCK','pulls?'),
                                ('PROBE_GH_BLOCK','/events')]:
            with self.subTest(variable=variable,value=value):
                self.env[variable]=value
                if value == '/events': self.env['PROBE_BLOCK_CHILD']='1'
                trace=self.root/'debug'/'blocking-io.log'
                trace.unlink(missing_ok=True)
                self.env['PROBE_BLOCK_TRACE']=str(trace)
                started=time.monotonic()
                budget=1.5 if value == '/events' else 0.75
                result=self.cli('wait','--timeout',str(budget),'--flush')
                elapsed=time.monotonic()-started
                self.env.pop(variable)
                self.env.pop('PROBE_BLOCK_CHILD',None)
                self.assertLess(elapsed,budget+0.55,result.stdout+result.stderr)
                self.assertIn(value,trace.read_text())
                value=json.loads(result.stdout)
                self.assertTrue(value['timed_out'])
                self.assertEqual(value['ready'],[])
        self.assertEqual(self.tip(),self.base)
        self.assertEqual(self.state().get('gates',[]),[])

    def test_wait_budget_includes_dependency_ancestry_checks(self):
        first=self.pr(1)
        self.pr(2,base=first,depends=[(1,first)])
        self.env['PROBE_GIT_BLOCK']='merge-base'
        trace=self.root/'debug'/'blocking-io.log'
        self.env['PROBE_BLOCK_TRACE']=str(trace)
        started=time.monotonic()
        result=self.cli('wait','--timeout','1.5','--flush')
        elapsed=time.monotonic()-started
        self.env.pop('PROBE_GIT_BLOCK')
        self.assertLess(elapsed,2.05,result.stdout+result.stderr)
        self.assertIn('merge-base',trace.read_text())
        self.assertTrue(json.loads(result.stdout)['timed_out'])
        self.assertEqual(self.tip(),self.base)

    def test_wait_io_uses_one_overall_budget_and_retains_pending(self):
        self.pr(1); self.pr(2)
        state=self.state(); state['pulls']['1']['draft']=True
        self.state_path.write_text(json.dumps(state))
        self.env['PROBE_GH_BLOCK']='/events'
        self.env['PROBE_BLOCK_TRACE']=str(self.root/'debug'/'blocking-io.log')
        result=self.cli('wait','--timeout','1.5','--flush')
        self.env.pop('PROBE_GH_BLOCK')
        value=json.loads(result.stdout)
        self.assertTrue(value['timed_out'])
        self.assertEqual(value['ready'],[])
        self.assertEqual([p['number'] for p in value['pending']],[1])
        self.env['PROBE_IO_DELAY']='0.15'
        started=time.monotonic()
        result=self.cli('wait','--timeout','0.25','--flush')
        elapsed=time.monotonic()-started
        self.env.pop('PROBE_IO_DELAY')
        self.assertLess(elapsed,1,result.stdout+result.stderr)
        self.assertTrue(json.loads(result.stdout)['timed_out'])

    def test_zero_timeout_is_one_poll_with_bounded_io(self):
        started=time.monotonic()
        result=self.cli('wait','--timeout','0')
        self.assertLess(time.monotonic()-started,3,result.stdout+result.stderr)
        value=json.loads(result.stdout)
        self.assertEqual(value['ready'],[])
        self.assertFalse(value['timed_out'])
        state=self.state()
        self.assertEqual(sum('fetch' in call for call in state['git_calls']),1)

    def test_missing_context_limits_managed_agent_worktrees_only(self):
        policy = str(self.root / 'tools' / 'agent_context.py')
        for name, expected in [('agent-task', 'work'),
                               ('.codex/worktrees/1234/x2c', 'work'),
                               ('worktrees/task/x2c', 'all'),
                               ('x2c', 'all')]:
            with self.subTest(name=name):
                checkout = self.directory / name
                checkout.mkdir(parents=True)
                result = self.command([sys.executable, policy, 'pushes',
                                       '--root', '.'], cwd=checkout)
                self.assertEqual(result.stdout.strip(), expected)

    def test_provider_neutral_push_guard(self):
        hook=str(self.root/'tools'/'hooks'/'pre-push')
        for role,delivery,shared,work in [('worker','private',False,False),
                                          ('individual','pr',False,True),
                                          ('orchestrator','pr',False,True),
                                          ('individual','direct',True,True),
                                          ('integrator','direct',True,True)]:
            with self.subTest(role=role,delivery=delivery):
                self.cli('context','--role',role,'--delivery',delivery)
                for branch,allowed in [('dev',shared),('main',shared),('work',work)]:
                    ref=f'refs/heads/{branch}'
                    result=self.command([hook],input=f'{ref} {self.base} {ref} {self.base}\n',
                                        ok=False)
                    self.assertEqual(result.returncode==0,allowed,branch+': '+result.stderr)
                # An older shared hook asks only whether dev and main are blocked.
                older=self.command([sys.executable,str(self.root/'tools'/'agent_context.py'),
                                    'blocked','--root',str(self.root)],ok=False)
                self.assertEqual(older.returncode,1 if shared else 0,older.stderr)

    def test_context_rejects_worker_without_private_delivery(self):
        self.cli('context','--role','worker','--delivery','private')
        for delivery in ('direct','pr'):
            with self.subTest(delivery=delivery):
                result=self.cli('context','--role','worker','--delivery',delivery,ok=False)
                self.assertEqual(result.returncode,1,result.stdout+result.stderr)
                self.assertIn('use --delivery private',result.stderr)
                self.assertEqual(
                    json.loads((self.root/'debug'/'agent-context.json').read_text()),
                    {'role':'worker','delivery':'private'})


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tool-root',type=Path,default=TOOL_ROOT,
                        help='checkout containing the implementation under test')
    args,unittest_args=parser.parse_known_args()
    TOOL_ROOT=args.tool_root.resolve()
    unittest.main(argv=[sys.argv[0],*unittest_args],verbosity=2)
