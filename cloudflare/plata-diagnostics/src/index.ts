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
const MAX_OTA_ASSET_BYTES = 64 * 1024 * 1024; // 64 MiB strict upstream APK/delta cap
const UPSTREAM_TIMEOUT_MS = 30_000; // 30s hard upstream fetch deadline
const RETENTION_DAYS = 30;
const TOS_FREE_OTA_MANIFEST =
  "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/latest.json";
const TOS_FREE_OTA_MANIFEST_SIG =
  "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/latest.json.sig";
const GITHUB_PRO_OTA_MANIFEST =
  "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-pro-latest.json";
const GITHUB_PRO_OTA_MANIFEST_SIG =
  "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-pro-latest.json.sig";
const GITHUB_RELEASE_DOWNLOAD_PREFIX =
  "https://github.com/foxmuldery/plata/releases/download/";
const OTA_TAG_RE = /^android-(?:free-)?v[0-9]+\.[0-9]+\.[0-9]+-b[0-9]+$/;
const OTA_ASSET_RE = /^[A-Za-z0-9._-]+\.(apk|agdelta)$/;
const GITHUB_CDN_ASSET_PATH_RE = /^\/[A-Za-z0-9._~/%-]{12,}$/;
const SHA256_RE = /^[0-9a-fA-F]{64}$/;
const APP_VERSION_RE = /^\d{1,4}\.\d{1,4}(?:\.\d{1,4})?$/;
const BUILD_NUMBER_RE = /^\d{1,8}$/;
const OS_VERSION_RE = /^(iOS|Android) \d{1,3}$/;
const HARDWARE_ID_RE = /^[A-Za-z0-9][A-Za-z0-9 ,._/+()-]{0,47}$/;
const GPU_ID_RE = /^[A-Za-z0-9][A-Za-z0-9 ,._/+()-]{0,63}$/;
const MAX_REDIRECT_HOPS = 5;

const ALLOWED_UPSTREAM_HOSTS = new Set<string>([
  "github.com",
  "objects.githubusercontent.com",
  "release-assets.githubusercontent.com",
  "foxlaoy-public-ota.tos-cn-beijing.volces.com",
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
  "cameraTelemetry",
  "exportTelemetry",
  "recentSessions",
]);

const DIM_RE = /^\d{2,5}x\d{2,5}$/;
const FOCAL_STOP_RE = /^\d{1,3}(?:\.\d)?(?:x|mm)$/;
const ENUM_TOKEN_RE = /^[A-Z][A-Z0-9_]{1,39}$/;

const ALLOWED_CAMERA_TELEMETRY_KEYS = new Set<string>([
  "previewSize",
  "captureSize",
  "rawSupported",
  "rawConfigured",
  "logicalMultiCam",
  "physicalLensCount",
  "focalStops",
  "hardwareTier",
]);

const ALLOWED_EXPORT_TELEMETRY_KEYS = new Set<string>([
  "route",
  "preset",
  "sourceSize",
  "outputSize",
  "jpegQuality",
  "aspect",
  "matStyle",
]);

const ALLOWED_RECENT_SESSION_KEYS = new Set<string>([
  "appVersion",
  "buildNumber",
  "warnings",
  "errors",
  "events",
  "errorCodes",
]);

const ALLOWED_EXPORT_ROUTES = new Set<string>([
  "DIRECT_SHUTTER",
  "PRINT_SAVE",
  "PRINT_SHARE",
  "QUICK_SNAP",
  "UNKNOWN",
]);

const ALLOWED_EXPORT_PRESETS = new Set<string>([
  "SOCIAL_1440",
  "MOMENTS_2K",
  "ARCHIVE_FULL",
  "UNKNOWN",
]);

const ALLOWED_HARDWARE_TIERS = new Set<string>([
  "CLASSIC",
  "BALANCED",
  "FLAGSHIP",
  "FLAGSHIP_ADAPTIVE",
  "STANDARD",
  "UNKNOWN",
]);

const ALLOWED_EVENT_CATEGORIES = new Set<string>([
  "Camera",
  "Darkroom",
  "PrintRoom",
  "Export",
  "Storage",
  "Updater",
  "Audio",
  "Permissions",
  "Lifecycle",
  "Optical",
  "SuperSnap",
  "Other",
]);

const ALLOWED_EVENT_LEVELS = new Set<string>(["INFO", "WARN", "ERROR"]);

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
    if (parsed.pathname.includes("..")) return false;
    if (host === "github.com") {
      return parsed.pathname.startsWith("/foxmuldery/plata/releases/");
    }
    if (host === "foxlaoy-public-ota.tos-cn-beijing.volces.com") {
      return parsed.pathname.startsWith("/ag47/ota/");
    }
    return GITHUB_CDN_ASSET_PATH_RE.test(parsed.pathname);
  } catch {
    return false;
  }
}

