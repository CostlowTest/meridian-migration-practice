#!/usr/bin/env python3
"""Compare two Moderne VulnerabilityReport CSVs (before / after a recipe run).

Usage: vuln_compare.py BEFORE.csv AFTER.csv OUT_DIR [--kev KEV.json] [--title TITLE]

Writes to OUT_DIR:
  report.html   - full report for the Harness Artifacts tab
  summary.md    - short Markdown summary for PR comments
  outputs.env   - KEY=VALUE lines (for Harness output variables)
  per-repo/<repo>.md - per-repo Markdown summary for that repo's PR comment
Standard library only.
"""
import argparse, collections, csv, html, json, os, urllib.request

SEVS = ["CRITICAL", "HIGH", "MODERATE", "LOW"]
KEV_URL = "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json"


def load(path):
    with open(path, newline="") as f:
        rows = list(csv.DictReader(l for l in f if not l.startswith("#")))
    uniq = {}
    for r in rows:
        repo = r["repositoryPath"].split("/")[-1]
        uniq[(repo, r["cve"], r["groupId"], r["artifactId"])] = r
    return uniq


def load_kev(path):
    try:
        if path:
            data = json.load(open(path))
        else:
            with urllib.request.urlopen(KEV_URL, timeout=20) as resp:
                data = json.load(resp)
        return {v["cveID"] for v in data["vulnerabilities"]}
    except Exception as e:  # report still works without KEV data
        print(f"warning: KEV list unavailable ({e}); KEV marks omitted")
        return set()


def sev_counts(findings):
    c = collections.Counter(r["severity"] for r in findings.values())
    return {s: c.get(s, 0) for s in SEVS}


def per_repo(findings):
    out = collections.defaultdict(lambda: {s: 0 for s in SEVS})
    for (repo, *_), r in findings.items():
        if r["severity"] in SEVS:
            out[repo][r["severity"]] += 1
    return out


def cves(findings):
    return {r["cve"]: r for r in findings.values()}


