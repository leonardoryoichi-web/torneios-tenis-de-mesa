// Camada de dados do site: liga a página ao Supabase.
// A página foi escrita com uma API de documentos (doc/collection/onSnapshot);
// este arquivo implementa essa API em cima da tabela "docs" do Supabase.
import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.119.2/+esm';
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';

const $ = s => document.querySelector(s);
const configured = SUPABASE_URL && SUPABASE_ANON_KEY;
const sb = configured ? createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { auth: { flowType: 'implicit', detectSessionInUrl: true, persistSession: true } }) : null;

let session = null;
if (sb) {
  const { data } = await sb.auth.getSession();
  session = data.session;
  if (session && /access_token|refresh_token|error_description/.test(location.hash)) {
    let v = ''; try { v = localStorage.getItem('voltarPara') || ''; localStorage.removeItem('voltarPara'); } catch {}
    history.replaceState(null, '', location.pathname + (v || '#organizar'));
  }
  sb.auth.onAuthStateChange((ev, s) => {
    const before = session && session.user.id;
    session = s;
    if (window.__semRecarregar) return;
    if ((s && s.user.id) !== before) location.reload();
  });
}
const uid = session ? session.user.id : null;
const anon = !!(session && session.user.is_anonymous);

/* ---------- cache + tempo real ---------- */
const rows = new Map();          // path -> data
const colSubs = new Map();       // col -> Set(cb)
const docSubs = new Map();       // path -> Set(cb)
const loadedCols = new Set();
const colOf = p => p.split('/')[0];
const snapDoc = p => ({ id: p.split('/').slice(1).join('/'), exists: rows.has(p), data: () => rows.get(p), metadata: { fromCache: false, hasPendingWrites: false } });
const snapCol = c => {
  const docs = [...rows.keys()].filter(p => colOf(p) === c).sort().map(snapDoc);
  return { docs, size: docs.length, empty: !docs.length, metadata: { fromCache: false, hasPendingWrites: false } };
};
function notify(p) {
  (docSubs.get(p) || []).forEach(cb => cb(snapDoc(p)));
  if (loadedCols.has(colOf(p))) (colSubs.get(colOf(p)) || []).forEach(cb => cb(snapCol(colOf(p))));
}
function put(p, data) { if (data == null) rows.delete(p); else rows.set(p, data); notify(p); }

// Tempo real em canais: "geral" (torneios, níveis, planos) e "t:<id>" (inscrições e chaves de um torneio).
const onDoc = ({ payload }) => { if (payload && payload.path) put(payload.path, payload.data); };
if (sb) sb.channel('geral').on('broadcast', { event: 'doc' }, onDoc).subscribe();
// Inscrições e chaves só são carregadas para o torneio aberto.
const LAZY = new Set(['inscricoes', 'chaves']);
const watched = new Map(); // tid -> canal
async function watchTorneio(tid) {
  if (!sb || !tid || watched.has(tid)) return;
  for (const [t, ch] of watched) { sb.removeChannel(ch); watched.delete(t); }
  watched.set(tid, sb.channel('t:' + tid).on('broadcast', { event: 'doc' }, onDoc).subscribe());
  let res = await sb.from('docs').select('path,data').in('col', [...LAZY]).contains('tids', [tid]).limit(5000);
  // Banco ainda sem a coluna tids (schema.sql antigo): carrega do jeito antigo para não ficar vazio.
  if (res.error) { console.warn('tids indisponível, carregando tudo:', res.error.message); res = await sb.from('docs').select('path,data').in('col', [...LAZY]).limit(10000); }
  const data = await check(res);
  data.forEach(r => rows.set(r.path, r.data));
  LAZY.forEach(c => (colSubs.get(c) || []).forEach(cb => cb(snapCol(c))));
}
async function contagens() {
  if (!sb) return {};
  const o = {};
  const res = await sb.rpc('contagens');
  if (!res.error) { (res.data || []).forEach(r => o[r.tid] = +r.n); return o; }
  // Banco sem a função nova (schema.sql antigo): conta baixando as inscrições.
  const data = await check(await sb.from('docs').select('data').eq('col', 'inscricoes').limit(10000));
  data.forEach(r => Object.entries((r.data && r.data.torneios) || {}).forEach(([k, v]) => { if (v && typeof v === 'object') o[k] = (o[k] || 0) + 1; }));
  return o;
}

