// POST /functions/v1/translate   { q, source, target, format: 'text' | 'html' }   (signed-in users only)
// Google Cloud Translation v2 with the key kept on the server.
import { handle, json, userClient, HttpError } from '../_shared/http.ts';
import { checkAndLog } from '../_shared/limits.ts';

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
