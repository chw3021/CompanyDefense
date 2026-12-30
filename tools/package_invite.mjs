// Only the public shell and the generic Godot runtime leave the build unsealed.
import { createCipheriv, randomBytes } from 'node:crypto';
import { copyFileSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [source, dest, release] = process.argv.slice(2);
if (!/^\d+-\d+$/.test(release) || !/^[a-f0-9]{64}$/.test(process.env.TEST_INVITE_KEY ?? ''))
    throw new Error('Missing test release ID or invitation key');
const key = Buffer.from(process.env.TEST_INVITE_KEY, 'hex');
mkdirSync(dest);
const files = join(dest, release);
mkdirSync(files);
const music = readdirSync(join(source, 'bgm')).filter(name => /^[a-z_0-9]+\.mp3$/.test(name));
for (const name of ['index.pck', ...music]) {
    const input = readFileSync(join(source, name === 'index.pck' ? '' : 'bgm', name));
    const nonce = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', key, nonce);
    cipher.setAAD(Buffer.from(release + '/' + name));
    writeFileSync(join(files, name + '.bin'), Buffer.concat([nonce, cipher.update(input), cipher.final(), cipher.getAuthTag()]));
}
for (const name of readdirSync(source)) {
    if (/^index(?:\.wasm|(?:\.audio(?:\.position)?\.worklet)?\.js|(?:\.[\w-]+)?\.png)$/.test(name))
        copyFileSync(join(source, name), join(files, name));
}
const html = readFileSync(join(source, 'index.html'), 'utf8');
const start = /<script src="index\.js"><\/script>\s*<script>/;
if (!start.test(html) || !html.includes('engine.startGame(') || !html.includes('<head>'))
    throw new Error('Unexpected web template');
const loader = readFileSync(new URL('../web/invite.js', import.meta.url), 'utf8');
const end = html.lastIndexOf('</script>');
const output = html.slice(0, end).replace('<head>', '<head><meta name="referrer" content="no-referrer"><meta name="robots" content="noindex,nofollow,noarchive"><base href="./' + release + '/">')
    .replace(start, () => '<script>\n' + loader + '\ncdInvite(' + JSON.stringify(release) + ',' + JSON.stringify(music) + ', () => {\n')
    + '\n});\n' + html.slice(end);
writeFileSync(join(dest, 'index.html'), output);
