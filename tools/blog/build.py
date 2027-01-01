import io
import json
import hashlib

from typing          import Any
from typing          import Dict
from typing          import List
from pathlib         import Path
from PIL             import Image
from typing          import Tuple
from typing          import Set
from functools       import partial
from multiprocessing import Pool

from page_helper        import PageHelper
from document_converter import DocumentConverter
from blog_configuration import BlogConfiguration
from style_helper       import StyleHelper

##################################################
# 사이트 만들기
# 원본 글을 게시 저장소(output_directory_path)에 정적 파일로 만든다.
# 내용이 같은 파일은 다시 쓰지 않고, 원본이 없어진 글의 파일은 지운다.
##################################################

def write_file(file_path : Path, content_bytes : bytes):
    if not file_path.exists() or file_path.read_bytes() != content_bytes:
        file_path.parent.mkdir(parents = True, exist_ok = True)
        file_path.write_bytes(content_bytes)

# 화면 캡처는 무손실이 더 작을 때가 많으므로 둘 다 만들어 작은 쪽을 쓴다.
def write_image(source_file_path : Path, target_file_path : Path):
    if target_file_path.exists() and target_file_path.stat().st_mtime >= source_file_path.stat().st_mtime:
        return
    with Image.open(source_file_path) as source_image:
        image = source_image.convert("RGBA" if source_image.mode in ("P", "LA", "RGBA") else "RGB")
    content_list = []
    for option_dictionary in ({"quality" : 85, "method" : 4}, {"lossless" : True, "quality" : 60, "method" : 3}):
        buffer = io.BytesIO()
        image.save(buffer, "WEBP", **option_dictionary)
        content_list.append(buffer.getvalue())
    target_file_path.parent.mkdir(parents = True, exist_ok = True)
    target_file_path.write_bytes(min(content_list, key = len))

def get_attachment_list(path_list : List[str], attachment_dictionary : Dict[str, Any], review_dictionary : Dict[str, Any], allow_set : Set[str]) -> List[Dict[str, Any]]:
    attachment_list = []
    for path in path_list:
        name  = path.rsplit("/", 1)[-1].split("_", 1)[-1]
        entry = attachment_dictionary.get(path, {})
        if review_dictionary["attachment"][path]["hit_list"] and path not in allow_set or review_dictionary["attachment"][path]["size"] < 0:
            attachment_list.append({"name" : name, "note" : "제공하지 않음"})
        else:
            attachment_list.append({"name" : name, "note" : "올리는 중", "url" : entry.get("url"), "size" : entry.get("size")})
    return attachment_list

def build_document(blog_configuration : BlogConfiguration, version : str, attachment_dictionary : Dict[str, Any], review_dictionary : Dict[str, Any], allow_set : Set[str], sequence : str) -> Tuple[List[str], Set[str], List[str]]:
    source_directory_path = blog_configuration.get_source_directory_path() / sequence
    metadata_dictionary   = json.loads((source_directory_path / f"{sequence}.json").read_text(encoding = "utf-8-sig"))
    source_html           = (source_directory_path / f"{sequence}.html").read_text(encoding = "utf-8-sig")
    document              = DocumentConverter(source_html, f"{sequence}/").convert()
    relative_path         = PageHelper.get_document_path(sequence)
    relative_path_list    = [relative_path]
    for image_name in document.image_name_list:
        image_path = f"{relative_path[:-5]}/{image_name.rsplit('.', 1)[0]}.webp"
        write_image(source_directory_path / f"{sequence}_files" / image_name, blog_configuration.output_directory_path / image_path)
        relative_path_list.append(image_path)
    attachment_list = get_attachment_list(document.attachment_path_list, attachment_dictionary, review_dictionary, allow_set)
    page_html       = PageHelper.get_document_html(metadata_dictionary, document.content_html, document.description, attachment_list, blog_configuration.site_url, version)
    write_file(blog_configuration.output_directory_path / relative_path, page_html.encode("utf-8"))
    row = [sequence, metadata_dictionary["SUBJECT"], metadata_dictionary["WRITE_DATE"][:10]] + [metadata_dictionary.get(f"CATEGORY{number}") or "" for number in range(2, 6)]
    return row, document.class_name_set, relative_path_list

