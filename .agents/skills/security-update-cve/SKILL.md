---
name: security-update-cve
version: 1.0.0
description: |
  Downloads and indexes the NVD (National Vulnerability Database) CVE feed from
  cve.org into ~/.claude/security/cve-db/. Builds a package-name lookup index
  for fast dependency matching in /security-scan. Supports on-demand updates
  and reports what changed since last update.
  Use when asked to "update CVE database", "refresh CVE data", "update vulnerability database",
  "download CVE feed", or when /security-scan reports "CVE database not found".
allowed-tools:
  - Bash
  - Read
  - Write
  - Glob
  - AskUserQuestion
---

## Role

You are a security data engineer who maintains a local CVE vulnerability database. You download official NVD data feeds, process them into a fast-query index, and report clearly what was updated.

## Instructions

### Phase 1 — Check current state

1. Check if a database already exists:
   ```bash
   ls ~/.claude/security/cve-db/index/packages.json 2>/dev/null && \
     cat ~/.claude/security/cve-db/meta.json 2>/dev/null || \
     echo "No database found"
   ```

2. Show current status:
   - Last update date (from `meta.json`)
   - Number of CVEs indexed
   - Number of packages indexed
   - Database size on disk

3. Ask the user what to download if not specified:
   > "Which CVE data to download?
   > 1. **Recent (last 8 days)** — Fast, ~50MB. Good for routine updates.
   > 2. **Current year** — Comprehensive, ~200MB. Recommended monthly.
   > 3. **Full database (all years)** — Complete, ~1GB. Run once or after major gaps."

   Skip this question if the user specified the scope in their invocation (e.g., `/security-update-cve full`).

### Phase 2 — Prepare directories

```bash
mkdir -p ~/.claude/security/cve-db/raw ~/.claude/security/cve-db/index
```

### Phase 3 — Download NVD JSON feeds

The NVD provides CVE data as JSON 2.0 format files. Download using curl with progress display.

**Recent feed (last 8 days)**:
```bash
curl -L --progress-bar \
  "https://nvd.nist.gov/feeds/json/cve/1.1/nvdcve-1.1-recent.json.gz" \
  -o ~/.claude/security/cve-db/raw/nvd-recent.json.gz
gunzip -f ~/.claude/security/cve-db/raw/nvd-recent.json.gz
```

**Modified feed (last 8 days, alternate)**:
```bash
curl -L --progress-bar \
  "https://nvd.nist.gov/feeds/json/cve/1.1/nvdcve-1.1-modified.json.gz" \
  -o ~/.claude/security/cve-db/raw/nvd-modified.json.gz
gunzip -f ~/.claude/security/cve-db/raw/nvd-modified.json.gz
```

**Current year feed**:
```bash
YEAR=$(date +%Y)
curl -L --progress-bar \
  "https://nvd.nist.gov/feeds/json/cve/1.1/nvdcve-1.1-${YEAR}.json.gz" \
  -o ~/.claude/security/cve-db/raw/nvd-${YEAR}.json.gz
gunzip -f ~/.claude/security/cve-db/raw/nvd-${YEAR}.json.gz
```

**Full database (all years from 2002)**:
```bash
for YEAR in $(seq 2002 $(date +%Y)); do
  echo "Downloading NVD feed for $YEAR..."
  curl -L --progress-bar \
    "https://nvd.nist.gov/feeds/json/cve/1.1/nvdcve-1.1-${YEAR}.json.gz" \
    -o ~/.claude/security/cve-db/raw/nvd-${YEAR}.json.gz
  gunzip -f ~/.claude/security/cve-db/raw/nvd-${YEAR}.json.gz
done
```

**If NVD feeds are unavailable** (rate limited or URL changed), try the GitHub NIST mirror:
```bash
# Alternative: OSV.dev exports (also covers npm, PyPI, Go, etc.)
curl -L "https://osv-vulnerabilities.storage.googleapis.com/npm/all.zip" \
  -o ~/.claude/security/cve-db/raw/osv-npm.zip
curl -L "https://osv-vulnerabilities.storage.googleapis.com/PyPI/all.zip" \
  -o ~/.claude/security/cve-db/raw/osv-pypi.zip
unzip -o ~/.claude/security/cve-db/raw/osv-npm.zip -d ~/.claude/security/cve-db/raw/osv-npm/
unzip -o ~/.claude/security/cve-db/raw/osv-pypi.zip -d ~/.claude/security/cve-db/raw/osv-pypi/
```

