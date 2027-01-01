import os
import json
import time
import hashlib
import subprocess
import urllib.request
import urllib.error

from typing       import Any
from typing       import Dict
from typing       import Optional
from pathlib      import Path
from urllib.parse import quote

from blog_configuration import BlogConfiguration

##################################################
# 첨부 업로더
# 첨부를 GitHub Releases(files-01, files-02, ...)에 하나씩 올리고 주소·크기·SHA256을 attachments.json에 적는다.
# 하나 올릴 때마다 저장하므로 멈춰도 다시 실행하면 이어서 올린다.
##################################################

class AttachmentUploader:
    def __init__(self, blog_configuration : BlogConfiguration):
        self.blog_configuration    = blog_configuration
        self.token                 = subprocess.run(["gh", "auth", "token"], capture_output = True, text = True, check = True).stdout.strip()
        attachment_file_path       = blog_configuration.get_attachment_file_path()
        self.attachment_dictionary = json.loads(attachment_file_path.read_text(encoding = "utf-8")) if attachment_file_path.exists() else {}
        self.release_id_dictionary : Dict[str, int] = {}

    ##################################################
    # GitHub API
    ##################################################

    def _request(self, method : str, url : str, data : Any = None, header_dictionary : Optional[Dict[str, str]] = None) -> Any:
        request = urllib.request.Request(url, data = data, method = method, headers = {"Authorization" : f"Bearer {self.token}", "Accept" : "application/vnd.github+json", "User-Agent" : "blog-publisher", **(header_dictionary or {})})
        with urllib.request.urlopen(request, timeout = 900) as response:
            content_bytes = response.read()
            return json.loads(content_bytes) if content_bytes else None

    def _get_release_id(self, tag : str) -> int:
        if tag not in self.release_id_dictionary:
            base_url = f"https://api.github.com/repos/{self.blog_configuration.repository}/releases"
            try:
                release_dictionary = self._request("GET", f"{base_url}/tags/{tag}")
            except urllib.error.HTTPError as http_error:
                if http_error.code != 404:
                    raise
                body               = {"tag_name" : tag, "name" : f"블로그 첨부 파일 {tag[-2:]}", "body" : "https://devlack.com/blog/ 글의 첨부 파일이에요.", "make_latest" : "false"}
                release_dictionary = self._request("POST", base_url, json.dumps(body).encode("utf-8"))
            self.release_id_dictionary[tag] = release_dictionary["id"]
        return self.release_id_dictionary[tag]

    def _delete_asset(self, release_id : int, asset_name : str):
        for page in range(1, 11):
            asset_list = self._request("GET", f"https://api.github.com/repos/{self.blog_configuration.repository}/releases/{release_id}/assets?per_page=100&page={page}")
            for asset_dictionary in asset_list:
                if asset_dictionary["name"] == asset_name:
                    self._request("DELETE", asset_dictionary["url"])
                    return

    ##################################################
    # 업로드
    ##################################################

    def _get_next_tag(self) -> str:
        count_dictionary = {}
        for entry in self.attachment_dictionary.values():
            count_dictionary[entry["tag"]] = count_dictionary.get(entry["tag"], 0) + 1
        number = 1
        while count_dictionary.get(f"files-{number:02d}", 0) >= self.blog_configuration.maximum_release_asset_count:
            number += 1
        return f"files-{number:02d}"

    def _save(self):
        attachment_file_path = self.blog_configuration.get_attachment_file_path()
        temporary_file_path  = attachment_file_path.with_suffix(".tmp")
        temporary_file_path.write_text(json.dumps(self.attachment_dictionary, ensure_ascii = False, indent = 1), encoding = "utf-8")
        os.replace(temporary_file_path, attachment_file_path)

    def upload(self, path : str):
        file_path  = self.blog_configuration.file_root_directory_path / path
        tag        = self._get_next_tag()
        release_id = self._get_release_id(tag)
        # GitHub는 영문이 아닌 글자를 '.'으로 바꾸므로 GUID와 확장자만 남긴 이름으로 올린다.
        asset_name = file_path.name if file_path.name.isascii() and " " not in file_path.name else f"{file_path.name[:36]}{file_path.suffix}"
        url        = f"https://uploads.github.com/repos/{self.blog_configuration.repository}/releases/{release_id}/assets?name={quote(asset_name)}"
        with open(file_path, "rb") as buffered_reader:
            sha256 = hashlib.file_digest(buffered_reader, "sha256").hexdigest()
        size = file_path.stat().st_size
        for attempt_count in range(1, 7):
            try:
                with open(file_path, "rb") as buffered_reader:
                    asset_dictionary = self._request("POST", url, buffered_reader, {"Content-Type" : "application/octet-stream", "Content-Length" : str(size)})
                if asset_dictionary["size"] != size or asset_dictionary["digest"] != f"sha256:{sha256}":
                    self._request("DELETE", asset_dictionary["url"])
                    raise OSError(f"DIGEST MISMATCH : {path}")
                self.attachment_dictionary[path] = {"tag" : tag, "url" : asset_dictionary["browser_download_url"], "size" : size, "sha256" : sha256}
                self._save()
                return
            except urllib.error.HTTPError as http_error:
                message = http_error.read().decode("utf-8", "replace")[:300]
                print(f"UPLOAD FAILED : {path} - {http_error.code} {message}", flush = True)
                if http_error.code == 422 and "already_exists" in message:
                    # 지난번에 올리다 끊긴 파일이다.
                    self._delete_asset(release_id, asset_name)
                elif http_error.code in (403, 429):
                    time.sleep(int(http_error.headers.get("Retry-After") or 60 * 2 ** attempt_count))
                elif http_error.code < 500:
                    raise
            except OSError as os_error:
                print(f"UPLOAD FAILED : {path} - {os_error}", flush = True)
            time.sleep(10 * attempt_count)
        raise RuntimeError(f"UPLOAD GAVE UP : {path}")
