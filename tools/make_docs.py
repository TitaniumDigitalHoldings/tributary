# SPDX-License-Identifier: Apache-2.0
"""Builds the two PDFs that ship with this repository:

  docs/TUTORIAL.pdf       the codelab (docs/CODELAB.md), with a cover, the
                          real output of its tested run on QNX
                          (results/qnx/codelab.log) and its two source files;
  docs/PROJECT-GUIDE.pdf  the project for a judge: what it is and why QNX,
                          the architecture, the evidence of QNX use, what is
                          proven and where the logs are, how to build and run
                          it, the limits, provenance and licenses.

Everything comes from files in this repository; nothing is typed in twice.
The PDFs are printed by Chrome headless, locally, with a throwaway profile.

Usage: python tools/make_docs.py [--name "Entry Name"]   (default: the name in
README.md's title, "Tributary")
"""
from __future__ import annotations

import argparse
import html
import os
import re
import subprocess
import tempfile
from pathlib import Path

import markdown
from pypdf import PdfReader

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
CHROME = Path("C:/Program Files/Google/Chrome/Application/chrome.exe")

CSS = """
@page { size: Letter; margin: 18mm 17mm 18mm 17mm;
        @bottom-right { content: counter(page); font: 9pt 'Segoe UI', Arial, sans-serif; color: #667; } }
body { font: 10.5pt/1.45 'Segoe UI', Arial, sans-serif; color: #1b2330; }
h1 { font-size: 20pt; margin: 0 0 8pt; color: #0c1a2b; }
h2 { font-size: 14.5pt; margin: 18pt 0 6pt; color: #0c1a2b; border-bottom: 1.5pt solid #40baa0; padding-bottom: 2pt; }
h3 { font-size: 11.5pt; margin: 12pt 0 4pt; }
h2, h3 { break-after: avoid; page-break-after: avoid; }
p, li { margin: 3pt 0; }
code { font: 8.8pt 'Cascadia Mono', Consolas, monospace; background: #f0f3f6; padding: 0 2pt; border-radius: 2pt; }
pre { font: 8.3pt/1.35 'Cascadia Mono', Consolas, monospace; background: #f4f6f8; border: 0.6pt solid #d5dbe1;
      padding: 6pt 8pt; white-space: pre-wrap; word-break: break-word; page-break-inside: avoid; }
pre code { background: none; padding: 0; font-size: inherit; }
pre.capture { background: #0f1720; color: #e6edf3; border: none; page-break-inside: auto; }
table { border-collapse: collapse; width: 100%; font-size: 8.4pt; margin: 6pt 0; page-break-inside: auto; }
th, td { border: 0.6pt solid #c9d1d9; padding: 3pt 4pt; vertical-align: top; text-align: left; }
th { background: #e8eef3; }
tr { page-break-inside: avoid; }
td code, th code { font-size: 7.8pt; }
.cover { height: 225mm; display: flex; flex-direction: column; justify-content: center; page-break-after: always; }
.cover .name { font-size: 40pt; font-weight: 700; color: #0c1a2b; margin: 0; }
.cover .rule { width: 60mm; height: 2.2mm; background: #40baa0; margin: 10pt 0 14pt; }
.cover .what { font-size: 16pt; color: #2b3a4d; margin: 0 0 18pt; }
.cover .meta { font-size: 10.5pt; color: #4a5a6c; margin: 2pt 0; }
.note { font-size: 9pt; color: #4a5a6c; }
.diagram { margin: 8pt 0 4pt; page-break-inside: avoid; }
.break { page-break-before: always; }
"""


def git(*args: str) -> str:
    return subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True,
                          check=True).stdout.strip()


