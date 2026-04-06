import { useState, type FormEvent } from "react";

interface Props {
  onSubmit: (query: string) => void;
  disabled: boolean;
}

export default function MessageInput({ onSubmit, disabled }: Props) {
  const [text, setText] = useState("");

  function handleSubmit(e: FormEvent) {
    e.preventDefault();
    const query = text.trim();
    if (!query || disabled) return;
    setText("");
    onSubmit(query);
  }

  return (
    <form onSubmit={handleSubmit} style={styles.form}>
      <input
        type="text"
        value={text}
        onChange={(e) => setText(e.target.value)}
        placeholder="Ask a question about your documents..."
        disabled={disabled}
        style={styles.input}
      />
      <button type="submit" disabled={disabled || !text.trim()} style={styles.button}>
        Send
      </button>
    </form>
  );
}

const styles: Record<string, React.CSSProperties> = {
  form: {
    display: "flex",
    gap: 8,
    padding: 16,
    borderTop: "1px solid #e0e0e0",
  },
  input: {
    flex: 1,
    padding: "10px 14px",
    fontSize: 14,
    border: "1px solid #ccc",
    borderRadius: 6,
    outline: "none",
  },
  button: {
    padding: "10px 20px",
    fontSize: 14,
    backgroundColor: "#2563eb",
    color: "#fff",
    border: "none",
    borderRadius: 6,
    cursor: "pointer",
  },
};
