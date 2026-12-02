// FLAVANA · flavana-push
// Шлёт пуш через Apple Push Notification service на телефон(ы) получателя.
// Вызывается из базы (триггеры в 003_push_chat.sql) с заголовком x-flavana-secret.
//
// Secrets (Supabase → Edge Functions → Secrets):
//   APNS_TEAM_ID       — Team ID (developer.apple.com → Membership)
//   APNS_KEY_ID        — Key ID ключа APNs (.p8)
//   APNS_PRIVATE_KEY   — всё содержимое .p8 файла, включая строки BEGIN/END
//   APNS_BUNDLE_ID     — com.radiukov.flavana (или твой bundle id)
//   FLAVANA_PUSH_SECRET — значение из vault (см. README)
// SUPABASE_URL и SUPABASE_SERVICE_ROLE_KEY Supabase подставляет сам.

import { createClient } from "jsr:@supabase/supabase-js@2";

const TEAM_ID = Deno.env.get("APNS_TEAM_ID") ?? "";
const KEY_ID = Deno.env.get("APNS_KEY_ID") ?? "";
const PRIVATE_KEY = Deno.env.get("APNS_PRIVATE_KEY") ?? "";
const BUNDLE_ID = Deno.env.get("APNS_BUNDLE_ID") ?? "com.radiukov.flavana";
const SECRET = Deno.env.get("FLAVANA_PUSH_SECRET") ?? "";

const HOSTS: Record<string, string> = {
  sandbox: "https://api.sandbox.push.apple.com",
  production: "https://api.push.apple.com",
};

const db = createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  { auth: { persistSession: false } },
);

function b64url(data: Uint8Array | string): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : data;
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

let signingKey: CryptoKey | null = null;
let cachedJwt: { token: string; at: number } | null = null;

async function apnsJwt(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedJwt && now - cachedJwt.at < 45 * 60) return cachedJwt.token;
  if (!signingKey) {
    const pem = PRIVATE_KEY.replace(/\\n/g, "\n")
      .replace(/-----[^-]+-----/g, "")
      .replace(/\s+/g, "");
    const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
    signingKey = await crypto.subtle.importKey(
      "pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"],
    );
  }
  const head = b64url(JSON.stringify({ alg: "ES256", kid: KEY_ID }));
  const claims = b64url(JSON.stringify({ iss: TEAM_ID, iat: now }));
  const input = `${head}.${claims}`;
  const sig = new Uint8Array(await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" }, signingKey, new TextEncoder().encode(input),
  ));
  const token = `${input}.${b64url(sig)}`;
  cachedJwt = { token, at: now };
  return token;
}

async function sendTo(host: string, token: string, payload: unknown, thread: string) {
  const res = await fetch(`${host}/3/device/${token}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${await apnsJwt()}`,
      "apns-topic": BUNDLE_ID,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "apns-collapse-id": thread.slice(0, 60),
      "content-type": "application/json",
    },
    body: JSON.stringify(payload),
  });
  let reason = "";
  if (res.status !== 200) {
    try { reason = (await res.json()).reason ?? ""; } catch { /* empty body */ }
  } else {
    await res.body?.cancel();
  }
  return { status: res.status, reason };
}

Deno.serve(async (req) => {
  if (!SECRET || req.headers.get("x-flavana-secret") !== SECRET) {
    return new Response("forbidden", { status: 403 });
  }
  let input: { recipient?: string; title?: string; body?: string; thread?: string };
  try { input = await req.json(); } catch { return new Response("bad json", { status: 400 }); }

  const recipient = input.recipient;
  if (recipient !== "slava" && recipient !== "anya") return new Response("bad recipient", { status: 400 });
  const thread = input.thread ?? "signal";

  const { data: devices, error } = await db.from("devices").select("token, env").eq("role", recipient);
  if (error) return new Response(error.message, { status: 500 });

  const payload = {
    aps: {
      alert: { title: input.title ?? "FLAVANA", body: (input.body ?? "").slice(0, 900) },
      sound: "default",
      badge: 1,
      "thread-id": thread,
    },
    thread,
  };

  const results = [];
  for (const d of devices ?? []) {
    const first = d.env === "production" ? "production" : "sandbox";
    const second = first === "production" ? "sandbox" : "production";
    let r = await sendTo(HOSTS[first], d.token, payload, thread);
    // Сборка из Xcode и из TestFlight используют разные серверы Apple — пробуем второй.
    if (r.status === 400 && (r.reason === "BadDeviceToken" || r.reason === "DeviceTokenNotForTopic")) {
      const r2 = await sendTo(HOSTS[second], d.token, payload, thread);
      if (r2.status === 200) await db.from("devices").update({ env: second }).eq("token", d.token);
      r = r2;
    }
    if (r.status === 410 || r.reason === "Unregistered") {
      await db.from("devices").delete().eq("token", d.token);
    }
    results.push({ token: d.token.slice(0, 8), ...r });
  }

  return Response.json({ sent: results.filter((r) => r.status === 200).length, results });
});
