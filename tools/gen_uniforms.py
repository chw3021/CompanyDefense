"""직원 기본 리그로 부서별 복장 4종을 만든다. 실행은 python tools/gen_uniforms.py."""

from pathlib import Path

from gen_characters import CHARACTERS, ROOT, SPRITE, character_layers, circle, line, path, rect

TEAMS = ("hr", "dv", "sl")
ROLES = ("1", "2", "3", "4", "5_1", "5_2", "7", "6_1", "6_2", "6_3")
# 부서 포인트 색, 겨울 코트와 모자 색
COLORS = {
    "hr": ("#fc6487", "#b63252"),
    "dv": ("#52c6ff", "#2664ae"),
    "sl": ("#ffae32", "#188373"),
}


def style_employee(team, role, style):
    staff = CHARACTERS[team + role].copy()
    color, deep = COLORS[team]
    staff.pop("strap", None)
    accessories = []
    if style == "formal":
        staff.update(top=("suit", "#faf1dc", "#23233e", color, "stripe"),
                     bottom=("pants", "#242942"), pocket_square=True, shoes="#272238")
        # 금빛 월계수 핀과 부서색 리본
        accessories += [
            path("M166 41 L172 71 L183 63 L195 67 L186 37Z", deep, 4),
            circle(179, 42, 14, "#ffc131", 4),
            path("M179 32 L182 39 L190 40 L184 45 L185 52 L179 48 L173 52 L174 45 L168 40 L176 39Z", "#fff5c9"),
        ]
    elif style == "casual":
        staff.update(top=("hoodie", color, "#fffdf3"), bottom=("jeans", "#4772a6"),
                     shoes="#fffdf2", shoe_kind="sneaker")
        accessories += [
            path("M60 61 Q71 7 138 10 Q196 11 203 58 Q139 38 60 61Z", deep, 6),
            path("M84 51 Q138 32 206 51 L227 65 Q229 75 201 72 Q123 54 84 62Z", color, 6),
            path("M131 17 Q146 16 157 47", "none", 4, "#ffffff"),
            circle(134, 10, 6, color, 3),
            rect(97, 24, 25, 16, "#fff6d6", 3, 5),
        ]
    elif style == "night":
        staff.update(top=("hoodie", "#5449a4"), bottom=("pants", "#322d57"),
                     shoes="#76dee9", shoe_kind="sneaker")
        accessories.append(path("M50 104 C40 -19 216 -19 206 104", "none", 13, "#29213e"))
        accessories.append(path("M50 104 C40 -19 216 -19 206 104", "none", 5, "#91f8ff"))
        for x in (38, 195):
            accessories += [rect(x, 81, 24, 48, "#47365f", 5, 11),
                            rect(x + 5, 89, 14, 30, color, 2, 6)]
        accessories += [path("M210 15 A18 18 0 1 0 234 37 Q211 41 210 15Z", "#ffe582", 3)]
    elif style == "winter":
        staff.update(top=("turtleneck", deep), bottom=("pants", "#38405d"), shoes="#684035")
        accessories += [
            path("M57 55 Q68 8 128 12 Q195 9 202 57Z", deep, 6),
            circle(124, 15, 13, "#fff4d8", 5),
            rect(48, 40, 160, 29, "#fffbeb", 6, 14),
            rect(141, 163, 23, 44, color, 5, 7),
            rect(88, 156, 85, 21, "#fff8e4", 5, 10),
            line([(101, 160), (108, 173)], color, 6),
            line([(115, 160), (122, 173)], color, 6),
        ]
        for x, y in ((20, 81), (228, 137)):
            accessories.append(path(f"M{x} {y-12}v24 m-10 -18l20 12 m-20 0l20 -12", "none", 4, "#e3fbff"))
    return character_layers(staff, SPRITE) + "".join(accessories)


def main():
    # 10열은 등급 순서, 3행은 부서 순서. 각 칸에 여백을 두어 축소 시 옆 복장이 섞이지 않게 한다.
    for style in ("formal", "casual", "night", "winter"):
        buf = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2560 768" width="1280" height="384">']
        for row, team in enumerate(TEAMS):
            for col, role in enumerate(ROLES):
                buf.append(f'<g transform="translate({256 * col + 4} {256 * row + 4}) scale(0.97)">')
                buf.append(style_employee(team, role, style))
                buf.append("</g>")
        buf.append("</svg>")
        target = Path(ROOT, "assets", "tower", f"uniform_{style}.svg")
        target.write_text("\n".join(buf) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
