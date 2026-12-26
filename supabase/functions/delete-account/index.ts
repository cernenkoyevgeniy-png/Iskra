import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { isAllowedOrigin, parseAllowedOrigins } from "../_shared/origin-allowlist.mjs";

const allowedOrigins = parseAllowedOrigins(
  Deno.env.get("APP_ALLOWED_ORIGINS") ?? "",
  [
    "https://iskra-audit-preview.vercel.app",
    "https://iskra-audit-preview-git-iskra-visual-polish-2026-12-24-iskra15.vercel.app",
  ],
);

function corsHeadersFor(origin: string | null): HeadersInit {
  const headers: Record<string, string> = {
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Content-Type": "application/json",
    "Vary": "Origin",
  };

  if (origin && isAllowedOrigin(origin, allowedOrigins)) {
    headers["Access-Control-Allow-Origin"] = origin;
  }

  return headers;
}

const response = (status: number, body: Record<string, unknown>, headers: HeadersInit) =>
  new Response(JSON.stringify(body), { status, headers });

const PAGE_SIZE = 100;

async function listUserFiles(
  admin: ReturnType<typeof createClient>,
  prefix: string,
  bucket: "avatars" | "match-media",
): Promise<string[]> {
  const files: string[] = [];
  let offset = 0;

  while (true) {
    const { data, error } = await admin.storage
      .from(bucket)
      .list(prefix, { limit: PAGE_SIZE, offset, sortBy: { column: "name", order: "asc" } });

    if (error) throw new Error("Не удалось получить список файлов аккаунта.");

    const entries = data ?? [];
    for (const entry of entries) {
      if (!entry.name || entry.name === ".emptyFolderPlaceholder") continue;

      // Storage list returns folders with a null id. Recurse so older nested
      // avatar paths are cleaned up as well as the current flat avatar path.
      if (entry.id === null) {
        files.push(...await listUserFiles(admin, `${prefix}/${entry.name}`, bucket));
      } else {
        files.push(`${prefix}/${entry.name}`);
      }
    }

    if (entries.length < PAGE_SIZE) break;
    offset += entries.length;
  }

  return files;
}

async function listProtectedReportedMatchMediaPaths(
  admin: ReturnType<typeof createClient>,
): Promise<Set<string>> {
  const protectedPaths = new Set<string>();
  let offset = 0;

  // Report snapshots survive comment/account deletion. Keep their images until
  // an assigned operator dismisses the report or confirms evidence cleanup.
  while (true) {
    const { data, error } = await admin
      .from("match_comment_reports")
      .select("id, created_at, comment_image_path")
      .not("comment_image_path", "is", null)
      .is("comment_image_cleaned_at", null)
      .neq("status", "dismissed")
      .order("created_at", { ascending: true })
      .order("id", { ascending: true })
      .range(offset, offset + PAGE_SIZE - 1);

    if (error) {
      // Fail closed: never delete account media if evidence retention cannot
      // be checked reliably.
      throw new Error("Не удалось проверить фото, сохранённые в жалобах.");
    }

    const reports = data ?? [];
    for (const report of reports) {
      if (typeof report.comment_image_path === "string") {
        protectedPaths.add(report.comment_image_path);
      }
    }

    if (reports.length < PAGE_SIZE) break;
    offset += reports.length;
  }

  return protectedPaths;
}

async function removeUserFiles(
  admin: ReturnType<typeof createClient>,
  userId: string,
  bucket: "avatars" | "match-media",
  protectedPaths: ReadonlySet<string> = new Set<string>(),
): Promise<void> {
  const paths = await listUserFiles(admin, userId, bucket);
  const deletablePaths = paths.filter((path) => !protectedPaths.has(path));

  for (let index = 0; index < deletablePaths.length; index += 100) {
    const batch = deletablePaths.slice(index, index + 100);
    const { error } = await admin.storage.from(bucket).remove(batch);
    if (error) throw new Error(`Не удалось очистить файлы аккаунта из хранилища ${bucket}.`);
  }
}