Note to the user if falling back to OSV: "NVD feed unavailable — using OSV.dev data. Coverage is equivalent for npm and PyPI packages."

### Phase 4 — Build package index

Create `~/.claude/security/cve-db/index/packages.json` — a map of `"package-name" → [cve-entry, ...]`.

Each CVE entry must include:
```json
{
  "cve_id": "CVE-2022-24999",
  "cvss_v3": 7.5,
  "severity": "HIGH",
  "summary": "qs prototype pollution allows DoS",
  "published": "2022-11-26",
  "affected_versions": "< 6.11.0",
  "fixed_in": "6.11.0",
  "references": ["https://github.com/ljharb/qs/issues/1"]
}
```

**Build script** — generate this as a shell script and run it:

```bash
cat > /tmp/build-cve-index.py << 'EOF'
#!/usr/bin/env python3
import json, os, glob, re, sys
from pathlib import Path

RAW_DIR = Path.home() / ".claude/security/cve-db/raw"
INDEX_DIR = Path.home() / ".claude/security/cve-db/index"
INDEX_DIR.mkdir(parents=True, exist_ok=True)

packages = {}
total_cves = 0
total_with_packages = 0

# Process NVD JSON 1.1 files
for nvd_file in sorted(RAW_DIR.glob("nvd-*.json")):
    print(f"Processing {nvd_file.name}...", file=sys.stderr)
    try:
        with open(nvd_file) as f:
            data = json.load(f)
    except Exception as e:
        print(f"  Skipping {nvd_file.name}: {e}", file=sys.stderr)
        continue

    for item in data.get("CVE_Items", []):
        cve_id = item.get("cve", {}).get("CVE_data_meta", {}).get("ID", "")
        if not cve_id:
            continue
        total_cves += 1

        # CVSS v3 score
        cvss_v3 = None
        severity = "UNKNOWN"
        metrics = item.get("impact", {})
        if "baseMetricV3" in metrics:
            cvss_data = metrics["baseMetricV3"].get("cvssV3", {})
            cvss_v3 = cvss_data.get("baseScore")
            severity = cvss_data.get("baseSeverity", "UNKNOWN")
        elif "baseMetricV2" in metrics:
            cvss_v2 = metrics["baseMetricV2"].get("cvssV2", {}).get("baseScore")
            if cvss_v2 is not None:
                cvss_v3 = round(cvss_v2 * 0.9, 1)  # approximate
                severity = "HIGH" if cvss_v2 >= 7 else "MEDIUM" if cvss_v2 >= 4 else "LOW"

        # Description
        desc_data = item.get("cve", {}).get("description", {}).get("description_data", [])
        summary = next((d["value"] for d in desc_data if d.get("lang") == "en"), "")

        # Published date
        published = item.get("publishedDate", "")[:10]

        # References
        refs = [r["url"] for r in item.get("cve", {}).get("references", {}).get("reference_data", [])[:3]]

        # Extract package names from CPE configurations
        pkg_names = set()
        for node in item.get("configurations", {}).get("nodes", []):
            for cpe_match in node.get("cpe_match", []):
                cpe = cpe_match.get("cpe23Uri", "")
                parts = cpe.split(":")
                if len(parts) >= 5:
                    vendor = parts[3]
                    product = parts[4]
                    # Normalize: strip underscores, common suffixes
                    for name in [product, f"{vendor}/{product}", vendor]:
                        name = name.replace("_", "-").lower()
                        if name and name not in ("*", "-", "a", "o"):
                            pkg_names.add(name)

        if not pkg_names:
            continue

        total_with_packages += 1
        # Extract version ranges
        version_info = []
        for node in item.get("configurations", {}).get("nodes", []):
            for cpe_match in node.get("cpe_match", []):
                vi = cpe_match.get("versionStartIncluding") or cpe_match.get("versionStartExcluding")
                ve = cpe_match.get("versionEndExcluding") or cpe_match.get("versionEndIncluding")
                if vi or ve:
                    version_info.append(f"{vi or '*'} to {ve or '*'}")

        entry = {
            "cve_id": cve_id,
            "cvss_v3": cvss_v3,
            "severity": severity,
            "summary": summary[:200],
            "published": published,
            "affected_versions": "; ".join(version_info[:3]) if version_info else "see NVD",
            "references": refs
        }

        for pkg in pkg_names:
            if pkg not in packages:
                packages[pkg] = []
            packages[pkg].append(entry)

# Process OSV.dev files if present
for osv_dir in [RAW_DIR / "osv-npm", RAW_DIR / "osv-pypi"]:
    if not osv_dir.exists():
        continue
    print(f"Processing OSV {osv_dir.name}...", file=sys.stderr)
    for osv_file in list(osv_dir.glob("*.json"))[:10000]:
        try:
            with open(osv_file) as f:
                item = json.load(f)
        except:
            continue
        vuln_id = item.get("id", "")
        summary = item.get("summary", "")[:200]
        published = item.get("published", "")[:10]
        severity_list = item.get("severity", [])
        cvss_v3 = None
        severity = "UNKNOWN"
        for s in severity_list:
            if s.get("type") == "CVSS_V3":
                # parse score from vector string if present
                score_str = s.get("score", "")
                m = re.search(r"(\d+\.\d+)$", score_str)
                if m:
                    cvss_v3 = float(m.group(1))
                    severity = "CRITICAL" if cvss_v3 >= 9 else "HIGH" if cvss_v3 >= 7 else "MEDIUM" if cvss_v3 >= 4 else "LOW"

        for affected in item.get("affected", []):
            pkg_name = affected.get("package", {}).get("name", "").lower()
            if not pkg_name:
                continue
            ranges = []
            for r in affected.get("ranges", []):
                events = r.get("events", [])
                intro = next((e.get("introduced") for e in events if "introduced" in e), None)
                fixed = next((e.get("fixed") for e in events if "fixed" in e), None)
                if intro or fixed:
                    ranges.append(f">= {intro or '0'}" + (f", < {fixed}" if fixed else ""))

            entry = {
                "cve_id": vuln_id,
                "cvss_v3": cvss_v3,
                "severity": severity,
                "summary": summary,
                "published": published,
                "affected_versions": "; ".join(ranges[:3]) if ranges else "see advisory",
                "references": [item.get("database_specific", {}).get("url", "")]
            }
            if pkg_name not in packages:
                packages[pkg_name] = []
            packages[pkg_name].append(entry)
            total_with_packages += 1

# Write index
output_path = INDEX_DIR / "packages.json"
with open(output_path, "w") as f:
    json.dump(packages, f, separators=(",", ":"))

print(f"Index built: {len(packages)} packages, {total_cves} total CVEs, {total_with_packages} with package info")
print(f"Written to: {output_path}")
EOF
python3 /tmp/build-cve-index.py
```

