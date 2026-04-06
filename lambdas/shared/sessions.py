import os
import time
import uuid
import boto3

_table = None
TTL_DAYS = int(os.environ.get("SESSION_TTL_DAYS", "7"))


def _get_table():
    global _table
    if _table is None:
        dynamodb = boto3.resource("dynamodb")
        _table = dynamodb.Table(os.environ["SESSIONS_TABLE_NAME"])
    return _table


def generate_session_id():
    return str(uuid.uuid4())


def get_session_turns(session_id, limit=10):
    """Retrieve the most recent turns for a session, returned in chronological order."""
    table = _get_table()
    response = table.query(
        KeyConditionExpression="session_id = :sid",
        ExpressionAttributeValues={":sid": session_id},
        ScanIndexForward=False,
        Limit=limit,
    )
    turns = response.get("Items", [])
    turns.sort(key=lambda t: int(t["turn_index"]))
    return turns


def put_turn(session_id, turn_index, role, content):
    """Write a single conversation turn with TTL."""
    table = _get_table()
    table.put_item(
        Item={
            "session_id": session_id,
            "turn_index": turn_index,
            "role": role,
            "content": content,
            "expires_at": int(time.time()) + TTL_DAYS * 86400,
        }
    )
