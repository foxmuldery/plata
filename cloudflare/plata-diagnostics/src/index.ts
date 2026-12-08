/**
 * Ag47 Anonymous Diagnostics Collector & OTA Proxy (Cloudflare Worker + D1)
 *
 * Privacy Contract (App Store / Google Play "Diagnostics — Not Linked to You"):
 * - Stores strictly anonymous technical diagnostics (device model, OS, GPU, app version,
 *   millisecond launch/capture timings, warnings, errors).
 * - Never stores photos, GPS coordinates, user accounts, names, emails, IDFAs, or raw IP addresses.
 * - Automatically prunes reports older than 30 days via scheduled Cron trigger + ingest cleanup.
 */

export interface Env {
  PLATA_DIAG_DB: D1Database;
  ADMIN_READ_TOKEN: string;
}

const MAX_BODY_BYTES = 96 * 1024; // 96 KB strict ceiling
const MAX_REPORT_TEXT_CHARS = 64_000;
const RETENTION_DAYS = 30;
const GITHUB_OTA_MANIFEST =
  "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json";
const GITHUB_RELEASE_DOWNLOAD_PREFIX =
  "https://github.com/foxmuldery/plata/releases/download/";
const OTA_TAG_RE = /^android-v[0-9]+\.[0-9]+\.[0-9]+-b[0-9]+$/;
const OTA_ASSET_RE = /^[A-Za-z0-9._-]+\.(apk|agdelta)$/;
const SHA256_RE = /^[0-9a-fA-F]{64}$/;
const MAX_REDIRECT_HOPS = 5;

const ALLOWED_UPSTREAM_HOSTS = new Set<string>([
  "github.com",
  "objects.githubusercontent.com",
  "release-assets.githubusercontent.com",
]);

const ALLOWED_REPORT_KEYS = new Set<string>([
  "platform",
  "appVersion",
  "buildNumber",
  "deviceModel",
  "osVersion",
  "gpuName",
  "triggerKind",
  "warningsCount",
  "errorsCount",
  "userNote",
  "reportText",
]);

// Ephemeral per-isolate sliding-window rate limiter keyed by hashed client IP (never persisted)
const RATE_WINDOW_MS = 60_000;
const RATE_MAX_REQUESTS = 10;
const ipRateBuckets = new Map<string, number[]>();

function jsonResponse(payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
    },
  });
}

function isAllowedUpstreamUrl(rawUrl: string): boolean {
  try {
    const parsed = new URL(rawUrl);
    if (parsed.protocol !== "https:") return false;
    if (parsed.username || parsed.password) return false;
    if (parsed.port && parsed.port !== "443") return false;
    return ALLOWED_UPSTREAM_HOSTS.has(parsed.hostname.toLowerCase());
  } catch {
    return false;
  }
}

/** Manually validates every redirect hop against the strict GitHub release host allowlist. */
async function fetchWithValidatedRedirects(
  initialUrl: string,
  init: RequestInit
): Promise<Response> {
  let currentUrl = initialUrl;
  for (let hop = 0; hop <= MAX_REDIRECT_HOPS; hop++) {
    if (!isAllowedUpstreamUrl(currentUrl)) {
      throw new Error("disallowed_upstream_host");
    }
    const resp = await fetch(currentUrl, {
      ...init,
      redirect: "manual",
    });
    if (resp.status >= 300 && resp.status < 400) {
      const location = resp.headers.get("location");
      if (!location || hop >= MAX_REDIRECT_HOPS) {
        throw new Error("invalid_or_excessive_redirect");
      }
      currentUrl = new URL(location, currentUrl).toString();
      continue;
    }
    return resp;
  }
  throw new Error("too_many_redirects");
}

