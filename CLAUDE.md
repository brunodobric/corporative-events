# Korporativni eventi: upute za rad na projektu

Ovu datoteku Claude Code učitava sam. Postavljanje je u `README.md`, ovdje su pravila rada i trenutno stanje.

## Projekt i vlasnik

Proizvod za organizatore korporativnih evenata: **pozivnice s potvrdom dolaska (RSVP)** i **registracija sudionika**. Ulaznice možda kasnije, ako ih klijenti budu trebali. Ime proizvoda i domena još nisu odabrani (privremeno ime u kodu: varijabla `IME_PROIZVODA`, Worker `corporative-events`).

- **Kupac:** organizatori korporativnih evenata. **Naplata po eventu**, uplatom na račun (ponuda i virman, R1 račun s OIB-om kupca). Kartice (Stripe) zasad nema.
- **Gosti** se prijavljuju svojim e-mailom, bez lozinke i bez aplikacije: dobiju osobnu poveznicu `/s/<token>` (iz pozivnice ili e-mailom nakon registracije).
- **Jezici:** hrvatski i engleski za goste (`src/lib/i18n.ts`); organizator po eventu bira nudi li i engleski. Nadzorna ploča je zasad samo na hrvatskom.
- Vlasnik je Bruno (Hrvatska, Europe/Zagreb), kod piše Claude. **Bruno ne piše kod:** objasni što si napravio u dvije do tri rečenice i što on mora učiniti (npr. pokrenuti migraciju). Ne nagađaj o stvarima koje ne možeš provjeriti, reci to.
- S Brunom se razgovara na hrvatskom. Imena u kodu i komentari su na hrvatskom. Poruke commitova na hrvatskom.
- Kod je na početku kopiran iz Kuverte (repozitorij `brunodobric/MyWeddingInvite`) i razvija se **neovisno**. Kod iz Kuverte se preuzima kopiranjem kad zatreba, bez zajedničke biblioteke. Vizualni identitet Kuverte (burgundy, lan, zlatotisak, pečat) se ne prenosi.

## Pravila pisanja teksta

Vrijede pravila skilla **dp-pisanje-teksta**, prilagođena tvrtkama:
- Kratko i konkretno: tekst kaže što se dogodi, ne obećava osjećaj.
- Bez uskličnika u službenim tekstovima, **bez em dasha** (zarez, dvotočka ili nova rečenica), bez konstrukcije „nije samo X, nego Y“.
- Bez klišeja i praznih pojačivača (revolucionarno, vrhunsko, inovativno). Brojke i statistike se ne izmišljaju.
- Obraćanje s „vi“, poslovniji ton nego u Kuverti. Engleski tekst je britanski (organiser, colour).
- Cijene će stajati samo u jednoj datoteci u kodu. Sniženje uvijek uz najnižu cijenu u 30 dana prije sniženja.

## Stack i naredbe

TypeScript, **Astro 7** (SSR) na **Cloudflare Workers** (`@astrojs/cloudflare`, ulazna točka `src/worker.ts`), **Supabase** (Postgres, prijava organizatora; projekt `corporative-events`, regija eu-west-1). Bez frontend frameworka i bez Tailwinda: ručni CSS (`src/styles/global.css`, privremeni neutralni izgled).

```
npm install
npm run dev          # lokalno, treba .dev.vars (SUPABASE_URL, SUPABASE_ANON_KEY, WORKER_TAJNA)
npx astro check      # provjera tipova: mora biti 0 grešaka prije commita
npm run build
```

Važne datoteke:
- `src/middleware.ts`: Supabase klijent po zahtjevu (httpOnly kolačići), jezik (`?lang=`, kolačić `ce_jezik`, Accept-Language), zaštita `/nadzorna`, CSP i sigurnosna zaglavlja, noindex.
- `src/pages/e/[slug].astro`: javna registracija na event. `src/pages/s/[token].astro`: osobna poveznica gosta (odgovor, promjena prijave).
- `src/pages/nadzorna/`: popis evenata, novi event, gosti eventa i dodavanje na popis.
- `src/lib/mail.ts`: Resend bez biblioteke. `src/lib/turnstile.ts`: zaštita od botova.

