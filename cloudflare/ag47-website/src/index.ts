interface Env {
  ASSETS: Fetcher;
  MEDIA_BUCKET: R2Bucket;
}

const PROMO_PREFIX = "/media/promo/";
const SAFE_FILENAME_RE = /^[A-Za-z0-9._-]+\.(mp4|webm|jpg|jpeg|webp)$/;

function contentTypeFor(name: string): string {
  const lower = name.toLowerCase();
  if (lower.endsWith(".mp4")) return "video/mp4";
  if (lower.endsWith(".webm")) return "video/webm";
  if (lower.endsWith(".webp")) return "image/webp";
  return "image/jpeg";
}

function parseSingleByteRange(
  header: string,
  totalSize: number
): { offset: number; length: number; end: number } | "invalid" | null {
  const trimmed = header.trim();
  if (!trimmed.startsWith("bytes=")) return "invalid";
  const spec = trimmed.slice(6).trim();
  if (!spec || spec.includes(",")) return "invalid";

  const dash = spec.indexOf("-");
  if (dash === -1) return "invalid";

  const startStr = spec.slice(0, dash).trim();
  const endStr = spec.slice(dash + 1).trim();

  if (totalSize <= 0) return "invalid";

  let start: number;
  let end: number;

  if (startStr === "") {
    const suffixLen = Number(endStr);
    if (!Number.isInteger(suffixLen) || suffixLen <= 0) return "invalid";
    const length = Math.min(suffixLen, totalSize);
    start = totalSize - length;
    end = totalSize - 1;
  } else {
    start = Number(startStr);
    if (!Number.isInteger(start) || start < 0 || start >= totalSize) return "invalid";
    if (endStr === "") {
      end = totalSize - 1;
    } else {
      end = Number(endStr);
      if (!Number.isInteger(end) || end < start) return "invalid";
      if (end >= totalSize) end = totalSize - 1;
    }
  }

  return { offset: start, length: end - start + 1, end };
}

async function handlePromoMedia(request: Request, env: Env, pathname: string): Promise<Response> {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return new Response("Method Not Allowed", {
      status: 405,
      headers: { Allow: "GET, HEAD" },
    });
  }

  const filename = pathname.slice(PROMO_PREFIX.length);
  if (!SAFE_FILENAME_RE.test(filename)) {
    return new Response("Not Found", { status: 404 });
  }

  const key = `ag47/promo/${filename}`;
  const rangeHeader = request.headers.get("Range");

  const baseHeaders = (obj: R2Object): Headers => {
    const headers = new Headers();
    headers.set("Content-Type", obj.httpMetadata?.contentType || contentTypeFor(filename));
    headers.set("Accept-Ranges", "bytes");
    headers.set("Cache-Control", obj.httpMetadata?.cacheControl || "public, max-age=31536000, immutable");
    headers.set("ETag", obj.httpEtag);
    headers.set("X-Content-Type-Options", "nosniff");
    return headers;
  };

  if (request.method === "HEAD") {
    const head = await env.MEDIA_BUCKET.head(key);
    if (!head) return new Response("Not Found", { status: 404 });
    const headers = baseHeaders(head);
    headers.set("Content-Length", String(head.size));
    return new Response(null, { status: 200, headers });
  }

  if (rangeHeader) {
    const head = await env.MEDIA_BUCKET.head(key);
    if (!head) return new Response("Not Found", { status: 404 });

    const parsed = parseSingleByteRange(rangeHeader, head.size);
    if (parsed === "invalid") {
      return new Response("Range Not Satisfiable", {
        status: 416,
        headers: {
          "Content-Range": `bytes */${head.size}`,
          "Accept-Ranges": "bytes",
        },
      });
    }

    if (parsed) {
      const rangedObj = await env.MEDIA_BUCKET.get(key, {
        range: { offset: parsed.offset, length: parsed.length },
      });
      if (!rangedObj) return new Response("Not Found", { status: 404 });

      const headers = baseHeaders(rangedObj);
      headers.set("Content-Range", `bytes ${parsed.offset}-${parsed.end}/${head.size}`);
      headers.set("Content-Length", String(parsed.length));
      return new Response(rangedObj.body, { status: 206, headers });
    }
  }

  const fullObj = await env.MEDIA_BUCKET.get(key);
  if (!fullObj) return new Response("Not Found", { status: 404 });

  const headers = baseHeaders(fullObj);
  headers.set("Content-Length", String(fullObj.size));
  return new Response(fullObj.body, { status: 200, headers });
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname.startsWith(PROMO_PREFIX)) {
      return handlePromoMedia(request, env, url.pathname);
    }
    return env.ASSETS.fetch(request);
  },
};
