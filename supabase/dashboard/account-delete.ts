// Atleha Mosali · account-delete
// Supabase dashboard → Edge Functions → Deploy a new function → Via Editor. Name it exactly: account-delete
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

// POST /functions/v1/account-delete   (signed-in users only)
// POPIA right to deletion: removes the user's files, then the auth user. Every table row
// references auth.users with ON DELETE CASCADE, so profile, workspace, documents and bids go with it.

Deno.serve(handle(async (req) => {
  const { userId } = await userClient(req);
  const body = await req.json().catch(() => ({})) as { confirm?: string };
  if (body.confirm !== 'DELETE') throw new HttpError(400, 'Confirmation missing.');
  const sb = serviceClient();
  const { data: files } = await sb.storage.from('documents').list(userId, { limit: 1000 });
  if (files?.length) await sb.storage.from('documents').remove(files.map(f => `${userId}/${f.name}`));
  const { error } = await sb.auth.admin.deleteUser(userId);
  if (error) throw new HttpError(500, error.message);
  return json({ deleted: true });
}));
