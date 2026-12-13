// E-mailovi gostima (migracija 003): pozivnica, podsjetnik, follow-up i potvrda registracije.
// Mail nosi brend eventa (logo, glavna boja) i osobnu poveznicu gosta /s/<token>.
// Tokene vidi samo Worker, preko funkcija s tajnom WORKER_TAJNA.
import type { SupabaseClient } from '@supabase/supabase-js';
import { procitaj } from './env';
import { datumVrijeme, krajEventa, jeJezik, type Jezik } from './i18n';
import { naziv as nazivEventa, type EventJavno } from './eventi';
import { jeBoja, sigurnaSlika } from './brend';
import { esc, posaljiSkupno, type Poruka } from './mail';

export const VRSTE_MAILA = { pozivnica: 'Pozivnica', podsjetnik: 'Podsjetnik', follow_up: 'Follow-up' } as const;
export type VrstaMaila = keyof typeof VRSTE_MAILA;
export const jeVrstaMaila = (v: unknown): v is VrstaMaila => typeof v === 'string' && v in VRSTE_MAILA;
export const KOME: Record<VrstaMaila, string> = {
  pozivnica: 'svim gostima s popisa koji je još nisu dobili',
  podsjetnik: 'gostima koji još nisu odgovorili',
  follow_up: 'gostima koji su potvrdili dolazak',
};

type Tekst = Partial<Record<Jezik, string>>;
export type MailTekstovi = Partial<Record<VrstaMaila, { naslov?: Tekst; uvod?: Tekst }>>;
export type MailEvent = EventJavno & { mail_tekstovi: MailTekstovi; odgovor_na: string; allowed: boolean };

// Zadani tekstovi. {ime} = ime gosta, {event} = naziv eventa.
export const ZADANO: Record<VrstaMaila | 'registracija', { naslov: Record<Jezik, string>; uvod: Record<Jezik, string>; gumb: Record<Jezik, string> }> = {
  pozivnica: {
    naslov: { hr: 'Pozivnica: {event}', en: 'Invitation: {event}' },
    uvod: {
      hr: 'Poštovani {ime},\n\npozivamo vas na {event}. Molimo da preko poveznice ispod potvrdite dolazite li.',
      en: 'Dear {ime},\n\nyou are invited to {event}. Please use the link below to let us know whether you will attend.',
    },
    gumb: { hr: 'Odgovorite na pozivnicu', en: 'Reply to the invitation' },
  },
  podsjetnik: {
    naslov: { hr: 'Podsjetnik: {event}', en: 'Reminder: {event}' },
    uvod: {
      hr: 'Poštovani {ime},\n\njoš nismo primili vaš odgovor za {event}. Molimo da ga pošaljete preko poveznice ispod.',
      en: 'Dear {ime},\n\nwe have not yet received your reply for {event}. Please send it using the link below.',
    },
    gumb: { hr: 'Odgovorite', en: 'Reply' },
  },
  follow_up: {
    naslov: { hr: 'Hvala na dolasku: {event}', en: 'Thank you for attending: {event}' },
    uvod: {
      hr: 'Poštovani {ime},\n\nhvala što ste bili s nama na {event}.',
      en: 'Dear {ime},\n\nthank you for joining us at {event}.',
    },
    gumb: { hr: 'Stranica eventa', en: 'Event page' },
  },
  registracija: {
    naslov: { hr: 'Vaša prijava: {event}', en: 'Your registration: {event}' },
    uvod: {
      hr: 'Poštovani {ime},\n\nprimili smo vašu prijavu za {event}. Preko poveznice ispod potvrđujete e-mail i možete promijeniti prijavu.',
      en: 'Dear {ime},\n\nwe have received your registration for {event}. Use the link below to confirm your email and change your registration.',
    },
    gumb: { hr: 'Moja prijava', en: 'My registration' },
  },
};

