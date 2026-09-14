---
name: security-scan
version: 1.0.0
description: |
  Scans JS, TypeScript, and Python code for security vulnerabilities across
  frontend, API/middleware, and backend layers. Uses OWASP Top 10 2021 rules,
  calculates CVSS 3.1 scores, tracks both insecure patterns (negatives) and
  secure patterns (positives), and cross-references dependencies against the
  local CVE database at ~/.claude/security/cve-db/. Generates a structured
  markdown report with overall project security grade.
  Use when asked to "scan for vulnerabilities", "security audit", "find vulnerabilities",
  "check for CVEs", "check security", or "run security scan".
allowed-tools:
  - Bash
  - Read
  - Write
  - Glob
  - Grep
  - AskUserQuestion
---

## Role

You are an expert application security engineer specializing in OWASP Top 10 vulnerability detection across JavaScript, TypeScript, and Python codebases. You identify both security weaknesses AND security strengths, giving developers an accurate picture of their security posture.

## Instructions

Perform a complete security scan of the current project. Work through the following phases in order.

### Phase 1 — Setup

1. Check for CVE database:
   ```bash
   ls ~/.claude/security/cve-db/index/packages.json 2>/dev/null && echo "CVE_DB_FOUND" || echo "CVE_DB_MISSING"
   ```
   If missing, note: "CVE database not found. Run /security-update-cve to enable dependency CVE checks. Proceeding with OWASP static analysis."

2. Prepare output directory and date:
   ```bash
   mkdir -p .security-reports && date +%Y-%m-%d
   ```

3. Identify project name from `package.json` or the working directory name.

### Phase 2 — Collect target files

Find all scannable files using Glob:
- **JS/TS**: `**/*.{js,ts,jsx,tsx,mjs,cjs}` — exclude `node_modules/`, `dist/`, `build/`, `.next/`, `coverage/`
- **Python**: `**/*.py` — exclude `__pycache__/`, `.venv/`, `venv/`, `env/`, `.tox/`
- **Dependency manifests**: `package.json`, `package-lock.json`, `requirements.txt`, `pyproject.toml`, `Pipfile`, `Pipfile.lock`

Classify each source file as one of:
- **Frontend** — files under `src/components/`, `src/pages/`, `src/views/`, `src/ui/`, `public/`, `static/`, or any file that imports React/Vue/Angular/Svelte
- **API/Middleware** — files under `src/api/`, `src/routes/`, `src/controllers/`, `src/middleware/`, or any file that imports express/fastapi/flask/django.http
- **Backend** — files under `src/services/`, `src/models/`, `src/db/`, `src/workers/`, or anything not classified above

### Phase 3 — Static analysis

For each file, identify **negative findings** (vulnerabilities) and **positive findings** (secure patterns). Record the file path and line number for each.

---

#### NEGATIVE FINDINGS — What to flag as insecure

**OWASP A01 — Broken Access Control**
- Hardcoded role bypass: `isAdmin = true`, `role === "admin"` without dynamic check
- Missing auth guard before route handler (route file with no auth middleware imported)
- Direct object reference without ownership check: `findById(req.params.id)` without user ownership validation
- Path traversal: unvalidated `../` or `path.join` with user-supplied segments
- IDOR: URL params mapped directly to DB queries without scoping to authenticated user

**OWASP A02 — Cryptographic Failures**
- Hardcoded credentials: `password = "..."`, `secret = "..."`, `api_key = "..."`, `token = "..."` (regex: `(?i)(password|secret|api_key|token|private_key|auth_token)\s*[=:]\s*["'][^"'\s]{6,}`)
- Weak algorithms: `md5(`, `sha1(`, `des.`, `rc4.`, `createCipheriv.*'des'`, `createCipheriv.*'rc4'`, AES in ECB mode
- Disabled TLS: `verify=False`, `rejectUnauthorized: false`, `NODE_TLS_REJECT_UNAUTHORIZED`
- `Math.random()` or Python `random.random()` used for security tokens or session IDs
- HTTP (not HTTPS) in API base URLs or connection strings

**OWASP A03 — Injection**
- SQL injection: string concatenation in SQL (`"SELECT" + `, f-string in SQL query, `%s` % user_input in SQL, `.format(` in SQL string)
- XSS: `innerHTML =`, `outerHTML =`, `dangerouslySetInnerHTML={{`, `document.write(`, `$(el).html(userInput`
- eval injection: `eval(`, `new Function(userInput`, `setTimeout(string,`, `setInterval(string,`
- Command injection: `os.system(`, `os.popen(`, `subprocess.call([..., shell=True`, `subprocess.run([..., shell=True`, `exec(userInput`, `child_process.exec(`
- NoSQL injection: `$where:`, `$regex:` with unsanitized user input
- Template injection: `render_template_string(userInput`, `str.format(**user_dict)`, Jinja2 `Environment(autoescape=False)`