async function fetchWithValidatedRedirects(
  initialUrl: string,
  init: RequestInit,
  timeoutMs = UPSTREAM_TIMEOUT_MS,
  keepBodyAliveAfterHeaders = false
): Promise<Response> {
  const deadline = Date.now() + timeoutMs;
  let currentUrl = initialUrl;
  for (let hop = 0; hop <= MAX_REDIRECT_HOPS; hop++) {
    if (!isAllowedUpstreamUrl(currentUrl)) {
      throw new Error("disallowed_upstream_host");
    }
    const remainingMs = deadline - Date.now();
    if (remainingMs <= 0) {
      throw new Error("upstream_timeout");
    }
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), remainingMs);
    let resp: Response;
    try {
      resp = await fetch(currentUrl, {
        ...init,
        redirect: "manual",
        signal: controller.signal,
      });
    } catch (err) {
      clearTimeout(timer);
      throw err;
    }
    if (keepBodyAliveAfterHeaders || (resp.status >= 300 && resp.status < 400)) {
      clearTimeout(timer);
    }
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

async function readBoundedStreamBytes(
  stream: ReadableStream<Uint8Array> | null,
  contentLengthHeader: string | null,
  maxBytes: number
): Promise<Uint8Array | null> {
  if (contentLengthHeader) {
    const parsed = Number(contentLengthHeader);
    if (Number.isFinite(parsed) && parsed > maxBytes) {
      return null;
    }
  }
  if (!stream) return new Uint8Array(0);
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
  return merged;
}

function parseByteRangeHeader(
  rangeHeader: string,
  totalBytes: number
): { start: number; end: number } | null {
  const m = /^bytes=(\d+)-(\d*)$/.exec(rangeHeader);
  if (!m) return null;
  const start = Number(m[1]);
  const end = m[2] ? Math.min(Number(m[2]), totalBytes - 1) : totalBytes - 1;
  if (!Number.isFinite(start) || !Number.isFinite(end) || start < 0 || start >= totalBytes || end < start) {
    return null;
  }
  return { start, end };
}

function sliceStreamRange(
  source: ReadableStream<Uint8Array>,
  start: number,
  end: number
): ReadableStream<Uint8Array> {
  const reader = source.getReader();
  let offset = 0;
  return new ReadableStream<Uint8Array>({
    async pull(controller) {
      while (true) {
        const { done, value } = await reader.read();
        if (done) {
          controller.close();
          return;
        }
        if (!value || value.byteLength === 0) continue;
        const chunkStart = offset;
        const chunkEnd = offset + value.byteLength - 1;
        offset += value.byteLength;
        if (chunkEnd < start) continue;
        const sliceStart = Math.max(0, start - chunkStart);
        const sliceEndExclusive = Math.min(value.byteLength, end - chunkStart + 1);
        if (sliceEndExclusive > sliceStart) {
          controller.enqueue(value.subarray(sliceStart, sliceEndExclusive));
        }
        if (chunkEnd >= end) {
          await reader.cancel();
          controller.close();
          return;
        }
        return;
      }
    },
    async cancel() {
      await reader.cancel();
    },
  });
}

function createBoundedAssetStream(
  source: ReadableStream<Uint8Array>,
  maxBytes: number
): ReadableStream<Uint8Array> {
  let streamed = 0;
  const transformer = new TransformStream<Uint8Array, Uint8Array>({
    transform(chunk, controller) {
      streamed += chunk.byteLength;
      if (streamed > maxBytes) {
        controller.error(new Error("upstream_asset_exceeded_cap"));
        return;
      }
      controller.enqueue(chunk);
    },
  });
  return source.pipeThrough(transformer);
}

type OtaTrack = "pro" | "free";

