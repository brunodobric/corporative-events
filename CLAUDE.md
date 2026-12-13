# Korporativni eventi: upute za rad na projektu

Ovu datoteku Claude Code učitava sam. Postavljanje je u `README.md`, ovdje su pravila rada i trenutno stanje.

## Projekt i vlasnik

Proizvod za organizatore korporativnih evenata: **pozivnice s potvrdom dolaska (RSVP)** i **registracija sudionika**. Ulaznice možda kasnije, ako ih klijenti budu trebali. Ime proizvoda i domena još nisu odabrani (privremeno ime u kodu: varijabla `IME_PROIZVODA`, Worker `corporative-events`).

- **Kupac:** event agencije (white-label) i tvrtke. **Naplata po eventu**, uplatom na račun (ponuda i virman, R1 račun s OIB-om kupca). Kartice (Stripe) zasad nema. Paketi (odluka 12. 12. 2026.): Start 590 € (pozivnica, landing s RSVP-om, osobni linkovi, izvoz), Event 1.490 € (+ microsite s agendom i govornicima, tri e-maila, dashboard s QR check-inom), Event + App 2.990 € (+ PWA, tek na zahtjev).
- **Tko što radi (odluka 12. 12. 2026.):** evente slaže **administrator** (Bruno), ne agencije same; ovo nije samoposlužni SaaS. Agencija (svi njezini eventi) i klijent (jedan event) dobivaju pristup **samo za pregled** gostiju, odgovora i izvoza. Pristup se daje po e-mailu (tablica `pristupi`), prijava je poveznicom na e-mail bez lozinke.
- **Adrese:** svi eventi su na jednoj platformi; event je na `/e/<slug>`. Kasnije poddomena ili domena klijenta preko Cloudflare for SaaS (custom hostnames: 100 uključeno, zatim 0,10 USD mjesečno po domeni, provjereno 12. 12. 2026.).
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
- `src/pages/e/[slug].astro`: microsite eventa (`components/Microsite.astro`, blokovi redom) s registracijom. `src/pages/s/[token].astro`: osobna poveznica gosta (odgovor, promjena prijave). Obje stranice nose brend eventa (`lib/brend.ts`: CSS varijable `--boja`, `--pozadina`, `--tekst`, `--font`, logo u zaglavlju).
- `src/pages/nadzorna/`: eventi (`index`), agencije s brendovima i pristupima (`agencije/`), event: gosti, filtri, izvoz CSV i pristup klijenta (`[id].astro`, `[id]/izvoz.csv.ts`), postavke i objava (`[id]/postavke`), uređivač blokova (`[id]/microsite`), dodatna pitanja za goste (`[id]/pitanja`, do 10, spremaju se u `eventi.pitanja`), uvoz gostiju (`[id]/uvoz`), pregled stranice i prije objave (`[id]/pregled`). Uloga je u `locals.admin` (RPC `je_admin`, middleware).
- `src/pages/prijava.astro` i `src/pages/auth/potvrda.ts`: prijava poveznicom (`signInWithOtp`, povratak s `code` ili `token_hash`) ili lozinkom. Javne registracije računa nema.
- Blokovi: `lib/blokovi.ts` (vrste `naslovna`, `tekst`, `detalji`, `agenda`, `govornici`, `faq`, `galerija`, `registracija`; tekstovi `{hr, en}`). Agenda, govornici, FAQ i galerija imaju listu `sadrzaj.stavke` (polja u `STAVKE`, najviše 40; migracija 004). Nova vrsta bloka: stavka u `VRSTE` i `POLJA` (i `STAVKE` za liste), prikaz u `Microsite.astro` i proširenje provjere u bazi.
- **Slike (`src/lib/slike.ts`):** učitavanje u uređivaču stranice (naslovna, govornici, galerija, više slika odjednom), Cloudflare R2 binding `SLIKE` (bucket `corporative-events-slike`, EU jurisdikcija), ključ `e/<event>/<uuid>.<nastavak>`, posluživanje na `/slike/<ključ>` (`pages/slike/[...kljuc].ts`). Do 5 MB, JPG/PNG/WebP/GIF provjereno po bajtovima. `sigurnaSlika` prihvaća https adrese i `/slike/...`. Obrisane slike ostaju u R2 (čišćenje još ne postoji).
- **Uvoz gostiju (`src/lib/uvoz.ts`, bez biblioteka):** CSV (razdjelnik `;`, `,` ili tab; UTF-8 ili Windows-1250), Excel `.xlsx` (ZIP raspakiran s `DecompressionStream`, prvi list) ili tablica zalijepljena iz Excela. Stupci se prepoznaju po naslovu (HR i EN), administrator ih može promijeniti; pregled prije spremanja, preskaču se postojeći, ponovljeni i neispravni e-mailovi. Stari `.xls` nije podržan. Uvoz ne šalje mailove.
- **QR check-in (migracija 005, `src/lib/qr.ts`, biblioteka `qrcode-generator`):** gost koji dolazi vidi QR kod na `/s/<token>`. QR sadrži `<SITE_URL>/nadzorna/ulaz/<checkin_kod>` (kod nije token, 12 hex znakova); skenira se običnom kamerom mobitela, prijavljena osoba koja vidi event (administrator, agencija, klijent) potvrđuje dolazak (`checkin_po_kodu`, `checkin_oznaci`, stupac `sudionici.dosao_at`). Kartica Ulaz (`[id]/ulaz`): brojke, traženje i ručna potvrda. Izvoz CSV ima stupac Došao.
- `src/lib/mail.ts`: Resend bez biblioteke (pojedinačno i skupno do 100 po pozivu, Idempotency-Key). `src/lib/turnstile.ts`: zaštita od botova.
- **E-mailovi gostima (migracija 003, `src/lib/mailovi.ts`, stranica `[id]/mailovi`):** pozivnica (gosti s popisa), podsjetnik (status `ceka`) i follow-up (status `dolazi`), svaki gostu najviše jednom (tablica `mailovi`, neuspjeli se ponavljaju). Mail nosi brend eventa i osobnu poveznicu `/s/<token>`; tokene daje samo `mail_primatelji` s tajnom. Tekstovi po eventu u `eventi.mail_tekstovi` (`{ime}`, `{event}`), Reply-To `eventi.odgovor_na`. Podsjetnik i follow-up zakazuju se (`podsjetnik_at`, `follow_up_at`), a šalje ih cron u `src/worker.ts` (`5 * * * *`, `mail_zakazani`, prozor 7 dana). Slanje gostima samo za objavljen event; proba ide administratoru. Poveznice u mailu: `SITE_URL`, inače `ADRESA_WORKERA` (u `wrangler.jsonc`). Potvrda registracije koristi isti predložak (`registracija`).