const err = (code, message) => Object.assign(new Error(message), { code });
async function check(res) {
  if (res.error) {
    const m = res.error.message || '';
    throw err(/permiss|denied|not allowed|negad/i.test(m) || res.error.code === '42501' || res.error.code === 'P0001' ? 'invalid_argument' : 'unavailable', m);
  }
  return res.data;
}

function docRef(path) {
  return {
    id: path.split('/').pop(), path,
    async get() { const d = await check(await sb.from('docs').select('data').eq('path', path).maybeSingle()); if (d) rows.set(path, d.data); else rows.delete(path); return snapDoc(path); },
    async set(data) { await check(await sb.from('docs').upsert({ path, data }, { onConflict: 'path' })); put(path, JSON.parse(JSON.stringify(data))); },
    async update(patch) { const d = await check(await sb.rpc('doc_merge', { p_path: path, p_patch: patch })); put(path, d); },
    async delete() { await check(await sb.from('docs').delete().eq('path', path)); put(path, null); },
    onSnapshot(next, onErr) {
      if (!docSubs.has(path)) docSubs.set(path, new Set());
      docSubs.get(path).add(next);
      this.get().then(s => next(s)).catch(e => onErr && onErr(e));
      return () => docSubs.get(path).delete(next);
    },
    collection(sub) { return colRef(path + '/' + sub); }
  };
}
function colRef(col) {
  return {
    path: col,
    doc: id => docRef(col + '/' + (id || crypto.randomUUID())),
    async add(data) { const r = docRef(col + '/' + crypto.randomUUID()); await r.set(data); return r; },
    async get() { await loadCol(col); return snapCol(col); },
    onSnapshot(next, onErr) {
      if (!colSubs.has(col)) colSubs.set(col, new Set());
      colSubs.get(col).add(next);
      if (LAZY.has(col)) { loadedCols.add(col); Promise.resolve().then(() => next(snapCol(col))); }
      else loadCol(col).then(() => next(snapCol(col))).catch(e => onErr && onErr(e));
      return () => colSubs.get(col).delete(next);
    }
  };
}
async function loadCol(col) {
  const data = await check(await sb.from('docs').select('path,data').eq('col', col).limit(10000));
  [...rows.keys()].filter(p => colOf(p) === col).forEach(p => rows.delete(p));
  data.forEach(r => rows.set(r.path, r.data));
  loadedCols.add(col);
}
const db = sb ? { doc: docRef, collection: colRef, torneio: watchTorneio, contagens } : null;

/* ---------- usuário ---------- */
let isOwner = false;
if (sb && uid) {
  const r = await sb.from('site_admins').select('user_id').eq('user_id', uid).maybeSingle();
  isOwner = !!(r.data);
}
const user = {
  id: async () => uid,
  me: async () => ({ id: uid }),
  canEdit: async () => !!uid && !anon,
  isOwner: async () => isOwner,
  can: async () => !!sb
};

/* ---------- downloads ---------- */
const downloads = {
  async save({ filename, data }) {
    const blob = data instanceof Blob ? data : new Blob([data], { type: filename.endsWith('.html') ? 'text/html' : 'application/octet-stream' });
    const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = filename;
    document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 5000);
    return { status: 'saved' };
  }
};

