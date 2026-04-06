import { useState, useCallback, useRef } from "react";
import { getAccessToken } from "../auth";
import { API_BASE_URL } from "../config";

interface Source {
  source_key: string;
  score: number;
}

interface StreamingState {
  isStreaming: boolean;
  streamedText: string;
  sources: Source[];
  error: string | null;
}

export function useStreamingQuery(
  sessionId: string | null,
  onSessionId: (id: string) => void,
  onComplete: (answer: string, sources: Source[]) => void
) {
  const [state, setState] = useState<StreamingState>({
    isStreaming: false,
    streamedText: "",
    sources: [],
    error: null,
  });
  const abortRef = useRef<AbortController | null>(null);

  const sendQuery = useCallback(
    async (query: string) => {
      setState({ isStreaming: true, streamedText: "", sources: [], error: null });

      try {
        const token = await getAccessToken();
        const controller = new AbortController();
        abortRef.current = controller;

        const response = await fetch(`${API_BASE_URL}/api/query`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${token}`,
          },
          body: JSON.stringify({ query, session_id: sessionId }),
          signal: controller.signal,
        });

        if (!response.ok) {
          throw new Error(`HTTP ${response.status}: ${response.statusText}`);
        }

        const reader = response.body!.getReader();
        const decoder = new TextDecoder();
        let accumulated = "";
        let buffer = "";

        while (true) {
          const { done, value } = await reader.read();
          if (done) break;

          buffer += decoder.decode(value, { stream: true });
          const lines = buffer.split("\n\n");
          buffer = lines.pop()!;

          for (const line of lines) {
            if (!line.startsWith("data: ")) continue;
            const data = JSON.parse(line.slice(6));

            if (data.token) {
              accumulated += data.token;
              setState((s) => ({ ...s, streamedText: accumulated }));
            }

            if (data.done) {
              setState((s) => ({
                ...s,
                isStreaming: false,
                sources: data.sources,
              }));
              onSessionId(data.session_id);
              onComplete(accumulated, data.sources);
            }
          }
        }
      } catch (err) {
        if ((err as Error).name === "AbortError") return;
        setState((s) => ({
          ...s,
          isStreaming: false,
          error: (err as Error).message,
        }));
      }
    },
    [sessionId, onSessionId, onComplete]
  );

  return { ...state, sendQuery };
}