## Baza i migracije

- Migracije su u `supabase/migrations/NNN_ime.sql` i **Bruno ih pokreće ručno** u Supabase SQL Editoru. Claude nema pristup bazi. Nikad ne pretpostavljaj da je migracija pokrenuta. Svaka nova migracija se i nadodaje u `supabase/schema.sql`.
- **Pokrenuto u Supabaseu:** `001_osnova.sql` (10. 12. 2026.), tajna `worker_tajna` upisana i postavljena u Cloudflareu kao `WORKER_TAJNA`. `002_agencije_brend_blokovi.sql` (12. 12. 2026.), Bruno upisan kao administrator (račun napravljen u Supabaseu, prijava lozinkom). `003_mailovi.sql` (13. 12. 2026.); Resend domena `event.digitalnipartner.hr` potvrđena, `RESEND_API_KEY` i `MAIL_FROM` (`event@event.digitalnipartner.hr`) postavljeni u Cloudflareu.
- **Uloge (migracija 002):** `administratori` (upisuje se ručno, funkcija `je_admin()`) uređuju sve. `pristupi` (e-mail + agencija ili event, `vidi_event()`, `vidi_agenciju()`) daju samo čitanje evenata, gostiju i blokova. Stupac `sudionici.token` nije čitljiv preko API-ja nikome (dozvole po stupcima), pa u upitima nad `sudionici` uvijek navedi stupce, ne `*`.
- Sigurnost je u bazi: **RLS** na svim tablicama. Organizator radi izravno nad svojim redovima. Gosti nemaju pristup tablicama: sve ide kroz **SECURITY DEFINER funkcije** (`event_javno`, `event_registracija`, `sudionik_po_tokenu`, `sudionik_potvrdi_email`, `sudionik_odgovor`). `service_role` ključ se u aplikaciji ne koristi.
- Tablica `organizatori` iz 001 obrisana je u 002; podaci za račun su u `agencije`.
- `event_registracija` vraća token gosta, pa je zove samo Worker s tajnom `WORKER_TAJNA` (= `private_settings.worker_tajna`). Token gost dobiva samo e-mailom, a stranica ne otkriva je li e-mail već bio na popisu.
- **Objava nakon uplate:** gosti vide event tek kad je `eventi.allowed` uključen. Bruno ga uključuje u Postavkama eventa (kvačica „Objavljen“); okidač `eventi_guard` dopušta promjenu samo administratoru ili bez prijave (SQL Editor). Uređivanje i dodavanje gostiju rade i prije objave, a pregled stranice je pod `/nadzorna/<id>/pregled`.
- Kapacitet i rok prijave provjeravaju se u bazi, uz zaključavanje reda eventa.
- Nove funkcije: `set search_path = ''`, `revoke all ... from public, anon, authenticated` pa `grant` samo potrebnima. Nakon `drop function` ponovno dodijeli `grant` i pošalji `notify pgrst, 'reload schema'`.
- Migracije se mogu provjeriti na lokalnom Postgresu (uloge `anon`, `authenticated`, shema `auth` s `users` i `uid()`), bez pravog Supabasea.

