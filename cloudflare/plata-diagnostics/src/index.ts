/**
 * PLATA Anonymous Diagnostics Collector (Cloudflare Worker + D1)
 *
 * Privacy Contract (App Store / Google Play "Diagnostics — Not Linked to You"):
 * - Stores strictly anonymous technical diagnostics (device model, OS, GPU, app version,
 *   millisecond launch/capture timings, warnings, errors).
 * - Never stores photos, GPS coordinates, user accounts, names, emails, IDFAs, or IP addresses.
 * - Automatically prunes reports older than 30 days.
 */

export interface Env {
  PLATA_DIAG_DB: D1Database;
  ADMIN_READ_TOKEN: string;
}

const MAX_BODY_BYTES = 128 * 1024; // 128 KB strict ceiling
const RETENTION_DAYS = 30;
const GITHUB_OTA_MANIFEST =
  "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json";
const GITHUB_RELEASE_DOWNLOAD_PREFIX =
  "https://github.com/foxmuldery/plata/releases/download/";
const OTA_TAG_RE = /^android-v[0-9]+\.[0-9]+\.[0-9]+-b[0-9]+$/;
const OTA_ASSET_RE = /^[A-Za-z0-9._-]+\.(apk|agdelta)$/;

function jsonResponse(payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store",
    },
  });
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
  return value.trim().slice(0, maxLen);
}

function clampInt(value: unknown): number {
  const n = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(n) || n < 0) return 0;
  return Math.min(Math.floor(n), 100000);
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);

    if (request.method === "GET" && url.pathname === "/health") {
      return jsonResponse({ ok: true, service: "plata-diagnostics", retentionDays: RETENTION_DAYS });
    }

    // China-direct Android OTA manifest proxy (strictly scoped to foxmuldery/plata releases)
    if (request.method === "GET" && url.pathname === "/ota/android/latest.json") {
      try {
        const upstream = await fetch(GITHUB_OTA_MANIFEST, {
          redirect: "follow",
          headers: {
            "user-agent": "AG47-OTA-Proxy/1.0",
            accept: "application/json",
          },
        });
        if (!upstream.ok) {
          return jsonResponse({ ok: false, error: "upstream_manifest_unavailable", status: upstream.status }, 502);
        }
        const manifest = (await upstream.json()) as Record<string, unknown>;
        const rawApkUrl = typeof manifest.apkUrl === "string" ? manifest.apkUrl : "";
        if (rawApkUrl.startsWith(GITHUB_RELEASE_DOWNLOAD_PREFIX)) {
          const tail = rawApkUrl.slice(GITHUB_RELEASE_DOWNLOAD_PREFIX.length);
          const parts = tail.split("/");
          if (parts.length === 2 && OTA_TAG_RE.test(parts[0]) && OTA_ASSET_RE.test(parts[1])) {
            manifest.apkUrl = `${url.origin}/ota/android/apk/${parts[0]}/${parts[1]}`;
            manifest.originApkUrl = rawApkUrl;
          }
        }
        if (Array.isArray(manifest.deltas)) {
          manifest.deltas = manifest.deltas.map((entry: unknown) => {
            if (!entry || typeof entry !== "object") return entry;
            const d = { ...(entry as Record<string, unknown>) };
            const rawPatchUrl = typeof d.patchUrl === "string" ? d.patchUrl : "";
            if (rawPatchUrl.startsWith(GITHUB_RELEASE_DOWNLOAD_PREFIX)) {
              const tail = rawPatchUrl.slice(GITHUB_RELEASE_DOWNLOAD_PREFIX.length);
              const parts = tail.split("/");
              if (parts.length === 2 && OTA_TAG_RE.test(parts[0]) && OTA_ASSET_RE.test(parts[1])) {
                d.patchUrl = `${url.origin}/ota/android/apk/${parts[0]}/${parts[1]}`;
                d.originPatchUrl = rawPatchUrl;
              }
            }
            return d;
          });
        }
        return new Response(JSON.stringify(manifest, null, 2), {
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
        const upstream = await fetch(upstreamUrl, {
          method: request.method,
          redirect: "follow",
          headers: {
            "user-agent": "AG47-OTA-Proxy/1.0",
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

    // Anonymous diagnostics ingest from PLATA iOS & Android apps
    if (request.method === "POST" && url.pathname === "/v1/report") {
      try {
        const raw = await readBoundedText(request, MAX_BODY_BYTES);
        if (raw === null) {
          return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
        }
        let body: Record<string, unknown>;
        try {
          body = JSON.parse(raw) as Record<string, unknown>;
        } catch {
          return jsonResponse({ ok: false, error: "invalid_json" }, 400);
        }

        const platform = clampString(body.platform, 24, "unknown").toLowerCase();
        if (platform !== "ios" && platform !== "android") {
          return jsonResponse({ ok: false, error: "invalid_platform" }, 400);
        }

        const reportText = clampString(body.reportText, 115_000, "");
        if (reportText.length < 20) {
          return jsonResponse({ ok: false, error: "empty_report" }, 400);
        }

        const appVersion = clampString(body.appVersion, 32, "unknown");
        const buildNumber = clampString(body.buildNumber, 32, "0");
        const deviceModel = clampString(body.deviceModel, 64, "unknown");
        const osVersion = clampString(body.osVersion, 64, "unknown");
        const gpuName = clampString(body.gpuName, 96, "unknown");
        const rawTrigger = clampString(body.triggerKind, 24, "manual");
        const triggerKind = rawTrigger === "auto_error" ? "auto_error" : "manual";
        const warningsCount = clampInt(body.warningsCount);
        const errorsCount = clampInt(body.errorsCount);
        const userNote = clampString(body.userNote, 500, "");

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
            triggerKind,
            warningsCount,
            errorsCount,
            userNote,
            reportText
          )
          .run();

        // Opportunistic 30-day retention cleanup bound to request lifetime
        const cutoff = new Date(Date.now() - RETENTION_DAYS * 86_400_000).toISOString();
        ctx.waitUntil(
          env.PLATA_DIAG_DB.prepare("DELETE FROM diagnostic_reports WHERE created_at < ?")
            .bind(cutoff)
            .run()
            .catch(() => {})
        );

        console.log(
          JSON.stringify({
            event: "report_stored",
            reportId,
            platform,
            appVersion,
            buildNumber,
            deviceModel,
            triggerKind,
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
