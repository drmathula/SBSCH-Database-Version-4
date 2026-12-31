// icd-search — searches the WHO ICD-11 (MMS) service for the SBSCH EHR.
// Only signed-in users on the allowed_users list can use it.
// WHO access codes live in Supabase secrets WHO_ICD_CLIENT_ID / WHO_ICD_CLIENT_SECRET.
// Request: POST { "q": "solitary rectal ulcer" }
// Response: { release, results: [{ code, title, matched, uri }] }
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

let whoToken = "";
let whoTokenExpires = 0;
let releaseId = "";

async function getWhoToken(): Promise<string> {
  if (whoToken && Date.now() < whoTokenExpires - 60_000) return whoToken;
  const id = Deno.env.get("WHO_ICD_CLIENT_ID");
  const sec = Deno.env.get("WHO_ICD_CLIENT_SECRET");
  if (!id || !sec) throw new Error("WHO ICD access codes have not been added to Supabase secrets yet.");
  const r = await fetch("https://icdaccessmanagement.who.int/connect/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ client_id: id, client_secret: sec, scope: "icdapi_access", grant_type: "client_credentials" }),
  });
  if (!r.ok) throw new Error(`WHO sign-in failed (${r.status}) - check the WHO access codes in Supabase secrets.`);
  const j = await r.json();
  whoToken = j.access_token;
  whoTokenExpires = Date.now() + (Number(j.expires_in) || 3600) * 1000;
  return whoToken;
}

const whoHeaders = (t: string) => ({
  Authorization: `Bearer ${t}`, Accept: "application/json", "Accept-Language": "en", "API-Version": "v2",
});

async function getRelease(t: string): Promise<string> {
  if (releaseId) return releaseId;
  const r = await fetch("https://id.who.int/icd/release/11/mms", { headers: whoHeaders(t) });
  if (r.ok) {
    const j = await r.json();
    const m = String(j.latestRelease || "").match(/release\/11\/([^/]+)\/mms/);
    if (m) releaseId = m[1];
  }
  return releaseId || "2025-01";
}

const strip = (s: unknown) => String(s ?? "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim();

async function whoSearch(q: string, flexi: boolean) {
  const t = await getWhoToken();
  const rel = await getRelease(t);
  const url = `https://id.who.int/icd/release/11/${rel}/mms/search?q=${encodeURIComponent(q)}` +
    `&flatResults=true&highlightingEnabled=false&useFlexisearch=${flexi}`;
  const r = await fetch(url, { headers: whoHeaders(t) });
  if (!r.ok) throw new Error(`WHO search failed (${r.status}).`);
  const j = await r.json();
  const results = (j.destinationEntities || [])
    .filter((e: any) => e.theCode)
    .slice(0, 15)
    .map((e: any) => ({ code: e.theCode, title: strip(e.title), matched: strip(e.matchingPVs?.[0]?.label), uri: e.id }));
  return { release: rel, results };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });

  const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: userData } = await admin.auth.getUser(jwt);
  const email = userData?.user?.email?.toLowerCase();
  if (!email) return json({ error: "Not signed in." }, 401);
  const { data: allowed } = await admin.from("allowed_users").select("email").eq("email", email).maybeSingle();
  if (!allowed) return json({ error: "Not authorised." }, 403);

  let q = "";
  try { q = String((await req.json()).q || "").trim(); } catch { /* no body */ }
  if (q.length < 2) return json({ results: [] });
  if (q.length > 200) q = q.slice(0, 200);

  try {
    let out = await whoSearch(q, false);
    if (out.results.length === 0) out = await whoSearch(q, true);
    return json(out);
  } catch (err) {
    return json({ error: (err as Error).message }, 502);
  }
});