def pct(before, after):
    return 0 if before == 0 else round(100 * (before - after) / before)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("before"); ap.add_argument("after"); ap.add_argument("out")
    ap.add_argument("--kev")
    ap.add_argument("--scanned-after", help="file listing repos whose after-scan succeeded, one per line; "
                    "other repos are excluded from both sides and listed as not compared")
    ap.add_argument("--title", default="Meridian Payments: vulnerabilities before and after modernization")
    a = ap.parse_args()
    os.makedirs(os.path.join(a.out, "per-repo"), exist_ok=True)

    b, af = load(a.before), load(a.after)
    not_compared = []
    if a.scanned_after:
        ok = {l.strip().split("/")[-1] for l in open(a.scanned_after) if l.strip()}
        not_compared = sorted({k[0] for k in b} - ok)
        b = {k: v for k, v in b.items() if k[0] in ok}
        af = {k: v for k, v in af.items() if k[0] in ok}
    kev = load_kev(a.kev)
    bs, as_ = sev_counts(b), sev_counts(af)
    bc, ac = cves(b), cves(af)
    removed = sorted(set(bc) - set(ac), key=lambda c: (SEVS.index(bc[c]["severity"]) if bc[c]["severity"] in SEVS else 9, c))
    added = sorted(set(ac) - set(bc))
    kev_before = sorted(set(bc) & kev); kev_after = sorted(set(ac) & kev)
    bt, at = sum(bs.values()), sum(as_.values())
    br, ar = per_repo(b), per_repo(af)
    repos = sorted(set(br) | set(ar))

    # outputs.env
    with open(os.path.join(a.out, "outputs.env"), "w") as f:
        f.write(f"FINDINGS_BEFORE={bt}\nFINDINGS_AFTER={at}\nFINDINGS_REDUCTION_PCT={pct(bt, at)}\n")
        f.write(f"CRITICAL_BEFORE={bs['CRITICAL']}\nCRITICAL_AFTER={as_['CRITICAL']}\n")
        f.write(f"HIGH_BEFORE={bs['HIGH']}\nHIGH_AFTER={as_['HIGH']}\n")
        f.write(f"CVES_BEFORE={len(bc)}\nCVES_AFTER={len(ac)}\nCVES_REMOVED={len(removed)}\nCVES_NEW={len(added)}\n")
        f.write(f"REPOS_NOT_COMPARED={len(not_compared)}\n")
        f.write(f"KEV_BEFORE={len(kev_before)}\nKEV_AFTER={len(kev_after)}\n")

    # summary.md
    def table_md(bs, as_):
        rows = ["| Severity | Before | After | Change |", "|---|---:|---:|---:|"]
        for s in SEVS:
            rows.append(f"| {s.title()} | {bs[s]} | {as_[s]} | {as_[s] - bs[s]:+d} |")
        rows.append(f"| **Total** | **{sum(bs.values())}** | **{sum(as_.values())}** | **{sum(as_.values()) - sum(bs.values()):+d}** |")
        return "\n".join(rows)

    md = [f"## {a.title}", "",
          f"**{len(bc)} → {len(ac)} distinct CVEs** · findings {bt} → {at} (−{pct(bt, at)}%) · "
          f"actively exploited (CISA KEV) {len(kev_before)} → {len(kev_after)}", "",
          table_md(bs, as_), ""]
    if kev_before:
        md.append("**Known exploited (CISA KEV):** " + ", ".join(
            f"{c} {'✅ removed' if c not in ac else '⚠️ still present'}" for c in kev_before))
        md.append("")
    if not_compared:
        md.append(f"⚠️ Not compared (after-scan failed to build): {', '.join(not_compared)}")
        md.append("")
    if added:
        md.append(f"⚠️ New CVEs introduced: {', '.join(added[:10])}{' …' if len(added) > 10 else ''}")
    open(os.path.join(a.out, "summary.md"), "w").write("\n".join(md) + "\n")

    # per-repo md
    for repo in repos:
        rb = {k: v for k, v in b.items() if k[0] == repo}; ra = {k: v for k, v in af.items() if k[0] == repo}
        rbs, ras = sev_counts(rb), sev_counts(ra)
        rbc, rac = cves(rb), cves(ra)
        gone = sorted(set(rbc) - set(rac))
        lines = [f"## Vulnerabilities in `{repo}`: before and after this PR", "",
                 f"**{len(rbc)} → {len(rac)} distinct CVEs**", "", table_md(rbs, ras), ""]
        k = [c for c in gone if c in kev]
        if k: lines.append("Removes actively exploited (CISA KEV): " + ", ".join(k))
        if gone: lines.append(f"Removed CVEs ({len(gone)}): " + ", ".join(gone[:25]) + (" …" if len(gone) > 25 else ""))
        lines += ["", "_Generated by the Meridian `modernize` Harness pipeline (Moderne `DependencyVulnerabilityCheck`)._"]
        open(os.path.join(a.out, "per-repo", f"{repo}.md"), "w").write("\n".join(lines) + "\n")

    # report.html
    e = html.escape
    def bar(n, total, color):
        w = 0 if total == 0 else max(1, round(300 * n / total)) if n else 0
        return f'<span class="bar" style="width:{w}px;background:{color}"></span> {n}'
    colors = {"CRITICAL": "#b42318", "HIGH": "#dc6803", "MODERATE": "#ca8504", "LOW": "#667085"}
    sev_rows = "".join(
        f"<tr><td>{s.title()}</td><td>{bar(bs[s], max(bt,1), colors[s])}</td><td>{bar(as_[s], max(bt,1), colors[s])}</td>"
        f"<td class='num'>{as_[s]-bs[s]:+d}</td></tr>" for s in SEVS)
    repo_rows = "".join(
        f"<tr><td>{e(r)}</td><td class='num'>{br[r]['CRITICAL']}</td><td class='num'>{ar[r]['CRITICAL']}</td>"
        f"<td class='num'>{sum(br[r].values())}</td><td class='num'>{sum(ar[r].values())}</td>"
        f"<td class='num'>{pct(sum(br[r].values()), sum(ar[r].values()))}%</td></tr>" for r in repos)
    rem_rows = "".join(
        f"<tr><td>{e(c)}{' <b class=kev>KEV</b>' if c in kev else ''}</td><td>{e(bc[c]['severity'].title())}</td>"
        f"<td>{e(bc[c]['artifactId'])} {e(bc[c]['version'])}</td><td>{e(bc[c]['summary'][:90])}</td></tr>"
        for c in removed[:60])
    remaining_kev = "".join(f"<li>{e(c)}</li>" for c in kev_after) or "<li>None</li>"
    page = f"""<!doctype html><html><head><meta charset="utf-8"><title>{e(a.title)}</title>
<style>body{{font:14px/1.45 -apple-system,Segoe UI,Roboto,sans-serif;margin:32px;color:#101828;max-width:1100px}}
h1{{font-size:22px}}h2{{font-size:16px;margin-top:28px}}table{{border-collapse:collapse;width:100%}}
td,th{{border-bottom:1px solid #eaecf0;padding:6px 8px;text-align:left;vertical-align:top}}th{{background:#f9fafb}}
.num{{text-align:right;font-variant-numeric:tabular-nums}}.bar{{display:inline-block;height:10px;border-radius:2px;vertical-align:middle}}
.kpis{{display:flex;gap:16px;margin:16px 0}}.kpi{{border:1px solid #eaecf0;border-radius:8px;padding:12px 16px;flex:1}}
.kpi b{{display:block;font-size:24px}}.kev{{background:#b42318;color:#fff;border-radius:3px;padding:0 4px;font-size:11px}}</style></head><body>
<h1>{e(a.title)}</h1>
<div class="kpis">
<div class="kpi">Distinct CVEs<b>{len(bc)} → {len(ac)}</b></div>
<div class="kpi">Critical findings<b>{bs['CRITICAL']} → {as_['CRITICAL']}</b></div>
<div class="kpi">All findings<b>{bt} → {at} (−{pct(bt, at)}%)</b></div>
<div class="kpi">Actively exploited (CISA KEV)<b>{len(kev_before)} → {len(kev_after)}</b></div></div>
<h2>By severity</h2><table><tr><th>Severity</th><th>Before</th><th>After</th><th class=num>Change</th></tr>{sev_rows}</table>
<h2>By repository</h2><table><tr><th>Repository</th><th class=num>Critical before</th><th class=num>Critical after</th>
<th class=num>All before</th><th class=num>All after</th><th class=num>Reduction</th></tr>{repo_rows}</table>
{"<p><b>Not compared</b> (after-scan failed to build): " + e(", ".join(not_compared)) + "</p>" if not_compared else ""}
<h2>Actively exploited CVEs still present</h2><ul>{remaining_kev}</ul>
<h2>CVEs removed ({len(removed)}{', first 60 shown' if len(removed) > 60 else ''})</h2>
<table><tr><th>CVE</th><th>Severity</th><th>Was in</th><th>Summary</th></tr>{rem_rows}</table>
<p style="color:#667085">Findings = one CVE per repository and artifact. Source: Moderne recipe
org.openrewrite.java.dependencies.DependencyVulnerabilityCheck, before and after the recipe run. KEV: CISA Known Exploited Vulnerabilities catalog.</p>
</body></html>"""
    open(os.path.join(a.out, "report.html"), "w").write(page)
    print(open(os.path.join(a.out, "summary.md")).read())


if __name__ == "__main__":
    main()
