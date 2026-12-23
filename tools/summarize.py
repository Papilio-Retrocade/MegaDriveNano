#!/usr/bin/env python3
"""Print logic / registers / BSRAM / DSP and clock Fmax of a Gowin build.
Usage: summarize.py [impl dir (default impl)]. Reads gwsynthesis *_syn.rpt.html, pnr *.rpt.txt and *.tr."""
import glob, html, os, re, sys

impl = sys.argv[1] if len(sys.argv) > 1 else "impl"

def flat(path):
    t = open(path, encoding="utf-8", errors="replace").read()
    t = html.unescape(re.sub(r"<[^>]+>", "|", t))
    return re.sub(r"[\s|]+", "|", t)

def main():
    syn = glob.glob(os.path.join(impl, "gwsynthesis", "*_syn.rpt.html"))
    if syn:
        t = flat(syn[0])
        i = t.find("Resource Utilization Summary")
        seg = t[i:i + 600]
        for key, pat in (("Logic", r"Logic\|([^|]+\|[^|]+)\|"), ("Register", r"Register\|(\d+ / \d+)\|(\d+%)"),
                         ("BSRAM", r"BSRAM\|(\d+ / \d+)\|(\d+%)")):
            m = re.search(pat, seg)
            if m: print("synth", key, m.group(0).replace("|", " "))
    for rpt in sorted(glob.glob(os.path.join(impl, "pnr", "*.rpt.txt")), key=os.path.getmtime)[-1:]:
        txt = open(rpt, encoding="utf-8", errors="replace").read()
        for key in ("Logic", "Register", "BSRAM", "DSP", "I/O Port"):
            m = re.search(r"^\s*%s\s*\|\s*([^|\n]+)\|?\s*([^|\n]*)" % re.escape(key), txt, re.M)
            if m: print("pnr  ", key, m.group(1).strip(), m.group(2).strip())
        i = txt.find("Max Frequency Summary")
        if i >= 0: print(txt[i:i + 1500])
        for key in ("Setup", "Hold"):
            m = re.search(r"Numbers of %s Violated Endpoints>:\s*(\d+)" % key, txt)
            if m: print("violated", key, m.group(1))
    for tr in glob.glob(os.path.join(impl, "pnr", "*.tr")):
        t = open(tr, encoding="utf-8", errors="replace").read()
        for key in ("Setup", "Hold"):
            m = re.search(r"<Numbers of %s Violated Endpoints>:\s*(\d+)" % key, t)
            if m: print("tr violated", key, m.group(1))
main()
