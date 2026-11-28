// Atleha Mosali · mosadi
// Supabase dashboard → Edge Functions → Deploy a new function → Via Editor. Name it exactly: mosadi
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

// POST /functions/v1/mosadi   (signed-in users only)
// One step of Mosadi's conversation. The app runs the tool loop itself because Mosadi's tools
// (add a task, set a reminder, write a draft) change the user's workspace on her phone.
// The Claude API key never leaves the server.

const API = `${Deno.env.get('ANTHROPIC_BASE_URL') ?? 'https://api.anthropic.com'}/v1/messages`;
const MODELS: Record<string, string> = {
  default: Deno.env.get('ANTHROPIC_MODEL') ?? 'claude-sonnet-5-5',
  quick: Deno.env.get('ANTHROPIC_MODEL_QUICK') ?? 'claude-haiku-5-5',
};
const PER_HOUR = Number(Deno.env.get('MOSADI_PER_HOUR') ?? 60);

// deno-lint-ignore no-explicit-any
type Any = any;

Deno.serve(handle(async (req) => {
  const { userId } = await userClient(req);
  const body = await req.json().catch(() => null) as Any;
  if (!body || !Array.isArray(body.messages) || !body.messages.length) throw new HttpError(400, 'Send messages.');
  const raw = JSON.stringify(body);
  if (raw.length > 400_000) throw new HttpError(413, 'That conversation is too long. Clear the chat and try again.');
  if (body.messages.length > 40) throw new HttpError(400, 'Too many messages in one request.');
  // count only the first step of each question, so tool follow-ups don't use up the allowance
  if (!body.continuation) await checkAndLog(userId, 'mosadi', PER_HOUR);

  const tools = Array.isArray(body.tools) ? body.tools.slice(0, 12).map((t: Any) => ({
    name: String(t.name).slice(0, 64), description: String(t.description ?? '').slice(0, 1000), input_schema: t.input_schema ?? { type: 'object' },
  })) : undefined;

  const key = Deno.env.get('ANTHROPIC_API_KEY');
  if (!key) throw new HttpError(503, 'Mosadi isn’t set up yet. Add ANTHROPIC_API_KEY to your Supabase secrets.');
  const res = await fetch(API, {
    method: 'POST',
    headers: { 'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
    body: JSON.stringify({
      model: MODELS[body.tier] ?? MODELS.default,
      max_tokens: Math.min(Number(body.max_tokens) || 1500, 3000),
      ...(typeof body.system === 'string' ? { system: body.system.slice(0, 60_000) } : {}),
      messages: body.messages,
      ...(tools?.length ? { tools } : {}),
    }),
  });
  if (res.status === 429) throw new HttpError(429, 'Mosadi is busy. Please try again in a minute.');
  if (!res.ok) { console.error('Anthropic', res.status, await res.text()); throw new HttpError(502, 'Mosadi couldn’t answer just now. Please try again.'); }
  const out = await res.json() as Any;
  return json({ content: out.content ?? [], stop_reason: out.stop_reason ?? 'end_turn' });
}));
