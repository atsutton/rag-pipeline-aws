import json
import os
import boto3
from fastapi import FastAPI, Depends
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
from typing import Optional

from auth import verify_token
from embeddings import embed_text
from db import search_similar
from sessions import generate_session_id, get_session_turns, put_turn

app = FastAPI()

bedrock = boto3.client("bedrock-runtime")
LLM_MODEL_ID = os.environ.get("LLM_MODEL_ID", "us.amazon.nova-lite-v1:0")

SYSTEM_PROMPT = """You are a helpful assistant that answers questions based on the provided context.
Use ONLY the context below to answer. If the context does not contain enough information, say so.
Cite the source document for each piece of information you use."""


class QueryRequest(BaseModel):
    query: str
    session_id: Optional[str] = None


@app.get("/api/health")
def health():
    return {"status": "ok"}


@app.post("/api/query")
def query_stream(request: QueryRequest, _user=Depends(verify_token)):
    session_id = request.session_id or generate_session_id()

    conversation_history = []
    if request.session_id:
        conversation_history = get_session_turns(session_id, limit=10)

    query_embedding = embed_text(request.query)
    top_chunks = search_similar(query_embedding, limit=5)

    context = "\n\n---\n\n".join(
        f"[Source: {c['source_key']}]\n{c['content']}" for c in top_chunks
    )

    messages = []
    for turn in conversation_history:
        messages.append({"role": turn["role"], "content": [{"text": turn["content"]}]})
    messages.append(
        {"role": "user", "content": [{"text": f"Context:\n{context}\n\nQuestion: {request.query}"}]}
    )

    sources = [
        {"source_key": c["source_key"], "score": round(c["score"], 4)}
        for c in top_chunks
    ]

    def generate():
        full_response = []

        response = bedrock.invoke_model_with_response_stream(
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

        for event in response["body"]:
            chunk = json.loads(event["chunk"]["bytes"])
            if "contentBlockDelta" in chunk:
                text = chunk["contentBlockDelta"].get("delta", {}).get("text", "")
                if text:
                    full_response.append(text)
                    yield f"data: {json.dumps({'token': text})}\n\n"

        answer = "".join(full_response)

        # Store conversation turns
        turn_index = 0
        if conversation_history:
            turn_index = max(int(t["turn_index"]) for t in conversation_history) + 1
        put_turn(session_id, turn_index, "user", request.query)
        put_turn(session_id, turn_index + 1, "assistant", answer)

        yield f"data: {json.dumps({'done': True, 'sources': sources, 'session_id': session_id})}\n\n"

    return StreamingResponse(generate(), media_type="text/event-stream")