function rewriteAllowlistedReleaseUrl(rawUrl: unknown, origin: string): { proxyUrl: string; originUrl: string } | null {
  if (typeof rawUrl !== "string" || !rawUrl.startsWith(GITHUB_RELEASE_DOWNLOAD_PREFIX)) {
    return null;
  }
  const tail = rawUrl.slice(GITHUB_RELEASE_DOWNLOAD_PREFIX.length);
  const parts = tail.split("/");
  if (parts.length !== 2 || !OTA_TAG_RE.test(parts[0]) || !OTA_ASSET_RE.test(parts[1])) {
    return null;
  }
  return {
    proxyUrl: `${origin}/ota/android/apk/${parts[0]}/${parts[1]}`,
    originUrl: rawUrl,
  };
}

/** Bounded streaming body reader preventing memory exhaustion from unbounded payloads. */
async function readBoundedText(request: Request, maxBytes: number): Promise<string | null> {
  const lenHeader = request.headers.get("content-length");
  if (lenHeader) {
    const parsed = Number(lenHeader);
    if (Number.isFinite(parsed) && parsed > maxBytes) {
      return null;
    }
  }
  const stream = request.body;
  if (!stream) return "";
  const reader = stream.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    if (value) {
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        return null;
      }
      chunks.push(value);
    }
  }
  const merged = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    merged.set(c, offset);
    offset += c.byteLength;
  }
  return new TextDecoder("utf-8", { fatal: false }).decode(merged);
}

async function checkRateLimit(request: Request): Promise<boolean> {
  const rawIp =
    request.headers.get("cf-connecting-ip") ??
    request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ??
    "unknown";
  const hashBuf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(rawIp));
  const key = Array.from(new Uint8Array(hashBuf).slice(0, 8))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  const now = Date.now();
  const cutoff = now - RATE_WINDOW_MS;
  const timestamps = (ipRateBuckets.get(key) ?? []).filter((t) => t > cutoff);
  if (timestamps.length >= RATE_MAX_REQUESTS) {
    ipRateBuckets.set(key, timestamps);
    return false;
  }
  timestamps.push(now);
  ipRateBuckets.set(key, timestamps);
  if (ipRateBuckets.size > 1024) {
    for (const [k, v] of ipRateBuckets) {
      const kept = v.filter((t) => t > cutoff);
      if (kept.length === 0) ipRateBuckets.delete(k);
      else ipRateBuckets.set(k, kept);
    }
  }
  return true;
}

/** Constant-time bearer secret comparison via SHA-256 digest + crypto.subtle.timingSafeEqual. */
async function verifyAdminBearer(request: Request, expectedSecret: string | undefined): Promise<boolean> {
  if (!expectedSecret || expectedSecret.length < 16) return false;
  const auth = request.headers.get("authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return false;
  const provided = auth.slice(7).trim();
  if (!provided) return false;

  const enc = new TextEncoder();
  const [hashA, hashB] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(provided)),
    crypto.subtle.digest("SHA-256", enc.encode(expectedSecret)),
  ]);
  return crypto.subtle.timingSafeEqual(new Uint8Array(hashA), new Uint8Array(hashB));
}

function clampString(value: unknown, maxLen: number, fallback = ""): string {
  if (typeof value !== "string") return fallback;
  return value.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "").trim().slice(0, maxLen);
}

function clampInt(value: unknown): number {
  const n = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(n) || n < 0) return 0;
  return Math.min(Math.floor(n), 100000);
}

async function pruneExpiredReports(env: Env): Promise<number> {
  const cutoff = new Date(Date.now() - RETENTION_DAYS * 86_400_000).toISOString();
  const res = await env.PLATA_DIAG_DB.prepare(
    "DELETE FROM diagnostic_reports WHERE created_at < ?"
  )
    .bind(cutoff)
    .run();
  return Number(res.meta?.changes ?? 0);
}

