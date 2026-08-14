const SUPABASE_URL = (process.env.SUPABASE_URL || process.env.VITE_SUPABASE_URL || '').replace(/\/$/, '');
const SUPABASE_KEY = process.env.SUPABASE_SERVICE_KEY || '';
const LAB_KEY = process.env.WAKE_LAB_PASSWORD || '';

function authorized(req) {
  if (!LAB_KEY) return true;
  return String(req.headers?.['x-wake-lab-key'] || '') === LAB_KEY;
}

async function rpc(name, body) {
  if (!SUPABASE_URL || !SUPABASE_KEY) throw new Error('SUPABASE_URL / SUPABASE_SERVICE_KEY が未設定です');
  const r = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: {
      apikey: SUPABASE_KEY,
      Authorization: `Bearer ${SUPABASE_KEY}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(body || {}),
  });
  const text = await r.text();
  if (!r.ok) throw new Error(text || `RPC ${name} failed`);
  return text ? JSON.parse(text) : [];
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('Access-Control-Allow-Origin', '*');
  try {
    if (!authorized(req)) return res.status(401).json({ ok:false, error:'WAKE LAB password error' });
    const action = String(req.query.action || '');
    if (action === 'exhibition_profile') {
      const regno = Number(req.query.regno);
      const days = Math.max(30, Math.min(730, Number(req.query.days || 365)));
      if (!regno) return res.status(400).json({ok:false,error:'regno required'});
      const data = await rpc('wake_lab_exhibition_profile', { p_regno:regno, p_days:days });
      return res.status(200).json({ok:true, action, regno, days, data});
    }
    if (action === 'condition') {
      const first = Number(req.query.first || 1);
      const second = Number(req.query.second || 2);
      const days = Math.max(30, Math.min(730, Number(req.query.days || 365)));
      const kimarite = String(req.query.kimarite || '');
      const data = await rpc('wake_lab_exacta_condition_profile', {
        p_first_course:first, p_second_course:second, p_kimarite:kimarite || null, p_days:days
      });
      return res.status(200).json({ok:true, action, first, second, kimarite, days, data});
    }
    return res.status(400).json({ok:false,error:'unknown action'});
  } catch (e) {
    return res.status(500).json({ok:false,error:e?.message || String(e)});
  }
}
