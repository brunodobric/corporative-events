# corporative-events

Pozivnice, potvrda dolaska i registracija sudionika za korporativne evente. Astro (SSR) na Cloudflare Workers, Supabase. Pravila rada i stanje su u `CLAUDE.md`.

## Postavljanje

1. **Supabase:** u SQL Editoru pokrenuti `supabase/migrations/001_osnova.sql`, zatim upisati tajnu za Worker (naredba je na dnu migracije).
   U Authentication → URL Configuration postaviti Site URL (adresa Workera, kasnije domena).
2. **Cloudflare Workers:** spojiti repozitorij (Workers Builds, naredba `npm run build`, deploy `npx wrangler deploy`) i postaviti varijable iz `CLAUDE.md` (Okruženja i tajne).
3. **Lokalno:** datoteka `.dev.vars` s `SUPABASE_URL`, `SUPABASE_ANON_KEY` i `WORKER_TAJNA`, pa `npm install` i `npm run dev`.

## Adrese

- `/nadzorna`: eventi organizatora (traži prijavu)
- `/e/<slug>`: javna registracija na event
- `/s/<token>`: osobna poveznica gosta