/* ---------- entrar / sair ---------- */
const email = session && session.user.email;
window.authHtml = () => uid && !anon
  ? `<a href="#" data-logout title="${String(email || '').replace(/[&<>"']/g, '')}">Sair</a>`
  : `<a href="#" data-login="org">Área do organizador</a><a href="#" data-login>Entrar</a><a href="#" data-login="nova" class="cta2">Criar conta</a>`;
let modoNova = false;
function modo(nova, msg) {
  modoNova = nova;
  $('#lTit').textContent = nova ? 'Criar conta de organizador' : 'Entrar';
  $('#lMsg').textContent = msg || (nova ? 'Crie sua conta para organizar torneios. O primeiro torneio é grátis.' : 'Entre com o e-mail e a senha da sua conta de organizador.');
  $('#lBtn').textContent = nova ? 'Criar conta' : 'Entrar';
  $('#lSenha').autocomplete = nova ? 'new-password' : 'current-password';
  $('#lTroca').textContent = nova ? 'Já tenho conta: entrar' : 'Não tem conta? Criar conta';
  $('#lRes').textContent = '';
}
window.openLogin = (msg, nova = false) => { modo(nova, msg); $('#ovL').hidden = false; $('#lEmail').focus(); };
// Jogador se inscreve sem conta: cria um acesso anônimo neste aparelho (não manda e-mail).
window.anonUid = async () => {
  if (!sb) return null;
  window.__semRecarregar = true;
  const { data, error } = await sb.auth.signInAnonymously();
  if (error) { window.__semRecarregar = false; throw err('unavailable', error.message); }
  return data.user.id;
};
document.addEventListener('click', async e => {
  const lg = e.target.closest('[data-login]');
  if (lg) { e.preventDefault(); window.openLogin(lg.dataset.login === 'org' ? 'Área do organizador: entre com sua conta ou crie uma.' : '', lg.dataset.login === 'nova'); }
  if (e.target.id === 'lTroca') { e.preventDefault(); modo(!modoNova); }
  if (e.target.closest('[data-logout]')) { e.preventDefault(); await sb.auth.signOut(); location.reload(); }
});
$('#lCancel').addEventListener('click', () => { $('#ovL').hidden = true; });
$('#fLogin').addEventListener('submit', async e => {
  e.preventDefault(); const res = $('#lRes');
  if (!sb) { res.textContent = 'O site ainda não está ligado ao banco de dados.'; return; }
  const email = $('#lEmail').value.trim(), password = $('#lSenha').value;
  if (modoNova && password.length < 6) { res.textContent = 'A senha precisa ter pelo menos 6 caracteres.'; res.className = 'err'; return; }
  res.textContent = modoNova ? 'Criando conta…' : 'Entrando…'; res.className = 'muted';
  window.__semRecarregar = true;
  if (anon) await sb.auth.signOut({ scope: 'local' });
  if (modoNova) {
    const { data, error } = await sb.auth.signUp({ email, password });
    if (error) { window.__semRecarregar = false; res.textContent = /registered|exists/i.test(error.message) ? 'Já existe uma conta com esse e-mail. Clique em "Já tenho conta: entrar".' : 'Não foi possível criar: ' + error.message; res.className = 'err'; return; }
    if (!data.session) { window.__semRecarregar = false; res.textContent = 'Conta criada, mas falta confirmar pelo e-mail. Fale com a gente no WhatsApp para liberar.'; res.className = 'err'; return; }
  } else {
    const { error } = await sb.auth.signInWithPassword({ email, password });
    if (error) { window.__semRecarregar = false; res.textContent = /invalid/i.test(error.message) ? 'E-mail ou senha incorretos.' : 'Não foi possível entrar: ' + error.message; res.className = 'err'; return; }
  }
  location.hash = '#organizar'; location.reload();
});

window.claude = { use: async name => name === 'db' ? db : name === 'user' ? user : name === 'downloads' ? downloads : null };
window.__claudeResolve();
dispatchEvent(new HashChangeEvent('hashchange'));