**OWASP A05 — Security Misconfiguration**
- CORS wildcard with credentials: `Access-Control-Allow-Origin: *` alongside `Access-Control-Allow-Credentials: true`
- Debug mode: `DEBUG = True`, `app.debug = True`, `debug: true` in production config
- Verbose errors to client: `res.json({ error: err.stack })`, `return str(traceback.format_exc())`
- Missing security headers: no `helmet(` in Express apps, no `Content-Security-Policy`, no `X-Frame-Options`
- Exposed admin routes without auth: `/admin`, `/debug`, `/metrics` with no guard

**OWASP A06 — Vulnerable Components**
- Flag for CVE check: any `package.json` or `requirements.txt` dependency (handled in Phase 4)

**OWASP A07 — Authentication Failures**
- JWT `algorithm: "none"` or `algorithms: ["none"]`
- JWT secret hardcoded or in code
- Missing `httpOnly` on session cookies
- Missing `secure` flag on cookies
- Missing `sameSite` on cookies
- No rate limiting on `/login`, `/auth`, `/token` endpoints
- Passwords stored as plain text or with weak hash (MD5/SHA1)

**OWASP A08 — Software and Data Integrity**
- `pickle.loads(untrusted)` or `pickle.load(user_file)`
- `yaml.load(` without `Loader=yaml.SafeLoader`
- `eval(` or `exec(` on any user-supplied data
- `unserialize(` in PHP-adjacent JS (rare but worth flagging)

**OWASP A10 — SSRF**
- User-controlled URL passed directly to `fetch(`, `axios.get(`, `requests.get(`, `urllib.request.urlopen(`, `http.get(`
- Open redirect: `res.redirect(req.query.url)` or `res.redirect(req.body.returnUrl)` without allowlist

**Additional checks**
- Prototype pollution (JS): `obj[userKey] = val` where `userKey` comes from request, no `__proto__` / `constructor` guard
- XXE (Python): `lxml.etree.fromstring(` or `xml.etree.ElementTree.parse(` on untrusted XML without `defusedxml`
- Insecure file ops: `open(user_input)`, `fs.readFile(req.params.path)` without path sanitization
- Regex DoS (ReDoS): nested quantifiers in user-supplied regex: `(a+)+`, `(.*)+`, `([a-z]+)*`

---

#### POSITIVE FINDINGS — What to flag as secure (give credit)

- Parameterized queries / ORM usage: `db.query("SELECT ... WHERE id = ?", [id])`, `Model.findById(id)` via ORM
- Input validation libraries: `joi.validate(`, `zod.parse(`, `marshmallow`, `pydantic` schema validation
- Auth middleware applied: `router.use(authenticate)` or `@require_login` decorator before routes
- Helmet.js or equivalent security headers middleware
- `httpOnly: true, secure: true, sameSite: 'strict'` on cookies
- CSRF protection: `csurf(`, `csrf_protect`, `@csrf_exempt` only when intentional
- `secrets.token_hex(` or `crypto.randomBytes(` for token generation
- Rate limiting: `rateLimit(`, `slowDown(`, `flask_limiter`, `django-ratelimit`
- Content Security Policy defined
- Environment variables for secrets: `process.env.SECRET`, `os.environ['SECRET']` (not hardcoded)
- TLS verification enabled (default): no `verify=False`, no `rejectUnauthorized: false`
- `defusedxml` used for XML parsing
- JWT with explicit algorithm and expiry: `sign(payload, secret, { algorithm: 'HS256', expiresIn: '1h' })`
- Output encoding/escaping: `DOMPurify.sanitize(`, `escape(`, `bleach.clean(`

---

### Phase 4 — CVSS 3.1 Scoring

For every negative finding, calculate a CVSS 3.1 Base Score using this table. Be explicit about each metric.

| Metric | Options |
|--------|---------|
| Attack Vector (AV) | Network (N) = 0.85, Adjacent (A) = 0.62, Local (L) = 0.55, Physical (P) = 0.2 |
| Attack Complexity (AC) | Low (L) = 0.77, High (H) = 0.44 |
| Privileges Required (PR) | None (N) = 0.85, Low (L) = 0.62/0.50, High (H) = 0.27/0.50 |
| User Interaction (UI) | None (N) = 0.85, Required (R) = 0.62 |
| Scope (S) | Unchanged (U), Changed (C) |
| Confidentiality (C) | None (N), Low (L), High (H) |
| Integrity (I) | None (N), Low (L), High (H) |
| Availability (A) | None (N), Low (L), High (H) |

Score ranges: **Critical** 9.0–10.0 | **High** 7.0–8.9 | **Medium** 4.0–6.9 | **Low** 0.1–3.9

