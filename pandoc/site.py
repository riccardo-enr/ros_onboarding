"""Build the website: onboarding.tex -> one Markdown page per section -> Zensical.

Pandoc writes the whole guide as JSON; each top-level section becomes a page in
build/web/docs, links between sections become page links, and Zensical builds
build/web/site from the config in pandoc/zensical.toml plus the generated nav.
"""

import json
import shutil
import subprocess
from pathlib import Path

WEB = Path("build/web")
DOCS = WEB / "docs"
# Python-Markdown dialect: raw <div> instead of ::: fences, <figure> instead of
# implicit figures, no pandoc-only span or attribute syntax
MARKDOWN = (
    "markdown-fenced_divs-bracketed_spans-native_spans-implicit_figures"
    "-link_attributes-inline_code_attributes-raw_attribute-raw_tex-smart"
    "-simple_tables-multiline_tables-grid_tables"
)


def pandoc(*args: str, stdin: str | None = None) -> str:
    return subprocess.run(
        ["pandoc", *args], input=stdin, capture_output=True, text=True, check=True
    ).stdout


def walk(node, fn) -> None:
    if isinstance(node, dict):
        fn(node)
        node = list(node.values())
    if isinstance(node, list):
        for child in node:
            walk(child, fn)


def main() -> None:
    doc = json.loads(
        pandoc(
            "onboarding.tex",
            "-f",
            "latex+raw_tex",
            "-t",
            "json",
            "--lua-filter",
            "pandoc/callouts.lua",
        )
    )

    # split at each level-1 header; the title header (no id) opens index.md
    pages: list[tuple[str, list]] = []
    for block in doc["blocks"]:
        if block["t"] == "Header" and block["c"][0] == 1:
            pages.append((block["c"][1][0] or "index", []))
        pages[-1][1].append(block)

    # which page each header anchor lives on
    home = {}
    for name, blocks in pages:
        walk(blocks, lambda n: n.get("t") == "Header" and home.setdefault(n["c"][1][0], name))

    def relink(name: str):
        def fix(node) -> None:
            if node.get("t") != "Link":
                return
            target = node["c"][2]
            anchor = target[0][1:]
            if target[0].startswith("#") and home.get(anchor, name) != name:
                page = home[anchor]
                target[0] = f"{page}.md" + ("" if anchor == page else f"#{anchor}")

        return fix

    shutil.rmtree(WEB, ignore_errors=True)
    DOCS.mkdir(parents=True)
    for name, blocks in pages:
        walk(blocks, relink(name))
        page = {**doc, "meta": {}, "blocks": blocks}
        md = pandoc("-f", "json", "-t", MARKDOWN, "--wrap=none", stdin=json.dumps(page))
        (DOCS / f"{name}.md").write_text(md)

    shutil.copytree(
        "figures",
        DOCS / "figures",
        ignore=shutil.ignore_patterns("*.tex", "*.pdf", "*.py", "*.aux", "*.log", "*.dvi"),
    )
    shutil.copy("docs/onboarding.pdf", DOCS)

    nav = json.dumps([f"{name}.md" for name, _ in pages])
    config = Path("pandoc/zensical.toml").read_text()
    (WEB / "zensical.toml").write_text(
        config.replace("[project]\n", f"[project]\nnav = {nav}\n", 1)
    )
    subprocess.run(["zensical", "build", "--strict", "-f", str(WEB / "zensical.toml")], check=True)


if __name__ == "__main__":
    main()
