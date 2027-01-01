import json
import time
import argparse
import subprocess

from blog_configuration  import BlogConfiguration
from attachment_uploader import AttachmentUploader

import build
import review

##################################################
# 블로그 게시
# 점검 → 사이트 만들기 → 게시 → 첨부 업로드 → 첨부 링크를 넣어 다시 게시
#
# 사용법:
#   uv run publish.py                # 전체 실행 (새로 바뀐 것만 올라간다)
#   uv run publish.py --limit 20     # 첨부를 20개만 올린다
##################################################

def push(blog_configuration : BlogConfiguration, message : str):
    command_list = ["git", "-C", str(blog_configuration.output_directory_path)]
    subprocess.run(command_list + ["add", "-A"], check = True)
    if subprocess.run(command_list + ["diff", "--cached", "--quiet"]).returncode != 0:
        subprocess.run(command_list + ["commit", "-q", "-m", message], check = True)
    subprocess.run(command_list + ["push", "-q", "origin", "main"], check = True)
    print(f"PUSHED : {message}", flush = True)

def main():
    argument_parser = argparse.ArgumentParser()
    argument_parser.add_argument("--limit", type = int, default = None)
    limit              = argument_parser.parse_args().limit
    blog_configuration = BlogConfiguration()
    review.main()
    build.main()
    push(blog_configuration, "블로그 글 업데이트")
    allow_file_path     = blog_configuration.get_allow_file_path()
    allow_set           = set(allow_file_path.read_text(encoding = "utf-8").split("\n")) if allow_file_path.exists() else set()
    review_dictionary   = json.loads(blog_configuration.get_review_file_path().read_text(encoding = "utf-8"))
    attachment_uploader = AttachmentUploader(blog_configuration)
    path_list           = []
    for path, entry in review_dictionary["attachment"].items():
        is_held     = entry["size"] < 0 or entry["hit_list"] and path not in allow_set or entry["sequence"] in review_dictionary["document"] and entry["sequence"] not in allow_set
        is_uploaded = attachment_uploader.attachment_dictionary.get(path, {}).get("size") == entry["size"]
        if not is_held and not is_uploaded:
            path_list.append(path)
    # 최신 글의 첨부부터 올린다.
    path_list.sort(key = lambda path : review_dictionary["attachment"][path]["sequence"], reverse = True)
    path_list = path_list[:limit]
    print(f"UPLOAD TARGETS : {len(path_list)}", flush = True)
    for number, path in enumerate(path_list, 1):
        start_time = time.monotonic()
        attachment_uploader.upload(path)
        if number % 50 == 0:
            print(f"UPLOADED : {number}/{len(path_list)}", flush = True)
        if number % 1000 == 0:
            build.main()
            push(blog_configuration, "블로그 첨부 파일 링크 추가")
        time.sleep(max(0, blog_configuration.upload_interval_second - (time.monotonic() - start_time)))
    if path_list:
        build.main()
        push(blog_configuration, "블로그 첨부 파일 링크 추가")

if __name__ == "__main__":
    main()