## Baza i migracije

- Migracije su u `supabase/migrations/NNN_ime.sql` i **Bruno ih pokreće ručno** u Supabase SQL Editoru. Claude nema pristup bazi. Nikad ne pretpostavljaj da je migracija pokrenuta. Svaka nova migracija se i nadodaje u `supabase/schema.sql`.
- **Pokrenuto u Supabaseu:** `001_osnova.sql` (10. 12. 2026.), tajna `worker_tajna` upisana i postavljena u Cloudflareu kao `WORKER_TAJNA`.
- Sigurnost je u bazi: **RLS** na svim tablicama. Organizator radi izravno nad svojim redovima. Gosti nemaju pristup tablicama: sve ide kroz **SECURITY DEFINER funkcije** (`event_javno`, `event_registracija`, `sudionik_po_tokenu`, `sudionik_potvrdi_email`, `sudionik_odgovor`). `service_role` ključ se u aplikaciji ne koristi.
- `event_registracija` vraća token gosta, pa je zove samo Worker s tajnom `WORKER_TAJNA` (= `private_settings.worker_tajna`). Token gost dobiva samo e-mailom, a stranica ne otkriva je li e-mail već bio na popisu.
- **Otključavanje nakon uplate:** gosti vide event tek kad je `eventi.allowed` uključen. Uključuje ga Bruno u Table Editoru kad stigne uplata; okidač `eventi_guard` organizatoru ne dopušta promjenu (provjera se preskače kad nema prijavljenog korisnika). Uređivanje i dodavanje gostiju rade i prije uplate.
- Kapacitet i rok prijave provjeravaju se u bazi, uz zaključavanje reda eventa.
- Nove funkcije: `set search_path = ''`, `revoke all ... from public, anon, authenticated` pa `grant` samo potrebnima. Nakon `drop function` ponovno dodijeli `grant` i pošalji `notify pgrst, 'reload schema'`.
- Migracije se mogu provjeriti na lokalnom Postgresu (uloge `anon`, `authenticated`, shema `auth` s `users` i `uid()`), bez pravog Supabasea.

## Okruženja i tajne

Cloudflare (Worker → Variables and Secrets): `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `WORKER_TAJNA`, `TURNSTILE_SITE_KEY`, `TURNSTILE_SECRET_KEY`, `RESEND_API_KEY`, `MAIL_FROM`, `SITE_URL` (kad bude domene), `IME_PROIZVODA`. `wrangler.jsonc` ima `keep_vars: true`. Ključ `service_role` i lozinka baze ne idu u repozitorij ni u chat.

## SEO

Dok nema `SITE_URL`, sve stranice imaju noindex, a `robots.txt` zabranjuje sve. Stranice za goste (`/e/`, `/s/`) i nadzorna ploča ostaju noindex i poslije. Sitemap, llms.txt, JSON-LD i OG slike dolaze s imenom i domenom.

## Stanje (prosinac 2026.)

Gotovo: kostur (Astro, Worker, middleware, prijava i registracija organizatora), migracija 001 (organizatori, eventi, sudionici, funkcije za goste), stranica registracije i stranica odgovora gosta na HR i EN, osnovna nadzorna ploča.

**Sljedeće:**
1. Uređivanje eventa (opis, mjesto, kraj, kapacitet, rok, registracija, pitanja, engleski tekstovi).
2. Slanje pozivnica e-poštom (Resend, domena za slanje), uvoz popisa gostiju (CSV), izvoz odgovora.
3. Podaci tvrtke organizatora (`organizatori`) i ponuda za uplatu, R1 račun.
4. Ime, domena i vizualni identitet.
5. Ulaznice (QR na ulazu), ako ih klijenti budu trebali.
