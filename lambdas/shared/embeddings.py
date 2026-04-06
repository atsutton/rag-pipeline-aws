import json
import os
import boto3

_client = None


def _get_client():
    global _client
    if _client is None:
        _client = boto3.client("bedrock-runtime")
    return _client


def embed_text(text, model_id=None):
    """Return an embedding vector (list of floats) for the given text."""
    model_id = model_id or os.environ.get(
        "EMBEDDING_MODEL_ID", "amazon.titan-embed-text-v2:0"
    )
    response = _get_client().invoke_model(
        modelId=model_id,
        contentType="application/json",
        accept="application/json",
        body=json.dumps({"inputText": text}),
    )
    body = json.loads(response["body"].read())
    return body["embedding"]


def embed_texts(texts, model_id=None):
    """Embed a list of texts, returning a list of embedding vectors."""
    return [embed_text(t, model_id) for t in texts]
