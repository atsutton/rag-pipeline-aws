# Data Ingestion Pipeline

## Overview

The ingestion pipeline transforms raw documents into searchable vector embeddings stored in PostgreSQL with pgvector. It is fully event-driven: uploading a file to S3 triggers the entire pipeline automatically with no manual steps.

```
┌──────────┐     ┌──────────────────┐     ┌──────────────────────────────────────────────┐
│  Upload  │     │  S3 Bucket       │     │  Ingest Lambda                               │
│  document│────>│  (docs bucket)   │────>│                                              │
│  to S3   │     │                  │     │  1. Download file from S3                    │
└──────────┘     │  Event:          │     │  2. Extract text (PDF or plain text)         │
                 │  s3:ObjectCreated│     │  3. Chunk text (512 words, 50-word overlap)  │
                 └──────────────────┘     │  4. Embed each chunk (Bedrock Titan V2)     │
                                          │  5. Insert chunks + embeddings into pgvector │
                                          └─────────────────────────┬────────────────────┘
                                                                    │
                                                          ┌────────▼────────┐
                                                          │  RDS PostgreSQL │
                                                          │  chunks table   │
                                                          │  + HNSW index   │
                                                          └─────────────────┘
```

## Components

### S3 Document Bucket

- **Resource**: `aws_s3_bucket.documents` (`rag-pipeline-docs-*`)
- **Versioning**: Enabled
- **Event notification**: `s3:ObjectCreated:*` triggers the ingest Lambda
- **Teardown**: `force_destroy = true` ensures the bucket is deleted even with objects inside
- **Access**: Ingest Lambda has a scoped IAM policy (`s3:GetObject` on the bucket ARN)

### Ingest Lambda Function

- **Resource**: `aws_lambda_function.ingest` (`rag-pipeline-ingest`)
- **Runtime**: Python 3.12 on x86_64
- **Memory**: 512 MB
- **Timeout**: 120 seconds
- **VPC**: Runs in the private subnet with access to RDS via the Lambda security group
- **Dependencies**: Shared Lambda layer providing `psycopg2-binary` and `pypdf`
- **Source**: `lambdas/ingest/handler.py` with shared modules (`db.py`, `embeddings.py`, `chunker.py`) copied at deploy time

### Database Schema

Created by the `db_init` Lambda at deploy time:

```sql
CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE IF NOT EXISTS chunks (
    id         SERIAL PRIMARY KEY,
    source_key TEXT NOT NULL,
    chunk_idx  INT NOT NULL,
    content    TEXT NOT NULL,
    embedding  vector(1024) NOT NULL,
    created_at TIMESTAMPTZ DEFAULT now()
);

CREATE INDEX IF NOT EXISTS chunks_embedding_idx
ON chunks USING hnsw (embedding vector_cosine_ops);
```

- **Vector dimensions**: 1024 (Amazon Titan Embed Text V2)
- **Index type**: HNSW (Hierarchical Navigable Small World) for approximate nearest neighbor search
- **Distance metric**: Cosine similarity (`vector_cosine_ops`)

## Pipeline Stages

### 1. Text Extraction

**File**: `lambdas/ingest/handler.py`

| Format | Method |
|---|---|
| PDF (`.pdf`) | `pypdf.PdfReader` -- extracts text from each page, joins with newlines |
| Plain text, Markdown, HTML | UTF-8 decode with `errors="replace"` for resilience |

Empty documents (whitespace-only after extraction) are skipped with a log message.

### 2. Chunking

**File**: `lambdas/shared/chunker.py`

| Parameter | Default | Description |
|---|---|---|
| `chunk_size` | 512 | Target number of words per chunk |
| `overlap` | 50 | Words shared between consecutive chunks |

The chunker splits on whitespace boundaries (word-level), producing overlapping windows. Overlap ensures that concepts spanning chunk boundaries are captured in at least one chunk.

### 3. Embedding

**File**: `lambdas/shared/embeddings.py`

- **Model**: Amazon Titan Embed Text V2 (`amazon.titan-embed-text-v2:0`)
- **Dimensions**: 1024
- **API**: Bedrock `invoke_model`
- **Processing**: Sequential per chunk
- **Network path**: Lambda -> NAT Gateway -> Bedrock API endpoint

### 4. Database Insert

**File**: `lambdas/shared/db.py`

- Constructs a single bulk `INSERT` statement for all chunks in a document
- Each row: `(source_key, chunk_idx, content, embedding::vector)`
- Connection uses SSL (`sslmode=require`) with password authentication
- Connection is cached across Lambda invocations (warm starts)

## Supported File Types

| Type | Extensions | Extraction Method |
|---|---|---|
| PDF | `.pdf` | pypdf page-by-page text extraction |
| Plain text | `.txt`, `.text` | UTF-8 decode |
| Markdown | `.md` | UTF-8 decode (rendered as raw text) |
| HTML | `.html`, `.htm` | UTF-8 decode (tags included as-is) |

Any file not ending in `.pdf` is treated as plain text.

## Web URL Ingestion

A companion script (`scripts/fetch_urls.py`) fetches content from web URLs and uploads it to the S3 bucket. See [INGEST_SCRIPT.md](INGEST_SCRIPT.md) for setup and usage.

## Cost per Document

| Component | Cost | Notes |
|---|---|---|
| S3 storage | $0.023/GB/month | Negligible for typical documents |
| Lambda execution | ~$0.001 per invocation | 512 MB, ~30s average for a 10-page PDF |
| Bedrock embedding | ~$0.0001 per chunk | Titan V2 at $0.00002 per 1K input tokens |
| RDS storage | $0.115/GB/month | ~1 KB per chunk (text + 1024-dim vector) |

A 10-page PDF producing 30 chunks costs approximately $0.004 to ingest.