const ZAVRSNO: Record<Jezik, string> = {
  hr: 'Poveznica je osobna, molimo ne prosljeđujte je.',
  en: 'This link is personal, please do not forward it.',
};
const POZDRAV: Record<Jezik, string> = { hr: 'Poštovani,', en: 'Dear guest,' };

export function sastaviMail(o: {
  vrsta: VrstaMaila | 'registracija';
  event: EventJavno & { mail_tekstovi?: MailTekstovi; odgovor_na?: string };
  jezik: Jezik;
  ime: string;
  email: string;
  poveznica: string;
}): Poruka {
  const { vrsta, event, ime, poveznica } = o;
  const jezik: Jezik = event.jezici.includes(o.jezik) ? o.jezik : jeJezik(event.jezici[0]) ? event.jezici[0] : 'hr';
  const vlastiti = vrsta === 'registracija' ? undefined : event.mail_tekstovi?.[vrsta];
  const z = ZADANO[vrsta];
  const ev = nazivEventa(event, jezik);
  const zamijeni = (s: string) => s.replaceAll('{event}', ev).replaceAll('{ime}', ime.trim());
  const subject = zamijeni(vlastiti?.naslov?.[jezik] || z.naslov[jezik]).slice(0, 200);
  let uvod = zamijeni(vlastiti?.uvod?.[jezik] || z.uvod[jezik]);
  // Bez imena: "Poštovani ," postaje općeniti pozdrav.
  if (!ime.trim()) uvod = uvod.replace(/^(Poštovani|Dear)\s*,/, POZDRAV[jezik]);

  const kada = event.pocetak ? `${datumVrijeme(event.pocetak, jezik)}${event.kraj ? ` ${jezik === 'hr' ? 'do' : 'until'} ${krajEventa(event.pocetak, event.kraj, jezik)}` : ''}` : '';
  const gdje = [event.mjesto, event.adresa].filter(Boolean).join(', ');
  const boja = event.brend && jeBoja(event.brend.boja_primarna) ? event.brend.boja_primarna : '#1f3a5f';
  const logoPut = sigurnaSlika(event.brend?.logo_url);
  const logo = logoPut.startsWith('/') ? `${javnaAdresa()}${logoPut}` : logoPut;
  const gumb = z.gumb[jezik];

  const text = [uvod, '', ev, kada, gdje, '', `${gumb}: ${poveznica}`, '', ZAVRSNO[jezik]].filter((l, i, a) => l !== '' || a[i - 1] !== '').join('\n');
  const odlomci = uvod.split(/\n{2,}/).map((p) => `<p style="margin:0 0 16px">${esc(p).replace(/\n/g, '<br>')}</p>`).join('');
  const html = `<!doctype html><html lang="${jezik}"><body style="margin:0;background:#f4f5f7;font-family:Arial,Helvetica,sans-serif;color:#1a1d21">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f4f5f7;padding:24px 12px"><tr><td align="center">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:8px;overflow:hidden">
<tr><td style="background:${boja};height:6px;font-size:0;line-height:0">&nbsp;</td></tr>
<tr><td style="padding:28px 28px 8px">${logo ? `<img src="${esc(logo)}" alt="${esc(event.brend?.naziv ?? '')}" style="max-height:48px;max-width:200px;display:block;margin-bottom:20px">` : ''}
<h1 style="font-size:22px;line-height:1.3;margin:0 0 16px">${esc(ev)}</h1>
${kada ? `<p style="margin:0 0 4px;color:#5b6470">${esc(kada)}</p>` : ''}${gdje ? `<p style="margin:0 0 4px;color:#5b6470">${esc(gdje)}</p>` : ''}
</td></tr>
<tr><td style="padding:16px 28px 8px;font-size:16px;line-height:1.5">${odlomci}</td></tr>
<tr><td style="padding:0 28px 28px"><a href="${esc(poveznica)}" style="display:inline-block;background:${boja};color:#ffffff;text-decoration:none;font-weight:bold;padding:12px 22px;border-radius:6px">${esc(gumb)}</a>
<p style="margin:20px 0 0;font-size:13px;color:#5b6470">${esc(ZAVRSNO[jezik])}<br><a href="${esc(poveznica)}" style="color:#5b6470">${esc(poveznica)}</a></p></td></tr>
</table></td></tr></table></body></html>`;
  return { to: o.email, subject, text, html, replyTo: event.odgovor_na || undefined, fromIme: event.brend?.naziv || undefined };
}