function validateOtaManifestBytes(rawBytes: Uint8Array, origin: string, expectedTrack: OtaTrack): { ok: true; tag: string } | { ok: false; error: string } {
  let rawManifest: Record<string, unknown>;
  try {
    const decoded = new TextDecoder("utf-8", { fatal: true }).decode(rawBytes);
    const parsed = JSON.parse(decoded);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return { ok: false, error: "invalid_upstream_manifest" };
    }
    rawManifest = parsed as Record<string, unknown>;
  } catch {
    return { ok: false, error: "invalid_upstream_manifest_json" };
  }

  const rewrittenApk = rewriteAllowlistedReleaseUrl(rawManifest.apkUrl, origin);
  const sha256 = typeof rawManifest.sha256 === "string" ? rawManifest.sha256.trim().toLowerCase() : "";
  const versionCode = Number(rawManifest.versionCode);
  const versionName = typeof rawManifest.versionName === "string" ? rawManifest.versionName.trim() : "";

  if (!rewrittenApk || !SHA256_RE.test(sha256) || !Number.isInteger(versionCode) || versionCode <= 0 || !versionName) {
    return { ok: false, error: "invalid_upstream_manifest" };
  }
  const expectedProTag = "android-v" + versionName + "-b" + versionCode;
  const expectedFreeTag = "android-free-v" + versionName + "-b" + versionCode;
  if (rawManifest.channel !== undefined && typeof rawManifest.channel !== "string") {
    return { ok: false, error: "upstream_track_mismatch" };
  }
  const normChannel = typeof rawManifest.channel === "string" ? rawManifest.channel.trim().toLowerCase() : "";
  if (expectedTrack === "pro" ? normChannel !== "production-pro" : (normChannel !== "" && normChannel !== "production")) {
    return { ok: false, error: "upstream_track_mismatch" };
  }
  const tagMatches = expectedTrack === "pro"
    ? rewrittenApk.tag === expectedProTag
    : rewrittenApk.tag === expectedFreeTag || (versionCode <= 67 && rewrittenApk.tag === expectedProTag);
  if (!tagMatches) {
    return { ok: false, error: "upstream_version_mismatch" };
  }
  if (Array.isArray(rawManifest.deltas)) {
    for (const entry of rawManifest.deltas) {
      if (!entry || typeof entry !== "object") {
        return { ok: false, error: "invalid_upstream_delta" };
      }
      const d = entry as Record<string, unknown>;
      if (
        rewriteAllowlistedReleaseUrl(d.patchUrl, origin)?.tag !== rewrittenApk.tag ||
        typeof d.fromSha256 !== "string" || !SHA256_RE.test(d.fromSha256.trim()) ||
        typeof d.patchSha256 !== "string" || !SHA256_RE.test(d.patchSha256.trim())
      ) {
        return { ok: false, error: "invalid_upstream_delta" };
      }
    }
  }
  return { ok: true, tag: rewrittenApk.tag };
}

