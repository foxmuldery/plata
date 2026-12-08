/**
 * Ag47 Structured Anonymous Diagnostics Collector & OTA Proxy (Cloudflare Worker + D1)
 *
 * Privacy Contract (App Store / Google Play "Diagnostics — Not Linked to You"):
 * - Stores ONLY strictly allowlisted structured technical diagnostics (device model, major OS, GPU,
 *   app version, launch count, and category/level counts).
 * - Rejects free-form notes, raw log text, photos, GPS coordinates, user accounts, emails, or IDFAs.
 * - Automatically prunes reports older than 30 days via scheduled Cron trigger + ingest cleanup.
 */

export interface Env {
  PLATA_DIAG_DB: D1Database;
  ADMIN_READ_TOKEN: string;
}

const MAX_BODY_BYTES = 16 * 1024; // 16 KB strict ceiling for structured diagnostics payload
const MAX_MANIFEST_BYTES = 256 * 1024; // 256 KB strict upstream manifest cap
const MAX_SIG_BYTES = 4 * 1024; // 4 KB strict upstream manifest .sig cap
const MAX_OTA_ASSET_BYTES = 64 * 1024 * 1024; // 64 MB strict upstream APK/delta cap
const RETENTION_DAYS = 30;
const GITHUB_OTA_MANIFEST =
  "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json";
const GITHUB_OTA_MANIFEST_SIG =
  "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json.sig";
const GITHUB_RELEASE_DOWNLOAD_PREFIX =
  "https://github.com/foxmuldery/plata/releases/download/";
const OTA_TAG_RE = /^android-v[0-9]+\.[0-9]+\.[0-9]+-b[0-9]+$/;
const OTA_ASSET_RE = /^[A-Za-z0-9._-]+\.(apk|agdelta)$/;
const SHA256_RE = /^[0-9a-fA-F]{64}$/;
const TOKEN_FIELD_RE = /^[A-Za-z0-9 ._:/()-]{1,96}$/;
const STRUCTURED_EVENT_KEY_RE = /^[A-Za-z0-9_-]{1,32}$/;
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
  "launchCount",
  "warningsCount",
  "errorsCount",
  "structuredEvents",
]);

const ALLOWED_EVENT_LEVELS = new Set<string>(["INFO", "WARN", "ERROR", "FATAL", "DEBUG"]);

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
    const host = parsed.hostname.toLowerCase();
    if (!ALLOWED_UPSTREAM_HOSTS.has(host)) return false;
    if (host === "github.com" && !parsed.pathname.startsWith("/foxmuldery/plata/releases/")) {
      return false;
    }
    return true;
  } catch {
    return false;
  }
}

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

