# corporative-events

Pozivnice, potvrda dolaska i registracija sudionika za korporativne evente. Astro (SSR) na Cloudflare Workers, Supabase. Pravila rada i stanje su u `CLAUDE.md`.

## Postavljanje

1. **Supabase:** u SQL Editoru pokrenuti migracije iz `supabase/migrations/` redom (naredbe za tajnu Workera i administratora su na dnu 001 i 002).
   U Authentication → URL Configuration postaviti Site URL (adresa Workera, kasnije domena) i u Redirect URLs dodati `<adresa>/auth/potvrda**`.
2. **Cloudflare Workers:** spojiti repozitorij (Workers Builds, naredba `npm run build`, deploy `npx wrangler deploy`) i postaviti varijable iz `CLAUDE.md` (Okruženja i tajne).
3. **Resend:** u Resendu dodati i potvrditi domenu za slanje (poddomena `event.`, DNS zapisi koje Resend pokaže), zatim u Cloudflareu postaviti `RESEND_API_KEY` (tajna) i `MAIL_FROM`.
4. **Lokalno:** datoteka `.dev.vars` s `SUPABASE_URL`, `SUPABASE_ANON_KEY` i `WORKER_TAJNA`, pa `npm install` i `npm run dev`.

## Adrese

- `/nadzorna`: eventi; administrator uređuje, agencija i klijent gledaju svoje (traži prijavu)
- `/nadzorna/agencije`: agencije, brendovi, pristupi (administrator)
- `/e/<slug>`: stranica eventa (microsite) s registracijom
- `/s/<token>`: osobna poveznica gosta