function rewriteAllowlistedReleaseUrl(rawUrl: unknown, origin: string): { proxyUrl: string; originUrl: string; tag: string } | null {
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
    tag: parts[0],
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

function normalizeHardwareToken(value: unknown, pattern: RegExp, maxLen: number, fallback = "unknown"): string {
  if (typeof value !== "string") return fallback;
  const cleaned = value.trim().replace(/\s+/g, " ").slice(0, maxLen);
  return pattern.test(cleaned) ? cleaned : fallback;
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

async function serveOtaSig(upstreamUrl: string, cacheControl: string): Promise<Response> {
  const upstream = await fetchWithValidatedRedirects(upstreamUrl, {
    method: "GET",
    headers: { "user-agent": "AG47-OTA-Proxy/2.2" },
  });
  if (!upstream.ok) {
    return jsonResponse({ ok: false, error: "upstream_sig_unavailable", status: upstream.status }, 502);
  }
  const sigBytes = await readBoundedStreamBytes(
    upstream.body,
    upstream.headers.get("content-length"),
    MAX_SIG_BYTES
  );
  if (sigBytes === null || sigBytes.byteLength < 16) {
    return jsonResponse({ ok: false, error: "invalid_upstream_sig" }, 502);
  }
  // Validate UTF-8 / Base64 shape without mutating raw bytes returned to client
  try {
    const trimmed = new TextDecoder("utf-8", { fatal: true }).decode(sigBytes).trim();
    if (trimmed.length < 16 || !/^[A-Za-z0-9+/=_-]+$/.test(trimmed)) {
      return jsonResponse({ ok: false, error: "invalid_upstream_sig" }, 502);
    }
  } catch {
    return jsonResponse({ ok: false, error: "invalid_upstream_sig" }, 502);
  }
  return new Response(sigBytes, {
    status: 200,
    headers: {
      "content-type": "text/plain; charset=utf-8",
      "cache-control": cacheControl,
      "content-length": String(sigBytes.byteLength),
    },
  });
}

async function serveOtaManifest(upstreamUrl: string, origin: string, cacheControl: string, expectedTrack: OtaTrack, expectedTag?: string): Promise<Response> {
  const upstream = await fetchWithValidatedRedirects(upstreamUrl, {
    method: "GET",
    headers: {
      "user-agent": "AG47-OTA-Proxy/2.2",
      accept: "application/json",
    },
  });
  if (!upstream.ok) {
    return jsonResponse({ ok: false, error: "upstream_manifest_unavailable", status: upstream.status }, 502);
  }
  const rawBytes = await readBoundedStreamBytes(
    upstream.body,
    upstream.headers.get("content-length"),
    MAX_MANIFEST_BYTES
  );
  if (rawBytes === null || rawBytes.byteLength === 0) {
    return jsonResponse({ ok: false, error: "upstream_manifest_too_large" }, 502);
  }
  const validation = validateOtaManifestBytes(rawBytes, origin, expectedTrack);
  if (!validation.ok) {
    return jsonResponse({ ok: false, error: validation.error }, 502);
  }
  if (expectedTag && validation.tag !== expectedTag) {
    return jsonResponse({ ok: false, error: "manifest_tag_mismatch" }, 502);
  }
  // Return the exact raw Uint8Array bytes from upstream so ECDSA P-256 (.sig) verifies bit-for-bit!
  return new Response(rawBytes, {
    status: 200,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": cacheControl,
      "content-length": String(rawBytes.byteLength),
      "x-ag47-release-tag": validation.tag,
    },
  });
}

export default {
  async scheduled(_event: ScheduledEvent, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(
      pruneExpiredReports(env)
        .then((deleted) => {
          console.log(JSON.stringify({ event: "scheduled_prune_complete", deleted, retentionDays: RETENTION_DAYS }));
        })
        .catch(() => {
          console.error(JSON.stringify({ event: "scheduled_prune_error" }));
        })
    );
  },

  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);

    if (request.method === "GET" && url.pathname === "/health") {
      return jsonResponse({ ok: true, service: "ag47-diagnostics", retentionDays: RETENTION_DAYS });
    }

    // Immutable tag-pinned manifest & signature endpoints (eliminates latest-cutover cache skew!)
    if (request.method === "GET" && url.pathname.startsWith("/ota/android/v/")) {
      const rest = url.pathname.slice("/ota/android/v/".length);
      const parts = rest.split("/");
      if (parts.length !== 2 || !OTA_TAG_RE.test(parts[0])) {
        return jsonResponse({ ok: false, error: "invalid_ota_version_path" }, 400);
      }
      const [tag, file] = parts;
      try {
        if (file === "pro-manifest.json") {
          return await serveOtaManifest(
            `${GITHUB_RELEASE_DOWNLOAD_PREFIX}${tag}/plata-android-pro-latest.json`,
            url.origin,
            "public, max-age=3600, immutable", "pro", tag
          );
        }
        if (file === "pro-manifest.json.sig") {
          return await serveOtaSig(
            `${GITHUB_RELEASE_DOWNLOAD_PREFIX}${tag}/plata-android-pro-latest.json.sig`,
            "public, max-age=3600, immutable"
          );
        }
        if (file === "manifest.json") {
          return await serveOtaManifest(
            `${GITHUB_RELEASE_DOWNLOAD_PREFIX}${tag}/plata-android-latest.json`,
            url.origin,
            "public, max-age=3600, immutable", "free", tag
          );
        }
        if (file === "manifest.json.sig") {
          return await serveOtaSig(
            `${GITHUB_RELEASE_DOWNLOAD_PREFIX}${tag}/plata-android-latest.json.sig`,
            "public, max-age=3600, immutable"
          );
        }
        return jsonResponse({ ok: false, error: "invalid_ota_version_file" }, 400);
      } catch {
        console.error(JSON.stringify({ event: "ota_versioned_proxy_error" }));
        return jsonResponse({ ok: false, error: "ota_proxy_error" }, 502);
      }
    }

    // China-direct Android OTA paid-track (pro) latest manifest & signature proxy
    if (request.method === "GET" && url.pathname === "/ota/android/pro/latest.json.sig") {
      try {
        return await serveOtaSig(GITHUB_PRO_OTA_MANIFEST_SIG, "public, max-age=30, must-revalidate");
      } catch {
        console.error(JSON.stringify({ event: "ota_pro_sig_proxy_error" }));
        return jsonResponse({ ok: false, error: "ota_sig_proxy_error" }, 502);
      }
    }

    if (request.method === "GET" && url.pathname === "/ota/android/pro/latest.json") {
      try {
        return await serveOtaManifest(GITHUB_PRO_OTA_MANIFEST, url.origin, "public, max-age=30, must-revalidate", "pro");
      } catch {
        console.error(JSON.stringify({ event: "ota_pro_manifest_proxy_error" }));
        return jsonResponse({ ok: false, error: "ota_proxy_error" }, 502);
      }
    }

    // China-direct Android OTA legacy free-track latest manifest signature proxy (isolated on Beijing TOS free track!)
    if (request.method === "GET" && url.pathname === "/ota/android/latest.json.sig") {
      try {
        return await serveOtaSig(TOS_FREE_OTA_MANIFEST_SIG, "public, max-age=30, must-revalidate");
      } catch {
        console.error(JSON.stringify({ event: "ota_sig_proxy_error" }));
        return jsonResponse({ ok: false, error: "ota_sig_proxy_error" }, 502);
      }
    }

    // China-direct Android OTA legacy free-track latest manifest proxy (isolated on Beijing TOS free track!)
    if (request.method === "GET" && url.pathname === "/ota/android/latest.json") {
      try {
        return await serveOtaManifest(TOS_FREE_OTA_MANIFEST, url.origin, "public, max-age=30, must-revalidate", "free");
      } catch {
        console.error(JSON.stringify({ event: "ota_manifest_proxy_error" }));
        return jsonResponse({ ok: false, error: "ota_proxy_error" }, 502);
      }
    }

    // China-direct Android OTA APK & Delta Patch streaming proxy (edge-cached immutable assets + HTTP Range 206 resume + no mid-stream 30s abort)
    if ((request.method === "GET" || request.method === "HEAD") && url.pathname.startsWith("/ota/android/apk/")) {
      const rest = url.pathname.slice("/ota/android/apk/".length);
      const parts = rest.split("/");
      if (parts.length !== 2 || !OTA_TAG_RE.test(parts[0]) || !OTA_ASSET_RE.test(parts[1])) {
        return jsonResponse({ ok: false, error: "invalid_ota_asset" }, 400);
      }
      const [tag, file] = parts;
      const upstreamUrl = `${GITHUB_RELEASE_DOWNLOAD_PREFIX}${tag}/${file}`;
      const incomingRange = request.headers.get("range")?.trim() ?? "";
      const validRange = /^bytes=\d+-\d*$/.test(incomingRange) ? incomingRange : "";

      // Check Cloudflare Edge Cache first (immutable tag + filename, v2 key carries x-ag47-total-bytes)
      const cache = caches.default;
      const canonicalCacheUrl = `${url.origin}/ota/android/apk/${tag}/${file}?__ag47_v=2`;
      const rangeCacheUrl = validRange
        ? `${url.origin}/ota/android/apk/${tag}/${file}?__ag47_v=2&range=${encodeURIComponent(validRange)}`
        : "";

      // 1) Exact Range-chunk edge cache HIT (instant 206 without scanning preceding bytes!)
      if (validRange && request.method === "GET") {
        const cachedChunk = await cache.match(new Request(rangeCacheUrl, { method: "GET" }));
        if (cachedChunk) {
          const cr = cachedChunk.headers.get("x-ag47-content-range");
          const sliceBytes = cachedChunk.headers.get("x-ag47-slice-bytes") ?? cachedChunk.headers.get("content-length");
          if (cr && sliceBytes) {
            const chunkHeaders = new Headers(cachedChunk.headers);
            chunkHeaders.delete("x-ag47-content-range");
            chunkHeaders.delete("x-ag47-slice-bytes");
            chunkHeaders.set("content-range", cr);
            chunkHeaders.set("content-length", sliceBytes);
            chunkHeaders.set("accept-ranges", "bytes");
            chunkHeaders.set("x-ag47-cache", "HIT-RANGE");
            return new Response(cachedChunk.body, { status: 206, headers: chunkHeaders });
          }
        }
      }

      // 2) Full-object edge cache HIT (serves full 200 directly, or slices exact 206 in Worker!)
      const cachedFull = await cache.match(new Request(canonicalCacheUrl, { method: "GET" }));
      if (cachedFull) {
        const totalLen = Number(
          cachedFull.headers.get("x-ag47-total-bytes") ?? cachedFull.headers.get("content-length") ?? "0"
        );
        if (validRange && totalLen > 0) {
          const parsedRange = parseByteRangeHeader(validRange, totalLen);
          if (!parsedRange) {
            return new Response(null, {
              status: 416,
              headers: {
                "accept-ranges": "bytes",
                "content-range": `bytes */${totalLen}`,
              },
            });
          }
          const sliceLen = parsedRange.end - parsedRange.start + 1;
          const hitHeaders = new Headers(cachedFull.headers);
          hitHeaders.delete("x-ag47-total-bytes");
          hitHeaders.set("accept-ranges", "bytes");
          hitHeaders.set("content-range", `bytes ${parsedRange.start}-${parsedRange.end}/${totalLen}`);
          hitHeaders.set("content-length", String(sliceLen));
          hitHeaders.set("x-ag47-cache", "HIT-SLICE");
          if (request.method === "HEAD") {
            return new Response(null, { status: 206, headers: hitHeaders });
          }
          if (cachedFull.body) {
            return new Response(sliceStreamRange(cachedFull.body, parsedRange.start, parsedRange.end), {
              status: 206,
              headers: hitHeaders,
            });
          }
        } else if (!validRange) {
          const hitHeaders = new Headers(cachedFull.headers);
          hitHeaders.delete("x-ag47-total-bytes");
          hitHeaders.set("x-ag47-cache", "HIT");
          hitHeaders.set("accept-ranges", "bytes");
          return new Response(request.method === "HEAD" ? null : cachedFull.body, {
            status: 200,
            headers: hitHeaders,
          });
        }
      }

      const upstreamHeaders: Record<string, string> = {
        "user-agent": "AG47-OTA-Proxy/2.4",
      };
      if (validRange) {
        upstreamHeaders["range"] = validRange;
      }
      try {
        // Clear header timeout once upstream headers arrive so slow mobile downloads are NEVER killed at 30s!
        const upstream = await fetchWithValidatedRedirects(
          upstreamUrl,
          {
            method: request.method,
            headers: upstreamHeaders,
          },
          UPSTREAM_TIMEOUT_MS,
          true
        );
        if (upstream.status === 416) {
          const headers416 = new Headers();
          headers416.set("accept-ranges", "bytes");
          const cr = upstream.headers.get("content-range");
          if (cr) headers416.set("content-range", cr);
          return new Response(null, { status: 416, headers: headers416 });
        }
        if (upstream.status !== 200 && upstream.status !== 206) {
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
        headers.set("cache-control", "public, max-age=31536000, immutable");
        headers.set("accept-ranges", "bytes");
        headers.set("content-length", String(Math.floor(contentLen)));
        headers.set("x-ag47-cache", "MISS");
        if (upstream.status === 206) {
          const contentRange = upstream.headers.get("content-range");
          if (contentRange) {
            headers.set("content-range", contentRange);
          }
        }
        if (request.method === "HEAD") {
          return new Response(null, { status: upstream.status, headers });
        }
        if (!upstream.body) {
          return jsonResponse({ ok: false, error: "upstream_empty_body" }, 502);
        }
        // Enforce runtime byte ceiling even if upstream misreports Content-Length
        const boundedBody = createBoundedAssetStream(upstream.body, MAX_OTA_ASSET_BYTES);

        // Populate Cloudflare Edge Cache on full 200 GET (with explicit x-ag47-total-bytes for reliable Range slicing)
        if (request.method === "GET" && upstream.status === 200 && !validRange) {
          const [clientBranch, cacheBranch] = boundedBody.tee();
          const cacheHeaders = new Headers(headers);
          cacheHeaders.delete("x-ag47-cache");
          cacheHeaders.set("x-ag47-total-bytes", String(Math.floor(contentLen)));
          ctx.waitUntil(
            cache
              .put(
                new Request(canonicalCacheUrl, { method: "GET" }),
                new Response(cacheBranch, { status: 200, headers: cacheHeaders })
              )
              .catch(() => {})
          );
          return new Response(clientBranch, { status: 200, headers });
        }

        // Cache bounded Range 206 chunks (<= 2 MiB) directly in edge cache for instant repeat/resume hits
        if (request.method === "GET" && upstream.status === 206 && validRange && contentLen <= 2 * 1024 * 1024) {
          const cr = upstream.headers.get("content-range");
          if (cr) {
            const [clientBranch, chunkCacheBranch] = boundedBody.tee();
            const chunkCacheHeaders = new Headers(headers);
            chunkCacheHeaders.delete("x-ag47-cache");
            chunkCacheHeaders.delete("content-range");
            chunkCacheHeaders.set("x-ag47-content-range", cr);
            chunkCacheHeaders.set("x-ag47-slice-bytes", String(Math.floor(contentLen)));
            ctx.waitUntil(
              cache
                .put(
                  new Request(rangeCacheUrl, { method: "GET" }),
                  new Response(chunkCacheBranch, { status: 200, headers: chunkCacheHeaders })
                )
                .catch(() => {})
            );
            return new Response(clientBranch, { status: 206, headers });
          }
        }

        return new Response(boundedBody, {
          status: upstream.status,
          headers,
        });
      } catch {
        console.error(JSON.stringify({ event: "ota_apk_proxy_error" }));
        return jsonResponse({ ok: false, error: "ota_apk_proxy_error" }, 502);
      }
    }

    // Strictly structured anonymous diagnostics ingest (ZERO free-form text, strict fixed enums)
    if (request.method === "POST" && (url.pathname === "/v1/report" || url.pathname === "/diagnostics")) {
      try {
        if (!(await checkRateLimit(request))) {
          return jsonResponse({ ok: false, error: "rate_limited" }, 429);
        }

        const rawBytes = await readBoundedStreamBytes(
          request.body,
          request.headers.get("content-length"),
          MAX_BODY_BYTES
        );
        if (rawBytes === null) {
          return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
        }
        let parsed: unknown;
        try {
          parsed = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(rawBytes));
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

        const rawPlatform = typeof body.platform === "string" ? body.platform.trim().toLowerCase() : "";
        let platform: "iOS" | "Android";
        if (rawPlatform === "ios") {
          platform = "iOS";
        } else if (rawPlatform === "android") {
          platform = "Android";
        } else {
          return jsonResponse({ ok: false, error: "invalid_platform" }, 400);
        }

        const rawTrigger = typeof body.triggerKind === "string" ? body.triggerKind.trim() : "";
        if (rawTrigger !== "manual" && rawTrigger !== "auto_prev_session") {
          return jsonResponse({ ok: false, error: "invalid_trigger_kind" }, 400);
        }

        const appVersion = typeof body.appVersion === "string" ? body.appVersion.trim() : "";
        if (!APP_VERSION_RE.test(appVersion)) {
          return jsonResponse({ ok: false, error: "invalid_app_version" }, 400);
        }

        const buildNumber = typeof body.buildNumber === "string" ? body.buildNumber.trim() : "";
        if (!BUILD_NUMBER_RE.test(buildNumber)) {
          return jsonResponse({ ok: false, error: "invalid_build_number" }, 400);
        }

        const osVersion = typeof body.osVersion === "string" ? body.osVersion.trim() : "";
        if (!OS_VERSION_RE.test(osVersion)) {
          return jsonResponse({ ok: false, error: "invalid_os_version" }, 400);
        }

        if (!Array.isArray(body.structuredEvents) || body.structuredEvents.length > 64) {
          return jsonResponse({ ok: false, error: "invalid_structured_events" }, 400);
        }
        const eventBuckets = new Map<string, { category: string; level: string; count: number }>();
        for (const item of body.structuredEvents) {
          if (!item || typeof item !== "object" || Array.isArray(item)) {
            return jsonResponse({ ok: false, error: "invalid_event_item" }, 400);
          }
          const e = item as Record<string, unknown>;
          const keys = Object.keys(e);
          if (keys.length !== 3 || !("category" in e) || !("level" in e) || !("count" in e)) {
            return jsonResponse({ ok: false, error: "invalid_event_keys" }, 400);
          }
          if (typeof e.category !== "string" || typeof e.level !== "string") {
            return jsonResponse({ ok: false, error: "invalid_event_values" }, 400);
          }
          const rawCat = e.category.trim();
          const mappedCat = ALLOWED_EVENT_CATEGORIES.has(rawCat) ? rawCat : "Other";
          const lvl = e.level.trim().toUpperCase();
          const cnt = clampInt(e.count, 10000);
          if (!ALLOWED_EVENT_LEVELS.has(lvl) || cnt <= 0) {
            return jsonResponse({ ok: false, error: "invalid_event_values" }, 400);
          }
          const bucketKey = `${mappedCat}|${lvl}`;
          const prev = eventBuckets.get(bucketKey);
          if (prev) {
            prev.count = Math.min(prev.count + cnt, 10000);
          } else {
            eventBuckets.set(bucketKey, { category: mappedCat, level: lvl, count: cnt });
          }
        }
        const validatedEvents = Array.from(eventBuckets.values());

        const deviceModel = normalizeHardwareToken(body.deviceModel, HARDWARE_ID_RE, 48);
        const gpuName = normalizeHardwareToken(body.gpuName, GPU_ID_RE, 64);
        const launchCount = clampInt(body.launchCount, 100000);
        const warningsCount = clampInt(body.warningsCount, 100000);
        const errorsCount = clampInt(body.errorsCount, 100000);

        // Optional v4 strictly structured numeric/enum telemetry (ZERO free-form text, backward-compatible with v3)
        let validatedCameraTelemetry: Record<string, unknown> | undefined;
        if (body.cameraTelemetry !== undefined) {
          if (!body.cameraTelemetry || typeof body.cameraTelemetry !== "object" || Array.isArray(body.cameraTelemetry)) {
            return jsonResponse({ ok: false, error: "invalid_camera_telemetry" }, 400);
          }
          const cam = body.cameraTelemetry as Record<string, unknown>;
          for (const k of Object.keys(cam)) {
            if (!ALLOWED_CAMERA_TELEMETRY_KEYS.has(k)) {
              return jsonResponse({ ok: false, error: "invalid_camera_telemetry_key" }, 400);
            }
          }
          const previewSize = typeof cam.previewSize === "string" && DIM_RE.test(cam.previewSize.trim())
            ? cam.previewSize.trim() : "0x0";
          const captureSize = typeof cam.captureSize === "string" && DIM_RE.test(cam.captureSize.trim())
            ? cam.captureSize.trim() : "0x0";
          const rawTier = typeof cam.hardwareTier === "string" ? cam.hardwareTier.trim().toUpperCase() : "UNKNOWN";
          const hardwareTier = ALLOWED_HARDWARE_TIERS.has(rawTier) ? rawTier : "UNKNOWN";
          const focalStops: string[] = [];
          if (Array.isArray(cam.focalStops)) {
            for (const s of cam.focalStops.slice(0, 12)) {
              if (typeof s === "string" && FOCAL_STOP_RE.test(s.trim())) {
                focalStops.push(s.trim());
              }
            }
          }
          validatedCameraTelemetry = {
            previewSize,
            captureSize,
            rawSupported: cam.rawSupported === true,
            rawConfigured: cam.rawConfigured === true,
            logicalMultiCam: cam.logicalMultiCam === true,
            physicalLensCount: clampInt(cam.physicalLensCount, 16),
            focalStops,
            hardwareTier,
          };
        }

        let validatedExportTelemetry: Record<string, unknown> | undefined;
        if (body.exportTelemetry !== undefined) {
          if (!body.exportTelemetry || typeof body.exportTelemetry !== "object" || Array.isArray(body.exportTelemetry)) {
            return jsonResponse({ ok: false, error: "invalid_export_telemetry" }, 400);
          }
          const exp = body.exportTelemetry as Record<string, unknown>;
          for (const k of Object.keys(exp)) {
            if (!ALLOWED_EXPORT_TELEMETRY_KEYS.has(k)) {
              return jsonResponse({ ok: false, error: "invalid_export_telemetry_key" }, 400);
            }
          }
          const rawRoute = typeof exp.route === "string" ? exp.route.trim().toUpperCase() : "UNKNOWN";
          const rawPreset = typeof exp.preset === "string" ? exp.preset.trim().toUpperCase() : "UNKNOWN";
          const sourceSize = typeof exp.sourceSize === "string" && DIM_RE.test(exp.sourceSize.trim())
            ? exp.sourceSize.trim() : "0x0";
          const outputSize = typeof exp.outputSize === "string" && DIM_RE.test(exp.outputSize.trim())
            ? exp.outputSize.trim() : "0x0";
          const rawAspect = typeof exp.aspect === "string" && ENUM_TOKEN_RE.test(exp.aspect.trim().toUpperCase())
            ? exp.aspect.trim().toUpperCase() : "UNKNOWN";
          const rawMat = typeof exp.matStyle === "string" && ENUM_TOKEN_RE.test(exp.matStyle.trim().toUpperCase())
            ? exp.matStyle.trim().toUpperCase() : "UNKNOWN";
          validatedExportTelemetry = {
            route: ALLOWED_EXPORT_ROUTES.has(rawRoute) ? rawRoute : "UNKNOWN",
            preset: ALLOWED_EXPORT_PRESETS.has(rawPreset) ? rawPreset : "UNKNOWN",
            sourceSize,
            outputSize,
            jpegQuality: clampInt(exp.jpegQuality, 100),
            aspect: rawAspect,
            matStyle: rawMat,
          };
        }

        let validatedRecentSessions: Array<Record<string, unknown>> | undefined;
        if (body.recentSessions !== undefined) {
          if (!Array.isArray(body.recentSessions) || body.recentSessions.length > 10) {
            return jsonResponse({ ok: false, error: "invalid_recent_sessions" }, 400);
          }
          validatedRecentSessions = [];
          for (const item of body.recentSessions) {
            if (!item || typeof item !== "object" || Array.isArray(item)) {
              return jsonResponse({ ok: false, error: "invalid_recent_session_item" }, 400);
            }
            const s = item as Record<string, unknown>;
            for (const k of Object.keys(s)) {
              if (!ALLOWED_RECENT_SESSION_KEYS.has(k)) {
                return jsonResponse({ ok: false, error: "invalid_recent_session_key" }, 400);
              }
            }
            const sVer = typeof s.appVersion === "string" && APP_VERSION_RE.test(s.appVersion.trim())
              ? s.appVersion.trim() : appVersion;
            const sBuild = typeof s.buildNumber === "string" && BUILD_NUMBER_RE.test(s.buildNumber.trim())
              ? s.buildNumber.trim() : buildNumber;
            const errorCodes: string[] = [];
            if (Array.isArray(s.errorCodes)) {
              for (const code of s.errorCodes.slice(0, 8)) {
                if (typeof code === "string" && ENUM_TOKEN_RE.test(code.trim().toUpperCase())) {
                  errorCodes.push(code.trim().toUpperCase());
                }
              }
            }
            validatedRecentSessions.push({
              appVersion: sVer,
              buildNumber: sBuild,
              warnings: clampInt(s.warnings, 10000),
              errors: clampInt(s.errors, 10000),
              events: clampInt(s.events, 10000),
              errorCodes,
            });
          }
        }

        const hasV4Telemetry =
          validatedCameraTelemetry !== undefined ||
          validatedExportTelemetry !== undefined ||
          validatedRecentSessions !== undefined;

        const structuredSummary = JSON.stringify({
          schema: hasV4Telemetry ? "ag47.diag.v4" : "ag47.diag.v3",
          launchCount,
          events: validatedEvents,
          ...(validatedCameraTelemetry ? { cameraTelemetry: validatedCameraTelemetry } : {}),
          ...(validatedExportTelemetry ? { exportTelemetry: validatedExportTelemetry } : {}),
          ...(validatedRecentSessions ? { recentSessions: validatedRecentSessions } : {}),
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

        // Sanitized server-side log: emit ONLY server-assigned ID + strict enum/numeric aggregates (zero raw client strings)
        console.log(
          JSON.stringify({
            event: "report_stored",
            reportId,
            platform,
            triggerKind: rawTrigger,
            warningsCount,
            errorsCount,
          })
        );

        return jsonResponse({ ok: true, reportId, createdAt }, 201);
      } catch {
        console.error(JSON.stringify({ event: "report_store_error" }));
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