async function readBoundedStreamText(
  stream: ReadableStream<Uint8Array> | null,
  contentLengthHeader: string | null,
  maxBytes: number
): Promise<string | null> {
  if (contentLengthHeader) {
    const parsed = Number(contentLengthHeader);
    if (Number.isFinite(parsed) && parsed > maxBytes) {
      return null;
    }
  }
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

function clampToken(value: unknown, maxLen: number, fallback = "unknown"): string {
  if (typeof value !== "string") return fallback;
  const cleaned = value.trim().slice(0, maxLen);
  return TOKEN_FIELD_RE.test(cleaned) ? cleaned : fallback;
}

function clampInt(value: unknown, ceiling = 100000): number {
  const n = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(n) || n < 0) return 0;
  return Math.min(Math.floor(n), ceiling);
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

    // China-direct Android OTA manifest signature proxy (exact raw .sig bytes so ECDSA verifies cleanly!)
    if (request.method === "GET" && url.pathname === "/ota/android/latest.json.sig") {
      try {
        const upstream = await fetchWithValidatedRedirects(GITHUB_OTA_MANIFEST_SIG, {
          method: "GET",
          headers: { "user-agent": "AG47-OTA-Proxy/2.1" },
        });
        if (!upstream.ok) {
          return jsonResponse({ ok: false, error: "upstream_sig_unavailable", status: upstream.status }, 502);
        }
        const sigText = await readBoundedStreamText(
          upstream.body,
          upstream.headers.get("content-length"),
          MAX_SIG_BYTES
        );
        if (sigText === null || sigText.trim().length < 16) {
          return jsonResponse({ ok: false, error: "invalid_upstream_sig" }, 502);
        }
        return new Response(sigText.trim(), {
          status: 200,
          headers: {
            "content-type": "text/plain; charset=utf-8",
            "cache-control": "public, max-age=60",
          },
        });
      } catch (err) {
        console.error(JSON.stringify({ event: "ota_sig_proxy_error", message: String(err) }));
        return jsonResponse({ ok: false, error: "ota_sig_proxy_error" }, 502);
      }
    }

    // China-direct Android OTA manifest proxy (bounded <= 256 KB; validates allowlisted URLs & SHA-256;
    // preserves exact signed upstream bytes when signature is verified by clients, OR returns sanitized JSON)
    if (request.method === "GET" && url.pathname === "/ota/android/latest.json") {
      try {
        const upstream = await fetchWithValidatedRedirects(GITHUB_OTA_MANIFEST, {
          method: "GET",
          headers: {
            "user-agent": "AG47-OTA-Proxy/2.1",
            accept: "application/json",
          },
        });
        if (!upstream.ok) {
          return jsonResponse({ ok: false, error: "upstream_manifest_unavailable", status: upstream.status }, 502);
        }
        const rawText = await readBoundedStreamText(
          upstream.body,
          upstream.headers.get("content-length"),
          MAX_MANIFEST_BYTES
        );
        if (rawText === null) {
          return jsonResponse({ ok: false, error: "upstream_manifest_too_large" }, 502);
        }
        const rawManifest = JSON.parse(rawText) as Record<string, unknown>;
        const rewrittenApk = rewriteAllowlistedReleaseUrl(rawManifest.apkUrl, url.origin);
        const sha256 = typeof rawManifest.sha256 === "string" ? rawManifest.sha256.trim().toLowerCase() : "";
        const versionCode = Number(rawManifest.versionCode);
        const versionName = typeof rawManifest.versionName === "string" ? rawManifest.versionName.trim() : "";

        // Fail closed: reject unrecognized apkUrl or missing SHA-256
        if (!rewrittenApk || !SHA256_RE.test(sha256) || !Number.isInteger(versionCode) || versionCode <= 0 || !versionName) {
          return jsonResponse({ ok: false, error: "invalid_upstream_manifest" }, 502);
        }
        if (Array.isArray(rawManifest.deltas)) {
          for (const entry of rawManifest.deltas) {
            if (!entry || typeof entry !== "object") {
              return jsonResponse({ ok: false, error: "invalid_upstream_delta" }, 502);
            }
            const d = entry as Record<string, unknown>;
            if (
              !rewriteAllowlistedReleaseUrl(d.patchUrl, url.origin) ||
              typeof d.fromSha256 !== "string" || !SHA256_RE.test(d.fromSha256.trim()) ||
              typeof d.patchSha256 !== "string" || !SHA256_RE.test(d.patchSha256.trim())
            ) {
              return jsonResponse({ ok: false, error: "invalid_upstream_delta" }, 502);
            }
          }
        }
        // Return the exact validated upstream manifest bytes so ECDSA P-256 signature (.sig) verifies bit-for-bit!
        // Clients automatically prefer China-direct proxy URLs via `buildDownloadCandidates`.
        return new Response(rawText, {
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

    // China-direct Android OTA APK & Delta Patch streaming proxy (strictly whitelisted tag + .apk/.agdelta + <= 64 MB cap)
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
            "user-agent": "AG47-OTA-Proxy/2.1",
          },
        });
        if (!upstream.ok) {
          return jsonResponse({ ok: false, error: "upstream_apk_unavailable", status: upstream.status }, 502);
        }
        const contentLenRaw = upstream.headers.get("content-length");
        const contentLen = contentLenRaw ? Number(contentLenRaw) : NaN;
        if (!Number.isFinite(contentLen) || contentLen <= 0 || contentLen > MAX_OTA_ASSET_BYTES) {
          return jsonResponse({ ok: false, error: "upstream_asset_size_out_of_bounds" }, 502);
        }
        const headers = new Headers();
        headers.set(
          "content-type",
          file.endsWith(".agdelta") ? "application/octet-stream" : "application/vnd.android.package-archive"
        );
        headers.set("content-disposition", `attachment; filename="${file}"`);
        headers.set("cache-control", "public, max-age=3600");
        headers.set("content-length", String(Math.floor(contentLen)));
        return new Response(request.method === "HEAD" ? null : upstream.body, {
          status: 200,
          headers,
        });
      } catch (err) {
        console.error(JSON.stringify({ event: "ota_apk_proxy_error", message: String(err) }));
        return jsonResponse({ ok: false, error: "ota_apk_proxy_error" }, 502);
      }
    }

    // Strictly structured anonymous diagnostics ingest (ZERO free-form text or user notes accepted)
    if (request.method === "POST" && (url.pathname === "/v1/report" || url.pathname === "/diagnostics")) {
      try {
        if (!(await checkRateLimit(request))) {
          return jsonResponse({ ok: false, error: "rate_limited" }, 429);
        }

        const raw = await readBoundedStreamText(
          request.body,
          request.headers.get("content-length"),
          MAX_BODY_BYTES
        );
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

        // Strict field allowlist — reject free-form text, user notes, or any unexpected keys
        for (const k of Object.keys(body)) {
          if (!ALLOWED_REPORT_KEYS.has(k)) {
            return jsonResponse({ ok: false, error: "unexpected_field" }, 400);
          }
        }

        const platform = typeof body.platform === "string" ? body.platform.trim().toLowerCase() : "";
        if (platform !== "ios" && platform !== "android") {
          return jsonResponse({ ok: false, error: "invalid_platform" }, 400);
        }

        const rawTrigger = typeof body.triggerKind === "string" ? body.triggerKind.trim() : "manual";
        if (rawTrigger !== "manual" && rawTrigger !== "auto_error") {
          return jsonResponse({ ok: false, error: "invalid_trigger_kind" }, 400);
        }

        if (!Array.isArray(body.structuredEvents) || body.structuredEvents.length > 64) {
          return jsonResponse({ ok: false, error: "invalid_structured_events" }, 400);
        }
        const validatedEvents: Array<{ category: string; level: string; count: number }> = [];
        for (const item of body.structuredEvents) {
          if (!item || typeof item !== "object" || Array.isArray(item)) {
            return jsonResponse({ ok: false, error: "invalid_event_item" }, 400);
          }
          const e = item as Record<string, unknown>;
          const keys = Object.keys(e);
          if (keys.length !== 3 || !("category" in e) || !("level" in e) || !("count" in e)) {
            return jsonResponse({ ok: false, error: "invalid_event_keys" }, 400);
          }
          const cat = typeof e.category === "string" ? e.category.trim() : "";
          const lvl = typeof e.level === "string" ? e.level.trim().toUpperCase() : "";
          const cnt = clampInt(e.count, 10000);
          if (!STRUCTURED_EVENT_KEY_RE.test(cat) || !ALLOWED_EVENT_LEVELS.has(lvl) || cnt <= 0) {
            return jsonResponse({ ok: false, error: "invalid_event_values" }, 400);
          }
          validatedEvents.push({ category: cat, level: lvl, count: cnt });
        }

        const appVersion = clampToken(body.appVersion, 32);
        const buildNumber = clampToken(body.buildNumber, 32, "0");
        const deviceModel = clampToken(body.deviceModel, 64);
        const osVersion = clampToken(body.osVersion, 32);
        const gpuName = clampToken(body.gpuName, 96);
        const launchCount = clampInt(body.launchCount, 100000);
        const warningsCount = clampInt(body.warningsCount, 100000);
        const errorsCount = clampInt(body.errorsCount, 100000);

        const structuredSummary = JSON.stringify({
          schema: "ag47.diag.v2",
          launchCount,
          events: validatedEvents,
        });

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
            "",
            structuredSummary
          )
          .run();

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
            launchCount,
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
                os_version, gpu_name, trigger_kind, warnings_count, errors_count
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
          "content-type": "application/json; charset=utf-8",
          "cache-control": "no-store",
        },
      });
    }

    return jsonResponse({ ok: false, error: "not_found" }, 404);
  },
} satisfies ExportedHandler<Env>;
