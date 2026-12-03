// POST /functions/v1/account-delete   (signed-in users only)
// POPIA right to deletion: removes the user's files, then the auth user. Every table row
// references auth.users with ON DELETE CASCADE, so profile, workspace, documents and bids go with it.
import { handle, json, userClient, serviceClient, HttpError } from '../_shared/http.ts';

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