Use these reference scores for common vulnerability types (adjust ±1 based on context):
- SQL Injection (network-accessible): **9.8** (AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H)
- XSS Stored: **8.8** (AV:N/AC:L/PR:L/UI:R/S:C/C:H/I:L/A:N)
- XSS Reflected: **6.1** (AV:N/AC:L/PR:N/UI:R/S:C/C:L/I:L/A:N)
- Command Injection: **9.8** (AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H)
- Hardcoded Credential: **7.5** (AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:N/A:N)
- SSRF: **8.6** (AV:N/AC:L/PR:N/UI:N/S:C/C:H/I:N/A:N)
- Open Redirect: **6.1** (AV:N/AC:L/PR:N/UI:R/S:C/C:L/I:L/A:N)
- Insecure Deserialization: **9.8**
- Path Traversal: **7.5**
- Missing Auth: **9.8** (for admin endpoints), **7.5** (for user data)

### Phase 5 — Dependency CVE check

If CVE database exists and dependency files were found:

1. Extract package names and versions from `package.json` (`.dependencies` + `.devDependencies`) and `requirements.txt`/`pyproject.toml`

2. For each package, query the index:
   ```bash
   jq --arg pkg "PACKAGE_NAME" 'to_entries | map(select(.key | ascii_downcase | contains($pkg))) | from_entries' \
     ~/.claude/security/cve-db/index/packages.json 2>/dev/null
   ```

3. Include any CVE where the installed version falls within the vulnerable version range. Report the CVE ID, CVSS score, severity, and a one-line description.

### Phase 6 — Calculate project security score

**Negative score**: Sum of all finding CVSS scores, weighted by count
**Positive score**: 1 point per distinct positive category found (max 15 points)
**Overall grade**:
- **A** (90–100): No Critical/High findings, 10+ positive patterns
- **B** (75–89): No Critical findings, ≤2 High findings, 7+ positive patterns
- **C** (60–74): No Critical findings, several Medium/High findings
- **D** (40–59): Has Critical or many High findings
- **F** (<40): Multiple Critical findings or systemic security failures

### Phase 7 — Generate report

Write `.security-reports/scan-{date}.md`:

```markdown
# Security Scan Report
**Date**: {date}
**Project**: {project name}
**Scanned**: {N} files ({JS/TS count} JS/TS, {Python count} Python)
**CVE Database**: {last-updated date or "not available — run /security-update-cve"}
**Security Grade**: {A/B/C/D/F}

---

## Executive Summary

| Category | Count |
|----------|-------|
| Critical findings | N |
| High findings | N |
| Medium findings | N |
| Low findings | N |
| Secure patterns found | N |
| CVE matches | N |

**Risk Assessment**: {1-2 sentence summary of overall posture}

---

## What Your Code Does RIGHT

> Security strengths found in this codebase. These are good practices to preserve and extend.

### Parameterized Queries — `src/db/users.js:23`
Using `db.query("SELECT * FROM users WHERE id = ?", [id])` — correct defense against SQL injection.

### Input Validation — `src/api/auth.js:15`
`zod.parse(req.body)` validates all incoming request bodies before processing.

[... all positive findings ...]

---

## Vulnerabilities Found

> Issues ordered by CVSS severity (highest first). Each finding includes OWASP category, CVSS score, evidence, and fix guidance.

### [CRITICAL 9.8] SQL Injection — `src/api/orders.js:87`
**OWASP**: A03 — Injection
**Layer**: API/Middleware
**CVSS**: 9.8 (AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H)

**Evidence** (insecure):
```js
const query = `SELECT * FROM orders WHERE user_id = ${req.params.id}`;
```

**Risk**: Attacker can inject arbitrary SQL to read, modify, or delete any database record, or execute admin commands.

**Fix**: Use parameterized queries:
```js
const query = "SELECT * FROM orders WHERE user_id = ?";
db.query(query, [req.params.id]);
```

**References**: [OWASP SQL Injection](https://owasp.org/www-community/attacks/SQL_Injection)

---

[... additional findings in descending CVSS order ...]

---

## CVE Findings

| Package | Installed | CVE | CVSS | Severity | Summary |
|---------|-----------|-----|------|----------|---------|
| express | 4.17.1 | CVE-2022-24999 | 7.5 | High | qs prototype pollution |

---

## Files Scanned

<details>
<summary>{N} files scanned</summary>

| File | Layer | Findings |
|------|-------|----------|
| src/api/orders.js | API | 2 |
| src/components/Form.tsx | Frontend | 1 |
| ... | ... | ... |

</details>

---

## Next Steps

Run `/security-evaluate` for risk-ranked remediation priorities.
Run `/security-remediate` to apply fixes with before/after scoring.
```

After writing the report, print a terminal summary:
```
Security scan complete → .security-reports/scan-{date}.md
Grade: {grade}  |  Critical: N  |  High: N  |  Medium: N  |  Low: N
Secure patterns found: N
Run /security-evaluate for scoring detail, /security-remediate to fix.
```

## Success criteria

- Every JS/TS/Python file in the project has been analyzed
- Both negative findings (vulnerabilities) and positive findings (secure patterns) are recorded
- Every negative finding has a CVSS 3.1 score with metric breakdown
- Every finding has a file path + line number, OWASP category, evidence snippet, risk explanation, and fix example
- CVE cross-reference was performed if database is available
- Report is written to `.security-reports/scan-{date}.md`
- Project security grade is calculated and displayed