def deepen(text: str) -> str:
    """Our Markdown nests lists under list items with 2 spaces, and puts
    fenced code inside list items; python-markdown wants 4 spaces and cannot
    fence code inside a list. So: indentation doubles outside top-level code
    blocks, and a fenced block inside a list item becomes an indented one."""
    out, fence_indent = [], None
    for line in text.split("\n"):
        lead = len(line) - len(line.lstrip(" "))
        if line.lstrip().startswith("```"):
            if fence_indent is None:
                fence_indent = lead
                out.append(line if lead == 0 else "")
            else:
                out.append(line if fence_indent == 0 else "")
                fence_indent = None
            continue
        if fence_indent == 0:
            out.append(line)
        elif fence_indent is not None:
            out.append(" " * (2 * fence_indent + 4) + line[fence_indent:])
        else:
            # A list item right after a more deeply indented line (the
            # previous item's text) needs a blank line, or it is read as more
            # of that text.
            if re.match(r"^\s*([-*]|\d+\.)\s", line) and out and out[-1].strip():
                prev = out[-1]
                if len(prev) - len(prev.lstrip(" ")) > 2 * lead and not re.match(r"^\s*([-*]|\d+\.)\s", prev):
                    out.append("")
            out.append(" " * (2 * lead) + line[lead:])
    return "\n".join(out)


def md(text: str) -> str:
    out = markdown.markdown(deepen(text), extensions=["tables", "fenced_code", "sane_lists"])
    # A link to a file of the repository has no address a PDF can use (Chrome
    # would make it a file:// link into the temporary folder it printed
    # from), so it stays as plain text; web links stay links.
    return re.sub(r'<a href="(?!https?://)[^"]*">(.*?)</a>', r"\1", out, flags=re.S)


def sections(path: Path) -> dict[str, str]:
    """A Markdown file's "## " sections by title, without the heading line."""
    found: dict[str, str] = {}
    title = "_top"
    lines: list[str] = []
    for line in path.read_text(encoding="utf-8").split("\n"):
        if line.startswith("## "):
            found[title] = "\n".join(lines)
            title, lines = line[3:].strip(), []
        else:
            lines.append(line)
    found[title] = "\n".join(lines)
    return found


def cover(name: str, what: str, meta: list[str]) -> str:
    rows = "".join(f'<p class="meta">{html.escape(m)}</p>' for m in meta)
    return (f'<div class="cover"><p class="name">{html.escape(name)}</p><div class="rule"></div>'
            f'<p class="what">{html.escape(what)}</p>{rows}</div>')


def stamp(log: Path) -> str:
    for line in log.read_text(encoding="utf-8").split("\n"):
        if line.startswith("# commit: "):
            return line[len("# commit: "):]
    return "unknown"


