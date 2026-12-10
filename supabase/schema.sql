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
