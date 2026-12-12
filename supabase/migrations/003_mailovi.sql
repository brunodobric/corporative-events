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
