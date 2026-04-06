import { useState, useEffect, useCallback } from "react";
import MessageList, { type Message } from "./MessageList";
import MessageInput from "./MessageInput";
import { useStreamingQuery } from "../hooks/useStreamingQuery";
import { signOut } from "../auth";
import { API_BASE_URL } from "../config";

interface Props {
  onSignOut: () => void;
}

export default function Chat({ onSignOut }: Props) {
  const [messages, setMessages] = useState<Message[]>([]);
  const [sessionId, setSessionId] = useState<string | null>(null);

  // Preconnect: warm ECS container on mount
  useEffect(() => {
    fetch(`${API_BASE_URL}/api/health`).catch(() => {});
  }, []);

  const handleComplete = useCallback(
    (answer: string, sources: { source_key: string; score: number }[]) => {
      setMessages((prev) => [...prev, { role: "assistant", content: answer, sources }]);
    },
    []
  );

  const { isStreaming, streamedText, error, sendQuery } = useStreamingQuery(
    sessionId,
    setSessionId,
    handleComplete
  );

  function handleSubmit(query: string) {
    setMessages((prev) => [...prev, { role: "user", content: query }]);
    sendQuery(query);
  }

  function handleSignOut() {
    signOut();
    onSignOut();
  }

  return (
    <div style={styles.container}>
      <div style={styles.header}>
        <h1 style={styles.title}>RAG Pipeline</h1>
        <button onClick={handleSignOut} style={styles.signOutBtn}>
          Sign Out
        </button>
      </div>
      {error && <div style={styles.error}>{error}</div>}
      <MessageList
        messages={messages}
        streamingText={streamedText}
        isStreaming={isStreaming}
      />
      <MessageInput onSubmit={handleSubmit} disabled={isStreaming} />
    </div>
  );
}

const styles: Record<string, React.CSSProperties> = {
  container: {
    display: "flex",
    flexDirection: "column",
    height: "100vh",
    maxWidth: 800,
    margin: "0 auto",
    fontFamily: "-apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif",
  },
  header: {
    display: "flex",
    justifyContent: "space-between",
    alignItems: "center",
    padding: "12px 16px",
    borderBottom: "1px solid #e0e0e0",
  },
  title: { fontSize: 18, margin: 0, fontWeight: 600 },
  signOutBtn: {
    padding: "6px 12px",
    fontSize: 13,
    backgroundColor: "transparent",
    border: "1px solid #ccc",
    borderRadius: 4,
    cursor: "pointer",
  },
  error: {
    padding: "8px 16px",
    backgroundColor: "#fee2e2",
    color: "#b91c1c",
    fontSize: 13,
  },
};
