import { serviceClient, HttpError } from './http.ts';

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
