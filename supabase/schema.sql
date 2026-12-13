-- Zbirna slika sheme: sve migracije redom. Svaka nova migracija nadodaje se i ovdje.

-- 001_osnova.sql: početna shema (organizatori, eventi, sudionici) i funkcije za goste.
-- Pokreni jednom u Supabase SQL Editoru, pa postavi tajnu za Worker (upute na dnu datoteke).
--
-- Model:
--   organizatori  profil tvrtke organizatora (za R1 račun), jedan red po računu (auth.users)
--   eventi        eventi organizatora; gosti ih vide tek kad je `allowed` uključen (nakon uplate)
--   sudionici     pozvani i registrirani gosti; svaki ima osobni token za poveznicu iz e-maila
--
-- Sigurnost: RLS na svim tablicama. Organizator radi izravno nad svojim redovima.
-- Gosti nemaju račun i ne čitaju tablice: sve što rade ide kroz SECURITY DEFINER funkcije.
-- Funkcije koje vraćaju token (registracija) zove samo Worker, s tajnom iz private_settings.

-- ---------------------------------------------------------------------------
-- Pomoćno
-- ---------------------------------------------------------------------------

-- Tajne koje znaju samo baza i Worker. Bez ikakvih dozvola za API.
create table if not exists public.private_settings (
  kljuc text primary key,
  vrijednost text not null
);
alter table public.private_settings enable row level security;
revoke all on public.private_settings from anon, authenticated;

create or replace function public.novi_token()
returns text
language sql
volatile
set search_path = ''
as $$
  select replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
$$;

create or replace function public.postavi_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Organizatori
-- ---------------------------------------------------------------------------

