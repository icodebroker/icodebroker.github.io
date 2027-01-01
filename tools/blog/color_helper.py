import colorsys

from typing import Tuple

##################################################
# 색 헬퍼
# 흰 바탕용 코드 색을 어두운 바탕에서 읽히는 색(명암비 4.5 이상)으로 바꾼다.
##################################################

class ColorHelper:
    @staticmethod
    def parse(color : str) -> Tuple[float, float, float]:
        return tuple(int(color[index : index + 2], 16) / 255 for index in (0, 2, 4))

    @staticmethod
    def get_luminance(color : str) -> float:
        red, green, blue = [value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4 for value in ColorHelper.parse(color)]
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue

    @staticmethod
    def get_contrast(color1 : str, color2 : str) -> float:
        luminance_list = sorted([ColorHelper.get_luminance(color1), ColorHelper.get_luminance(color2)])
        return (luminance_list[1] + 0.05) / (luminance_list[0] + 0.05)

    @staticmethod
    def get_readable_color(color : str, background_color : str, minimum_contrast : float = 4.5) -> str:
        step                       = 0.02 if ColorHelper.get_luminance(background_color) < 0.18 else -0.02
        hue, lightness, saturation = colorsys.rgb_to_hls(*ColorHelper.parse(color))
        while ColorHelper.get_contrast(color, background_color) < minimum_contrast and 0 < lightness + step < 1:
            lightness += step
            color      = "".join(f"{round(value * 255):02x}" for value in colorsys.hls_to_rgb(hue, lightness, saturation))
        return color
