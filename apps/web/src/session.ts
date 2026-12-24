export type Session = {
  token: string;
  expiresAt: string;
  user: { playerId: string; playerName: string; email: string };
};

const key = "cb-account";
function restore(): Session | null {
  try {
    const saved = JSON.parse(sessionStorage.getItem(key) || "null");
    if (
      saved?.token &&
      saved.user?.playerId &&
      Date.parse(saved.expiresAt) > Date.now()
    )
      return saved;
    sessionStorage.removeItem(key);
  } catch {}
  return null;
}

export const account = restore();
export const activeKey = account
  ? "cb-active-" + account.user.playerId
  : "cb-web-active";

export function switchAccount(next: Session | null) {
  if (next) sessionStorage.setItem(key, JSON.stringify(next));
  else sessionStorage.removeItem(key);
  // Drop pending requests, subscriptions and state belonging to the old player.
  location.reload();
}

export function saveName(player: { playerId: string; playerName: string }) {
  if (account) {
    account.user.playerName = player.playerName;
    sessionStorage.setItem(key, JSON.stringify(account));
  } else localStorage.setItem("cb-web-guest", JSON.stringify(player));
}
