import html

from typing       import Dict
from typing       import Any
from typing       import List
from urllib.parse import quote

##################################################
# 페이지 헬퍼
# 글 페이지와 목록 페이지의 HTML을 만든다. 머리글·바닥글과 색은 devlack.com의 site.css를 그대로 쓴다.
##################################################

class PageHelper:
    COLUMN_LIST = [("SUBJECT", "제목"), ("WRITE_DATE", "작성일"), ("CATEGORY2", "카테고리"), ("CATEGORY3", "대분류"), ("CATEGORY4", "태그"), ("CATEGORY5", "버전")]
    FILTER_LIST = [("SUBJECT", "제목"), ("WRITE_DATE", "작성일"), ("SEQUENCE", "순번"), ("CATEGORY2", "카테고리"), ("CATEGORY3", "대분류"), ("CATEGORY4", "태그"), ("CATEGORY5", "버전")]

    @staticmethod
    def get_document_path(sequence : str) -> str:
        return f"dev/{sequence[:6]}/{sequence}.html"

    @staticmethod
    def get_size_text(size : int) -> str:
        return f"{size / 1048576:.1f}MB" if size >= 1048576 else f"{max(1, round(size / 1024)):,}KB"

    @staticmethod
    def _get_page_html(title : str, description : str, url : str, version : str, body_html : str, head_html : str = "", script_html : str = "") -> str:
        title       = html.escape(title)
        description = html.escape(description)
        return f"""<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<script>(function(){{var t=null;try{{t=localStorage.getItem('theme')}}catch(e){{}}document.documentElement.setAttribute('data-theme',t==='light'?'light':'dark')}})()</script>
<title>{title} · devlack 블로그</title>
<meta name="description" content="{description}">
<meta property="og:type" content="article">
<meta property="og:site_name" content="devlack">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{description}">
<meta property="og:url" content="{url}">
<link rel="canonical" href="{url}">
<link rel="icon" href="/assets/favicon.png">
<link rel="stylesheet" href="/assets/css/site.css">
<link rel="stylesheet" href="/blog/blog.css?v={version}">
<link rel="stylesheet" href="https://cdn.jsdelivr.net/gh/orioncactus/pretendard@v1.3.9/dist/web/variable/pretendardvariable-dynamic-subset.min.css" media="print" onload="this.media='all'">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Nanum+Gothic+Coding:wght@400;700&amp;display=swap" media="print" onload="this.media='all'">
{head_html}</head>
<body>
<header class="site-header"><div class="wrap header-inner">
<a class="logo" href="/"><span class="logo-mark" aria-hidden="true">d</span><span class="logo-text">devlack</span></a>
<div class="header-tools"><nav class="blog-nav"><a href="/">프로그램</a><a href="/blog/" class="is-on">블로그</a></nav>
<button type="button" class="theme-toggle" id="theme-toggle" aria-label="다크 모드" title="다크 모드" aria-pressed="false"><svg class="icon-moon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z"/></svg><svg class="icon-sun" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg></button></div>
</div></header>
<main id="main" class="wrap blog">
{body_html}
</main>
<footer class="site-footer"><div class="wrap footer-inner"><p class="footer-links"><a href="/">프로그램</a><a href="/blog/">블로그</a><a href="https://github.com/icodebroker/blog/releases">GitHub</a></p><p class="footer-note">© devlack</p></div></footer>
<script src="/assets/js/site.js" defer></script>
{script_html}</body>
</html>
"""

    @staticmethod
    def _get_badge_html(parameter : str, value : str) -> str:
        return f'<a class="badge" href="/blog/?{parameter}={quote(value)}">{html.escape(value)}</a>' if value else ""

    @staticmethod
    def _get_attachment_html(attachment_list : List[Dict[str, Any]]) -> str:
        if not attachment_list:
            return ""
        item_html = ""
        for attachment in attachment_list:
            name = html.escape(attachment["name"])
            if attachment.get("url"):
                item_html += f'<li><a href="{html.escape(attachment["url"])}">{name}</a> <span>{PageHelper.get_size_text(attachment["size"])}</span></li>\n'
            else:
                item_html += f"<li>{name} <span>{attachment['note']}</span></li>\n"
        return f'<section class="files"><h2>첨부 파일</h2><ul>\n{item_html}</ul></section>\n'

    @staticmethod
    def get_document_html(metadata_dictionary : Dict[str, Any], content_html : str, description : str, attachment_list : List[Dict[str, Any]], site_url : str, version : str) -> str:
        sequence   = metadata_dictionary["SEQUENCE"]
        subject    = metadata_dictionary["SUBJECT"]
        tag_list   = [tag.strip() for tag in (metadata_dictionary.get("CATEGORY4") or "").split(",") if tag.strip()]
        badge_html = PageHelper._get_badge_html("category2", metadata_dictionary.get("CATEGORY2") or "") + "".join(PageHelper._get_badge_html("category4", tag) for tag in tag_list)
        body_html  = f"""<a class="back-link" id="back" href="/blog/"><span aria-hidden="true">←</span> 목록</a>
<article>
<h1>{html.escape(subject)}</h1>
<p class="meta"><time>{metadata_dictionary["WRITE_DATE"][:10]}</time>{badge_html}</p>
<div class="doc">{content_html}</div>
{PageHelper._get_attachment_html(attachment_list)}</article>"""
        script_html = "<script>document.getElementById('back').addEventListener('click',function(e){if(/\\/blog\\/(\\?|#|$)/.test(document.referrer)&&history.length>1){e.preventDefault();history.back()}})</script>\n"
        return PageHelper._get_page_html(subject, description or subject, f"{site_url}/{PageHelper.get_document_path(sequence)}", version, body_html, script_html = script_html)

    # 첫 쪽은 검색 목록을 받기 전에도 보이도록 미리 그려 둔다. 행 모양은 blog.js의 renderRow와 같아야 한다.
    @staticmethod
    def get_list_html(row_list : List[List[str]], page_row_count : int, site_url : str, version : str, index_version : str) -> str:
        filter_html = "".join(f'<label>{label}<input type="text" name="{field.lower()}" autocomplete="off"></label>' for field, label in PageHelper.FILTER_LIST)
        header_html = "".join(f'<th scope="col"><button type="button" data-sort="{field.lower()}">{label}</button></th>' for field, label in PageHelper.COLUMN_LIST)
        row_html    = ""
        for sequence, subject, write_date, category2, category3, category4, category5 in row_list[:page_row_count]:
            cell_html  = "".join(f"<td>{html.escape(value)}</td>" for value in (write_date, category2, category3, category4, category5))
            row_html  += f'<tr><td><a href="/blog/{PageHelper.get_document_path(sequence)}">{html.escape(subject)}</a></td>{cell_html}</tr>\n'
        head_html = '<script>if(location.search){document.documentElement.classList.add("is-query")}</script>\n<script type="speculationrules">{"prefetch":[{"where":{"href_matches":"/blog/dev/*"},"eagerness":"moderate"}]}</script>\n'
        body_html = f"""<h1>개발 코드</h1>
<form id="search-form" class="blog-search" role="search">
<div class="search-line"><label class="search"><span class="sr-only">전체 검색</span><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="11" cy="11" r="6.5" fill="none" stroke="currentColor" stroke-width="2"/><path d="m16 16 4 4" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg><input type="search" name="q" placeholder="제목, 카테고리, 태그에서 찾기" autocomplete="off"></label>
<button type="button" class="chip" id="reset">초기화</button></div>
<details id="filters"><summary>항목별로 찾기</summary><div class="filter-grid">{filter_html}</div></details>
</form>
<p class="result-count" id="result-count" aria-live="polite">{len(row_list):,}건</p>
<div class="table-wrap"><table class="list"><thead><tr>{header_html}</tr></thead>
<tbody id="rows">
{row_html}</tbody></table></div>
<p class="no-results" id="no-results" hidden>찾는 글이 없어요. 단어를 줄여 보세요.</p>
<nav class="pager" id="pager" aria-label="페이지"></nav>"""
        return PageHelper._get_page_html("개발 코드", f"C#, WPF, Python, LangChain 등 개발 예제 코드 {len(row_list):,}건", f"{site_url}/", version, body_html, head_html, f'<script src="/blog/blog.js?v={version}" data-index="/blog/index.json?v={index_version}" data-rows="{page_row_count}" defer></script>\n')