async function removeUserFilesFromExistingBuckets(
  admin: ReturnType<typeof createClient>,
  userId: string,
): Promise<void> {
  const { data: buckets, error } = await admin.storage.listBuckets();
  if (error) throw new Error("Не удалось проверить хранилища файлов аккаунта.");

  const availableBuckets = new Set(
    (buckets ?? []).map((bucket) => bucket.name ?? bucket.id),
  );

  // The account-deletion function can be deployed before an optional feature
  // bucket exists. Skip only absent allowlisted buckets; never ignore Storage
  // errors for a bucket that is present.
  if (availableBuckets.has("avatars")) {
    await removeUserFiles(admin, userId, "avatars");
  }

  if (availableBuckets.has("match-media")) {
    // Secret/service keys bypass Storage RLS. Re-apply the evidence-retention
    // rule explicitly so account deletion cannot erase an open report snapshot.
    const protectedPaths = await listProtectedReportedMatchMediaPaths(admin);
    await removeUserFiles(admin, userId, "match-media", protectedPaths);
  }
}

Deno.serve(async (request: Request) => {
  const origin = request.headers.get("Origin");

  if (origin && !isAllowedOrigin(origin, allowedOrigins)) {
    return response(403, { error: "Источник запроса не разрешён." }, corsHeadersFor(origin));
  }

  const corsHeaders = corsHeadersFor(origin);

  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }

  if (request.method !== "POST") {
    return response(405, { error: "Метод не поддерживается." }, corsHeaders);
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return response(401, { error: "Требуется авторизация." }, corsHeaders);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const publicKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  const secretKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY");

  if (!supabaseUrl || !publicKey || !secretKey) {
    console.error("delete-account: required Supabase environment variables are missing");
    return response(500, { error: "Сервис удаления аккаунта пока не настроен." }, corsHeaders);
  }

  const userClient = createClient(supabaseUrl, publicKey, {
    global: { headers: { Authorization: authorization } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const admin = createClient(supabaseUrl, secretKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: userData, error: userError } = await userClient.auth.getUser();
  const user = userData.user;

  if (userError || !user) {
    return response(401, { error: "Сессия недействительна. Войди снова." }, corsHeaders);
  }

  // The client re-authenticates with the password first. Check the session
  // embedded in this exact bearer token, not user.last_sign_in_at (which is
  // account-wide and could be refreshed by a different device).
  const accessToken = authorization.slice("Bearer ".length).trim();
  const { data: claimsData, error: claimsError } = await userClient.auth.getClaims(accessToken);
  const claims = claimsData?.claims as Record<string, unknown> | undefined;

  if (
    claimsError
    || !claims
    || claims.sub !== user.id
    || typeof claims.session_id !== "string"
  ) {
    return response(401, { error: "Не удалось подтвердить сессию. Войди снова." }, corsHeaders);
  }

  const { data: recentSession, error: sessionCheckError } = await admin.rpc(
    "verify_recent_account_deletion_session",
    {
      p_user_id: user.id,
      p_session_id: claims.session_id,
    },
  );

  if (sessionCheckError) {
    console.error("delete-account: recent-session verification failed");
    return response(500, { error: "Не удалось проверить повторный вход. Попробуй позже." }, corsHeaders);
  }

  if (recentSession !== true) {
    return response(403, { error: "Для удаления аккаунта войди заново на этом устройстве и повтори запрос." }, corsHeaders);
  }

  try {
    // Clean both user-owned buckets before deleting Auth. If any Storage
    // cleanup fails, the account remains intact so the operation can be retried.
    await removeUserFilesFromExistingBuckets(admin, user.id);

    // Avoid leaving a broken avatar URL if Auth deletion itself fails.
    const { error: profileUpdateError } = await admin
      .from("profiles")
      .update({ avatar_url: null })
      .eq("id", user.id);
    if (profileUpdateError) {
      throw new Error("Не удалось очистить ссылку на аватар.");
    }

    // Public rows and auth sessions cascade through the project's foreign keys.
    // JWTs already issued to this user can remain cryptographically valid until
    // expiry, so the client also clears its local session immediately on success.
    const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
    if (deleteError) throw new Error("Supabase не смог удалить аккаунт.");

    return response(200, { deleted: true }, corsHeaders);
  } catch (error) {
    console.error("delete-account failed", error instanceof Error ? error.message : "unknown error");
    return response(500, {
      error: error instanceof Error ? error.message : "Не удалось удалить аккаунт.",
    }, corsHeaders);
  }
});