DIAGRAM = """
<svg class="diagram" viewBox="0 0 760 330" width="100%" xmlns="http://www.w3.org/2000/svg"
     font-family="Segoe UI, Arial" font-size="12">
  <defs><marker id="a" markerWidth="9" markerHeight="7" refX="8" refY="3.5" orient="auto">
    <path d="M0,0 L9,3.5 L0,7 z" fill="#2b3a4d"/></marker></defs>
  <rect x="10" y="40" width="150" height="56" rx="6" fill="#fff4e0" stroke="#c98a1b"/>
  <text x="85" y="63" text-anchor="middle" font-weight="600">Microcontroller</text>
  <text x="85" y="81" text-anchor="middle" font-size="10.5">XRCE client (mcu_sim)</text>
  <rect x="190" y="10" width="420" height="300" rx="8" fill="#f3f7fb" stroke="#5b7290"/>
  <text x="400" y="30" text-anchor="middle" font-weight="700">QNX OS 8.0 (SLM starts and restarts everything)</text>
  <rect x="210" y="45" width="150" height="46" rx="5" fill="#fff" stroke="#5b7290"/>
  <text x="285" y="66" text-anchor="middle">/dev/ser2</text>
  <text x="285" y="82" text-anchor="middle" font-size="10">devc-ser8250</text>
  <rect x="420" y="45" width="170" height="46" rx="5" fill="#e6f6f1" stroke="#2f9c84"/>
  <text x="505" y="66" text-anchor="middle" font-weight="600">MicroXRCEAgent</text>
  <text x="505" y="82" text-anchor="middle" font-size="10">serial, user 1000</text>
  <rect x="210" y="125" width="150" height="46" rx="5" fill="#fff" stroke="#5b7290"/>
  <text x="285" y="146" text-anchor="middle">any QNX writer</text>
  <text x="285" y="162" text-anchor="middle" font-size="10">echo, a control loop</text>
  <rect x="210" y="200" width="380" height="92" rx="6" fill="#eef2ff" stroke="#4a5fc1"/>
  <text x="400" y="218" text-anchor="middle" font-weight="700">ros2fs: resource manager at /dev/ros2 (user 1001)</text>
  <rect x="222" y="228" width="160" height="52" rx="5" fill="#fff" stroke="#4a5fc1"/>
  <text x="302" y="248" text-anchor="middle" font-size="10.5">resmgr thread</text>
  <text x="302" y="264" text-anchor="middle" font-size="9.5">copy, reply, never the network</text>
  <rect x="418" y="228" width="160" height="52" rx="5" fill="#fff" stroke="#4a5fc1"/>
  <text x="498" y="248" text-anchor="middle" font-size="10.5">publisher thread</text>
  <text x="498" y="264" text-anchor="middle" font-size="9.5">XRCE session over UDP</text>
  <rect x="420" y="125" width="170" height="46" rx="5" fill="#e6f6f1" stroke="#2f9c84"/>
  <text x="505" y="146" text-anchor="middle" font-weight="600">MicroXRCEAgent</text>
  <text x="505" y="162" text-anchor="middle" font-size="10">UDP 8888, user 1000</text>
  <rect x="640" y="85" width="110" height="80" rx="6" fill="#f0f0f0" stroke="#777"/>
  <text x="695" y="112" text-anchor="middle" font-weight="600">DDS</text>
  <text x="695" y="130" text-anchor="middle" font-size="10">ROS 2 topics</text>
  <text x="695" y="146" text-anchor="middle" font-size="10">/chatter, /mcu/...</text>
  <line x1="160" y1="68" x2="208" y2="68" stroke="#2b3a4d" marker-end="url(#a)"/>
  <line x1="360" y1="68" x2="418" y2="68" stroke="#2b3a4d" marker-end="url(#a)"/>
  <line x1="285" y1="171" x2="285" y2="226" stroke="#2b3a4d" marker-end="url(#a)"/>
  <text x="292" y="196" font-size="10">write() = QNX message</text>
  <line x1="382" y1="254" x2="416" y2="254" stroke="#2b3a4d" marker-end="url(#a)"/>
  <text x="384" y="246" font-size="9">queue</text>
  <line x1="505" y1="228" x2="505" y2="173" stroke="#2b3a4d" marker-end="url(#a)"/>
  <line x1="590" y1="68" x2="638" y2="105" stroke="#2b3a4d" marker-end="url(#a)"/>
  <line x1="590" y1="148" x2="638" y2="135" stroke="#2b3a4d" marker-end="url(#a)"/>
</svg>
<p class="note">Each piece runs under its own type on the security-policy image (DECISIONS.md D17).</p>
"""


