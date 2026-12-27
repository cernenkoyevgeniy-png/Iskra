import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

type AlertRow = {
  alert_id: string;
  severity: string;
  category: string;
  occurred_at: string;
};

const encoder = new TextEncoder();

function bytesToHex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function signBody(secret: string, timestamp: string, body: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  // Bind the signature to a short-lived timestamp to prevent replay.
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    encoder.encode(`${timestamp}.${body}`),
  );
  return `sha256=${bytesToHex(new Uint8Array(signature))}`;
}

function isSafeWebhookUrl(value: string, allowedHosts: ReadonlySet<string>): boolean {
  try {
    const url = new URL(value);
    if (url.protocol !== "https:" || url.username || url.password) return false;

    // Normalize a trailing DNS root dot. Only exact, pre-approved DNS names are
    // accepted; literal IP addresses and local/private targets are denied.
    const host = url.hostname.toLowerCase().replace(/\.$/, "");
    if (!host || !allowedHosts.has(host)) return false;
    if (
      host.startsWith("[") ||
      host.includes(":") ||
      /^[0-9.]+$/.test(host) ||
      host === "localhost" ||
      host.endsWith(".localhost") ||
      host.endsWith(".local")
    ) return false;

    return true;
  } catch {
    return false;
  }
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const webhookUrl = Deno.env.get("MODERATION_ALERT_WEBHOOK_URL") ?? "";
  const webhookSecret = Deno.env.get("MODERATION_ALERT_WEBHOOK_SECRET") ?? "";
  const allowedWebhookHosts = new Set(
    (Deno.env.get("MODERATION_ALERT_WEBHOOK_ALLOWED_HOSTS") ?? "")
      .split(",")
      .map((host) => host.trim().toLowerCase().replace(/\.$/, ""))
      .filter(Boolean),
  );

  // The function keeps JWT verification enabled. Require the exact service-role
  // credential too, so authenticated user tokens cannot dispatch the outbox.
  const authorization = request.headers.get("authorization") ?? "";
  if (!serviceRoleKey || authorization !== `Bearer ${serviceRoleKey}`) {
    return new Response("Unauthorized", { status: 401 });
  }

  if (
    !supabaseUrl ||
    !webhookUrl ||
    webhookSecret.length < 32 ||
    allowedWebhookHosts.size === 0 ||
    !isSafeWebhookUrl(webhookUrl, allowedWebhookHosts)
  ) {
    return Response.json(
      { error: "Alert delivery is not configured. No alert was dispatched." },
      { status: 503 },
    );
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await admin.rpc("dispatch_moderation_alerts", {
    p_limit: 20,
  });

  if (error) {
    console.error("moderation-alert-dispatch: outbox claim failed");
    return Response.json({ error: "Could not claim alert events." }, { status: 500 });
  }

  const alerts = (data ?? []) as AlertRow[];
  let delivered = 0;
  let failed = 0;

  for (const alert of alerts) {
    // Metadata only: no message text, account IDs, emails, nicknames or profile data.
    const body = JSON.stringify({
      source: "ISKRA",
      event: "high_priority_chat_safety_signal",
      alert_id: alert.alert_id,
      severity: alert.severity,
      category: alert.category,
      occurred_at: alert.occurred_at,
      action: "Open the restricted moderation queue and review the event.",
    });

    try {
      const timestamp = Math.floor(Date.now() / 1000).toString();
      const signature = await signBody(webhookSecret, timestamp, body);
      const response = await fetch(webhookUrl, {
        method: "POST",
        redirect: "error",
        signal: AbortSignal.timeout(10000),
        headers: {
          "content-type": "application/json",
          "x-iskra-signature": signature,
          "x-iskra-timestamp": timestamp,
          "x-iskra-event": "chat-safety-alert",
          // The database outbox retries interrupted deliveries; the receiver
          // must deduplicate by this stable event identifier.
          "idempotency-key": alert.alert_id,
        },
        body,
      });

      if (!response.ok) {
        throw new Error(`webhook_http_${response.status}`);
      }

      const { error: markError } = await admin.rpc("mark_moderation_alert_delivered", {
        p_alert_id: alert.alert_id,
      });
      if (markError) throw new Error("outbox_mark_delivered_failed");
      delivered += 1;
    } catch (cause) {
      const code = cause instanceof Error && cause.message.startsWith("webhook_http_")
        ? cause.message
        : "webhook_delivery_failed";
      await admin.rpc("mark_moderation_alert_failed", {
        p_alert_id: alert.alert_id,
        p_error_code: code,
      });
      failed += 1;
    }
  }

  return Response.json({
    claimed: alerts.length,
    delivered,
    failed,
    note: "Delivery contains alert metadata only. Message content remains in the restricted in-app moderation queue.",
  });
});