## Okruženja i tajne

Cloudflare (Worker → Variables and Secrets): `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `WORKER_TAJNA`, `TURNSTILE_SITE_KEY`, `TURNSTILE_SECRET_KEY`, `RESEND_API_KEY`, `MAIL_FROM` (adresa na poddomeni `event.` potvrđenoj u Resendu, npr. `Pozivnice <pozivnice@event.domena.hr>`; ime pošiljatelja u mailu gostima je naziv brenda), `SITE_URL` (`https://event.digitalnipartner.hr`, custom domain Workera od 13. 12. 2026.; adresa za poveznice u mailovima i prijavi), `INDEKSIRANJE` (`da` tek s imenom i domenom proizvoda), `IME_PROIZVODA`. `wrangler.jsonc` ima `keep_vars: true`. Ključ `service_role` i lozinka baze ne idu u repozitorij ni u chat.

## Supabase Auth

Prijava poveznicom treba u Authentication → URL Configuration: Site URL (`https://event.digitalnipartner.hr`) i Redirect URLs s `<adresa>/auth/potvrda**`. Supabase zadano šalje mailove sa svog servera uz nisko ograničenje po satu; za stvarnu upotrebu postaviti vlastiti SMTP (Resend).

## SEO

Dok varijabla `INDEKSIRANJE` nije `da` (tek kad proizvod dobije ime i domenu), sve stranice imaju noindex, a `robots.txt` zabranjuje sve. Stranice za goste (`/e/`, `/s/`) i nadzorna ploča ostaju noindex i poslije. Sitemap, llms.txt, JSON-LD i OG slike dolaze s imenom i domenom.

## Stanje (prosinac 2026.)

Gotovo: kostur (Astro, Worker, middleware), migracija 001 (eventi, sudionici, funkcije za goste), migracija 002 (administrator, agencije, brendovi, pristupi, blokovi), microsite od blokova u brendu klijenta na HR i EN, stranica odgovora gosta, nadzorna ploča (agencije, brendovi, pristupi, postavke i objava eventa, uređivač blokova, pregled, gosti s filtrima, izvoz CSV), prijava poveznicom, e-mailovi gostima (pozivnica, podsjetnik, follow-up, cron, zapis poslanih; migracija 003). Provjereno lokalno (Postgres + PostgREST + lažni auth, Playwright), ne na pravom Supabaseu.

**Sljedeće (redoslijed dogovoren 12. 12. 2026.):**
1. E-mail: napravljeno (migracija 003 pokrenuta, Resend postavljen); proba na pravom Resendu i poveznice na event.digitalnipartner.hr rade (13. 12. 2026.). Mailovi su na početku završavali u spamu (nova domena); DMARC i ugled domene pratiti.
2. Uvoz popisa gostiju (CSV/Excel) i dodatna pitanja: napravljeno (13. 12. 2026.), bez migracije.
3. Blokovi za paket Event (agenda, govornici, FAQ, galerija) i slike u R2: napravljeno 13. 12. 2026. (migracija 004 i R2 bucket čekaju Brunu). QR check-in napravljen (migracija 005 čeka Brunu).
4. Domena klijenta (Cloudflare for SaaS), ime, domena i vizualni identitet platforme.
5. PWA, tek na zahtjev klijenta.
