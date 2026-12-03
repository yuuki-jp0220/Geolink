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

  const url = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
  const publicClient = createClient(url, anonKey, { auth: { persistSession: false } });

  try {
    const { action, username, password } = await req.json();
    const normalized = String(username ?? "").trim().toLowerCase();
    const pass = String(password ?? "");
    if (!/^[a-z0-9_]{3,24}$/.test(normalized)) return reply({ error: "ユーザー名は半角英数字と _ の3〜24文字で入力してください。" }, 400);
    if (pass.length < 8 || pass.length > 128) return reply({ error: "パスワードは8〜128文字にしてください。" }, 400);

    const email = normalized + "@users.geolink.invalid";
    if (action === "signup") {
      const { data: existing } = await admin.from("profiles").select("id").eq("username", normalized).maybeSingle();
      if (existing) return reply({ error: "このユーザー名はすでに使われています。" }, 409);
      const { data: created, error: createError } = await admin.auth.admin.createUser({
        email, password: pass, email_confirm: true, user_metadata: { username: normalized },
      });
      if (createError || !created.user) return reply({ error: createError?.message ?? "登録できませんでした。" }, 400);
      const { error: profileError } = await admin.from("profiles").insert({ id: created.user.id, username: normalized });
      if (profileError) {
        await admin.auth.admin.deleteUser(created.user.id);
        return reply({ error: "プロフィールを作成できませんでした。" }, 500);
      }
    } else if (action !== "login") {
      return reply({ error: "不明な操作です。" }, 400);
    }

    const { data: signed, error: signError } = await publicClient.auth.signInWithPassword({ email, password: pass });
    if (signError || !signed.session) return reply({ error: action === "login" ? "ユーザー名またはパスワードが違います。" : "ログインを完了できませんでした。" }, 401);
    await admin.from("profiles").update({ last_seen_at: new Date().toISOString() }).eq("id", signed.user.id);
    return reply({ access_token: signed.session.access_token, refresh_token: signed.session.refresh_token });
  } catch (_error) {
    return reply({ error: "リクエストを処理できませんでした。" }, 400);
  }
});