create table if not exists public.organizatori (
  id uuid primary key references auth.users (id) on delete cascade default auth.uid(),
  tvrtka text not null default '' check (char_length(tvrtka) <= 200),
  oib text not null default '' check (oib ~ '^([0-9]{11})?$'),
  adresa text not null default '' check (char_length(adresa) <= 300),
  kontakt_ime text not null default '' check (char_length(kontakt_ime) <= 120),
  telefon text not null default '' check (char_length(telefon) <= 40),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.organizatori enable row level security;

drop trigger if exists organizatori_updated_at on public.organizatori;
create trigger organizatori_updated_at before update on public.organizatori
  for each row execute function public.postavi_updated_at();

drop policy if exists organizatori_svoj on public.organizatori;
create policy organizatori_svoj on public.organizatori
  for all to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Eventi
-- ---------------------------------------------------------------------------

create table if not exists public.eventi (
  id uuid primary key default gen_random_uuid(),
  organizator_id uuid not null references auth.users (id) on delete cascade default auth.uid(),
  -- Javna adresa: /e/<slug>
  slug text not null unique check (slug ~ '^[a-z0-9]([a-z0-9-]{1,58}[a-z0-9])$'),
  naziv text not null check (char_length(naziv) between 1 and 200),
  naziv_en text not null default '' check (char_length(naziv_en) <= 200),
  opis text not null default '' check (char_length(opis) <= 5000),
  opis_en text not null default '' check (char_length(opis_en) <= 5000),
  -- Jezici koje gosti mogu birati. Prvi je zadani.
  jezici text[] not null default array['hr'] check (cardinality(jezici) between 1 and 2 and jezici <@ array['hr', 'en']),
  pocetak timestamptz,
  kraj timestamptz,
  mjesto text not null default '' check (char_length(mjesto) <= 200),
  adresa text not null default '' check (char_length(adresa) <= 300),
  -- Javna registracija preko /e/<slug>. Pozvani (popis organizatora) uvijek mogu odgovoriti.
  registracija_otvorena boolean not null default false,
  kapacitet integer check (kapacitet is null or kapacitet > 0),
  rok_prijave timestamptz,
  -- Dodatna pitanja za goste, npr.
  -- [{"id":"prehrana","tip":"tekst|izbor|da_ne","pitanje":{"hr":"…","en":"…"},"opcije":[{"hr":"…","en":"…"}],"obavezno":false}]
  pitanja jsonb not null default '[]'
    check (jsonb_typeof(pitanja) = 'array' and jsonb_array_length(pitanja) <= 10 and char_length(pitanja::text) <= 10000),
  -- Otključano nakon uplate (virman). Uključuje ga Bruno u Table Editoru; organizator ga ne može mijenjati.
  allowed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (kraj is null or pocetak is null or kraj >= pocetak)
);
alter table public.eventi enable row level security;
create index if not exists eventi_organizator on public.eventi (organizator_id);

drop trigger if exists eventi_updated_at on public.eventi;
create trigger eventi_updated_at before update on public.eventi
  for each row execute function public.postavi_updated_at();

-- Organizator ne može sam otključati event ni prebaciti ga drugom računu.
-- Bez prijavljenog korisnika (SQL Editor, Table Editor) provjera se preskače.
create or replace function public.eventi_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.allowed := false;
    new.organizator_id := auth.uid();
  else
    new.allowed := old.allowed;
    new.organizator_id := old.organizator_id;
  end if;
  return new;
end;
$$;

drop trigger if exists eventi_guard on public.eventi;
create trigger eventi_guard before insert or update on public.eventi
  for each row execute function public.eventi_guard();

drop policy if exists eventi_svoji on public.eventi;
create policy eventi_svoji on public.eventi
  for all to authenticated
  using (organizator_id = (select auth.uid()))
  with check (organizator_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Sudionici
-- ---------------------------------------------------------------------------

create table if not exists public.sudionici (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.eventi (id) on delete cascade,
  email text not null check (char_length(email) <= 254 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  ime text not null default '' check (char_length(ime) <= 100),
  prezime text not null default '' check (char_length(prezime) <= 100),
  tvrtka text not null default '' check (char_length(tvrtka) <= 200),
  jezik text not null default 'hr' check (jezik in ('hr', 'en')),
  -- pozivnica: organizator ga je dodao na popis; registracija: prijavio se sam preko /e/<slug>
  izvor text not null default 'pozivnica' check (izvor in ('pozivnica', 'registracija')),
  status text not null default 'ceka' check (status in ('ceka', 'dolazi', 'ne_dolazi')),
  odgovori jsonb not null default '{}'
    check (jsonb_typeof(odgovori) = 'object' and char_length(odgovori::text) <= 10000),
  napomena text not null default '' check (char_length(napomena) <= 1000),
  -- Osobna poveznica gosta: /s/<token>. Šalje se samo na njegov e-mail.
  token text not null unique default public.novi_token(),
  email_potvrden_at timestamptz,
  odgovoreno_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.sudionici enable row level security;
create unique index if not exists sudionici_event_email on public.sudionici (event_id, lower(email));

drop trigger if exists sudionici_updated_at on public.sudionici;
create trigger sudionici_updated_at before update on public.sudionici
  for each row execute function public.postavi_updated_at();

drop policy if exists sudionici_organizator on public.sudionici;
create policy sudionici_organizator on public.sudionici
  for all to authenticated
  using (exists (select 1 from public.eventi e where e.id = event_id and e.organizator_id = (select auth.uid())))
  with check (exists (select 1 from public.eventi e where e.id = event_id and e.organizator_id = (select auth.uid())));

-- ---------------------------------------------------------------------------
-- Dozvole za tablice: samo prijavljeni organizatori (RLS određuje redove). Gosti (anon) ništa.
-- ---------------------------------------------------------------------------

revoke all on public.organizatori, public.eventi, public.sudionici from anon;
grant select, insert, update, delete on public.organizatori, public.eventi, public.sudionici to authenticated;

-- ---------------------------------------------------------------------------
-- Funkcije za goste
-- ---------------------------------------------------------------------------

-- Javni podaci eventa koji su gostu potrebni (bez organizatora i bez popisa gostiju).
create or replace function public.event_podaci(e public.eventi)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'slug', e.slug,
    'naziv', e.naziv,
    'naziv_en', e.naziv_en,
    'opis', e.opis,
    'opis_en', e.opis_en,
    'jezici', to_jsonb(e.jezici),
    'pocetak', e.pocetak,
    'kraj', e.kraj,
    'mjesto', e.mjesto,
    'adresa', e.adresa,
    'pitanja', e.pitanja,
    'registracija_otvorena', e.registracija_otvorena,
    'rok_prijave', e.rok_prijave,
    'rok_prosao', e.rok_prijave is not null and e.rok_prijave < now(),
    'popunjeno', e.kapacitet is not null
      and (select count(*) from public.sudionici s where s.event_id = e.id and s.status = 'dolazi') >= e.kapacitet
  );
$$;

-- Stranica /e/<slug>: podaci eventa za javnu registraciju. Null ako event ne postoji ili nije otključan.
create or replace function public.event_javno(p_slug text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select public.event_podaci(e) from public.eventi e where e.slug = p_slug and e.allowed;
$$;

-- Javna registracija. Zove je samo Worker (p_tajna), jer vraća token koji Worker šalje gostu e-mailom.
-- Ako je e-mail već na popisu (pozvan ili već prijavljen), postojeći red se ne mijenja: vraća se
-- njegov token, pa gost dobiva poveznicu i tamo odgovara. Rezultat: {token, jezik, novi} ili {greska}.
create or replace function public.event_registracija(
  p_tajna text,
  p_slug text,
  p_email text,
  p_ime text,
  p_prezime text,
  p_tvrtka text,
  p_jezik text,
  p_odgovori jsonb
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_event public.eventi;
  v_postojeci public.sudionici;
  v_dolazi integer;
  v_token text;
  v_jezik text;
  v_email text := lower(trim(p_email));
begin
  if p_tajna is null or p_tajna = '' or p_tajna is distinct from
     (select vrijednost from public.private_settings where kljuc = 'worker_tajna') then
    raise exception 'nedozvoljeno' using errcode = '42501';
  end if;

  -- Zaključavanje reda eventa: dvije istovremene prijave ne mogu prijeći kapacitet.
  select * into v_event from public.eventi where slug = p_slug and allowed for update;
  if not found then
    return jsonb_build_object('greska', 'nema_eventa');
  end if;

  select * into v_postojeci from public.sudionici where event_id = v_event.id and lower(email) = v_email;
  if found then
    return jsonb_build_object('token', v_postojeci.token, 'jezik', v_postojeci.jezik, 'novi', false);
  end if;

  if not v_event.registracija_otvorena then
    return jsonb_build_object('greska', 'zatvoreno');
  end if;
  if v_event.rok_prijave is not null and v_event.rok_prijave < now() then
    return jsonb_build_object('greska', 'rok');
  end if;
  if v_event.kapacitet is not null then
    select count(*) into v_dolazi from public.sudionici where event_id = v_event.id and status = 'dolazi';
    if v_dolazi >= v_event.kapacitet then
      return jsonb_build_object('greska', 'popunjeno');
    end if;
  end if;

  insert into public.sudionici (event_id, email, ime, prezime, tvrtka, jezik, izvor, status, odgovori, odgovoreno_at)
  values (
    v_event.id, v_email, coalesce(trim(p_ime), ''), coalesce(trim(p_prezime), ''), coalesce(trim(p_tvrtka), ''),
    case when p_jezik in ('hr', 'en') then p_jezik else v_event.jezici[1] end,
    'registracija', 'dolazi', coalesce(p_odgovori, '{}'::jsonb), now()
  )
  returning token, jezik into v_token, v_jezik;

  return jsonb_build_object('token', v_token, 'jezik', v_jezik, 'novi', true);
end;
$$;

-- Stranica /s/<token>: gost i njegov event. Null ako token ne postoji ili event nije otključan.
create or replace function public.sudionik_po_tokenu(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'sudionik', jsonb_build_object(
      'email', s.email,
      'ime', s.ime,
      'prezime', s.prezime,
      'tvrtka', s.tvrtka,
      'jezik', s.jezik,
      'status', s.status,
      'odgovori', s.odgovori,
      'napomena', s.napomena,
      'email_potvrden', s.email_potvrden_at is not null
    ),
    'event', public.event_podaci(e)
  )
  from public.sudionici s
  join public.eventi e on e.id = s.event_id
  where s.token = p_token and char_length(p_token) = 64 and e.allowed;
$$;

-- Otvaranje osobne poveznice iz e-maila potvrđuje da adresa pripada gostu.
create or replace function public.sudionik_potvrdi_email(p_token text)
returns boolean
language sql
volatile
security definer
set search_path = ''
as $$
  update public.sudionici s
     set email_potvrden_at = now()
    from public.eventi e
   where s.token = p_token and char_length(p_token) = 64
     and e.id = s.event_id and e.allowed
     and s.email_potvrden_at is null
  returning true;
$$;

-- Odgovor gosta (dolazi / ne dolazi, podaci i odgovori na pitanja).
-- Rezultat: {ok:true} ili {greska: 'nema'|'rok'|'popunjeno'|'status'}.
create or replace function public.sudionik_odgovor(
  p_token text,
  p_status text,
  p_ime text,
  p_prezime text,
  p_tvrtka text,
  p_jezik text,
  p_odgovori jsonb,
  p_napomena text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_s public.sudionici;
  v_event public.eventi;
  v_dolazi integer;
begin
  if p_status not in ('dolazi', 'ne_dolazi') then
    return jsonb_build_object('greska', 'status');
  end if;

  select s.* into v_s from public.sudionici s where s.token = p_token and char_length(p_token) = 64;
  if not found then
    return jsonb_build_object('greska', 'nema');
  end if;
  select * into v_event from public.eventi where id = v_s.event_id and allowed for update;
  if not found then
    return jsonb_build_object('greska', 'nema');
  end if;

  if v_event.rok_prijave is not null and v_event.rok_prijave < now() then
    return jsonb_build_object('greska', 'rok');
  end if;
  if p_status = 'dolazi' and v_s.status <> 'dolazi' and v_event.kapacitet is not null then
    select count(*) into v_dolazi from public.sudionici where event_id = v_event.id and status = 'dolazi';
    if v_dolazi >= v_event.kapacitet then
      return jsonb_build_object('greska', 'popunjeno');
    end if;
  end if;

  update public.sudionici
     set status = p_status,
         ime = coalesce(trim(p_ime), ime),
         prezime = coalesce(trim(p_prezime), prezime),
         tvrtka = coalesce(trim(p_tvrtka), tvrtka),
         jezik = case when p_jezik in ('hr', 'en') then p_jezik else jezik end,
         odgovori = coalesce(p_odgovori, odgovori),
         napomena = coalesce(trim(p_napomena), napomena),
         odgovoreno_at = now(),
         email_potvrden_at = coalesce(email_potvrden_at, now())
   where id = v_s.id;

  return jsonb_build_object('ok', true);
end;
$$;

-- Dozvole za funkcije: zadano ih nitko ne smije zvati, pa otvaramo samo one za goste.
revoke all on function
  public.novi_token(),
  public.event_podaci(public.eventi),
  public.event_javno(text),
  public.event_registracija(text, text, text, text, text, text, text, jsonb),
  public.sudionik_po_tokenu(text),
  public.sudionik_potvrdi_email(text),
  public.sudionik_odgovor(text, text, text, text, text, text, jsonb, text),
  public.eventi_guard(),
  public.postavi_updated_at()
from public, anon, authenticated;

-- Zadana vrijednost stupca sudionici.token zove novi_token() s pravima korisnika koji upisuje red.
grant execute on function public.novi_token() to authenticated;
grant execute on function
  public.event_javno(text),
  public.event_registracija(text, text, text, text, text, text, text, jsonb),
  public.sudionik_po_tokenu(text),
  public.sudionik_potvrdi_email(text),
  public.sudionik_odgovor(text, text, text, text, text, text, jsonb, text)
to anon, authenticated;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Nakon pokretanja (jednom, ručno): tajna za Worker. Ista vrijednost ide u Cloudflare kao WORKER_TAJNA.
-- Dugi nasumični niz, npr. iz upravitelja lozinki. Ne upisuj je u repozitorij ni u chat.
--
--   insert into public.private_settings (kljuc, vrijednost) values ('worker_tajna', '<dugi nasumični niz>')
--   on conflict (kljuc) do update set vrijednost = excluded.vrijednost;
-- ---------------------------------------------------------------------------


-- 002_agencije_brend_blokovi.sql: agencije, brendovi, pristupi za pregled i microsite od blokova.
-- Pokreni jednom u Supabase SQL Editoru, pa se upiši kao administrator (naredba na dnu datoteke).
--
-- Model (odluka 12. 12. 2026.): evente slaže administrator (Bruno). Agencija i njezin klijent
-- dobivaju pristup samo za pregled gostiju, odgovora i check-ina, preko pozivnice e-poštom.
--
--   administratori  računi koji uređuju sve (upisuje se ručno)
--   agencije        kupci (event agencije), s podacima za R1 račun
--   brendovi        logo, boje i font; agencije ili klijenta agencije
--   pristupi        tko smije gledati: e-mail + agencija (svi njezini eventi) ili jedan event
--   blokovi         sadržaj microsita eventa, redom (naslovna, tekst, detalji, registracija)

-- ---------------------------------------------------------------------------
-- Administratori
-- ---------------------------------------------------------------------------

create table if not exists public.administratori (
  user_id uuid primary key references auth.users (id) on delete cascade
);
alter table public.administratori enable row level security;
revoke all on public.administratori from anon, authenticated;

create or replace function public.je_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.administratori where user_id = auth.uid());
$$;

-- E-mail prijavljenog korisnika (potvrđen pri prijavi), malim slovima.
create or replace function public.moj_email()
returns text
language sql
stable
set search_path = ''
as $$
  select lower(coalesce(auth.jwt() ->> 'email', ''));
$$;

-- ---------------------------------------------------------------------------
-- Agencije
-- ---------------------------------------------------------------------------

create table if not exists public.agencije (
  id uuid primary key default gen_random_uuid(),
  naziv text not null check (char_length(naziv) between 1 and 200),
  oib text not null default '' check (oib ~ '^([0-9]{11})?$'),
  adresa text not null default '' check (char_length(adresa) <= 300),
  kontakt_ime text not null default '' check (char_length(kontakt_ime) <= 120),
  kontakt_email text not null default '' check (char_length(kontakt_email) <= 254),
  telefon text not null default '' check (char_length(telefon) <= 40),
  napomena text not null default '' check (char_length(napomena) <= 2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.agencije enable row level security;

drop trigger if exists agencije_updated_at on public.agencije;
create trigger agencije_updated_at before update on public.agencije
  for each row execute function public.postavi_updated_at();

-- ---------------------------------------------------------------------------
-- Brendovi
-- ---------------------------------------------------------------------------

create table if not exists public.brendovi (
  id uuid primary key default gen_random_uuid(),
  -- Brend agencije ili njezina klijenta. Bez agencije: izravni klijent.
  agencija_id uuid references public.agencije (id) on delete cascade,
  naziv text not null check (char_length(naziv) between 1 and 200),
  logo_url text not null default '' check (logo_url = '' or (logo_url ~ '^https://' and char_length(logo_url) <= 1000)),
  boja_primarna text not null default '#1f3a5f' check (boja_primarna ~ '^#[0-9a-fA-F]{6}$'),
  boja_pozadina text not null default '#f6f7f9' check (boja_pozadina ~ '^#[0-9a-fA-F]{6}$'),
  boja_tekst text not null default '#1a1d21' check (boja_tekst ~ '^#[0-9a-fA-F]{6}$'),
  font text not null default 'sans' check (font in ('sans', 'serif', 'mono')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.brendovi enable row level security;
create index if not exists brendovi_agencija on public.brendovi (agencija_id);

drop trigger if exists brendovi_updated_at on public.brendovi;
create trigger brendovi_updated_at before update on public.brendovi
  for each row execute function public.postavi_updated_at();

-- ---------------------------------------------------------------------------
-- Eventi: agencija i brend
-- ---------------------------------------------------------------------------

alter table public.eventi add column if not exists agencija_id uuid references public.agencije (id) on delete set null;
alter table public.eventi add column if not exists brend_id uuid references public.brendovi (id) on delete set null;
alter table public.eventi alter column organizator_id drop not null;
create index if not exists eventi_agencija on public.eventi (agencija_id);

-- Tablica organizatori iz 001 se ne koristi: podaci za račun su sada u agencijama.
drop table if exists public.organizatori;

-- ---------------------------------------------------------------------------
-- Pristupi (pregled za agenciju ili klijenta)
-- ---------------------------------------------------------------------------

create table if not exists public.pristupi (
  id uuid primary key default gen_random_uuid(),
  email text not null check (char_length(email) <= 254 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  -- Točno jedno od dvoje: agencija (svi njezini eventi) ili jedan event (klijent).
  agencija_id uuid references public.agencije (id) on delete cascade,
  event_id uuid references public.eventi (id) on delete cascade,
  ime text not null default '' check (char_length(ime) <= 120),
  vrijedi_do timestamptz,
  created_at timestamptz not null default now(),
  check ((agencija_id is null) <> (event_id is null))
);
alter table public.pristupi enable row level security;
create unique index if not exists pristupi_agencija_email on public.pristupi (agencija_id, lower(email)) where agencija_id is not null;
create unique index if not exists pristupi_event_email on public.pristupi (event_id, lower(email)) where event_id is not null;
create index if not exists pristupi_email on public.pristupi (lower(email));

-- Smije li prijavljeni korisnik gledati event (administrator ili važeći pristup).
create or replace function public.vidi_event(p_event_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.je_admin() or exists (
    select 1
      from public.pristupi p
      join public.eventi e on e.id = p_event_id
     where lower(p.email) = public.moj_email()
       and public.moj_email() <> ''
       and (p.event_id = e.id or (p.agencija_id is not null and p.agencija_id = e.agencija_id))
       and (p.vrijedi_do is null or p.vrijedi_do > now())
  );
$$;

create or replace function public.vidi_agenciju(p_agencija_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.je_admin() or exists (
    select 1 from public.pristupi p
     where p.agencija_id = p_agencija_id
       and lower(p.email) = public.moj_email()
       and public.moj_email() <> ''
       and (p.vrijedi_do is null or p.vrijedi_do > now())
  );
$$;

-- ---------------------------------------------------------------------------
-- Blokovi microsita
-- ---------------------------------------------------------------------------

create table if not exists public.blokovi (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.eventi (id) on delete cascade,
  vrsta text not null check (vrsta in ('naslovna', 'tekst', 'detalji', 'registracija')),
  redoslijed integer not null default 0,
  vidljiv boolean not null default true,
  -- Sadržaj po vrsti, tekstovi po jeziku, npr. {"naslov":{"hr":"…","en":"…"},"slika_url":"https://…"}
  sadrzaj jsonb not null default '{}'
    check (jsonb_typeof(sadrzaj) = 'object' and char_length(sadrzaj::text) <= 20000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.blokovi enable row level security;
create index if not exists blokovi_event on public.blokovi (event_id, redoslijed);

drop trigger if exists blokovi_updated_at on public.blokovi;
create trigger blokovi_updated_at before update on public.blokovi
  for each row execute function public.postavi_updated_at();

-- ---------------------------------------------------------------------------
-- Pravila pristupa (RLS)
-- Administrator uređuje sve. Agencija i klijent samo čitaju ono za što imaju pristup.
-- ---------------------------------------------------------------------------

drop policy if exists eventi_svoji on public.eventi;
drop policy if exists eventi_admin on public.eventi;
drop policy if exists eventi_pregled on public.eventi;
create policy eventi_admin on public.eventi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy eventi_pregled on public.eventi for select to authenticated
  using (public.vidi_event(id));

drop policy if exists sudionici_organizator on public.sudionici;
drop policy if exists sudionici_admin on public.sudionici;
drop policy if exists sudionici_pregled on public.sudionici;
create policy sudionici_admin on public.sudionici for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy sudionici_pregled on public.sudionici for select to authenticated
  using (public.vidi_event(event_id));

drop policy if exists agencije_admin on public.agencije;
drop policy if exists agencije_pregled on public.agencije;
create policy agencije_admin on public.agencije for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy agencije_pregled on public.agencije for select to authenticated
  using (public.vidi_agenciju(id));

drop policy if exists brendovi_admin on public.brendovi;
create policy brendovi_admin on public.brendovi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));

drop policy if exists pristupi_admin on public.pristupi;
drop policy if exists pristupi_svoji on public.pristupi;
create policy pristupi_admin on public.pristupi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy pristupi_svoji on public.pristupi for select to authenticated
  using (lower(email) = (select public.moj_email()) and (select public.moj_email()) <> '');

drop policy if exists blokovi_admin on public.blokovi;
drop policy if exists blokovi_pregled on public.blokovi;
create policy blokovi_admin on public.blokovi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy blokovi_pregled on public.blokovi for select to authenticated
  using (public.vidi_event(event_id));

-- Otključavanje (allowed) i dalje samo administrator ili SQL Editor.
create or replace function public.eventi_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null or public.je_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.allowed := false;
  else
    new.allowed := old.allowed;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Dozvole za tablice
-- ---------------------------------------------------------------------------

revoke all on public.agencije, public.brendovi, public.pristupi, public.blokovi from anon;
grant select, insert, update, delete on public.agencije, public.brendovi, public.pristupi, public.blokovi to authenticated;

-- Token gosta (osobna poveznica) ne smije vidjeti nitko preko API-ja: agencija ili klijent bi se
-- inače mogli predstaviti kao gost. Pozivnice s tokenom šalje Worker preko funkcije s tajnom.
revoke select on public.sudionici from authenticated;
grant select (id, event_id, email, ime, prezime, tvrtka, jezik, izvor, status, odgovori, napomena,
              email_potvrden_at, odgovoreno_at, created_at, updated_at)
  on public.sudionici to authenticated;

-- ---------------------------------------------------------------------------
-- Javni podaci za goste: brend i blokovi
-- ---------------------------------------------------------------------------

create or replace function public.brend_podaci(p_brend_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'naziv', b.naziv,
    'logo_url', b.logo_url,
    'boja_primarna', b.boja_primarna,
    'boja_pozadina', b.boja_pozadina,
    'boja_tekst', b.boja_tekst,
    'font', b.font
  )
  from public.brendovi b where b.id = p_brend_id;
$$;

create or replace function public.event_podaci(e public.eventi)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'slug', e.slug,
    'naziv', e.naziv,
    'naziv_en', e.naziv_en,
    'opis', e.opis,
    'opis_en', e.opis_en,
    'jezici', to_jsonb(e.jezici),
    'pocetak', e.pocetak,
    'kraj', e.kraj,
    'mjesto', e.mjesto,
    'adresa', e.adresa,
    'pitanja', e.pitanja,
    'registracija_otvorena', e.registracija_otvorena,
    'rok_prijave', e.rok_prijave,
    'rok_prosao', e.rok_prijave is not null and e.rok_prijave < now(),
    'popunjeno', e.kapacitet is not null
      and (select count(*) from public.sudionici s where s.event_id = e.id and s.status = 'dolazi') >= e.kapacitet,
    'brend', public.brend_podaci(e.brend_id)
  );
$$;

-- Microsite: podaci eventa i vidljivi blokovi redom.
create or replace function public.event_javno(p_slug text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select public.event_podaci(e) || jsonb_build_object(
    'blokovi', coalesce((
      select jsonb_agg(jsonb_build_object('vrsta', b.vrsta, 'sadrzaj', b.sadrzaj) order by b.redoslijed, b.created_at)
        from public.blokovi b where b.event_id = e.id and b.vidljiv
    ), '[]'::jsonb)
  )
  from public.eventi e where e.slug = p_slug and e.allowed;
$$;

-- ---------------------------------------------------------------------------
-- Dozvole za funkcije
-- ---------------------------------------------------------------------------

revoke all on function
  public.je_admin(),
  public.moj_email(),
  public.vidi_event(uuid),
  public.vidi_agenciju(uuid),
  public.brend_podaci(uuid),
  public.event_podaci(public.eventi),
  public.event_javno(text),
  public.eventi_guard()
from public, anon, authenticated;

grant execute on function public.je_admin(), public.moj_email(), public.vidi_event(uuid), public.vidi_agenciju(uuid) to authenticated;
grant execute on function public.event_javno(text) to anon, authenticated;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Nakon pokretanja (jednom, ručno): upiši svoj račun kao administratora.
-- Račun mora postojati (prijava ili registracija na stranici). Zamijeni e-mail svojim.
--
--   insert into public.administratori (user_id)
--   select id from auth.users where lower(email) = lower('vas@email.hr')
--   on conflict do nothing;
-- ---------------------------------------------------------------------------

-- ===========================================================================
-- 003_mailovi.sql
-- ===========================================================================
-- 003_mailovi.sql: e-mailovi gostima (pozivnica, podsjetnik, follow-up) i zapis poslanih.
-- Pokreni jednom u Supabase SQL Editoru.
--
-- Mailove šalje Worker (Resend). Osobnu poveznicu gosta (token) vidi samo Worker, preko funkcija
-- s tajnom (private_settings.worker_tajna), kao i kod registracije.
--
--   eventi.mail_tekstovi        naslov i uvod po vrsti maila i jeziku (prazno = zadani tekst iz koda)
--   eventi.podsjetnik_at        kada poslati podsjetnik onima koji nisu odgovorili (cron)
--   eventi.follow_up_at         kada poslati follow-up onima koji su došli ili potvrdili dolazak (cron)
--   mailovi                     svaki poslani (ili neuspjeli) mail, najviše jedan po gostu i vrsti

alter table public.eventi add column if not exists mail_tekstovi jsonb not null default '{}'
  check (jsonb_typeof(mail_tekstovi) = 'object' and char_length(mail_tekstovi::text) <= 20000);
alter table public.eventi add column if not exists podsjetnik_at timestamptz;
alter table public.eventi add column if not exists follow_up_at timestamptz;
alter table public.eventi add column if not exists odgovor_na text not null default ''
  check (odgovor_na = '' or (char_length(odgovor_na) <= 254 and odgovor_na ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'));

create table if not exists public.mailovi (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.eventi (id) on delete cascade,
  sudionik_id uuid not null references public.sudionici (id) on delete cascade,
  vrsta text not null check (vrsta in ('pozivnica', 'podsjetnik', 'follow_up')),
  resend_id text not null default '',
  greska text not null default '' check (char_length(greska) <= 500),
  poslano_at timestamptz not null default now()
);
alter table public.mailovi enable row level security;
create unique index if not exists mailovi_sudionik_vrsta on public.mailovi (sudionik_id, vrsta);
create index if not exists mailovi_event on public.mailovi (event_id, vrsta);

drop policy if exists mailovi_admin on public.mailovi;
drop policy if exists mailovi_pregled on public.mailovi;
create policy mailovi_admin on public.mailovi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy mailovi_pregled on public.mailovi for select to authenticated
  using (public.vidi_event(event_id));

revoke all on public.mailovi from anon;
grant select, delete on public.mailovi to authenticated;

-- ---------------------------------------------------------------------------
-- Funkcije za Worker (s tajnom)
-- ---------------------------------------------------------------------------

create or replace function public.provjeri_tajnu(p_tajna text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if p_tajna is null or p_tajna = '' or p_tajna is distinct from
     (select vrijednost from public.private_settings where kljuc = 'worker_tajna') then
    raise exception 'nedozvoljeno' using errcode = '42501';
  end if;
end;
$$;

-- Primatelji maila za event: gosti koji tu vrstu još nisu dobili.
--   pozivnica   svi s popisa (izvor pozivnica)
--   podsjetnik  oni koji još nisu odgovorili (status ceka)
--   follow_up   oni koji su potvrdili dolazak
-- Rezultat: [{id, email, ime, prezime, jezik, token}], najviše p_limit.
create or replace function public.mail_primatelji(p_tajna text, p_event_id uuid, p_vrsta text, p_limit integer default 500)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.provjeri_tajnu(p_tajna);
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'email', s.email, 'ime', s.ime, 'prezime', s.prezime, 'jezik', s.jezik, 'token', s.token))
      from (
        select s.* from public.sudionici s
         where s.event_id = p_event_id
           and case p_vrsta
                 when 'pozivnica' then s.izvor = 'pozivnica'
                 when 'podsjetnik' then s.status = 'ceka'
                 when 'follow_up' then s.status = 'dolazi'
                 else false
               end
           and not exists (select 1 from public.mailovi m where m.sudionik_id = s.id and m.vrsta = p_vrsta and m.greska = '')
         order by s.created_at
         limit greatest(1, least(p_limit, 1000))
      ) s
  ), '[]'::jsonb);
end;
$$;

-- Zapis poslanih mailova, jednim pozivom za cijelu skupinu (Worker ima ograničen broj zahtjeva).
-- p_zapisi: [{sudionik_id, resend_id, greska}]. Neuspjeli se može ponoviti (greska se prepiše uspjehom).
create or replace function public.mail_zabiljezi(p_tajna text, p_vrsta text, p_zapisi jsonb)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform public.provjeri_tajnu(p_tajna);
  if p_vrsta not in ('pozivnica', 'podsjetnik', 'follow_up') or jsonb_typeof(p_zapisi) <> 'array' then
    raise exception 'neispravni podaci' using errcode = '22023';
  end if;
  insert into public.mailovi (event_id, sudionik_id, vrsta, resend_id, greska)
  select s.event_id, s.id, p_vrsta, left(coalesce(z->>'resend_id', ''), 100), left(coalesce(z->>'greska', ''), 500)
    from jsonb_array_elements(p_zapisi) z
    join public.sudionici s on s.id = (z->>'sudionik_id')::uuid
  on conflict (sudionik_id, vrsta) do update
    set resend_id = excluded.resend_id, greska = excluded.greska, poslano_at = now()
    where public.mailovi.greska <> '';
end;
$$;

-- Za cron: objavljeni eventi kojima je stiglo vrijeme podsjetnika ili follow-upa, a još imaju primatelje.
-- Rezultat: [{event_id, vrsta}]. Vrijeme se gleda unatrag najviše 7 dana (stari zakazani se ne šalju).
create or replace function public.mail_zakazani(p_tajna text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.provjeri_tajnu(p_tajna);
  return coalesce((
    select jsonb_agg(jsonb_build_object('event_id', z.id, 'vrsta', z.vrsta))
      from (
        select e.id, 'podsjetnik' as vrsta from public.eventi e
         where e.allowed and e.podsjetnik_at <= now() and e.podsjetnik_at > now() - interval '7 days'
        union all
        select e.id, 'follow_up' from public.eventi e
         where e.allowed and e.follow_up_at <= now() and e.follow_up_at > now() - interval '7 days'
      ) z
  ), '[]'::jsonb);
end;
$$;

-- Podaci eventa za mail (naziv, brend, tekstovi, odgovor_na), i za neobjavljen event (proba).
create or replace function public.mail_event(p_tajna text, p_event_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.provjeri_tajnu(p_tajna);
  return (
    select public.event_podaci(e) || jsonb_build_object('mail_tekstovi', e.mail_tekstovi, 'odgovor_na', e.odgovor_na, 'allowed', e.allowed)
      from public.eventi e where e.id = p_event_id
  );
end;
$$;

revoke all on function
  public.provjeri_tajnu(text),
  public.mail_primatelji(text, uuid, text, integer),
  public.mail_zabiljezi(text, text, jsonb),
  public.mail_zakazani(text),
  public.mail_event(text, uuid)
from public, anon, authenticated;

-- Worker ih zove s anon ključem (cron) ili u ime prijavljenog administratora; tajna je provjera.
grant execute on function
  public.mail_primatelji(text, uuid, text, integer),
  public.mail_zabiljezi(text, text, jsonb),
  public.mail_zakazani(text),
  public.mail_event(text, uuid)
to anon, authenticated;

notify pgrst, 'reload schema';

-- ===========================================================================
-- 004_blokovi_event.sql
-- ===========================================================================
-- 004_blokovi_event.sql: blokovi za paket Event (agenda, govornici, česta pitanja, galerija).
-- Pokreni jednom u Supabase SQL Editoru.
--
-- Sadržaj tih blokova je lista stavki (sadrzaj.stavke), pa je dopuštena veličina sadržaja veća.
-- Slike se spremaju u Cloudflare R2 (Worker, binding SLIKE), ne u bazu.

alter table public.blokovi drop constraint if exists blokovi_vrsta_check;
alter table public.blokovi add constraint blokovi_vrsta_check
  check (vrsta in ('naslovna', 'tekst', 'detalji', 'agenda', 'govornici', 'faq', 'galerija', 'registracija'));

alter table public.blokovi drop constraint if exists blokovi_sadrzaj_check;
alter table public.blokovi add constraint blokovi_sadrzaj_check
  check (jsonb_typeof(sadrzaj) = 'object' and char_length(sadrzaj::text) <= 100000);

notify pgrst, 'reload schema';

-- ===========================================================================
-- 005_checkin.sql
-- ===========================================================================
-- 005_checkin.sql: QR check-in na ulazu.
-- Pokreni jednom u Supabase SQL Editoru.
--
-- Svaki gost dobiva kod za ulaz (sudionici.checkin_kod). Gost ga vidi kao QR kod na svojoj osobnoj
-- poveznici. Kod nije token: s njim se ne može odgovarati u ime gosta, samo označiti dolazak, i to
-- samo prijavljena osoba koja vidi event (administrator, agencija ili klijent s pristupom).

alter table public.sudionici add column if not exists checkin_kod text unique
  default substr(replace(gen_random_uuid()::text, '-', ''), 1, 12);
alter table public.sudionici add column if not exists dosao_at timestamptz;
update public.sudionici set checkin_kod = substr(replace(gen_random_uuid()::text, '-', ''), 1, 12) where checkin_kod is null;
alter table public.sudionici alter column checkin_kod set not null;

grant select (checkin_kod, dosao_at) on public.sudionici to authenticated;

-- Osobna poveznica gosta: uz dosadašnje podatke i kod za ulaz.
create or replace function public.sudionik_po_tokenu(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'sudionik', jsonb_build_object(
      'email', s.email,
      'ime', s.ime,
      'prezime', s.prezime,
      'tvrtka', s.tvrtka,
      'jezik', s.jezik,
      'status', s.status,
      'odgovori', s.odgovori,
      'napomena', s.napomena,
      'email_potvrden', s.email_potvrden_at is not null,
      'checkin_kod', s.checkin_kod,
      'dosao', s.dosao_at is not null
    ),
    'event', public.event_podaci(e)
  )
  from public.sudionici s
  join public.eventi e on e.id = s.event_id
  where s.token = p_token and char_length(p_token) = 64 and e.allowed;
$$;

-- Gost po kodu s QR-a. Tko ne vidi event dobiva isti odgovor kao za nepostojeći kod.
create or replace function public.checkin_po_kodu(p_kod text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select jsonb_build_object(
      'id', s.id, 'event_id', s.event_id, 'event', e.naziv,
      'ime', s.ime, 'prezime', s.prezime, 'tvrtka', s.tvrtka, 'email', s.email,
      'status', s.status, 'dosao_at', s.dosao_at
    )
      from public.sudionici s
      join public.eventi e on e.id = s.event_id
     where s.checkin_kod = lower(trim(p_kod)) and public.vidi_event(s.event_id)
  ), jsonb_build_object('greska', 'nema'));
$$;

-- Označi dolazak (ili ga poništi). Vraća {dosao_at, ranije}: ranije = gost je već bio označen.
create or replace function public.checkin_oznaci(p_sudionik_id uuid, p_dosao boolean)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_event uuid;
  v_ranije timestamptz;
  v_sada timestamptz;
begin
  select event_id, dosao_at into v_event, v_ranije from public.sudionici where id = p_sudionik_id for update;
  if v_event is null or not public.vidi_event(v_event) then
    return jsonb_build_object('greska', 'nema');
  end if;
  update public.sudionici
     set dosao_at = case when p_dosao then coalesce(dosao_at, now()) else null end
   where id = p_sudionik_id
  returning dosao_at into v_sada;
  return jsonb_build_object('dosao_at', v_sada, 'ranije', p_dosao and v_ranije is not null);
end;
$$;

revoke all on function public.checkin_po_kodu(text), public.checkin_oznaci(uuid, boolean) from public, anon, authenticated;
grant execute on function public.checkin_po_kodu(text), public.checkin_oznaci(uuid, boolean) to authenticated;

notify pgrst, 'reload schema';
