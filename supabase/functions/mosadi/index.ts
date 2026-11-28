// POST /functions/v1/mosadi   (signed-in users only)
// One step of Mosadi's conversation. The app runs the tool loop itself because Mosadi's tools
// (add a task, set a reminder, write a draft) change the user's workspace on her phone.
// The Claude API key never leaves the server.
import { handle, json, userClient, HttpError } from '../_shared/http.ts';
import { checkAndLog } from '../_shared/limits.ts';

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