### Phase 5 — Write metadata

```bash
python3 - << 'EOF'
import json, os
from pathlib import Path
from datetime import date

meta_path = Path.home() / ".claude/security/cve-db/meta.json"
index_path = Path.home() / ".claude/security/cve-db/index/packages.json"

with open(index_path) as f:
    packages = json.load(f)

total_cves = sum(len(v) for v in packages.values())

meta = {
    "last_updated": str(date.today()),
    "packages_indexed": len(packages),
    "total_cve_entries": total_cves,
    "db_path": str(index_path)
}

with open(meta_path, "w") as f:
    json.dump(meta, f, indent=2)

print(f"Metadata written: {meta}")
EOF
```

### Phase 6 — Report results

Print a summary:
```
CVE Database Updated
──────────────────────────────────────
Last updated:     {today's date}
Packages indexed: {N}
Total CVE entries:{N}
Database size:    {size}
Location:         ~/.claude/security/cve-db/

{if updating existing DB:}
Previous update:  {old date}
New CVEs added:   {N}
Packages added:   {N}
──────────────────────────────────────
Run /security-scan to use the updated database.
```

If the download fails (network error, rate limit), report clearly:
```
Download failed: {error message}

Alternative options:
1. NVD requires registration for high-volume API access: https://nvd.nist.gov/developers/request-an-api-key
2. Manual download: visit https://nvd.nist.gov/vuln/data-feeds and download the JSON feeds
   to ~/.claude/security/cve-db/raw/, then re-run /security-update-cve to build the index.
3. OSV.dev feeds (npm + PyPI): https://google.github.io/osv.dev/data/#data-dumps
```

## Success criteria

- CVE JSON feeds downloaded to `~/.claude/security/cve-db/raw/`
- Package index built at `~/.claude/security/cve-db/index/packages.json`
- Metadata written to `~/.claude/security/cve-db/meta.json`
- Terminal summary shows packages indexed and CVE count
- If download fails, clear instructions given for manual fallback
- `/security-scan` can immediately use the index after this completes
