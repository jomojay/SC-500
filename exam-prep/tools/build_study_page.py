#!/usr/bin/env python3
"""Build a single-file, phone-friendly HTML study page from the exam-prep Markdown files.

Usage: python3 exam-prep/tools/build_study_page.py OUTPUT.html
Needs: pip install markdown
"""
import html
import re
import sys
from pathlib import Path

import markdown

ROOT = Path(__file__).resolve().parents[1]
EXT = ["tables", "md_in_html", "sane_lists"]


def md(text):
    out = markdown.markdown(text, extensions=EXT)
    # Wrap every table so it scrolls on narrow screens.
    out = out.replace("<table>", '<div class="scroll"><table>').replace("</table>", "</table></div>")
    # Open external links in a new context (the viewer opens them outside the page).
    out = re.sub(r'<a href="(https?://[^"]+)"', r'<a href="\1" target="_blank" rel="noopener"', out)
    # Repo-relative links don't resolve on the hosted page: keep the text only.
    out = re.sub(r'<a href="(?!https?://|#)[^"]*">(.*?)</a>', r"\1", out)
    return out


def strip_h1(text):
    return re.sub(r"\A# .*\n", "", text)


def questions_html(text):
    """Render each question as an article tagged with its domain for filtering."""
    parts = re.split(r"(?m)^## ", text)
    out = []
    for part in parts[1:]:
        title, body = part.split("\n", 1)
        dom = "d1" if "Domain 1" in title else "d2" if "Domain 2" in title else "d3" if "Domain 3" in title else "d4" if "Domain 4" in title else "cs"
        blocks = re.split(r"(?m)^### ", body)
        intro = blocks[0].replace("---", "").strip()
        out.append(f'<h3 class="qsec" data-d="{dom}">{html.escape(title.strip())}</h3>')
        if intro:
            out.append(f'<div class="qintro" data-d="{dom}">{md(intro)}</div>')
        for b in blocks[1:]:
            qid, qbody = b.split("\n", 1)
            qid = qid.strip()
            out.append(
                f'<article class="q" id="{qid.lower()}" data-d="{dom}"><header><b>{html.escape(qid)}</b>'
                f'<label><input type="checkbox" class="miss" data-q="{qid}"> missed</label></header>{md(qbody.strip())}</article>'
            )
    return "\n".join(out)


def main(dest):
    readme = (ROOT / "README.md").read_text()
    plan = strip_h1((ROOT / "01-study-plan.md").read_text())
    cheat = strip_h1((ROOT / "02-cheat-sheet.md").read_text())
    qs = (ROOT / "03-practice-questions.md").read_text()
    day = strip_h1((ROOT / "04-exam-day.md").read_text())
    count = len(re.findall(r"(?m)^### Q\d+", qs))
    facts = re.search(r"## Exam facts.*?\n\n(.*?)\n\n", readme, re.S).group(1)
    unverified = re.search(r"## What could not be verified\n\n(.*)", readme, re.S).group(1)

    page = TEMPLATE
    for k, v in {
        "{{FACTS}}": md(facts),
        "{{PLAN}}": md(plan),
        "{{CHEAT}}": md(cheat),
        "{{QUESTIONS}}": questions_html(qs),
        "{{DAY}}": md(day),
        "{{UNVERIFIED}}": md(unverified),
        "{{COUNT}}": str(count),
    }.items():
        page = page.replace(k, v)
    Path(dest).write_text(page)
    print(f"wrote {dest} ({len(page)//1024} KB, {count} questions)")


