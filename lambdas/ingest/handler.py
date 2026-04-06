import json
import os
import io
import boto3
from pypdf import PdfReader
from chunker import chunk_text
from embeddings import embed_texts
from db import insert_chunks

s3 = boto3.client("s3")


def _extract_text(bucket, key):
    """Download an object from S3 and extract its text content."""
    obj = s3.get_object(Bucket=bucket, Key=key)
    body = obj["Body"].read()

    if key.lower().endswith(".pdf"):
        reader = PdfReader(io.BytesIO(body))
        return "\n".join(page.extract_text() or "" for page in reader.pages)

    # Plain text / markdown / html — decode as UTF-8
    return body.decode("utf-8", errors="replace")


def handler(event, context):
    results = []

    for record in event.get("Records", []):
        bucket = record["s3"]["bucket"]["name"]
        key = record["s3"]["object"]["key"]
        source_key = f"s3://{bucket}/{key}"

        print(f"Processing: {source_key}")

        text = _extract_text(bucket, key)
        if not text.strip():
            print(f"Skipping empty document: {source_key}")
            continue

        chunks = chunk_text(text)
        print(f"Generated {len(chunks)} chunks")

        embeddings = embed_texts(chunks)

        rows = [
            (source_key, idx, chunk, str(emb))
            for idx, (chunk, emb) in enumerate(zip(chunks, embeddings))
        ]
        insert_chunks(rows)
        print(f"Inserted {len(rows)} chunks into database")

        results.append({"source": source_key, "chunks": len(rows)})

    return {"statusCode": 200, "body": json.dumps(results)}
