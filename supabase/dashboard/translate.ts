// Atleha Mosali · translate
// Supabase dashboard → Edge Functions → Deploy a new function → Via Editor. Name it exactly: translate
// Paste this whole file, then Deploy.

// Shared helpers for Atleha Mosali Edge Functions (Deno).
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2';

const ALLOWED_ORIGIN = Deno.env.get('APP_ORIGIN') ?? '*';

export const cors = {
  'Access-Control-Allow-Origin': ALLOWED_ORIGIN,
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-cron-secret',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

export class HttpError extends Error { constructor(public status: number, msg: string) { super(msg); } }

/** A Supabase client that acts as the signed-in user, so every query obeys row-level security. */
export async function userClient(req: Request): Promise<{ sb: SupabaseClient; userId: string }> {
  const auth = req.headers.get('Authorization');
  if (!auth?.startsWith('Bearer ')) throw new HttpError(401, 'Please sign in.');
  const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: auth } }, auth: { persistSession: false },
  });
  const { data, error } = await sb.auth.getUser(auth.slice(7));
  if (error || !data.user) throw new HttpError(401, 'Your session has expired. Please sign in again.');
  return { sb, userId: data.user.id };
}

export function serviceClient(): SupabaseClient {
  return createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
}

export function handle(fn: (req: Request) => Promise<Response>) {
  return async (req: Request) => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
    if (req.method !== 'POST') return json({ error: 'Use POST.' }, 405);
    try { return await fn(req); }
    catch (e) {
      const status = e instanceof HttpError ? e.status : 500;
      console.error(e);
      return json({ error: status === 500 ? 'Something went wrong on our side. Please try again.' : (e as Error).message }, status);
    }
  };
}

export const sast = (iso?: string | null) => iso
  ? new Intl.DateTimeFormat('en-ZA', { timeZone: 'Africa/Johannesburg', weekday: 'short', day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(new Date(iso))
  : 'not set';


/** Fair-use limit per user per hour. Logged with the service role; users can read their own usage. */
export async function checkAndLog(userId: string, kind: 'mosadi' | 'translate', perHour: number) {
  const sb = serviceClient();
  const since = new Date(Date.now() - 3600e3).toISOString();
  const { count, error } = await sb.from('ai_usage').select('id', { count: 'exact', head: true })
    .eq('user_id', userId).eq('kind', kind).gte('created_at', since);
  if (error) throw new HttpError(500, error.message);
  if ((count ?? 0) >= perHour) throw new HttpError(429, 'You’ve reached this hour’s limit. Please try again a little later.');
  await sb.from('ai_usage').insert({ user_id: userId, kind });
}

// POST /functions/v1/translate   { q, source, target, format: 'text' | 'html' }   (signed-in users only)
// Google Cloud Translation v2 with the key kept on the server.

const LANGS = new Set(['en', 'af', 'zu', 'xh', 'nso', 'st', 'tn', 'ts', 'ss', 've', 'nr']);
const PER_HOUR = Number(Deno.env.get('TRANSLATE_PER_HOUR') ?? 300);

Deno.serve(handle(async (req) => {
  const { userId } = await userClient(req);
  const b = await req.json().catch(() => ({})) as Record<string, unknown>;
  const q = String(b.q ?? ''), source = String(b.source ?? ''), target = String(b.target ?? '');
  if (!q.trim()) throw new HttpError(400, 'Nothing to translate.');
  if (q.length > 20_000) throw new HttpError(413, 'That text is too long to translate in one go.');
  if (!LANGS.has(source) || !LANGS.has(target)) throw new HttpError(400, 'Unsupported language.');
  const key = Deno.env.get('GOOGLE_TRANSLATE_API_KEY');
  if (!key) throw new HttpError(503, 'Translation isn’t set up yet. Add GOOGLE_TRANSLATE_API_KEY to your Supabase secrets.');
  await checkAndLog(userId, 'translate', PER_HOUR);
  const base = Deno.env.get('GOOGLE_TRANSLATE_URL') ?? 'https://translation.googleapis.com/language/translate/v2';
  const r = await fetch(`${base}?key=${encodeURIComponent(key)}`, {
    method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ q, source, target, format: b.format === 'html' ? 'html' : 'text' }),
  });
  const j = await r.json().catch(() => ({})) as { data?: { translations?: { translatedText: string }[] }; error?: { message?: string } };
  if (!r.ok) { console.error('Google', r.status, j?.error?.message); throw new HttpError(502, 'Translation failed. Please try again.'); }
  return json({ text: j.data?.translations?.[0]?.translatedText ?? '' });
}));
