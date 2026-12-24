import { useEffect, useRef, useState, type ReactNode } from "react";
import { request } from "./api";
import { account, switchAccount, type Session } from "./session";

type Google = {
  initialize(opts: {
    client_id: string;
    callback: (result: { credential: string }) => void;
  }): void;
  renderButton(el: HTMLElement, opts: { theme: string; size: string }): void;
};
declare global {
  interface Window {
    google?: { accounts?: { id?: Google } };
  }
}

let googleScript: Promise<Google> | undefined;
function loadGoogle() {
  if (!googleScript)
    googleScript = new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = "https://accounts.google.com/gsi/client";
      script.async = true;
      script.onload = () =>
        window.google?.accounts?.id
          ? resolve(window.google.accounts.id)
          : reject();
      script.onerror = () => reject();
      document.head.append(script);
    });
  return googleScript;
}

export function AuthPanel({ children }: { children?: ReactNode }) {
  const [mode, setMode] = useState(children ? "guest" : "login");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const button = useRef<HTMLDivElement>(null);
  const pending = useRef(false);
  const signup = mode === "register";
  async function submit(method: string, body: object) {
    if (pending.current) return;
    pending.current = true;
    setBusy(true);
    setError("");
    try {
      switchAccount(await request<Session>("/auth/" + method, body));
    } catch (e) {
      setError((e as Error).message);
      pending.current = false;
      setBusy(false);
    }
  }
  useEffect(() => {
    if (account) return;
    let live = true;
    request<{ googleClientId: string }>("/auth/config")
      .then(async (config) => {
        if (!live || !config.googleClientId) return;
        try {
          const google = await loadGoogle();
          if (!live || !button.current) return;
          google.initialize({
            client_id: config.googleClientId,
            callback: ({ credential }) => {
              if (live) void submit("google", { credential });
            },
          });
          google.renderButton(button.current, {
            theme: "outline",
            size: "large",
          });
        } catch {
          if (live)
            setError("Google sign-in could not load. Try email instead.");
        }
      })
      .catch(() => {
        /* Guest play can start while the API wakes up. */
      });
    return () => {
      live = false;
    };
  }, []);
  if (account)
    return (
      <div className="account-panel">
        <p className="muted">Signed in as {account.user.email}</p>
        <button className="secondary" onClick={() => switchAccount(null)}>
          Sign out
        </button>
      </div>
    );
  return (
    <div className="account-panel">
      <div className="account-tabs">
        {(children
          ? ["guest", "login", "register"]
          : ["login", "register"]
        ).map((id) => (
          <button
            key={id}
            type="button"
            disabled={busy}
            aria-pressed={mode === id}
            onClick={() => {
              setMode(id);
              setError("");
            }}
          >
            {id === "guest" ? "Guest" : id === "login" ? "Sign in" : "Register"}
          </button>
        ))}
      </div>
      {mode === "guest" ? (
        children
      ) : (
        <form
          key={mode}
          onSubmit={(e) => {
            e.preventDefault();
            void submit(
              mode,
              Object.fromEntries(new FormData(e.currentTarget)),
            );
          }}
        >
          {signup && (
            <label>
              Player name
              <input
                name="playerName"
                autoComplete="nickname"
                maxLength={32}
                required
              />
            </label>
          )}
          <label>
            Email
            <input
              name="email"
              type="email"
              maxLength={254}
              autoComplete="email"
              required
            />
          </label>
          <label>
            Password
            <input
              name="password"
              type="password"
              minLength={signup ? 12 : 1}
              maxLength={128}
              placeholder={signup ? "At least 12 characters" : ""}
              autoComplete={signup ? "new-password" : "current-password"}
              required
            />
          </label>
          <button className="primary full" disabled={busy}>
            {busy ? "Please wait…" : signup ? "Create account" : "Sign in"}
          </button>
        </form>
      )}
      <div className="google-login" ref={button} />
      {error && <p role="alert">{error}</p>}
      <small className="muted">
        Guest games stay in your guest profile. Sign in to use your account on
        other devices.
      </small>
    </div>
  );
}
