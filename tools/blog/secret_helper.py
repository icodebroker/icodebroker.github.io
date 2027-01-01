import re
import math
import zipfile

from typing  import List
from pathlib import Path
from typing  import Dict

##################################################
# 비밀 값 헬퍼
# 글과 첨부(ZIP 안의 파일 포함)에서 API 키, 개인 키로 보이는 문자열을 찾는다.
# 예시용 값(xxxx, your_key 등)은 글자 종류가 적거나 표시 단어가 있으면 뺀다.
##################################################

class SecretHelper:
    PATTERN_DICTIONARY = {
        "openai/anthropic" : r"\bsk-(?:ant-|proj-|svcacct-|or-v1-)?[A-Za-z0-9_\-]{32,}",
        "github"           : r"\b(?:gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{60,})",
        "aws"              : r"\bAKIA[0-9A-Z]{16}\b",
        "google"           : r"\bAIza[0-9A-Za-z_\-]{35}",
        "huggingface"      : r"\bhf_[A-Za-z0-9]{34}",
        "slack"            : r"\bxox[abp]-[0-9A-Za-z\-]{20,}",
        "tavily"           : r"\btvly-[A-Za-z0-9\-]{20,}",
        "langsmith"        : r"\blsv2_[a-z]{2}_[0-9a-f]{20,}",
        "private key"      : r"-----BEGIN (?:[A-Z]+ )*PRIVATE KEY-----\s*[A-Za-z0-9+/=\s\\n]{100,}"
    }
    TEXT_SUFFIX_SET    = {".cs", ".py", ".json", ".env", ".config", ".xml", ".txt", ".md", ".yml", ".yaml", ".toml", ".ini", ".js", ".ts", ".tsx", ".jsx", ".ipynb", ".html", ".sh", ".bat", ".ps1", ".pem", ".key", ".csproj", ".user", ".settings", ".properties", ".java", ".kt", ".dart", ".sql", ".csv", ".jsonl", ""}

    @staticmethod
    def _is_example(value : str) -> bool:
        if re.search(r"x{5,}|your|example|dummy|sample|1234567890|abcdefgh|\.\.\.", value, re.IGNORECASE):
            return True
        entropy = -sum(value.count(character) / len(value) * math.log2(value.count(character) / len(value)) for character in set(value))
        return entropy < 3.3

    @staticmethod
    def search_text(text : str) -> List[Dict[str, str]]:
        hit_list = []
        for name, pattern in SecretHelper.PATTERN_DICTIONARY.items():
            for value in sorted(set(re.findall(pattern, text))):
                if not SecretHelper._is_example(value):
                    hit_list.append({"type" : name, "masked" : f"{value[:10]}...{value[-4:]} ({len(value)})".replace("\n", " ")})
        return hit_list

    @staticmethod
    def search_file(file_path : Path) -> List[Dict[str, str]]:
        hit_list = []
        if zipfile.is_zipfile(file_path):
            with zipfile.ZipFile(file_path) as zip_file:
                for zip_info in zip_file.infolist():
                    if Path(zip_info.filename).suffix.lower() in SecretHelper.TEXT_SUFFIX_SET and zip_info.file_size < 20_000_000 and not zip_info.is_dir():
                        text      = zip_file.read(zip_info).decode("utf-8", "ignore")
                        hit_list += [{**hit_dictionary, "entry" : zip_info.filename} for hit_dictionary in SecretHelper.search_text(text)]
        elif file_path.suffix.lower() in SecretHelper.TEXT_SUFFIX_SET:
            hit_list = SecretHelper.search_text(file_path.read_text(encoding = "utf-8", errors = "ignore"))
        return hit_list
