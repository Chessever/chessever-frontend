// CORS for functions chessever.com calls from the browser (CONTRACT §3.2).
// Allowed: https://chessever.com exactly (the website), any
// https://*.chessever.com, and http://localhost on any port for local web
// builds. The phone and the desktop app send no Origin and never read these
// headers.

const WEBSITE = "https://chessever.com";
const SUBDOMAIN = /^https:\/\/[a-z0-9-]+(\.[a-z0-9-]+)*\.chessever\.com$/;
const LOCALHOST = /^http:\/\/localhost(:\d{1,5})?$/;

export function isAllowedOrigin(origin: string | null | undefined): boolean {
  if (!origin) return false;
  return origin === WEBSITE || SUBDOMAIN.test(origin) ||
    LOCALHOST.test(origin);
}

export function corsHeaders(req: Request): Record<string, string> {
  const origin = req.headers.get("Origin");
  const headers: Record<string, string> = {
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers":
      "authorization, x-client-info, apikey, content-type",
    "Access-Control-Max-Age": "600",
    "Vary": "Origin",
  };
  if (origin && isAllowedOrigin(origin)) {
    headers["Access-Control-Allow-Origin"] = origin;
  }
  return headers;
}

/** The OPTIONS answer: 204 for an allowed origin, 403 otherwise. */
export function preflight(req: Request): Response {
  const origin = req.headers.get("Origin");
  if (origin && !isAllowedOrigin(origin)) {
    return new Response(null, { status: 403, headers: { Vary: "Origin" } });
  }
  return new Response(null, { status: 204, headers: corsHeaders(req) });
}

export function jsonResponse(
  req: Request,
  body: unknown,
  status = 200,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      ...corsHeaders(req),
    },
  });
}
