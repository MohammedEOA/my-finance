// Sends family notices (a request, an apology) to phones through Firebase.
// Called by the database (update-5-push.sql) with only a product id: it reads
// the product itself, so a call from anywhere else cannot invent a notice, and
// each change is sent once (push_sent).
//
// Secret needed (Edge Functions > Secrets): FCM_SERVICE_ACCOUNT = the whole
// service-account JSON downloaded from Firebase. Deploy with "Verify JWT" off.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { importPKCS8, SignJWT } from 'npm:jose@5';

const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
const sa = JSON.parse(Deno.env.get('FCM_SERVICE_ACCOUNT') ?? '{}');

let access = '';
let accessUntil = 0;

async function googleToken(): Promise<string> {
  if (access && Date.now() < accessUntil) return access;
  const key = await importPKCS8(sa.private_key, 'RS256');
  const jwt = await new SignJWT({ scope: 'https://www.googleapis.com/auth/firebase.messaging' })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(sa.client_email)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt()
    .setExpirationTime('1h')
    .sign(key);
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: jwt }),
  });
  const j = await r.json();
  if (!j.access_token) throw new Error('google token: ' + JSON.stringify(j));
  access = j.access_token;
  accessUntil = Date.now() + 50 * 60 * 1000;
  return access;
}

async function nameOf(username: string): Promise<string> {
  const { data } = await sb.from('profiles').select('display_name').eq('username', username).maybeSingle();
  return data?.display_name || username;
}

async function tokensOf(userIds: string[]): Promise<string[]> {
  if (!userIds.length) return [];
  const { data } = await sb.from('push_tokens').select('token').in('user_id', userIds);
  return (data ?? []).map((t) => t.token);
}

async function send(tokens: string[], title: string, body: string, payload: string, tag: string) {
  if (!tokens.length) return;
  const auth = await googleToken();
  await Promise.all(tokens.map(async (token) => {
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${auth}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body },
          data: { payload },
          android: { priority: 'high', notification: { channel_id: 'family', tag } },
        },
      }),
    });
    // A phone that removed the app or signed out: forget it.
    if (r.status === 404 || r.status === 400) {
      const t = await r.text();
      if (t.includes('UNREGISTERED') || t.includes('INVALID_ARGUMENT')) {
        await sb.from('push_tokens').delete().eq('token', token);
      }
    }
  }));
}

Deno.serve(async (req) => {
  try {
    const { id } = await req.json();
    const { data: item } = await sb.from('shop_items')
      .select('id, space_id, name, needed, requested_by, deleted, rev').eq('id', String(id)).maybeSingle();
    if (!item || item.deleted !== 0 || !item.requested_by) return new Response('skip');

    const cancel = item.requested_by.startsWith('!cancel|');
    if (item.needed === 1 && !cancel) {
      // A request: everyone else in the space.
      const who = item.requested_by;
      const sent = await sb.from('push_sent').insert({
        key: `req|${item.id}|${item.rev}`, space_id: item.space_id, who, kind: 'req', name: item.name,
      });
      if (sent.error) return new Response('done before');
      const { data: members } = await sb.from('space_members').select('user_id').eq('space_id', item.space_id);
      const { data: asker } = await sb.from('profiles').select('id').eq('username', who).maybeSingle();
      const others = (members ?? []).map((m) => m.user_id).filter((u) => u !== asker?.id);
      // One notice per person and list, listing what they asked for in the last half hour.
      const since = new Date(Date.now() - 30 * 60 * 1000).toISOString();
      const { data: recent } = await sb.from('push_sent').select('name')
        .eq('kind', 'req').eq('space_id', item.space_id).eq('who', who).gte('at', since).order('at');
      const names = [...new Set((recent ?? []).map((r) => r.name))];
      const body = names.slice(0, 6).join('، ') + (names.length > 6 ? ` و${names.length - 6} غيرها` : '');
      await send(await tokensOf(others), `طلب ${await nameOf(who)} ${names.length} صنف`, body,
        `shop:${item.space_id}`, `req-${item.space_id}-${who}`);
      return new Response('sent');
    }
    if (item.needed === 0 && cancel) {
      // An apology: only to the one who asked, if they are in the space.
      const p = item.requested_by.substring('!cancel|'.length).split('|');
      if (p.length < 4) return new Response('skip');
      const [requester, by, at] = p;
      const reason = p.slice(3).join('|');
      const sent = await sb.from('push_sent').insert({
        key: `cancel|${item.id}|${at}`, space_id: item.space_id, who: by, kind: 'cancel', name: item.name,
      });
      if (sent.error) return new Response('done before');
      const { data: prof } = await sb.from('profiles').select('id').eq('username', requester).maybeSingle();
      if (!prof) return new Response('skip');
      const { data: member } = await sb.from('space_members').select('user_id')
        .eq('space_id', item.space_id).eq('user_id', prof.id).maybeSingle();
      if (!member) return new Response('skip');
      await send(await tokensOf([prof.id]), `اعتذار من ${await nameOf(by)}: لم يُشترَ «${item.name}»`,
        reason || 'أُزيل من القائمة.', `shop:${item.space_id}`, `cancel-${item.id}`);
      return new Response('sent');
    }
    return new Response('skip');
  } catch (e) {
    console.error(e);
    return new Response(String(e), { status: 500 });
  }
});
