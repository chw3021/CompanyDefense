"""Godot 웹 내보내기 결과를 GitHub Pages 배포 단위로 묶는다."""
import json
import re
import sys
from pathlib import Path


def package(root: Path, release: str) -> None:
    if not re.fullmatch(r"[0-9a-f]{8}-[0-9]+-[0-9]+", release):
        raise ValueError("Invalid release ID")
    entry = root / "index.html"
    html = entry.read_text(encoding="utf-8")
    loader = (Path(__file__).resolve().parents[1] / "web/update.js").read_text(encoding="utf-8")
    start = r'<script src="index\.js"></script>\s*<script>'
    if html.count("<head>") != 1 or len(re.findall(start, html)) != 1:
        raise ValueError("Unexpected Godot web shell")
    for name in ("index.js", "index.wasm", "index.pck", "index.audio.worklet.js", "bgm"):
        if not (root / name).exists():
            raise FileNotFoundError(name)

    # 로그인 리디렉션 주소는 유지하면서 엔진이 조합하는 파일명과 음악 경로를 함께 분리한다.
    prefix = f"releases/{release}/"
    html = html.replace("<head>", f'''<head>
        <meta name="cd-build" content="{release[:8]}">
        <base href="./{prefix}">''')
    # 캐시된 HTML이 이미 삭제된 이전 배포의 이미지를 미리 요청하지 않게 한다.
    html = re.sub(r'(src|href)="(index[.\w-]*\.png)"', r'data-cd-\1="\2"', html)
    html = re.sub(start, lambda _: f"<script>\n{loader}\n</script>\n<script>\ncdStart(() => {{", html)
    before, end, after = html.rpartition("</script>")
    if "engine.startGame(" not in before.rsplit("<script>", 1)[-1]:
        raise ValueError("Unexpected Godot startup script")

    files = [*root.glob("index.*"), root / "bgm"]
    target = root / prefix
    target.mkdir(parents=True)
    for item in files:
        if item != entry:
            item.rename(target / item.name)
    entry.write_text(before + "\n});\n" + end + after, encoding="utf-8")
    (root / "version.json").write_text(json.dumps({"release": release}), encoding="utf-8")
    # 자동 업데이트 도입 전의 HTML이 루트 index.js를 요청할 때 한 번만 다시 진입한다.
    (root / "index.js").write_text(
        """(() => {
    const next = new URL(location.href);
    if (!next.searchParams.has('cd_update')) {
        next.searchParams.set('cd_update', Date.now());
        location.replace(next);
    }
})();""", encoding="utf-8")


if __name__ == "__main__":
    package(Path(sys.argv[1]), sys.argv[2])
