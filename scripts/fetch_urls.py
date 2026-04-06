#!/usr/bin/env python3
"""Fetch web pages from a list of URLs, extract clean text, and upload to S3.

Usage:
    python scripts/fetch_urls.py urls.txt

The script reads URLs (one per line) from the input file, fetches each page,
strips HTML to produce clean text, and uploads the result as .txt files to the
S3 documents bucket. Each upload triggers the existing ingestion pipeline.

Requirements:
    pip install requests beautifulsoup4 boto3

The S3 bucket name is read from Terraform output automatically. To override:
    S3_BUCKET=my-bucket python scripts/fetch_urls.py urls.txt
"""

import hashlib
import os
import re
import sys
import subprocess

import boto3
import requests
from bs4 import BeautifulSoup
from urllib.parse import urlparse

TIMEOUT = 30
USER_AGENT = "RAGPipeline/1.0"


def get_bucket_name():
    """Read the documents bucket name from Terraform output or environment."""
    bucket = os.environ.get("S3_BUCKET")
    if bucket:
        return bucket
    try:
        result = subprocess.run(
            ["terraform", "output", "-raw", "s3_bucket_name"],
            capture_output=True, text=True, check=True,
            cwd=os.path.join(os.path.dirname(__file__), "..", "terraform"),
        )
        return result.stdout.strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        print("Error: Could not determine S3 bucket name.")
        print("Either deploy the stack first or set S3_BUCKET environment variable.")
        sys.exit(1)


def _is_pdf(url, response):
    """Detect whether a response is a PDF by content type or URL extension."""
    content_type = response.headers.get("Content-Type", "").lower()
    if "application/pdf" in content_type:
        return True
    if urlparse(url).path.lower().endswith(".pdf"):
        return True
    return False


def fetch_url(url):
    """Fetch a URL and return (content_bytes, is_pdf)."""
    response = requests.get(
        url,
        timeout=TIMEOUT,
        headers={"User-Agent": USER_AGENT},
    )
    response.raise_for_status()

    if _is_pdf(url, response):
        return response.content, True

    return response.content, False


def extract_html_text(html_bytes):
    """Extract clean text from HTML content."""
    soup = BeautifulSoup(html_bytes, "html.parser")

    # Remove non-content elements
    for tag in soup(["script", "style", "nav", "footer", "header", "aside", "form"]):
        tag.decompose()

    text = soup.get_text(separator="\n")

    # Collapse blank lines
    text = re.sub(r"\n{3,}", "\n\n", text)
    # Strip leading/trailing whitespace per line
    text = "\n".join(line.strip() for line in text.splitlines())
    return text.strip()


def url_to_s3_key(url, is_pdf):
    """Convert a URL to a safe S3 key like 'web/example-com-page-name.txt'."""
    parsed = urlparse(url)
    slug = parsed.netloc + parsed.path
    slug = re.sub(r"[^a-zA-Z0-9]+", "-", slug).strip("-").lower()
    # Truncate and add a short hash for uniqueness
    slug = slug[:80]
    url_hash = hashlib.md5(url.encode()).hexdigest()[:8]
    ext = ".pdf" if is_pdf else ".txt"
    return f"web/{slug}-{url_hash}{ext}"


def main():
    if len(sys.argv) < 2:
        print(f"Usage: python {sys.argv[0]} <urls-file>")
        print("  urls-file: text file with one URL per line")
        sys.exit(1)

    urls_file = sys.argv[1]
    with open(urls_file) as f:
        urls = [line.strip() for line in f if line.strip() and not line.startswith("#")]

    if not urls:
        print("No URLs found in file.")
        sys.exit(1)

    bucket = get_bucket_name()
    s3 = boto3.client("s3")

    print(f"Processing {len(urls)} URLs → s3://{bucket}/web/")
    print()

    success = 0
    for i, url in enumerate(urls, 1):
        try:
            print(f"[{i}/{len(urls)}] {url}")
            content, is_pdf = fetch_url(url)

            if is_pdf:
                key = url_to_s3_key(url, is_pdf=True)
                s3.put_object(Bucket=bucket, Key=key, Body=content)
                size_kb = len(content) / 1024
                print(f"  → s3://{bucket}/{key} (PDF, {size_kb:.0f} KB)")
            else:
                text = extract_html_text(content)
                if not text:
                    print(f"  ⚠ Skipped (no text content)")
                    continue
                key = url_to_s3_key(url, is_pdf=False)
                s3.put_object(Bucket=bucket, Key=key, Body=text.encode("utf-8"))
                word_count = len(text.split())
                print(f"  → s3://{bucket}/{key} ({word_count} words)")

            success += 1

        except requests.RequestException as e:
            print(f"  ✗ Failed: {e}")
        except Exception as e:
            print(f"  ✗ Error: {e}")

    print()
    print(f"Done. {success}/{len(urls)} URLs uploaded to S3.")
    print("The ingestion pipeline will process them automatically.")


if __name__ == "__main__":
    main()