def guide(name: str) -> str:
    readme = sections(ROOT / "README.md")
    top = readme["_top"].split("\n")
    intro = "\n".join(l for l in top if not l.startswith("# ") and "Working title" not in l)
    summary = (ROOT / "results/check-all-summary.log").read_text(encoding="utf-8")
    passed = [l[6:] for l in summary.split("\n") if l.startswith("PASS  ")]
    failed = [l for l in summary.split("\n") if l.startswith("FAIL  ")]
    secpol = (ROOT / "results/qnx/secpol.log").read_text(encoding="utf-8")
    secpol_ok = [l[len("-- ok: "):] for l in secpol.split("\n") if l.startswith("-- ok: ")]
    fits = re.sub(r"```.*?```", "", readme["How it fits together"], flags=re.S)
    proven = [
        "## What is proven, and where the logs are",
        f"The last full run on the main image (`scripts/check-all.sh`, commit {stamp(ROOT / 'results/check-all-summary.log')}) "
        f"passed {len(passed)} of {len(passed) + len(failed)} steps (`results/check-all-summary.log`):",
        "",
        *[f"- {p}" for p in passed],
        "",
        f"The security policy runs on a second image (`scripts/secpol.sh enforce`, commit "
        f"{stamp(ROOT / 'results/qnx/secpol.log')}): {len(secpol_ok)} checks pass (`results/qnx/secpol.log`). Among them:",
        "",
        *[f"- {c}" for c in secpol_ok if any(k in c for k in ("byte for byte", "cannot write", "cannot serve",
                                                              "cannot register", "runs as"))],
        "",
        "Every log in `results/` starts with the command that made it and the commit it ran from.",
    ]
    why = """## Why QNX

- **Message passing with priority inheritance.** A `write()` to `/dev/ros2` is a QNX message, served at the
  writer's own priority. ros2fs's resource-manager thread only copies and replies; the network is another
  thread's job. A kernel trace on QNX shows that thread only receiving, running and ready, at the writer's
  priority, with the Agent dead and every CPU busy (`results/qnx/trace/summary.log`).
- **Resource managers.** Any QNX program, even a shell, can publish to ROS 2 with a plain `write()`; the
  kernel and the file-system API do the rest.
- **SLM.** QNX's System Launch and Monitor starts the Agents and ros2fs and restarts one that dies (shown for
  the UDP Agent and ros2fs); the bridge reconnects by itself (`results/qnx/slm.log`, `results/qnx/demo.log`).
- **Security policies.** On a second image, each piece runs under its own type, and a program of an Agent's
  type cannot write to `/dev/ros2` (`results/qnx/secpol.log`).
- **QNX's own ROS 2 stack** has ROS 2 Jazzy, Nav2, ros2_control and MoveIt 2, but not micro-ROS's Agent, the
  bridge a robot's microcontrollers need.
"""
    parts = [
        cover(name, "micro-ROS's bridge, ported to QNX OS 8.0, with a plain write() into ROS 2",
              ["Project guide", "QNX Global Hackathon 2026, Open-Source Contribution & Ports",
               f"Built from repository commit {git('rev-parse', '--short', 'HEAD')}, {git('log', '-1', '--format=%cd', '--date=format:%B %d, %Y')}"]),
        "<h2>What it is</h2>", md(intro.replace("[ENTRY NAME]", name)),
        md(why),
        '<h2 class="break">How it fits together</h2>', DIAGRAM, md(fits),
        '<h2 class="break">Evidence of QNX use</h2>', md(readme["Evidence of QNX use"]),
        md("\n".join(proven)),
        '<h2 class="break">Build and run</h2>', md(readme["Build and run"]),
        "<h2>What the tests found</h2>", md(readme["What the tests found"]),
        '<h2 class="break">Limitations and scope</h2>', md(readme["Limitations and scope"]),
        "<h2>Provenance</h2>", md(readme["Provenance"]),
        "<h2>License</h2>", md(readme["License"]),
    ]
    return "\n".join(parts)


