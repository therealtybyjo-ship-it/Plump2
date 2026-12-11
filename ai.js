// The tax assistant's connection to Claude.
// The Anthropic API key lives only here, on the server. The browser sends the conversation;
// this function checks the user is signed in, applies a daily limit, and calls Claude.
// Tools (reading the books) run in the user's browser, so their data is only sent
// when the assistant asks for it.
import { env, send, getUser, adminFetch } from './_lib.js';

const GUARD =
  'You are the tax assistant built into Plumb, a bookkeeping app for small US businesses. ' +
  'Only help with this user\'s bookkeeping, tax, payroll and business-finance questions; politely decline anything else. ' +
  'You are not a licensed CPA, attorney or financial advisor and must not claim to be.';

const MAX_BODY = 900_000; // characters

export default async function handler(req, res) {
  if (req.method !== 'POST') return send(res, 405, { error: 'method_not_allowed' });

  let user;
  try { user = await getUser(req); } catch (e) { return send(res, 500, { error: 'not_configured' }); }
  if (!user) return send(res, 401, { error: 'session_expired' });

  const body = typeof req.body === 'string' ? safeJSON(req.body) : req.body;
  if (!body || JSON.stringify(body).length > MAX_BODY) return send(res, 413, { error: 'too_large' });

  const { messages, tools, system, tier } = body;
  if (!Array.isArray(messages) || !messages.length || messages.length > 80) return send(res, 400, { error: 'bad_request' });
  if (tools && (!Array.isArray(tools) || tools.length > 12)) return send(res, 400, { error: 'bad_request' });

  // Daily limit per user (each call to Claude counts once; a question that looks things up uses a few).
  const limit = parseInt(env('AI_DAILY_LIMIT', '150'), 10);
  try {
    const r = await adminFetch('/rest/v1/rpc/take_ai_credit', {
      method: 'POST', body: JSON.stringify({ p_user: user.id, p_limit: limit })
    });
    if (!r.ok) return send(res, 500, { error: 'usage_check_failed' });
    if ((await r.json()) !== true) return send(res, 429, { error: 'rate_limited' });
  } catch (e) {
    return send(res, 500, { error: 'usage_check_failed' });
  }

  const model = tier === 'quick'
    ? env('ANTHROPIC_MODEL_QUICK', 'claude-haiku-5-5')
    : env('ANTHROPIC_MODEL', 'claude-sonnet-5-5');

  const payload = {
    model,
    max_tokens: 2500,
    system: GUARD + '\n\n' + String(system || '').slice(0, 12000),
    messages
  };
  if (tools && tools.length) {
    payload.tools = tools.map(t => ({
      name: String(t.name).slice(0, 64),
      description: String(t.description || '').slice(0, 1000),
      input_schema: t.input_schema && typeof t.input_schema === 'object' ? t.input_schema : { type: 'object', properties: {} }
    }));
  }

  let r;
  try {
    r = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: {
        'x-api-key': env('ANTHROPIC_API_KEY'),
        'anthropic-version': '2023-06-01',
        'content-type': 'application/json'
      },
      body: JSON.stringify(payload)
    });
  } catch (e) {
    return send(res, 502, { error: 'upstream_unreachable' });
  }

  const out = await r.json().catch(() => null);
  if (!r.ok || !out) {
    console.error('Anthropic error', r.status, out && out.error);
    const code = r.status === 429 || r.status === 529 ? 'busy' : 'upstream_error';
    return send(res, 502, { error: code });
  }
  send(res, 200, { content: out.content, stop_reason: out.stop_reason });
}

function safeJSON(s) { try { return JSON.parse(s); } catch (e) { return null; } }
