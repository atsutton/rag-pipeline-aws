import json
from db import get_connection


def handler(event, context):
    conn = get_connection()
    with conn.cursor() as cur:
        cur.execute("CREATE EXTENSION IF NOT EXISTS vector")
        cur.execute(
            """
            CREATE TABLE IF NOT EXISTS chunks (
                id         SERIAL PRIMARY KEY,
                source_key TEXT NOT NULL,
                chunk_idx  INT NOT NULL,
                content    TEXT NOT NULL,
                embedding  vector(1024) NOT NULL,
                created_at TIMESTAMPTZ DEFAULT now()
            )
            """
        )
        cur.execute(
            """
            CREATE INDEX IF NOT EXISTS chunks_embedding_idx
            ON chunks USING hnsw (embedding vector_cosine_ops)
            """
        )

    return {"statusCode": 200, "body": json.dumps({"message": "Schema initialized"})}
