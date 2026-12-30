"""Godot 웹 내보내기 결과를 GitHub Pages 배포 단위로 묶는다."""
from html import escape
import json
import re
import shutil
from string import Template
import sys
from pathlib import Path
from urllib.parse import quote


PROJECT = Path(__file__).resolve().parents[1]
SITE = PROJECT / "web/site"
DOCUMENTS = {
    "terms": "이용약관",
    "privacy": "개인정보처리방침",
    "operations": "운영 및 환불 안내",
    "delete": "계정 및 데이터 삭제",
}


def package_site(root: Path) -> None:
    """앱에서 오프라인으로 읽는 문서와 같은 내용으로 정적 안내 페이지를 만든다."""
    dest = root / "site"
    dest.mkdir(parents=True, exist_ok=True)
    policy = json.loads((PROJECT / "assets/data/policies.json").read_text(encoding="utf-8"))
    layout = Template((SITE / "layout.html").read_text(encoding="utf-8"))
    context = {
        "operator": escape(policy["operator"]),
        "email": escape(policy["email"]),
        "version": escape(policy["version"]),
        "delete_subject": quote("컴퍼니 디펜스 계정 및 데이터 삭제 요청"),
        "support_subject": quote("컴퍼니 디펜스 이용 문의"),
    }
    for src in (
        "web/site/style.css", "assets/menu/defiance.png", "assets/menu/team_ace.svg",
        "assets/tower/hr/hr6_2.png", "assets/tower/dv/dv6_1.png", "assets/tower/sl/sl6_1.png",
        "fonts/Jua-Regular.ttf", "fonts/Jua-OFL.txt",
    ):
        shutil.copyfile(PROJECT / src, dest / Path(src).name)
    for name, title in {"index": "공식 홈페이지", "support": "고객지원", **DOCUMENTS}.items():
        if name in DOCUMENTS:
            sections = "".join(
                f'<section><h2>{escape(s["title"])}</h2><p>{escape(s["body"])}</p></section>\n'
                for s in policy[name]
            )
            extra = SITE / f"{name}.html"
            intro = extra.read_text(encoding="utf-8") if extra.is_file() else ""
            template = (SITE / "document.html").read_text(encoding="utf-8")
            content = Template(template).substitute(
                **context, title=title, sections=sections, intro=Template(intro).substitute(**context))
        else:
            template = (SITE / f"{name}.html").read_text(encoding="utf-8")
            content = Template(template).substitute(**context)
        page = layout.substitute(**context, title=title, content=content, name=name)
        (dest / f"{name}.html").write_text(page, encoding="utf-8")


def package(root: Path, release: str) -> None:
    if not re.fullmatch(r"[0-9a-f]{8}-[0-9]+-[0-9]+", release):
        raise ValueError("Invalid release ID")
    entry = root / "index.html"
    html = entry.read_text(encoding="utf-8")
    loader = (PROJECT / "web/update.js").read_text(encoding="utf-8")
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

    package_site(root)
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
    if len(sys.argv) == 3 and sys.argv[1] == "--site-only":
        package_site(Path(sys.argv[2]))
    elif len(sys.argv) == 3:
        package(Path(sys.argv[1]), sys.argv[2])
    else:
        sys.exit("Usage: package_web.py <web-root> <release> | --site-only <web-root>")
