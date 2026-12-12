// Ulazna točka Workera: stranice obrađuje Astro, a cron (wrangler.jsonc → triggers) svaki sat
// šalje zakazane podsjetnike i follow-upove (lib/mailovi.ts, migracija 003).
import { handle } from '@astrojs/cloudflare/handler';
import { createClient } from '@supabase/supabase-js';
import { procitaj, supabaseUrl } from './lib/env';
import { posaljiZakazane } from './lib/mailovi';

type Kontekst = { waitUntil(p: Promise<unknown>): void };

export default {
  fetch: handle,
  scheduled(_dogadaj: unknown, _env: unknown, ctx: Kontekst) {
    const url = supabaseUrl();
    const kljuc = procitaj('SUPABASE_ANON_KEY');
    if (!url || !kljuc) return;
    const sb = createClient(url, kljuc, { auth: { persistSession: false, autoRefreshToken: false } });
    ctx.waitUntil(posaljiZakazane(sb).catch((e) => console.error('zakazani mailovi', e)));
  },
};
