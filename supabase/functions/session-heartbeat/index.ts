import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "POST only" }, 405);
  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "");
  if (!token) return reply({ error: "ログインしてください" }, 401);

  const url = Deno.env.get("SUPABASE_URL")!;
  const anon = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!);
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data: authData, error: authError } = await anon.auth.getUser(token);
  if (authError || !authData.user) return reply({ error: "セッションが無効です" }, 401);

  const { data: profile, error } = await admin.from("profiles").select("last_seen_at").eq("id", authData.user.id).single();
  if (error || !profile) return reply({ error: "アカウント情報がありません" }, 401);
  const last = new Date(profile.last_seen_at).getTime();
  if (!Number.isFinite(last) || Date.now() - last > 15 * 24 * 60 * 60 * 1000) {
    return reply({ error: "15日間利用がなかったため、再ログインしてください" }, 401);
  }
  await admin.from("profiles").update({ last_seen_at: new Date().toISOString() }).eq("id", authData.user.id);
  return reply({ ok: true });
});
