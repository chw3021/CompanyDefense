// 배포 시 HTML에 직접 넣어 이 로더 자체가 이전 JS 캐시에 묶이지 않게 한다.
async function cdStart(startGame) {
    const current = new URL(document.baseURI).pathname.split('/').slice(-2)[0];
    let pending = null;
    let checking = false;
    let navigating = false;
    let idleSince = Date.now();

    // 자동 이동으로 도착한 문서에서만 로딩 안내를 표시하고, 주소에 남은 표시는 지운다.
    const entry = new URL(location.href);
    const updatedAt = Number(entry.searchParams.get('cd_update'));
    window.cdJustUpdated = entry.searchParams.get('v') === current &&
        updatedAt > 0 && Math.abs(Date.now() - updatedAt) < 300000;
    if (entry.searchParams.has('cd_update')) {
        entry.searchParams.delete('cd_update');
        history.replaceState(history.state, '', entry);
    }
    if (window.cdJustUpdated) {
        const status = document.getElementById('status');
        const message = document.createElement('div');
        message.setAttribute('role', 'status');
        message.textContent = '새 버전을 적용하고 있습니다...';
        message.style.cssText = 'position:absolute;bottom:16%;background:#10203ef5;color:#ffcf56;' +
            'border:1px solid #5177a4;border-radius:18px;padding:10px 18px;font:bold 14px sans-serif';
        status.appendChild(message);
        status.style.visibility = 'visible';
    }

    // base는 배포 폴더를 가리키므로 버전 확인은 실제 페이지 주소를 기준으로 한다.
    async function check() {
        if (checking || navigating) return;
        pending = null;
        checking = true;
        const controller = new AbortController();
        const timeout = setTimeout(() => controller.abort(), 4000);
        try {
            const url = new URL('version.json', location.href);
            url.searchParams.set('t', Date.now());
            const options = { cache: 'no-store', signal: controller.signal };
            const response = await fetch(url, options);
            if (!response.ok) return;
            const { release } = await response.json();
            if (!/^[a-f0-9]{8}-[0-9]+-[0-9]+$/.test(release)) return;
            if (release === current) return;

            // CDN 전파 중에는 새 진입 페이지도 같은 배포를 가리킬 때만 이동한다.
            const next = new URL(location.href);
            next.searchParams.set('v', release);
            const page = await fetch(next, options);
            if (page.ok && (await page.text()).includes('<base href="./releases/' + release + '/">')) {
                pending = release;
            }
        } catch {
            // 일시적인 연결 실패로 현재 게임을 중단하지 않는다.
        } finally {
            clearTimeout(timeout);
            checking = false;
        }
    }

    function apply() {
        if (!pending || navigating || !navigator.onLine) return false;
        const next = new URL(location.href);
        next.searchParams.set('v', pending);
        // 같은 주소가 오래된 HTML로 캐시된 경우에도 새 문서를 받는다.
        next.searchParams.set('cd_update', Date.now());
        navigating = true;
        location.replace(next);
        return true;
    }

    await check();
    if (apply()) return;
    for (const link of document.querySelectorAll('link[data-cd-href]')) {
        link.href = link.dataset.cdHref;
    }
    const splash = document.querySelector('img[data-cd-src]');
    if (splash) splash.src = splash.dataset.cdSrc;
    for (const event of ['pointerdown', 'pointerup', 'keydown', 'wheel']) {
        window.addEventListener(event, () => { idleSince = Date.now(); }, { passive: true });
    }
    // 실행 중에는 Godot이 로비와 타이틀의 안전한 시점에만 호출한다.
    window.cdPendingUpdate = () => document.hidden ? '' : pending || '';
    window.cdApplyUpdate = () => {
        if (!document.hidden && Date.now() - idleSince >= 4000) apply();
    };
    const refresh = () => {
        if (!document.hidden) check();
    };
    document.addEventListener('visibilitychange', refresh);
    window.addEventListener('online', refresh);
    window.addEventListener('pageshow', event => { if (event.persisted) refresh(); });
    setInterval(refresh, 60000);

    function loadEngine() {
        const engine = document.createElement('script');
        engine.src = 'index.js';
        engine.addEventListener('load', startGame);
        engine.addEventListener('error', () => {
            engine.remove();
            document.getElementById('status').style.visibility = 'visible';
            const notice = document.getElementById('status-notice');
            notice.style.display = 'block';
            notice.textContent = '게임을 불러오지 못했습니다. 잠시 후 다시 시도합니다.';
            setTimeout(async () => {
                await check();
                if (!apply() && !navigating) loadEngine();
            }, 10000);
        });
        document.head.appendChild(engine);
    }
    loadEngine();
}
