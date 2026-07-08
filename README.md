# 429er - Rate Limit Testing & Audit Tool

`429er` is a lightweight, concurrent Bash tool designed for security engineers and penetration testers to assess, audit, and verify rate-limiting controls on web endpoints. 

It generates structured, evidence-based reports in **Text**, **JSON**, and **CSV** formats, suitable for direct inclusion in formal vulnerability assessment and penetration testing (VAPT) reports.

---

## 🚀 Features

- **Concurrent Auditing**: Multi-threaded request dispatching via concurrent bash jobs.
- **Smart Throttling Detection**: Monitors response codes and identifies exactly which request triggered the first block.
- **Bypass Validation**: Spoofs origin IPs via random `X-Forwarded-For` and `X-Real-IP` headers to test for header-based IP rate limit bypasses.
- **Comprehensive Reports**:
  - **`.txt` Report**: Narrative finding summary, severity assessment, CVSS mapping, OWASP API Top 10 mapping, reproducible curl commands, and remediation advice.
  - **`.json` Report**: Parsable structured data for CI/CD integration.
  - **`.csv` Log**: Raw trace data of every single request (status, response time in ms, spoofed IP, and timestamp).
- **Customizable**: Set custom HTTP methods, payloads, custom headers, cookies, timeouts, threshold codes, and batch delays.

---

## 🛠️ Installation & Dependencies

`429er` utilizes standard system utilities. You can install the required dependencies (`curl`, `jq`, `bc`) using the package manager for your operating system:

#### Ubuntu / Debian / Kali Linux:
```bash
sudo apt update && sudo apt install curl jq bc -y
```

#### CentOS / RedHat / Fedora:
```bash
sudo dnf install curl jq bc -y
```

#### macOS (via Homebrew):
```bash
brew install curl jq bc
```

### Installation

Clone the repository and make the script executable:
```bash
git clone https://github.com/karthikparambil/429er.git
cd 429er
chmod +x 429er.sh
```

---

## 📖 Usage & Options

```bash
./429er.sh -u <URL> [options]
```

### Options

| Option | Parameter | Description | Default |
| :--- | :--- | :--- | :--- |
| `-u` | `URL` | Target URL **(Required)** | - |
| `-m` | `METHOD` | HTTP method: `GET`, `POST`, `PUT`, `DELETE` | `GET` |
| `-d` | `DATA` | POST/PUT request body payload | - |
| `-H` | `HEADER` | Custom header (e.g. `-H "Authorization: Bearer token"`, repeatable) | - |
| `-c` | `COOKIE` | HTTP request cookie string | - |
| `-n` | `NUMBER` | Total number of requests to send | `50` |
| `-p` | `PARALLEL`| Number of concurrent requests | `5` |
| `-s` | `DELAY` | Seconds to wait between request batches (supports floats) | `0` |
| `-t` | `TIMEOUT` | Request timeout duration in seconds | `10` |
| `-x` | `CODE` | HTTP status code to treat as "rate-limited" / blocked | `429` |
| `-i` | - | Rotate `X-Forwarded-For` & `X-Real-IP` spoofed headers | Disabled |
| `-o` | `DIR` | Output directory for reports and logs | `./429er_reports` |
| `-r` | `NAME` | Custom prefix for report filenames | `429er_<timestamp>` |
| `-v` | - | Verbose terminal logging (prints details for each request) | Disabled |
| `-h` | - | Display help menu and exit | - |

---

## 💡 Examples

### 1. Basic Rate-Limit Check
Send 50 GET requests (5 concurrently) to check if rate-limiting is implemented:
```bash
./429er.sh -u https://example.com/api/resource
```

### 2. High-Concurrency POST Authentication Audit
Send 100 POST login attempts (10 concurrently) with payload data:
```bash
./429er.sh -u https://target.local/api/login -m POST -d '{"user":"admin","pass":"password"}' -n 100 -p 10
```

### 3. Rate-Limit Bypass Test via IP Rotation
Verify if rotating header IPs bypasses rate limiting on an OTP endpoint:
```bash
./429er.sh -u https://target.local/api/otp/verify -m POST -d 'otp=1234' -n 200 -i -v
```

### 4. Custom Throttling Code & Batch Delays
Wait 1.5 seconds between batches of concurrent requests and consider `503 Service Unavailable` as rate-limited:
```bash
./429er.sh -u https://example.com/search -n 50 -p 2 -s 1.5 -x 503
```

---

## 📊 Report Generation

All runs generate three files in the output directory (default: `./429er_reports/`):

1. **`429er_<timestamp>.txt`**  
   Contains a ready-to-copy markdown-style vulnerability finding report:
   - **Verdict**: *MISSING* (No rate limit), *WEAK* (Late rate limit), or *PRESENT* (Functioning rate limit).
   - **Severity**: Classified based on CVSS v3.1 scoring guidelines (High/Medium/Info).
   - **OWASP Reference**: Mapped to **OWASP API4:2023 - Unrestricted Resource Consumption**.
   - **Remediation**: Industry-standard mitigation steps tailored to your findings.

2. **`429er_<timestamp>.json`**  
   Structured findings, stats, and metadata for ingestion by CI/CD scanners, automated VAPT pipelines, or dashboards.

3. **`429er_<timestamp>_raw.csv`**  
   Raw trace data of each request for strict validation. Columns:
   `req_num,status_code,response_time_ms,ip_header,timestamp`

---

## ⚖️ License & Disclaimer

This tool is designed strictly for authorized penetration testing, security audits, and educational purposes. Do not run it against systems you do not have explicit, written permission to test.
