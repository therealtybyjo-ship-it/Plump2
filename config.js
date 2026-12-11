// Gives the browser the public Supabase settings. Both values are safe to expose:
// the anon key only works within the row-level security rules in schema.sql.
import { env, send } from './_lib.js';

export default function handler(req, res) {
  try {
    send(res, 200, { supabaseUrl: env('SUPABASE_URL'), supabaseAnonKey: env('SUPABASE_ANON_KEY') });
  } catch (e) {
    send(res, 500, { error: 'not_configured' });
  }
}