def main():
    blog_configuration    = BlogConfiguration()
    output_directory_path = blog_configuration.output_directory_path
    review_dictionary     = json.loads(blog_configuration.get_review_file_path().read_text(encoding = "utf-8"))
    attachment_file_path  = blog_configuration.get_attachment_file_path()
    attachment_dictionary = json.loads(attachment_file_path.read_text(encoding = "utf-8")) if attachment_file_path.exists() else {}
    allow_file_path       = blog_configuration.get_allow_file_path()
    allow_set             = set(allow_file_path.read_text(encoding = "utf-8").split("\n")) if allow_file_path.exists() else set()
    hold_set              = set(review_dictionary["private_list"]) | (set(review_dictionary["document"]) - allow_set)
    sequence_list         = sorted((path.name for path in blog_configuration.get_source_directory_path().iterdir() if path.name not in hold_set), reverse = True)
    asset_bytes           = b"".join((blog_configuration.asset_directory_path / name).read_bytes() for name in ("blog.css", "blog.js"))
    # 글자 모양 CSS를 만드는 코드가 바뀌어도 방문자가 새 CSS를 받게 한다.
    version               = hashlib.sha256(asset_bytes + b"".join((Path(__file__).parent / name).read_bytes() for name in ("style_helper.py", "color_helper.py", "document_converter.py"))).hexdigest()[:8]
    build_callable        = partial(build_document, blog_configuration, version, attachment_dictionary, review_dictionary, allow_set)
    with Pool(blog_configuration.process_count) as pool:
        result_list = pool.map(build_callable, sequence_list, chunksize = 40)
    row_list       = [result[0] for result in result_list]
    class_name_set = set().union(*(result[1] for result in result_list))
    index_bytes    = json.dumps(row_list, ensure_ascii = False, separators = (",", ":")).encode("utf-8")
    css            = (blog_configuration.asset_directory_path / "blog.css").read_text(encoding = "utf-8") + StyleHelper.get_css(class_name_set)
    list_html      = PageHelper.get_list_html(row_list, blog_configuration.page_row_count, blog_configuration.site_url, version, hashlib.sha256(index_bytes).hexdigest()[:8])
    sitemap        = '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + "".join(f"<url><loc>{blog_configuration.site_url}/{path}</loc></url>\n" for path in [""] + [PageHelper.get_document_path(row[0]) for row in row_list]) + "</urlset>\n"
    site_dictionary = {
        "index.html"  : list_html.encode("utf-8"),
        "index.json"  : index_bytes,
        "blog.css"    : css.encode("utf-8"),
        "blog.js"     : (blog_configuration.asset_directory_path / "blog.js").read_bytes(),
        "sitemap.xml" : sitemap.encode("utf-8"),
        ".nojekyll"   : b""
    }
    for name, content_bytes in site_dictionary.items():
        write_file(output_directory_path / name, content_bytes)
    relative_path_set = {path for result in result_list for path in result[2]}
    removed_count     = 0
    total_size        = 0
    for file_path in (output_directory_path / "dev").rglob("*"):
        if file_path.is_file():
            if file_path.relative_to(output_directory_path).as_posix() not in relative_path_set:
                file_path.unlink()
                removed_count += 1
            else:
                total_size += file_path.stat().st_size
    print(f"DOCUMENTS : {len(row_list)}")
    print(f"HELD DOCUMENTS : {len(hold_set)}")
    print(f"FILES : {len(relative_path_set) + len(site_dictionary)}")
    print(f"REMOVED FILES : {removed_count}")
    print(f"SITE SIZE : {total_size / 1048576:.0f}MB")
    # GitHub Pages 사이트 한도는 1GB다.
    if total_size > 950 * 1048576:
        raise ValueError(f"SITE SIZE NEAR PAGES LIMIT : {total_size}")

if __name__ == "__main__":
    main()
