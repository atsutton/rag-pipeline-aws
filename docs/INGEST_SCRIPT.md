# Web URL Ingestion Script

A utility script that fetches content from a list of web URLs, extracts clean text (or downloads PDFs), and uploads the results to S3 -- triggering the ingestion pipeline automatically.

## Prerequisites

- Python 3.10+
- AWS CLI configured with credentials
- Stack deployed (`./scripts/deploy.sh` completed)

## Setup

```bash
cd scripts

# Create and activate a virtual environment
python3 -m venv .venv
source .venv/bin/activate

# Install dependencies
pip install -r requirements.txt
```

## Usage

### 1. Create a URL list

Create a file named `urls.txt` in the `scripts/` directory with one URL per line. Lines starting with `#` are ignored.

```bash
cp urls.txt.example urls.txt
# Edit urls.txt with your target URLs
```

### 2. Run the script

```bash
python fetch_urls.py urls.txt
```

The script will:
1. Read each URL from the input file
2. Detect content type (HTML or PDF) via response headers and URL extension
3. For HTML pages: strip non-content elements (`<script>`, `<style>`, `<nav>`, `<footer>`, `<header>`, `<aside>`, `<form>`) and extract clean text
4. For PDFs: download the raw binary content
5. Upload each result to `s3://<bucket>/web/<slug>.<ext>` where `<ext>` is `.txt` for HTML or `.pdf` for PDFs
6. Each upload triggers the ingestion pipeline (S3 event notification)

### 3. Verify ingestion

After all URLs are processed, verify that chunks were created in the vector database:

```bash
# Query the API to test retrieval
API_URL=$(cd ../terraform && terraform output -raw api_endpoint)
curl -X POST "$API_URL" \
  -H "Content-Type: application/json" \
  -d '{"query": "summarize the key points"}'
```

## Configuration

| Option | Default | Description |
|---|---|---|
| `S3_BUCKET` env var | *(from Terraform output)* | Override the target S3 bucket name |
| `TIMEOUT` | 30 seconds | HTTP request timeout per URL |
| `USER_AGENT` | `RAGPipeline/1.0` | User-Agent header sent with requests |

## Supported Content Types

| Type | Detection | Processing |
|---|---|---|
| HTML | Default for non-PDF URLs | BeautifulSoup text extraction with tag stripping |
| PDF | `Content-Type: application/pdf` or `.pdf` URL extension | Raw binary upload (parsed by the ingest Lambda) |

## File Naming

Uploaded files follow the pattern `web/<slug>-<hash>.<ext>`:
- `<slug>`: URL hostname + path, sanitized to alphanumeric characters, truncated to 80 characters
- `<hash>`: 8-character MD5 hash of the full URL for uniqueness
- `<ext>`: `.txt` for HTML content, `.pdf` for PDF documents

## Cleanup

```bash
deactivate  # Exit the virtual environment
```

The `.venv/` directory and `urls.txt` file are excluded from version control via `.gitignore`.
