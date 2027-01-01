from dataclasses import dataclass
from pathlib     import Path

##################################################
# 블로그 게시 설정
# 작업 폴더에는 공개하면 안 되는 점검 결과가 있으므로 저장소 밖에 둔다.
##################################################
@dataclass
class BlogConfiguration:
    menu_id                     : str  = "439BE38B-F7CD-447A-9266-54F906A22A7B"              # 개발 코드 메뉴 ID
    www_root_directory_path     : Path = Path("D:/wwwroot")                                  # 원본 HTML·JSON 폴더
    file_root_directory_path    : Path = Path("Z:/ARCA.DATA/프로그래밍_자료_개발코드")       # 원본 첨부 파일 폴더
    output_directory_path       : Path = Path("D:/DEVLACK.BLOG/blog")                        # 게시 저장소 (git)
    work_directory_path         : Path = Path("D:/DEVLACK.BLOG/work")                        # 점검 결과, 첨부 목록
    asset_directory_path        : Path = Path(__file__).parent / "assets"                    # blog.css, blog.js
    repository                  : str  = "icodebroker/blog"                                  # 게시 저장소 이름
    site_url                    : str  = "https://devlack.com/blog"                          # 블로그 주소
    page_row_count              : int  = 50                                                  # 목록 한 쪽의 글 수
    process_count               : int  = 12                                                  # 변환 프로세스 수
    maximum_release_asset_count : int  = 950                                                 # 릴리스 하나의 첨부 수 (GitHub 한도 1000)
    upload_interval_second      : float = 7.5                                                # 업로드 간격(초) (GitHub 일반 제한 시간당 500건)

    def get_source_directory_path(self) -> Path:
        return self.www_root_directory_path / self.menu_id

    def get_attachment_file_path(self) -> Path:
        return self.work_directory_path / "attachments.json"

    def get_review_file_path(self) -> Path:
        return self.work_directory_path / "review.json"

    def get_allow_file_path(self) -> Path:
        return self.work_directory_path / "allow.txt"
