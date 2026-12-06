#!/usr/bin/env python3
"""Meritium fundraising — markdown to PDF via Chrome headless.

ARCHIVED 2026-12-06: the plan was abandoned and the generated pdf/ exports were
deleted with it. Kept as a record of how they were produced; do not send output.

Reads *.md, wraps in HTML with Chinese-friendly CSS, then hands off to Chrome.

Usage:
    cd fundraising && python3 build-pdfs.py
"""
import subprocess
import sys
from pathlib import Path

import markdown

CSS = """
@page {
  size: A4;
  margin: 2cm 2cm 2.5cm 2cm;
  @bottom-center {
    content: counter(page) " / " counter(pages);
  }
}

body {
  font-family: -apple-system, "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei",
               "Helvetica Neue", Arial, sans-serif;
  font-size: 11pt;
  line-height: 1.65;
  color: #1a1a1a;
  max-width: 100%;
  margin: 0;
  padding: 0;
}

h1 {
  font-size: 22pt;
  font-weight: 700;
  color: #0a0a0a;
  border-bottom: 3px solid #0a0a0a;
  padding-bottom: 0.35em;
  margin-top: 0;
  margin-bottom: 0.8em;
  page-break-after: avoid;
}

h2 {
  font-size: 16pt;
  font-weight: 700;
  color: #0a0a0a;
  margin-top: 1.6em;
  margin-bottom: 0.6em;
  border-left: 4px solid #0a0a0a;
  padding-left: 0.6em;
  page-break-after: avoid;
}

h3 {
  font-size: 13pt;
  font-weight: 600;
  color: #1a1a1a;
  margin-top: 1.3em;
  margin-bottom: 0.5em;
  page-break-after: avoid;
}

h4 {
  font-size: 11.5pt;
  font-weight: 600;
  color: #2a2a2a;
  margin-top: 1em;
  margin-bottom: 0.4em;
  page-break-after: avoid;
}

p {
  margin: 0.5em 0 0.8em 0;
  text-align: justify;
}

strong { font-weight: 700; color: #000; }
em { font-style: italic; }

code {
  font-family: "SF Mono", Menlo, Monaco, Consolas, monospace;
  font-size: 9.5pt;
  background: #f4f4f4;
  padding: 0.12em 0.35em;
  border-radius: 3px;
  color: #c7254e;
}

pre {
  background: #f6f8fa;
  border: 1px solid #e1e4e8;
  border-radius: 5px;
  padding: 0.9em 1em;
  overflow-x: auto;
  font-size: 9.5pt;
  line-height: 1.45;
  page-break-inside: avoid;
}

pre code { background: transparent; color: #24292e; padding: 0; font-size: inherit; }

blockquote {
  border-left: 4px solid #c8c8c8;
  background: #fafafa;
  margin: 0.8em 0;
  padding: 0.5em 1em;
  color: #555;
  font-style: italic;
}

ul, ol { margin: 0.5em 0 0.8em 0; padding-left: 1.6em; }
li { margin: 0.2em 0; }
li > p { margin: 0.2em 0; }

table {
  border-collapse: collapse;
  width: 100%;
  margin: 0.8em 0;
  font-size: 10pt;
  page-break-inside: avoid;
}

th {
  background: #0a0a0a;
  color: #fff;
  padding: 0.55em 0.7em;
  text-align: left;
  font-weight: 600;
  border: 1px solid #0a0a0a;
}

td {
  padding: 0.45em 0.7em;
  border: 1px solid #ddd;
  vertical-align: top;
}

tr:nth-child(even) td { background: #fafafa; }

hr { border: none; border-top: 1px solid #d0d0d0; margin: 1.8em 0; }

a { color: #0366d6; text-decoration: none; }

blockquote:first-of-type {
  background: #fff8e7;
  border-left-color: #f0b429;
  font-style: normal;
  font-size: 10pt;
  color: #594900;
}

input[type="checkbox"] { margin-right: 0.3em; }

h2, h3 { font-feature-settings: "liga" 1; }

body > h1:first-child {
  font-size: 28pt;
  text-align: left;
  border-bottom-width: 4px;
  margin-bottom: 0.3em;
}
"""

HTML_TEMPLATE = """<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<title>{title}</title>
<style>{css}</style>
</head>
<body>
{body}
</body>
</html>
"""

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"


def convert(md_path: Path, out_dir: Path) -> Path | None:
    text = md_path.read_text(encoding="utf-8")
    html_body = markdown.markdown(
        text,
        extensions=["tables", "fenced_code", "nl2br", "sane_lists"],
    )
    title = md_path.stem
    html_full = HTML_TEMPLATE.format(title=title, css=CSS, body=html_body)

    html_path = out_dir / f"{md_path.stem}.html"
    pdf_path = out_dir / f"{md_path.stem}.pdf"
    html_path.write_text(html_full, encoding="utf-8")

    cmd = [
        CHROME,
        "--headless=new",
        "--disable-gpu",
        "--no-pdf-header-footer",
        f"--print-to-pdf={pdf_path}",
        f"file://{html_path.absolute()}",
    ]
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    if result.returncode != 0:
        print(f"[ERR] {md_path.name}:\n{result.stderr}", file=sys.stderr)
        return None
    print(f"[OK]  {md_path.name}  ->  {pdf_path.name}  ({pdf_path.stat().st_size // 1024} KB)")
    return pdf_path


def main():
    src = Path(__file__).parent
    out = src / "pdf"
    out.mkdir(exist_ok=True)

    md_files = sorted(src.glob("*.md"))
    print(f"Converting {len(md_files)} markdown files to PDF...")
    print(f"Output: {out}\n")

    for md in md_files:
        convert(md, out)

    # cleanup intermediate html
    for h in out.glob("*.html"):
        h.unlink()


if __name__ == "__main__":
    main()
