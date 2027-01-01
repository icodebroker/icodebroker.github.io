from dataclasses import dataclass
from dataclasses import field
from typing      import List
from typing      import Set

##################################################
# 변환된 글
# image_name_list는 원본 이미지 파일명, attachment_path_list는 첨부 저장 경로(DISK0001/...)다.
##################################################
@dataclass
class ConvertedDocument:
    content_html         : str                                              # 본문 HTML
    description          : str                                              # 검색 로봇용 요약
    image_name_list      : List[str] = field(default_factory = list)        # 본문에 쓰인 이미지
    attachment_path_list : List[str] = field(default_factory = list)        # 첨부 파일
    class_name_set       : Set[str]  = field(default_factory = set)         # 본문에 쓰인 글자 모양 클래스
