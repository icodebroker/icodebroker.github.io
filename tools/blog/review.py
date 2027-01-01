import re
import html
import json

from typing              import Tuple
from typing              import List
from typing              import Dict
from urllib.parse        import unquote
from multiprocessing     import Pool

from secret_helper      import SecretHelper
from blog_configuration import BlogConfiguration

##################################################
# 공개 전 점검
# 비밀 값이 의심되는 글·첨부와 원본이 없는 첨부를 work 폴더의 review.json에 적는다.
# 한 번 점검한 첨부는 크기가 같으면 다시 읽지 않는다.
##################################################

def review_document(sequence : str) -> Tuple[str, bool, List[Dict[str, str]], List[str]]:
    directory_path      = BlogConfiguration().get_source_directory_path() / sequence
    metadata_dictionary = json.loads((directory_path / f"{sequence}.json").read_text(encoding = "utf-8-sig"))
    source_html         = (directory_path / f"{sequence}.html").read_text(encoding = "utf-8-sig")
    text                = html.unescape(re.sub(r"<[^>]+>", "", re.sub(r"</p>", "\n", source_html)))
    path_list           = [unquote(html.unescape(path)) for path in re.findall(r'href="/file/[^/"]+/([^"]+)"', source_html)]
    return sequence, metadata_dictionary.get("CATEGORY1") == "공개", SecretHelper.search_text(text), path_list

def review_attachment(path : str) -> Tuple[str, int, List[Dict[str, str]]]:
    file_path = BlogConfiguration().file_root_directory_path / path
    if not file_path.exists():
        return path, -1, []
    try:
        return path, file_path.stat().st_size, SecretHelper.search_file(file_path)
    except Exception as exception:
        # 암호가 걸렸거나 깨진 ZIP은 안을 볼 수 없으므로 사람이 확인한다.
        return path, file_path.stat().st_size, [{"type" : "unreadable", "masked" : repr(exception)[:120]}]

def main():
    blog_configuration = BlogConfiguration()
    blog_configuration.work_directory_path.mkdir(parents = True, exist_ok = True)
    review_file_path   = blog_configuration.get_review_file_path()
    previous           = json.loads(review_file_path.read_text(encoding = "utf-8")) if review_file_path.exists() else {"attachment" : {}}
    sequence_list      = sorted(path.name for path in blog_configuration.get_source_directory_path().iterdir())
    with Pool(blog_configuration.process_count) as pool:
        document_list = pool.map(review_document, sequence_list, chunksize = 50)
    public_list           = [item for item in document_list if item[1]]
    sequence_dictionary   = {path : item[0] for item in public_list for path in item[3]}
    attachment_dictionary = {}
    changed_path_list     = []
    for path in sequence_dictionary:
        file_path = blog_configuration.file_root_directory_path / path
        entry     = previous["attachment"].get(path)
        if entry and file_path.exists() and entry["size"] == file_path.stat().st_size:
            attachment_dictionary[path] = entry
        else:
            changed_path_list.append(path)
    with Pool(blog_configuration.process_count) as pool:
        for path, size, hit_list in pool.imap_unordered(review_attachment, changed_path_list, chunksize = 4):
            attachment_dictionary[path] = {"size" : size, "hit_list" : hit_list}
    for path, entry in attachment_dictionary.items():
        entry["sequence"] = sequence_dictionary[path]
    review_dictionary = {
        "private_list" : [item[0] for item in document_list if not item[1]],
        "document"     : {item[0] : item[2] for item in public_list if item[2]},
        "attachment"   : dict(sorted(attachment_dictionary.items()))
    }
    review_file_path.write_text(json.dumps(review_dictionary, ensure_ascii = False, indent = 1), encoding = "utf-8")
    print(f"PUBLIC DOCUMENTS : {len(public_list)}")
    print(f"PRIVATE DOCUMENTS : {len(review_dictionary['private_list'])}")
    print(f"SUSPICIOUS DOCUMENTS : {len(review_dictionary['document'])}")
    print(f"ATTACHMENTS : {len(attachment_dictionary)}")
    print(f"MISSING ATTACHMENTS : {sum(entry['size'] < 0 for entry in attachment_dictionary.values())}")
    print(f"SUSPICIOUS ATTACHMENTS : {sum(bool(entry['hit_list']) for entry in attachment_dictionary.values())}")

if __name__ == "__main__":
    main()
