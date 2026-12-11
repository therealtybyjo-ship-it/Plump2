// Permanently deletes the signed-in user's account. Their books, shared copy, notes and
// AI usage rows are removed automatically by the "on delete cascade" rules in schema.sql.
import { send, getUser, adminFetch } from './_lib.js';

export default async function handler(req, res) {
  if (req.method !== 'POST') return send(res, 405, { error: 'method_not_allowed' });
  let user;
  try { user = await getUser(req); } catch (e) { return send(res, 500, { error: 'not_configured' }); }
  if (!user) return send(res, 401, { error: 'session_expired' });

  const r = await adminFetch('/auth/v1/admin/users/' + encodeURIComponent(user.id), { method: 'DELETE' });
  if (!r.ok) return send(res, 500, { error: 'delete_failed' });
  send(res, 200, { ok: true });
}
