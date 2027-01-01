import re
import html

from typing           import Any
from typing           import List
from typing           import Dict
from typing           import Tuple
from typing           import Optional
from urllib.parse     import unquote
from lxml             import html as lxml_html

from converted_document import ConvertedDocument

##################################################
# 글 변환기
# 문단마다 <p><span>이 겹친 원본을 줄바꿈으로 나눈 글 한 덩어리로 바꾼다.
# 글자 모양은 모든 글이 같이 쓰는 짧은 클래스로 바꾸고, 실제 CSS는 StyleHelper가 만든다.
##################################################

class DocumentConverter:
    def __init__(self, source_html : str, image_url_prefix : str):
        self.source_html          = source_html
        self.image_url_prefix     = image_url_prefix
        self.is_preformatted      = "white-space:pre-wrap" in source_html
        self.class_dictionary     : Dict[str, Dict[str, str]] = {}
        self.image_name_list      : List[str] = []
        self.attachment_path_list : List[str] = []
        self.class_name_set       = set()

    ##################################################
    # 글자 모양
    ##################################################

    def _parse_style(self, style : str) -> Dict[str, str]:
        style_dictionary = {}
        for declaration in style.split(";"):
            name, separator, value = declaration.partition(":")
            if separator:
                style_dictionary[name.strip().lower()] = value.strip().lower()
        return style_dictionary

    def _get_style(self, element : Any, parent_style_dictionary : Dict[str, str]) -> Dict[str, str]:
        style_dictionary = dict(parent_style_dictionary)
        for class_name in (element.get("class") or "").split():
            style_dictionary.update(self.class_dictionary.get(class_name, {}))
        style_dictionary.update(self._parse_style(element.get("style") or ""))
        if element.tag in ("b", "strong", "th"):
            style_dictionary["font-weight"] = "bold"
        if element.tag in ("i", "em"):
            style_dictionary["font-style"] = "italic"
        if element.tag in ("u", "s"):
            style_dictionary["text-decoration"] = "underline" if element.tag == "u" else "line-through"
        return style_dictionary

    def _get_hex_color(self, color : str) -> str:
        match = re.fullmatch(r"#([0-9a-f]{6})", color)
        return match[1] if match else ""

    # 배경이 흰색·노란색이 아니면 글자색과 배경색을 두 테마에서 그대로 쓴다 (x<글자색><배경색>).
    def _get_class_name(self, style_dictionary : Dict[str, str]) -> str:
        class_name_list  = []
        color            = self._get_hex_color(style_dictionary.get("color", "")) or "000000"
        background_color = self._get_hex_color(style_dictionary.get("background-color", "")) or "ffffff"
        if background_color not in ("ffffff", "ffff00"):
            class_name_list.append(f"x{color}{background_color}")
        else:
            if color != "000000":
                class_name_list.append(f"c{color}")
            if background_color == "ffff00":
                class_name_list.append("h")
        if style_dictionary.get("font-weight", "normal") in ("bold", "600", "700", "800", "900"):
            class_name_list.append("b")
        if style_dictionary.get("font-style") == "italic":
            class_name_list.append("i")
        if "underline" in style_dictionary.get("text-decoration", ""):
            class_name_list.append("u")
        if "line-through" in style_dictionary.get("text-decoration", ""):
            class_name_list.append("s")
        match = re.fullmatch(r"([0-9.]+)pt", style_dictionary.get("font-size", ""))
        if match and abs(float(match[1]) - 12) >= 2.5:
            class_name_list.append(f"z{round(float(match[1]))}")
        self.class_name_set.update(class_name_list)
        return " ".join(class_name_list)

    ##################################################
    # 글자 조각
    ##################################################

    def _get_text_html(self, text : Optional[str]) -> str:
        if not text:
            return ""
        if not self.is_preformatted:
            text = re.sub(r"[ \t]*[\r\n]+[ \t]*", " ", text)
        return html.escape(text.replace("\u00a0", " ").replace("\r", ""), quote = False)

    def _get_image_html(self, element : Any) -> str:
        image_name = unquote(element.get("src", "")).rsplit("/", 1)[-1]
        style      = self._parse_style(element.get("style") or "")
        size_list  = []
        for name in ("width", "height"):
            match = re.fullmatch(r"([0-9.]+)pt", style.get(name, ""))
            value = str(round(float(match[1]) * 96 / 72)) if match else element.get(name, "")
            if value.isdigit():
                size_list.append(f' {name}="{value}"')
        # 첫 이미지는 바로 보일 수 있으므로 늦게 불러오지 않는다.
        loading = ' loading="lazy"' if self.image_name_list else ""
        self.image_name_list.append(image_name)
        return f'<img src="{self.image_url_prefix}{html.escape(image_name.rsplit(".", 1)[0])}.webp"{"".join(size_list)} alt=""{loading}>'

    def _get_inline_list(self, element : Any, parent_style_dictionary : Dict[str, str]) -> List[Tuple[str, str]]:
        style_dictionary = self._get_style(element, parent_style_dictionary)
        class_name       = self._get_class_name(style_dictionary)
        inline_list      = [(class_name, self._get_text_html(element.text))]
        for child in element:
            if not isinstance(child.tag, str):
                pass
            elif child.tag == "img":
                inline_list.append(("", self._get_image_html(child)))
            elif child.tag == "br":
                inline_list.append(("", "\n"))
            elif child.tag in ("p", "div", "li", "ul", "ol", "table", "tbody", "thead", "tr", "td", "th", "pre", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote"):
                inline_list.append(("", self._get_block_html(child, style_dictionary)))
            elif child.tag == "a" and re.match(r"https?://|mailto:", child.get("href", "")):
                inline_list.append(("", f'<a href="{html.escape(child.get("href"))}" rel="noopener">{self._join(self._get_inline_list(child, {}))}</a>'))
            elif child.tag == "a" and child.get("href", "").startswith("/file/"):
                self.attachment_path_list.append(unquote(child.get("href")).split("/", 3)[3])
                inline_list += self._get_inline_list(child, style_dictionary)
            else:
                inline_list += self._get_inline_list(child, style_dictionary)
            inline_list.append((class_name, self._get_text_html(child.tail)))
        return inline_list

    def _join(self, inline_list : List[Tuple[str, str]]) -> str:
        merged_list = []
        for class_name, text_html in inline_list:
            if not text_html:
                continue
            # 공백은 배경·밑줄이 없으면 모양이 같으므로 앞 조각에 붙인다.
            is_plain_space = not text_html.strip() and not re.search(r"\b(h|u|s|x\w+)\b", class_name)
            if merged_list and (merged_list[-1][0] == class_name or is_plain_space and not re.search(r"\b(h|u|s|x\w+)\b", merged_list[-1][0])):
                merged_list[-1][1] += text_html
            else:
                merged_list.append(["" if is_plain_space else class_name, text_html])
        return "".join(f'<span class="{class_name}">{text_html}</span>' if class_name else text_html for class_name, text_html in merged_list)

    ##################################################
    # 문단
    ##################################################

    def _get_block_html(self, element : Any, parent_style_dictionary : Dict[str, str]) -> str:
        inline_html = self._join(self._get_inline_list(element, parent_style_dictionary))
        if element.tag in ("p", "div"):
            # 문단 끝 <br>은 화면에 보이지 않는다.
            return self._get_paragraph_html(element, inline_html[:-1] if inline_html.endswith("\n") else inline_html)
        attribute_html = "".join(f' {name}="{html.escape(element.get(name))}"' for name in ("colspan", "rowspan") if element.get(name))
        return f"<{element.tag}{attribute_html}>{inline_html}</{element.tag}>"

    def _get_paragraph_html(self, element : Any, inline_html : str) -> str:
        style_dictionary = self._get_style(element, {})
        declaration_list = []
        if style_dictionary.get("text-align") in ("center", "right"):
            declaration_list.append(f"text-align:{style_dictionary['text-align']}")
        margin_list = style_dictionary.get("margin", "").split()
        margin_left = margin_list[3] if len(margin_list) == 4 else style_dictionary.get("margin-left", "")
        for name, value in (("margin-left", margin_left), ("text-indent", style_dictionary.get("text-indent", ""))):
            if re.fullmatch(r"-?[0-9.]+(pt|px)", value) and float(value[:-2]) != 0:
                declaration_list.append(f"{name}:{value}")
        if re.fullmatch(r"[-=─━]{20,}", inline_html.strip()):
            return f'<span class="rule">{inline_html.strip()}</span>\n'
        if declaration_list:
            return f'<div style="{";".join(declaration_list)}">{inline_html or " "}</div>'
        return inline_html + "\n"

    ##################################################
    # 변환
    ##################################################

    def convert(self) -> ConvertedDocument:
        document_element = lxml_html.document_fromstring(self.source_html.lstrip("\ufeff").encode("utf-8"), parser = lxml_html.HTMLParser(encoding = "utf-8", huge_tree = True))
        for style_element in document_element.iter("style"):
            for class_name, style in re.findall(r"\.([\w-]+)\s*\{([^}]*)\}", style_element.text or ""):
                self.class_dictionary[class_name] = self._parse_style(style)
        block_list       = []
        attachment_index = None
        body_element     = document_element.find("body")
        for element in body_element:
            if not isinstance(element.tag, str):
                continue
            if element.text_content().strip() == "[첨부 파일]":
                attachment_index = len(block_list)
            block_list.append(self._get_block_html(element, {}))
        # 끝의 [첨부 파일] 문단은 페이지가 따로 보여 준다.
        if attachment_index is not None and len(self.attachment_path_list) > 0:
            block_list = block_list[:attachment_index]
        content_html = re.sub(r"^\s*\n", "", "".join(block_list)).rstrip()
        text         = html.unescape(re.sub(r"<[^>]+>", "", content_html))
        line_list    = [line.strip() for line in text.split("\n") if len(line.strip(" -=─━\t")) > 1]
        return ConvertedDocument(
            content_html         = content_html,
            description          = re.sub(r"\s+", " ", " ".join(line_list[:6]))[:150],
            image_name_list      = self.image_name_list,
            attachment_path_list = self.attachment_path_list,
            class_name_set       = self.class_name_set
        )
