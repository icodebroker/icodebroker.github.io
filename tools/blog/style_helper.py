from typing import Set

from color_helper import ColorHelper

##################################################
# 글자 모양 CSS 헬퍼
# DocumentConverter가 쓴 클래스 이름에서 밝은/어두운 테마의 CSS를 만든다.
# c<색>=글자색, h=노란 형광, x<글자색><배경색>=고정 색, z<pt>=글자 크기, b·i·u·s=굵게·기울임·밑줄·취소선
##################################################

class StyleHelper:
    @staticmethod
    def get_css(class_name_set : Set[str], light_background_color : str = "ffffff", dark_background_color : str = "4a3d12") -> str:
        fixed_dictionary = {
            "h" : "background:var(--mark)",
            "b" : "font-weight:700",
            "i" : "font-style:italic",
            "u" : "text-decoration:underline",
            "s" : "text-decoration:line-through"
        }
        light_css = ""
        dark_css  = ""
        for class_name in sorted(class_name_set):
            kind, value = class_name[0], class_name[1:]
            if class_name in fixed_dictionary:
                light_css += f".doc .{class_name}{{{fixed_dictionary[class_name]}}}\n"
            elif kind == "c":
                # 흰색 글자는 밝은 테마에서 안 보이므로 읽히는 색까지 어둡게 한다. 어두운 색은 형광 바탕 위에서도 읽히게 맞춘다.
                light_css += f".doc .{class_name}{{color:#{ColorHelper.get_readable_color(value, light_background_color, 3.0)}}}\n"
                dark_css  += f"[data-theme=dark] .doc .{class_name}{{color:#{ColorHelper.get_readable_color(value, dark_background_color)}}}\n"
            elif kind == "x":
                light_css += f".doc .{class_name}{{color:#{value[:6]};background:#{value[6:]}}}\n"
            elif kind == "z":
                light_css += f".doc .{class_name}{{font-size:{int(value) / 12:.2f}em}}\n"
        return light_css + dark_css