TEMPLATE = r"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>SC-500 study kit</title>
<meta name="claude:search" content="A one-week study kit for the Microsoft SC-500 Cloud and AI Security Engineer exam. It has a countdown, domain weights, a day-by-day plan, a cheat sheet of decision tables, and a filterable practice question bank with hidden answers and a missed-question tracker. Works like a phone-friendly exam prep workbook or flashcard deck.">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Inter+Tight:wght@600;700&family=Inter:wght@400;600&display=swap" rel="stylesheet">
<style>
:root{color-scheme:light dark;--bg:light-dark(#ffffff,#16191c);--ink:light-dark(#0d0f11,#eef1f3);--panel:light-dark(#d5dbe0,#22272c);--line:light-dark(#c3cad0,#343b42);--mute:light-dark(#4b545c,#a9b2ba);--red:#e8251a;--soft:light-dark(#f2f4f6,#1c2024)}
:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
*{box-sizing:border-box;min-width:0}
html{scroll-padding-top:64px}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.55 Inter,system-ui,sans-serif;overflow-x:clip}
h1,h2,h3{font-family:"Inter Tight",Inter,sans-serif;line-height:1.1}
h1{font-size:clamp(32px,6vw,52px);margin:0 0 8px}
h2{font-size:clamp(24px,4vw,34px);margin:40px 0 12px}
h3{font-size:20px;margin:28px 0 8px}
a{color:inherit;text-decoration-color:var(--red);text-underline-offset:3px}
.band{padding:clamp(24px,4vw,56px) max(5vw,16px)}
.wrap{max-width:1240px;margin:0 auto}
.top{background:var(--panel)}
.hero{display:grid;grid-template-columns:minmax(0,2fr) minmax(0,3fr);gap:clamp(20px,4vw,48px);align-items:stretch}
@media(max-width:760px){.hero{grid-template-columns:minmax(0,1fr)}}
.readout{background:#0d0f11;color:#fff;border-radius:6px;padding:24px;display:flex;flex-direction:column;justify-content:space-between;gap:16px}
.readout .n{font:700 clamp(64px,12vw,120px)/1 "Inter Tight",sans-serif;color:var(--red)}
.readout p{margin:0;color:#cfd5da}
.strips{display:flex;flex-direction:column;gap:10px;justify-content:center}
.strip{background:var(--bg);border-radius:4px;padding:10px 14px}
.strip .t{display:flex;justify-content:space-between;gap:12px;font-weight:600;font-size:15px}
.strip .t span:last-child{color:var(--mute);white-space:nowrap}
.bar{height:10px;background:var(--soft);border-radius:3px;margin-top:8px;overflow:hidden}
.bar i{display:block;height:100%;background:var(--ink)}
.bar i.hot{background:var(--red)}
nav{position:sticky;top:0;z-index:5;background:var(--bg);border-bottom:1px solid var(--line)}
nav .scroll{display:flex;gap:4px;max-width:1240px;margin:0 auto;padding:0 max(5vw,16px)}
nav a{flex:none;padding:14px 12px;font-weight:600;text-decoration:none;min-height:44px}
nav a:hover,nav a:focus-visible{color:var(--red)}
.scroll{overflow-x:auto}
table{border-collapse:collapse;width:100%;font-size:15px;margin:8px 0 16px}
th,td{border-bottom:1px solid var(--line);padding:8px 10px;text-align:left;vertical-align:top}
th{background:var(--soft);font-weight:600}
code{font-size:.9em;background:var(--soft);padding:1px 4px;border-radius:3px;overflow-wrap:anywhere}
pre{overflow-x:auto}
.q{border:1px solid var(--line);border-radius:6px;padding:14px 16px;margin:12px 0;background:var(--bg)}
.q header{display:flex;justify-content:space-between;align-items:center;gap:12px}
.q header b{font-family:"Inter Tight",sans-serif;font-size:18px}
.q label{display:flex;align-items:center;gap:6px;color:var(--mute);font-size:14px;min-height:44px;cursor:pointer}
.q input{width:20px;height:20px;accent-color:var(--red)}
.q.missed{border-color:var(--red)}
.q ul{padding-left:20px}
details{background:var(--soft);border-radius:4px;padding:8px 12px;margin-top:8px}
summary{cursor:pointer;font-weight:600;min-height:32px;display:flex;align-items:center}
.filters{display:flex;flex-wrap:wrap;gap:8px;margin:12px 0}
.filters button{font:600 15px Inter,sans-serif;padding:10px 14px;min-height:44px;border:1px solid var(--ink);background:var(--bg);color:var(--ink);border-radius:4px;cursor:pointer}
.filters button[aria-pressed=true]{background:var(--ink);color:var(--bg)}
.filters button:focus-visible,nav a:focus-visible,summary:focus-visible{outline:3px solid var(--red);outline-offset:2px}
.tally{font-weight:600}
.hide{display:none}
.note{color:var(--mute);font-size:14px}
section{max-width:1240px;margin:0 auto}
@media(max-width:600px){table{font-size:13px}}
</style></head><body>

<div class="top band"><div class="wrap hero">
  <div class="readout">
    <div><p>Days until the exam (Saturday 19 December 2026)</p><div class="n" id="days">6</div></div>
    <p>Pass mark 700 of 1000. 120 minutes. {{COUNT}} practice questions below, with answers hidden until you tap.</p>
  </div>
  <div>
    <h1>SC-500 study kit</h1>
    <p>Implementing End-to-End Security Controls for Cloud and AI Workloads. Checked against Microsoft Learn on 13 December 2026. Study hardest where the weight is highest.</p>
    <div class="strips">
      <div class="strip"><div class="t"><span>Storage, databases, networking</span><span>25-30% · Mon</span></div><div class="bar"><i class="hot" style="width:100%"></i></div></div>
      <div class="strip"><div class="t"><span>Identity, access, governance</span><span>20-25% · Tue</span></div><div class="bar"><i style="width:83%"></i></div></div>
      <div class="strip"><div class="t"><span>Compute: AI, VMs, app platform</span><span>20-25% · Wed</span></div><div class="bar"><i style="width:83%"></i></div></div>
      <div class="strip"><div class="t"><span>Posture: Defender, Sentinel, Security Copilot</span><span>20-25% · Thu</span></div><div class="bar"><i style="width:83%"></i></div></div>
    </div>
  </div>
</div></div>

<nav><div class="scroll"><a href="#plan">Plan</a><a href="#cheat">Cheat sheet</a><a href="#questions">Questions</a><a href="#examday">Exam day</a><a href="#facts">Facts</a></div></nav>

<main class="band">
<section id="plan"><h2>Day-by-day plan</h2>{{PLAN}}</section>
<section id="cheat"><h2>Cheat sheet</h2>{{CHEAT}}</section>
<section id="questions"><h2>Practice questions</h2>
<p class="note">Original exam-style questions, not real exam content. Tick "missed" on anything you got wrong or guessed; ticks stay in this browser only.</p>
<div class="filters" role="group" aria-label="Filter questions">
<button id="f-all" data-f="all" aria-pressed="true">All</button>
<button id="f-d2" data-f="d2" aria-pressed="false">Storage, DB, network</button>
<button id="f-d1" data-f="d1" aria-pressed="false">Identity, governance</button>
<button id="f-d3" data-f="d3" aria-pressed="false">Compute and AI</button>
<button id="f-d4" data-f="d4" aria-pressed="false">Posture, SIEM</button>
<button id="f-cs" data-f="cs" aria-pressed="false">Case studies</button>
<button id="f-miss" data-f="miss" aria-pressed="false">Missed only</button>
</div>
<p class="tally" id="tally">0 marked missed</p>
{{QUESTIONS}}
</section>
<section id="examday"><h2>Exam day</h2>{{DAY}}</section>
<section id="facts"><h2>Exam facts</h2>{{FACTS}}<h3>What could not be verified</h3>{{UNVERIFIED}}</section>
</main>

<script>
{
  const exam = new Date(2026, 11, 19);
  const now = new Date(); const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const d = Math.round((exam - today) / 864e5);
  document.getElementById('days').textContent = d > 0 ? d : (d === 0 ? 'Today' : 'Done');

  const KEY = 'sc500-missed';
  let missed = {};
  try { missed = JSON.parse(localStorage.getItem(KEY) || '{}'); } catch (e) { missed = {}; }
  const boxes = [...document.querySelectorAll('.miss')];
  const tally = document.getElementById('tally');
  const sync = () => {
    boxes.forEach(b => { b.checked = !!missed[b.dataset.q]; b.closest('.q').classList.toggle('missed', b.checked); });
    tally.textContent = Object.keys(missed).length + ' marked missed';
  };
  boxes.forEach(b => b.addEventListener('change', () => {
    if (b.checked) missed[b.dataset.q] = 1; else delete missed[b.dataset.q];
    try { localStorage.setItem(KEY, JSON.stringify(missed)); } catch (e) {}
    sync();
  }));
  sync();

  const btns = [...document.querySelectorAll('.filters button')];
  const items = [...document.querySelectorAll('#questions [data-d]')];
  btns.forEach(btn => btn.addEventListener('click', () => {
    const f = btn.dataset.f;
    btns.forEach(x => x.setAttribute('aria-pressed', x === btn ? 'true' : 'false'));
    items.forEach(el => {
      let show = f === 'all' || el.dataset.d === f;
      if (f === 'miss') show = el.classList.contains('q') && el.classList.contains('missed');
      el.classList.toggle('hide', !show);
    });
  }));
}
</script>
</body></html>
"""

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "sc500-study-kit.html")