def tutorial(name: str) -> str:
    text = (DOCS / "CODELAB.md").read_text(encoding="utf-8")
    title = text.split("\n", 1)[0].lstrip("# ").replace("Codelab: ", "")
    body = text.split("\n", 1)[1]
    log = ROOT / "results/qnx/codelab.log"
    parts = [
        cover(f"{name} codelab", title[0].upper() + title[1:],
              ["A tutorial for QNX OS 8.0, about 30 minutes",
               f"Every step was run on QNX OS 8.0 x86_64 in QEMU by scripts/codelab-check.sh, commit {stamp(log)}",
               "QNX Global Hackathon 2026"]),
        md(body),
        '<h2 class="break">The run that tested it</h2>',
        md("This is `results/qnx/codelab.log`, the terminal output of `scripts/codelab-check.sh` running every "
           "step above on QNX OS 8.0 in QEMU. Process IDs and counts change from run to run."),
        f'<pre class="capture">{html.escape(log.read_text(encoding="utf-8"))}</pre>',
        '<h2 class="break">The two files</h2>',
        "<h3>docs/codelab/handoff.c</h3>",
        f"<pre>{html.escape((DOCS / 'codelab/handoff.c').read_text(encoding='utf-8'))}</pre>",
        "<h3>docs/codelab/flood.c</h3>",
        f"<pre>{html.escape((DOCS / 'codelab/flood.c').read_text(encoding='utf-8'))}</pre>",
    ]
    return "\n".join(parts)


def print_pdf(body: str, title: str, out: Path) -> int:
    page = (f"<!DOCTYPE html><html><head><meta charset='utf-8'><title>{html.escape(title)}</title>"
            f"<style>{CSS}</style></head><body>{body}</body></html>")
    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / "page.html"
        source.write_text(page, encoding="utf-8")
        subprocess.run([str(CHROME), "--headless=new", "--disable-gpu", "--no-first-run",
                        f"--user-data-dir={Path(tmp) / 'profile'}", "--no-pdf-header-footer",
                        f"--print-to-pdf={out}", source.as_uri()],
                       capture_output=True, text=True, check=True, timeout=120)
    return len(PdfReader(str(out)).pages)


def user_name() -> str:
    """This machine's user: from the repository's folder (C:/Users/<name>/...)
    or the environment, never from a file."""
    parts = [part.lower() for part in ROOT.parts]
    if "users" in parts and parts.index("users") + 1 < len(ROOT.parts):
        return ROOT.parts[parts.index("users") + 1]
    return os.environ.get("USERNAME", "")


def leaks(pdf: Path) -> list[str]:
    """What in a PDF names this machine's user (DECISIONS.md D19): a Windows
    user's folder or the user's name, in its text, its links or its bytes."""
    reader = PdfReader(str(pdf))
    text = "\n".join(page.extract_text() for page in reader.pages)
    links = []
    for page in reader.pages:
        for annot in page.get("/Annots") or []:
            action = annot.get_object().get("/A")
            if action is not None and "/URI" in action:
                links.append(str(action["/URI"]))
    folder = re.compile(r"([A-Za-z]:|/mnt/[A-Za-z]|/[A-Za-z])[/\\]Users[/\\][^<]", re.I)
    name = user_name()
    found = []
    for where, content in (("text", text), ("links", "\n".join(links)),
                           ("bytes", pdf.read_bytes().decode("latin-1"))):
        if folder.search(content):
            found.append(f"a user's folder in its {where}")
        if name and re.search(rf"\b{re.escape(name)}\b", content, re.I):
            found.append(f"the user's name in its {where}")
    return found


def main() -> None:
    parser = argparse.ArgumentParser()
    title = (ROOT / "README.md").read_text(encoding="utf-8").split("\n", 1)[0]
    parser.add_argument("--name", default=title[2:].split(":", 1)[0].strip() if ":" in title else "[ENTRY NAME]")
    args = parser.parse_args()
    for body, title, out in ((tutorial(args.name), f"{args.name} codelab", DOCS / "TUTORIAL.pdf"),
                             (guide(args.name), f"{args.name} project guide", DOCS / "PROJECT-GUIDE.pdf")):
        pages = print_pdf(body, title, out)
        found = leaks(out)
        if found:
            raise SystemExit(f"make_docs.py: docs/{out.name} names this machine's user: {'; '.join(found)}")
        print(f"make_docs.py: docs/{out.name}, {pages} pages, names no user")


if __name__ == "__main__":
    main()