// Javna adresa za poveznice u mailovima: SITE_URL, inače adresa Workera (cron nema zahtjev).
export function javnaAdresa(zahtjev?: URL): string {
  return procitaj('SITE_URL') || procitaj('ADRESA_WORKERA') || zahtjev?.origin || '';
}

type Primatelj = { id: string; email: string; ime: string; prezime: string; jezik: Jezik; token: string };

// Šalje jednu vrstu maila svim primateljima eventa koji je još nisu dobili i bilježi ishod.
export async function posaljiVrstu(sb: SupabaseClient, eventId: string, vrsta: VrstaMaila, origin: string): Promise<{ poslano: number; greske: number; poruka?: string }> {
  const tajna = procitaj('WORKER_TAJNA');
  const { data: ev, error: e1 } = await sb.rpc('mail_event', { p_tajna: tajna, p_event_id: eventId });
  if (e1 || !ev) return { poslano: 0, greske: 0, poruka: 'Event nije učitan (je li pokrenuta migracija 003 i postavljen WORKER_TAJNA?).' };
  const event = ev as MailEvent;
  if (!event.allowed) return { poslano: 0, greske: 0, poruka: 'Event nije objavljen, pa poveznice gostima ne bi radile.' };
  const { data: lista, error: e2 } = await sb.rpc('mail_primatelji', { p_tajna: tajna, p_event_id: eventId, p_vrsta: vrsta, p_limit: 500 });
  if (e2) return { poslano: 0, greske: 0, poruka: 'Popis primatelja nije učitan.' };
  const primatelji = (lista ?? []) as Primatelj[];
  if (!primatelji.length) return { poslano: 0, greske: 0 };

  const poruke = primatelji.map((p) => sastaviMail({ vrsta, event, jezik: p.jezik, ime: p.ime, email: p.email, poveznica: `${origin}/s/${p.token}` }));
  // Ključ ovisi o skupini primatelja: ponovljeni isti zahtjev Resend ne šalje dvaput.
  const rez = await posaljiSkupno(poruke, `${vrsta}-${eventId}-${primatelji[0].id}-${primatelji.length}`);
  const zapisi = primatelji.map((p, i) => ({ sudionik_id: p.id, resend_id: rez[i].id, greska: rez[i].greska }));
  const greske = zapisi.filter((z) => z.greska).length;
  const poslano = zapisi.length - greske;
  const { error: e3 } = await sb.rpc('mail_zabiljezi', { p_tajna: tajna, p_vrsta: vrsta, p_zapisi: zapisi });
  if (e3) console.error('mail_zabiljezi', e3.message);
  return { poslano, greske, poruka: greske ? rez.find((r) => r.greska)?.greska : undefined };
}

// Cron: zakazani podsjetnici i follow-upovi za sve objavljene evente.
export async function posaljiZakazane(sb: SupabaseClient): Promise<void> {
  const { data, error } = await sb.rpc('mail_zakazani', { p_tajna: procitaj('WORKER_TAJNA') });
  if (error) {
    console.error('mail_zakazani', error.message);
    return;
  }
  const origin = javnaAdresa();
  for (const z of (data ?? []) as { event_id: string; vrsta: VrstaMaila }[]) {
    const r = await posaljiVrstu(sb, z.event_id, z.vrsta, origin);
    if (r.poslano || r.greske) console.log('zakazani mail', z.vrsta, z.event_id, r);
  }
}
