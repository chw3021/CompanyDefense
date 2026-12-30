// The fragment is consumed once. No storage, cookies or requests contain the invitation.
async function cdInvite(release, music, start) {
    const token = location.hash.slice(1);
    history.replaceState(null, '', location.pathname);
    const cover = document.createElement('div');
    cover.style.cssText = 'position:fixed;inset:0;z-index:2147483647;background:#0b1833;color:white;display:grid;place-content:center;text-align:center;font:16px/1.7 system-ui;padding:24px;word-break:keep-all';
    cover.innerHTML = '<strong style="color:#ffcf56;letter-spacing:2px">COMPANY DEFENSE</strong><h2>비공개 웹 테스트</h2><p role="status"></p>';
    document.body.append(cover);
    const notice = cover.querySelector('p');
    if (!/^[a-f0-9]{64}$/.test(token)) {
        notice.textContent = '초대 링크로 접속해 주세요.';
        return;
    }
    notice.textContent = '초대 링크를 확인하고 있습니다.';
    try {
        const key = await crypto.subtle.importKey('raw', Uint8Array.from(token.match(/../g), hex => parseInt(hex, 16)), 'AES-GCM', false, ['decrypt']);
        async function openFile(name) {
            const response = await fetch(name + '.bin', { credentials: 'omit' });
            if (!response.ok) throw new Error('Unavailable');
            const data = new Uint8Array(await response.arrayBuffer());
            return crypto.subtle.decrypt({ name: 'AES-GCM', iv: data.subarray(0, 12),
                additionalData: new TextEncoder().encode(release + '/' + name) }, key, data.subarray(12));
        }
        let pack = await openFile('index.pck');
        notice.textContent = '진행 기록은 테스트 전용이며 정식 서비스에 이전되지 않습니다.';
        const sounds = new Map();
        await Promise.all(music.map(async name => {
            const bytes = await openFile(name);
            sounds.set('bgm/' + name, URL.createObjectURL(new Blob([bytes], {type: 'audio/mpeg'})));
        }));
        const originalAudio = window.Audio;
        window.Audio = new Proxy(originalAudio, {
            construct(target, args) { return new target(sounds.get(args[0]) || args[0]); }
        });
        const originalFetch = window.fetch.bind(window);
        const packURL = new URL('index.pck', document.baseURI);
        window.fetch = (input, options) => {
            const url = new URL(input instanceof Request ? input.url : input, document.baseURI);
            if (url.origin === packURL.origin && url.pathname === packURL.pathname && pack) {
                const response = new Response(pack, {headers: {'Content-Length': String(pack.byteLength), 'Content-Type':'application/octet-stream'}});
                pack = null;
                window.fetch = originalFetch;
                return Promise.resolve(response);
            }
            return originalFetch(input, options);
        };
        await new Promise((resolve, reject) => {
            const script = document.createElement('script');
            script.src = 'index.js';
            script.onload = resolve;
            script.onerror = reject;
            document.head.append(script);
        });
        const enter = document.createElement('button');
        enter.textContent = '테스트 시작';
        enter.style.cssText = 'background:#ffcf56;color:#10203e;border:none;border-radius:14px;padding:15px;font:bold 18px system-ui;cursor:pointer';
        enter.onclick = () => { cover.remove(); start(); };
        cover.append(enter);
    } catch {
        notice.textContent = '테스트를 열 수 없습니다. 최신 초대 링크와 인터넷 연결을 확인해 주세요.';
    }
}
