import json
import os
import boto3
from embeddings import embed_text
from db import search_similar
from sessions import generate_session_id, get_session_turns, put_turn

bedrock = boto3.client("bedrock-runtime")
LLM_MODEL_ID = os.environ.get("LLM_MODEL_ID", "us.amazon.nova-lite-v1:0")

SYSTEM_PROMPT = """You are a helpful assistant that answers questions based on the provided context.
Use ONLY the context below to answer. If the context does not contain enough information, say so.
Cite the source document for each piece of information you use."""

CORS_HEADERS = {
    "Content-Type": "application/json",
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "Content-Type,Authorization",
}


def _build_messages(query, context_chunks, conversation_history):
    """Build the messages list with conversation history and current query."""
    messages = []

    for turn in conversation_history:
        messages.append({"role": turn["role"], "content": [{"text": turn["content"]}]})

    context = "\n\n---\n\n".join(
        f"[Source: {c['source_key']}]\n{c['content']}" for c in context_chunks
    )
    messages.append(
        {
            "role": "user",
            "content": [{"text": f"Context:\n{context}\n\nQuestion: {query}"}],
        }
    )
    return messages


def _generate_answer(messages):
    """Call Bedrock LLM with the full message history."""
    response = bedrock.invoke_model(
        modelId=LLM_MODEL_ID,
        contentType="application/json",
        accept="application/json",
        body=json.dumps(
            {
                "schemaVersion": "messages-v1",
                "system": [{"text": SYSTEM_PROMPT}],
                "messages": messages,
                "inferenceConfig": {"max_new_tokens": 1024},
            }
        ),
    )
    body = json.loads(response["body"].read())
    return body["output"]["message"]["content"][0]["text"]


def handler(event, context):
    body = json.loads(event.get("body", "{}"))
    query = body.get("query", "").strip()

    if not query:
        return {
            "statusCode": 400,
            "headers": CORS_HEADERS,
            "body": json.dumps({"error": "Missing 'query' in request body"}),
        }

    session_id = body.get("session_id")
    conversation_history = []

    if session_id:
        conversation_history = get_session_turns(session_id, limit=10)
    else:
        session_id = generate_session_id()

    query_embedding = embed_text(query)
    top_chunks = search_similar(query_embedding, limit=5)

    if not top_chunks:
        return {
            "statusCode": 200,
            "headers": CORS_HEADERS,
            "body": json.dumps(
                {
                    "answer": "No relevant documents found in the knowledge base.",
                    "sources": [],
                    "session_id": session_id,
                }
            ),
        }

    messages = _build_messages(query, top_chunks, conversation_history)
    answer = _generate_answer(messages)

    # Determine the next turn index
    turn_index = 0
    if conversation_history:
        turn_index = max(int(t["turn_index"]) for t in conversation_history) + 1

    put_turn(session_id, turn_index, "user", query)
    put_turn(session_id, turn_index + 1, "assistant", answer)

    sources = [
        {"source_key": c["source_key"], "score": round(c["score"], 4)}
        for c in top_chunks
    ]

    return {
        "statusCode": 200,
        "headers": CORS_HEADERS,
        "body": json.dumps(
            {"answer": answer, "sources": sources, "session_id": session_id}
        ),
    }