export default {
  async scheduled(_event: ScheduledEvent, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(
      pruneExpiredReports(env)
        .then((deleted) => {
          console.log(JSON.stringify({ event: "scheduled_prune_complete", deleted, retentionDays: RETENTION_DAYS }));
        })
        .catch((err) => {
          console.error(JSON.stringify({ event: "scheduled_prune_error", message: String(err) }));
        })
    );
  },

  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);

    if (request.method === "GET" && url.pathname === "/health") {
      return jsonResponse({ ok: true, service: "ag47-diagnostics", retentionDays: RETENTION_DAYS });
    }

    // China-direct Android OTA manifest proxy (strictly scoped & validated against foxmuldery/plata releases)
    if (request.method === "GET" && url.pathname === "/ota/android/latest.json") {
      try {
        const upstream = await fetchWithValidatedRedirects(GITHUB_OTA_MANIFEST, {
          method: "GET",
          headers: {
            "user-agent": "AG47-OTA-Proxy/2.0",
            accept: "application/json",
          },
        });
        if (!upstream.ok) {
          return jsonResponse({ ok: false, error: "upstream_manifest_unavailable", status: upstream.status }, 502);
        }
        const rawManifest = (await upstream.json()) as Record<string, unknown>;
        const rewrittenApk = rewriteAllowlistedReleaseUrl(rawManifest.apkUrl, url.origin);
        const sha256 = typeof rawManifest.sha256 === "string" ? rawManifest.sha256.trim().toLowerCase() : "";
        const versionCode = Number(rawManifest.versionCode);
        const versionName = typeof rawManifest.versionName === "string" ? rawManifest.versionName.trim() : "";

        // Fail closed: NEVER pass through unrecognized/untrusted apkUrl or missing SHA-256
        if (!rewrittenApk || !SHA256_RE.test(sha256) || !Number.isInteger(versionCode) || versionCode <= 0 || !versionName) {
          return jsonResponse({ ok: false, error: "invalid_upstream_manifest" }, 502);
        }

        const safeDeltas: Record<string, unknown>[] = [];
        if (Array.isArray(rawManifest.deltas)) {
          for (const entry of rawManifest.deltas) {
            if (!entry || typeof entry !== "object") continue;
            const d = entry as Record<string, unknown>;
            const rewrittenPatch = rewriteAllowlistedReleaseUrl(d.patchUrl, url.origin);
            const fromSha = typeof d.fromSha256 === "string" ? d.fromSha256.trim().toLowerCase() : "";
            const patchSha = typeof d.patchSha256 === "string" ? d.patchSha256.trim().toLowerCase() : "";
            const fromCode = Number(d.fromVersionCode);
            const patchSize = Number(d.patchSizeBytes);
            // Drop any delta entry with unrecognized URL or invalid digests
            if (
              !rewrittenPatch ||
              !SHA256_RE.test(fromSha) ||
              !SHA256_RE.test(patchSha) ||
              !Number.isInteger(fromCode) ||
              fromCode <= 0 ||
              !Number.isFinite(patchSize) ||
              patchSize <= 0
            ) {
              continue;
            }
            safeDeltas.push({
              fromVersionCode: fromCode,
              fromSha256: fromSha,
              patchUrl: rewrittenPatch.proxyUrl,
              originPatchUrl: rewrittenPatch.originUrl,
              patchSha256: patchSha,
              patchSizeBytes: Math.floor(patchSize),
            });
          }
        }

        const sanitizedManifest: Record<string, unknown> = {
          versionCode,
          versionName: clampString(versionName, 32),
          releasedAt: clampString(rawManifest.releasedAt, 64),
          apkUrl: rewrittenApk.proxyUrl,
          originApkUrl: rewrittenApk.originUrl,
          sha256,
          sizeBytes: clampInt(rawManifest.sizeBytes) > 0 ? Math.floor(Number(rawManifest.sizeBytes)) : 0,
          notes: clampString(rawManifest.notes, 2000),
          deltas: safeDeltas,
        };
        if (typeof rawManifest.signerCertSha256 === "string" && SHA256_RE.test(rawManifest.signerCertSha256.trim())) {
          sanitizedManifest.signerCertSha256 = rawManifest.signerCertSha256.trim().toLowerCase();
        }

        return new Response(JSON.stringify(sanitizedManifest, null, 2), {
          status: 200,
          headers: {
            "content-type": "application/json; charset=utf-8",
            "cache-control": "public, max-age=60",
          },
        });
      } catch (err) {
        console.error(JSON.stringify({ event: "ota_manifest_proxy_error", message: String(err) }));
        return jsonResponse({ ok: false, error: "ota_proxy_error" }, 502);
      }
    }

    // China-direct Android OTA APK & Delta Patch streaming proxy (strictly whitelisted tag + .apk/.agdelta filename)
    if ((request.method === "GET" || request.method === "HEAD") && url.pathname.startsWith("/ota/android/apk/")) {
      const rest = url.pathname.slice("/ota/android/apk/".length);
      const parts = rest.split("/");
      if (parts.length !== 2 || !OTA_TAG_RE.test(parts[0]) || !OTA_ASSET_RE.test(parts[1])) {
        return jsonResponse({ ok: false, error: "invalid_ota_asset" }, 400);
      }
      const [tag, file] = parts;
      const upstreamUrl = `${GITHUB_RELEASE_DOWNLOAD_PREFIX}${tag}/${file}`;
      try {
        const upstream = await fetchWithValidatedRedirects(upstreamUrl, {
          method: request.method,
          headers: {
            "user-agent": "AG47-OTA-Proxy/2.0",
          },
        });
        if (!upstream.ok) {
          return jsonResponse({ ok: false, error: "upstream_apk_unavailable", status: upstream.status }, 502);
        }
        const headers = new Headers();
        headers.set(
          "content-type",
          file.endsWith(".agdelta") ? "application/octet-stream" : "application/vnd.android.package-archive"
        );
        headers.set("content-disposition", `attachment; filename="${file}"`);
        headers.set("cache-control", "public, max-age=3600");
        const contentLen = upstream.headers.get("content-length");
        if (contentLen) headers.set("content-length", contentLen);
        return new Response(request.method === "HEAD" ? null : upstream.body, {
          status: 200,
          headers,
        });
      } catch (err) {
        console.error(JSON.stringify({ event: "ota_apk_proxy_error", message: String(err) }));
        return jsonResponse({ ok: false, error: "ota_apk_proxy_error" }, 502);
      }
    }

    // Anonymous diagnostics ingest from Ag47 iOS & Android apps
    if (request.method === "POST" && (url.pathname === "/v1/report" || url.pathname === "/diagnostics")) {
      try {
        if (!(await checkRateLimit(request))) {
          return jsonResponse({ ok: false, error: "rate_limited" }, 429);
        }

        const raw = await readBoundedText(request, MAX_BODY_BYTES);
        if (raw === null) {
          return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
        }
        let parsed: unknown;
        try {
          parsed = JSON.parse(raw);
        } catch {
          return jsonResponse({ ok: false, error: "invalid_json" }, 400);
        }
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
          return jsonResponse({ ok: false, error: "invalid_schema" }, 400);
        }
        const body = parsed as Record<string, unknown>;

        // Strict field allowlist — reject unexpected keys
        for (const k of Object.keys(body)) {
          if (!ALLOWED_REPORT_KEYS.has(k)) {
            return jsonResponse({ ok: false, error: "unexpected_field" }, 400);
          }
        }

        const platform = clampString(body.platform, 24, "unknown").toLowerCase();
        if (platform !== "ios" && platform !== "android") {
          return jsonResponse({ ok: false, error: "invalid_platform" }, 400);
        }

        const reportText = clampString(body.reportText, MAX_REPORT_TEXT_CHARS, "");
        if (reportText.length < 20) {
          return jsonResponse({ ok: false, error: "empty_report" }, 400);
        }

        const appVersion = clampString(body.appVersion, 32, "unknown");
        const buildNumber = clampString(body.buildNumber, 32, "0");
        const deviceModel = clampString(body.deviceModel, 64, "unknown");
        const osVersion = clampString(body.osVersion, 64, "unknown");
        const gpuName = clampString(body.gpuName, 96, "unknown");
        const rawTrigger = clampString(body.triggerKind, 24, "manual");
        if (rawTrigger !== "manual" && rawTrigger !== "auto_error") {
          return jsonResponse({ ok: false, error: "invalid_trigger_kind" }, 400);
        }
        const warningsCount = clampInt(body.warningsCount);
        const errorsCount = clampInt(body.errorsCount);
        const userNote = clampString(body.userNote, 300, "");

        const reportId = crypto.randomUUID().slice(0, 12);
        const createdAt = new Date().toISOString();

        await env.PLATA_DIAG_DB.prepare(
          `INSERT INTO diagnostic_reports (
            id, created_at, platform, app_version, build_number,
            device_model, os_version, gpu_name, trigger_kind,
            warnings_count, errors_count, user_note, report_text
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
        )
          .bind(
            reportId,
            createdAt,
            platform,
            appVersion,
            buildNumber,
            deviceModel,
            osVersion,
            gpuName,
            rawTrigger,
            warningsCount,
            errorsCount,
            userNote,
            reportText
          )
          .run();

        // Opportunistic 30-day retention cleanup (backed up by daily scheduled Cron)
        ctx.waitUntil(pruneExpiredReports(env).catch(() => {}));

        console.log(
          JSON.stringify({
            event: "report_stored",
            reportId,
            platform,
            appVersion,
            buildNumber,
            deviceModel,
            triggerKind: rawTrigger,
            warningsCount,
            errorsCount,
          })
        );

        return jsonResponse({ ok: true, reportId, createdAt }, 201);
      } catch (err) {
        console.error(JSON.stringify({ event: "report_store_error", message: String(err) }));
        return jsonResponse({ ok: false, error: "internal_error" }, 500);
      }
    }

    // Admin-only report listing & retrieval (requires Wrangler secret ADMIN_READ_TOKEN)
    if (request.method === "GET" && url.pathname === "/v1/reports") {
      if (!(await verifyAdminBearer(request, env.ADMIN_READ_TOKEN))) {
        return jsonResponse({ ok: false, error: "unauthorized" }, 401);
      }
      const limit = Math.min(Math.max(Number(url.searchParams.get("limit") ?? 20) || 20, 1), 100);
      const { results } = await env.PLATA_DIAG_DB.prepare(
        `SELECT id, created_at, platform, app_version, build_number, device_model,
                os_version, gpu_name, trigger_kind, warnings_count, errors_count, user_note
         FROM diagnostic_reports
         ORDER BY created_at DESC
         LIMIT ?`
      )
        .bind(limit)
        .all();
      return jsonResponse({ ok: true, count: results.length, reports: results });
    }

    if (request.method === "GET" && url.pathname.startsWith("/v1/reports/")) {
      if (!(await verifyAdminBearer(request, env.ADMIN_READ_TOKEN))) {
        return jsonResponse({ ok: false, error: "unauthorized" }, 401);
      }
      const id = url.pathname.slice("/v1/reports/".length).trim();
      if (!id || id.length > 64) {
        return jsonResponse({ ok: false, error: "invalid_id" }, 400);
      }
      const row = await env.PLATA_DIAG_DB.prepare(
        "SELECT * FROM diagnostic_reports WHERE id = ?"
      )
        .bind(id)
        .first<{ report_text: string }>();
      if (!row) {
        return jsonResponse({ ok: false, error: "not_found" }, 404);
      }
      if (url.searchParams.get("format") === "json") {
        return jsonResponse({ ok: true, report: row });
      }
      return new Response(row.report_text, {
        status: 200,
        headers: {
          "content-type": "text/plain; charset=utf-8",
          "cache-control": "no-store",
        },
      });
    }

    return jsonResponse({ ok: false, error: "not_found" }, 404);
  },
} satisfies ExportedHandler<Env>;
