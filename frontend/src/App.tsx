import { useState, useEffect, type FormEvent } from "react";
import Chat from "./components/Chat";
import { signIn, signUp, confirmSignUp, getCurrentUser, getAccessToken } from "./auth";

type View = "loading" | "sign-in" | "sign-up" | "confirm" | "chat";

export default function App() {
  const [view, setView] = useState<View>("loading");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [code, setCode] = useState("");
  const [error, setError] = useState("");

  useEffect(() => {
    const user = getCurrentUser();
    if (!user) return setView("sign-in");
    getAccessToken()
      .then(() => setView("chat"))
      .catch(() => setView("sign-in"));
  }, []);

  async function handleSignIn(e: FormEvent) {
    e.preventDefault();
    setError("");
    try {
      await signIn(email, password);
      setView("chat");
    } catch (err) {
      setError((err as Error).message);
    }
  }

  async function handleSignUp(e: FormEvent) {
    e.preventDefault();
    setError("");
    try {
      await signUp(email, password);
      setView("confirm");
    } catch (err) {
      setError((err as Error).message);
    }
  }

  async function handleConfirm(e: FormEvent) {
    e.preventDefault();
    setError("");
    try {
      await confirmSignUp(email, code);
      await signIn(email, password);
      setView("chat");
    } catch (err) {
      setError((err as Error).message);
    }
  }

  if (view === "loading") {
    return <div style={styles.center}>Loading...</div>;
  }

  if (view === "chat") {
    return <Chat onSignOut={() => setView("sign-in")} />;
  }

  return (
    <div style={styles.center}>
      <div style={styles.card}>
        <h1 style={styles.heading}>RAG Pipeline</h1>

        {error && <div style={styles.error}>{error}</div>}

        {view === "sign-in" && (
          <form onSubmit={handleSignIn}>
            <input
              type="email"
              placeholder="Email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              style={styles.input}
              required
            />
            <input
              type="password"
              placeholder="Password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              style={styles.input}
              required
            />
            <button type="submit" style={styles.primaryBtn}>Sign In</button>
            <button
              type="button"
              onClick={() => { setError(""); setView("sign-up"); }}
              style={styles.linkBtn}
            >
              Create an account
            </button>
          </form>
        )}

        {view === "sign-up" && (
          <form onSubmit={handleSignUp}>
            <input
              type="email"
              placeholder="Email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              style={styles.input}
              required
            />
            <input
              type="password"
              placeholder="Password (min 8 chars, uppercase, lowercase, number)"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              style={styles.input}
              required
            />
            <button type="submit" style={styles.primaryBtn}>Sign Up</button>
            <button
              type="button"
              onClick={() => { setError(""); setView("sign-in"); }}
              style={styles.linkBtn}
            >
              Already have an account? Sign in
            </button>
          </form>
        )}

        {view === "confirm" && (
          <form onSubmit={handleConfirm}>
            <p style={styles.hint}>Check your email for a confirmation code.</p>
            <input
              type="text"
              placeholder="Confirmation code"
              value={code}
              onChange={(e) => setCode(e.target.value)}
              style={styles.input}
              required
            />
            <button type="submit" style={styles.primaryBtn}>Confirm</button>
          </form>
        )}
      </div>
    </div>
  );
}

const styles: Record<string, React.CSSProperties> = {
  center: {
    display: "flex",
    justifyContent: "center",
    alignItems: "center",
    height: "100vh",
    fontFamily: "-apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif",
  },
  card: {
    width: 360,
    padding: 32,
    borderRadius: 8,
    boxShadow: "0 2px 12px rgba(0,0,0,0.1)",
  },
  heading: { fontSize: 22, marginBottom: 24, textAlign: "center" },
  input: {
    display: "block",
    width: "100%",
    padding: "10px 12px",
    marginBottom: 12,
    fontSize: 14,
    border: "1px solid #ccc",
    borderRadius: 6,
    boxSizing: "border-box",
  },
  primaryBtn: {
    display: "block",
    width: "100%",
    padding: "10px 0",
    fontSize: 14,
    backgroundColor: "#2563eb",
    color: "#fff",
    border: "none",
    borderRadius: 6,
    cursor: "pointer",
    marginBottom: 8,
  },
  linkBtn: {
    display: "block",
    width: "100%",
    padding: "8px 0",
    fontSize: 13,
    backgroundColor: "transparent",
    color: "#2563eb",
    border: "none",
    cursor: "pointer",
    textAlign: "center",
  },
  error: {
    padding: "8px 12px",
    marginBottom: 12,
    backgroundColor: "#fee2e2",
    color: "#b91c1c",
    borderRadius: 4,
    fontSize: 13,
  },
  hint: { fontSize: 13, color: "#666", marginBottom: 12 },
};
