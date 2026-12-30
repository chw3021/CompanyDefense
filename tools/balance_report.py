"""Summarize the isolated campaign, endless and boss benchmarks."""
from pathlib import Path
import json
from statistics import mean


def report(folder):
    games = json.loads((folder / "balance/balance.json").read_text(encoding="utf8"))
    matrix = json.loads((folder / "boss_matrix/matrix.json").read_text(encoding="utf8"))
    teams = {"only_dv": "개발", "only_sl": "영업", "casual": "혼합"}
    out = ["# 컴퍼니 디펜스 밸런스 측정", "",
           "각 조건에서 같은 시드 302101~302103으로 세 판씩 진행했다. 개발은 마법 위주, 영업은 물리 위주다. 혼합은 무작위 고용이다. "
           "자동 승진과 지시를 사용한다. 실제 사용자 승률을 추정하기에는 표본이 작다.", "",
           "중간 성장(mid)은 직원 레벨 5, 취미 5, 장비 30이다. 상위 성장(veteran)은 1~5등급 직원 레벨 15·12·10·8·6, 취미 10, 장비 70이다.",
           "", "## 캠페인 승리 횟수와 무한 야근 도달 웨이브", "",
           "| 근무지 | 성장 | 개발 | 영업 | 혼합 |", "|---|---|---:|---:|---:|"]
    for number, stage in enumerate([1,2,3,5,6,7,8,9,4], 1):
        for profile in ("mid", "veteran"):
            row = ["무한 야근" if stage == 4 else str(number), profile]
            for bot in teams:
                g = next(x for x in games if (x["stage"], x["profile"], x["bot"]) == (stage, profile, bot))
                row.append(f'{g["avg_wave"]:.1f}' if g["endless"] else f'{round(g["win_rate"]*g["runs"])}/{g["runs"]}')
            out.append("| " + " | ".join(row) + " |")
    late = folder / "late/balance.json"
    if late.exists():
        out += ["", "## 후반 전략 비교", "",
                "팀 강화, 유물 고용, 각성을 사용하는 봇으로 후반 두 곳을 재검사했다. 최고 성장(max)은 직원·취미·장비의 최고 레벨 기준이다.",
                "", "| 근무지 | 성장 | 승리 | 평균 남은 목숨 |", "|---|---|---:|---:|"]
        for row in json.loads(late.read_text(encoding="utf8")):
            name = {8: "인수합병", 9: "최종 이사회"}[row["stage"]]
            out.append(f'| {name} | {row["profile"]} | {round(row["runs"]*row["win_rate"])}/{row["runs"]} | {row["avg_life"]:.1f} |')
    out += ["", "## 실제 전투 보스별 처치", "",
            "보스를 만나지 못한 판은 집계에서 빠진다. 웨이브와 성장 단계가 섞여 있으므로 시간의 직접 비교에는 아래 고정 화력 표를 이용한다.",
            "", "| 보스 | 처치/조우 | 처치 평균(초) |", "|---|---:|---:|"]
    events = [e for g in games for run in g["bosses"] for e in run]
    for key in sorted({e["id"] for e in events}):
        records = [e for e in events if e["id"] == key]
        kills = [e["seconds"] for e in records if e["status"] == "처치"]
        duration = f"{mean(kills):.2f}" if kills else "—"
        out.append(f"| {key} | {len(kills)}/{len(records)} | {duration} |")
    out += ["", "## 고정 화력에서의 처치 시간(초)", "",
            "무한 모드 수식으로 체력과 방어를 계산하고 0.1초마다 총 100 피해를 적용했다. 이동, 지원 효과, 보스의 시간 경과 능력은 제외했다. 의장도 비교용으로 포함했다.",
            "", "| 보스 | 웨이브 | 물리 | 혼합 | 마법 |", "|---|---:|---:|---:|---:|"]
    for key in sorted({e["id"] for e in matrix}):
        for wave in [10,20,40]:
            values = [f'{e["seconds"]:.1f}' for e in matrix if e["id"] == key and e["wave"] == wave]
            out.append("| " + " | ".join([key, str(wave)] + values) + " |")
    (folder / "report.md").write_text("\n".join(out) + "\n", encoding="utf8")


if __name__ == "__main__":
    report(Path(__file__).resolve().parents[1] / "build/benchmark")
