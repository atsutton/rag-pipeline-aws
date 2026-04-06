import { useEffect, useRef } from "react";

export interface Message {
  role: "user" | "assistant";
  content: string;
  sources?: { source_key: string; score: number }[];
}

interface Props {
  messages: Message[];
  streamingText: string;
  isStreaming: boolean;
}

export default function MessageList({ messages, streamingText, isStreaming }: Props) {
  const bottomRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, streamingText]);

  return (
    <div style={styles.container}>
      {messages.length === 0 && !isStreaming && (
        <div style={styles.empty}>
          Ask a question about your uploaded documents.
        </div>
      )}
      {messages.map((msg, i) => (
        <div key={i} style={msg.role === "user" ? styles.userRow : styles.assistantRow}>
          <div style={msg.role === "user" ? styles.userBubble : styles.assistantBubble}>
            <div style={styles.text}>{msg.content}</div>
            {msg.sources && msg.sources.length > 0 && (
              <div style={styles.sources}>
                {msg.sources.map((s, j) => (
                  <span key={j} style={styles.source}>
                    {s.source_key} ({s.score})
                  </span>
                ))}
              </div>
            )}
          </div>
        </div>
      ))}
      {isStreaming && (
        <div style={styles.assistantRow}>
          <div style={styles.assistantBubble}>
            <div style={styles.text}>
              {streamingText || "Thinking..."}
            </div>
          </div>
        </div>
      )}
      <div ref={bottomRef} />
    </div>
  );
}

const styles: Record<string, React.CSSProperties> = {
  container: {
    flex: 1,
    overflowY: "auto",
    padding: 16,
    display: "flex",
    flexDirection: "column",
    gap: 12,
  },
  empty: {
    textAlign: "center",
    color: "#888",
    marginTop: 40,
    fontSize: 15,
  },
  userRow: { display: "flex", justifyContent: "flex-end" },
  assistantRow: { display: "flex", justifyContent: "flex-start" },
  userBubble: {
    maxWidth: "70%",
    padding: "10px 14px",
    borderRadius: "16px 16px 4px 16px",
    backgroundColor: "#2563eb",
    color: "#fff",
  },
  assistantBubble: {
    maxWidth: "70%",
    padding: "10px 14px",
    borderRadius: "16px 16px 16px 4px",
    backgroundColor: "#f0f0f0",
    color: "#1a1a1a",
  },
  text: { whiteSpace: "pre-wrap", fontSize: 14, lineHeight: 1.5 },
  sources: {
    marginTop: 8,
    display: "flex",
    flexWrap: "wrap",
    gap: 4,
  },
  source: {
    fontSize: 11,
    padding: "2px 6px",
    backgroundColor: "rgba(0,0,0,0.08)",
    borderRadius: 4,
    color: "#555",
  },
};
