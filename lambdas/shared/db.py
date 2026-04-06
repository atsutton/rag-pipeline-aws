import os
import psycopg2

_conn = None


def get_connection():
    global _conn
    if _conn is None or _conn.closed:
        _conn = psycopg2.connect(
            host=os.environ["DB_HOST"],
            port=int(os.environ.get("DB_PORT", "5432")),
            dbname=os.environ["DB_NAME"],
            user=os.environ["DB_USER"],
            password=os.environ["DB_PASSWORD"],
            sslmode="require",
        )
        _conn.autocommit = True
    return _conn


def insert_chunks(chunks):
    """Insert a list of (source_key, chunk_idx, content, embedding) tuples."""
    conn = get_connection()
    with conn.cursor() as cur:
        args = ",".join(
            cur.mogrify("(%s,%s,%s,%s::vector)", row).decode()
            for row in chunks
        )
        cur.execute(
            f"INSERT INTO chunks (source_key, chunk_idx, content, embedding) VALUES {args}"
        )


def search_similar(embedding, limit=5):
    """Return top-k similar chunks as list of dicts."""
    conn = get_connection()
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT content, source_key, 1 - (embedding <=> %s::vector) AS score
            FROM chunks
            ORDER BY embedding <=> %s::vector
            LIMIT %s
            """,
            (str(embedding), str(embedding), limit),
        )
        columns = [desc[0] for desc in cur.description]
        return [dict(zip(columns, row)) for row in cur.fetchall()]
