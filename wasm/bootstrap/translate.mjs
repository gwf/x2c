// Drive the browser compiler with the two strict batches from builds/stage.mk.
import {execFileSync} from 'node:child_process';
import fs from 'node:fs';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

const [compiler, output] = process.argv.slice(2);
globalThis.self = globalThis;
const {default: Module} = await import(pathToFileURL(join(compiler, 'compiler.mjs')));
const bytes = fs.readFileSync(join(compiler, 'compiler.wasm'));
const url = URL.createObjectURL(new Blob([bytes], {type: 'application/wasm'}));
for (const area of ['lib', 'src']) {
    const m = await Module({thisProgram: '/x2c', locateFile: () => url});
    const {FS, ENV} = m;
    ENV.X2C_HOME = '/x';
    ENV.X2C_CC = 'false';
    FS.writeFile('/x2c', bytes);
    FS.chdir('/x');
    FS.writeFile('etc/init.xlisp', fs.readFileSync('etc/init.xlisp'));

    // A copied header and its original have different canonical paths.
    const header = 'include/x2c/group-match.h';
    FS.unlink(header);
    FS.symlink(fs.readlinkSync(header), header);
    FS.mkdirTree('builds/1');
    FS.chdir('builds/1');
    const inputs = execFileSync('../../tools/sources.sh', ['--root', '../..', '--area', area],
                                {cwd: 'builds/0', encoding: 'utf8'}).trim().split('\n');
    const start = performance.now();
    const rc = m.callMain(['translate', '-q', '-j', '1', '--fatal-warnings',
                            '--out-dir', area, ...inputs]);
    if (rc) process.exit(rc);
    fs.mkdirSync(join(output, area));
    for (const name of FS.readdir(area)) {
        if (/\.[ch]$/.test(name))
            fs.writeFileSync(join(output, area, name), FS.readFile(area + '/' + name));
    }
    console.log(area, inputs.length, 'units in', Math.round(performance.now() - start), 'ms');
}
URL.revokeObjectURL(url);
