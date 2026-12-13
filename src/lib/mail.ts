import { procitaj } from './env';

// Slanje e-pošte preko Resenda (bez biblioteke). Varijable: RESEND_API_KEY, MAIL_FROM
// (npr. "Pozivnice <pozivnice@mail.domena.hr>", domena mora biti potvrđena u Resendu).
// Bez njih se mail ne šalje, nego se zapiše u log (korisno lokalno).

export type Poruka = { to: string; subject: string; text: string; html: string; replyTo?: string; fromIme?: string };

export const mailPostavljen = () => !!procitaj('RESEND_API_KEY') && !!procitaj('MAIL_FROM');

// Pošiljatelj: adresa iz MAIL_FROM, a ime može biti ime brenda (npr. "Klijent d.o.o. <pozivnice@…>").
function posiljatelj(fromIme?: string): string {
  const from = procitaj('MAIL_FROM');
  if (!fromIme) return from;
  const adresa = /<([^>]+)>/.exec(from)?.[1] ?? from;
  const ime = fromIme.replace(/["<>\r\n]/g, '').slice(0, 80).trim();
  return ime ? `"${ime}" <${adresa}>` : from;
}

const tijelo = (m: Poruka) => ({
  from: posiljatelj(m.fromIme),
  to: [m.to],
  subject: m.subject,
  text: m.text,
  html: m.html,
  ...(m.replyTo ? { reply_to: m.replyTo } : {}),
});

export async function posaljiMail(m: Poruka & { kljuc?: string }): Promise<boolean> {
  return (await posaljiMailGreska(m)) === '';
}

// Isto kao posaljiMail, ali vraća Resendovu poruku o grešci ('' kad je poslano), za prikaz administratoru.
export async function posaljiMailGreska(m: Poruka & { kljuc?: string }): Promise<string> {
  if (!mailPostavljen()) {
    console.log('mail nije postavljen, preskačem slanje', { to: m.to, subject: m.subject, text: m.text });
    return 'Resend nije postavljen (RESEND_API_KEY, MAIL_FROM).';
  }
  try {
    const r = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${procitaj('RESEND_API_KEY')}`,
        'Content-Type': 'application/json',
        ...(m.kljuc ? { 'Idempotency-Key': m.kljuc } : {}),
      },
      body: JSON.stringify(tijelo(m)),
    });
    if (r.ok) return '';
    const t = (await r.text()).slice(0, 400);
    console.error('resend', r.status, t);
    let poruka = t;
    try {
      poruka = (JSON.parse(t) as { message?: string }).message ?? t;
    } catch {}
    return `Resend ${r.status}: ${poruka}`;
  } catch (e) {
    return `Slanje nije uspjelo: ${String(e).slice(0, 200)}`;
  }
}

// Skupno slanje (Resend batch, najviše 100 po pozivu). Rezultat po poruci, istim redom: id ili greška.
export async function posaljiSkupno(poruke: Poruka[], kljuc: string): Promise<{ id: string; greska: string }[]> {
  if (!mailPostavljen()) {
    for (const m of poruke) console.log('mail nije postavljen, preskačem slanje', { to: m.to, subject: m.subject });
    return poruke.map(() => ({ id: '', greska: 'Resend nije postavljen (RESEND_API_KEY, MAIL_FROM).' }));
  }
  const rez: { id: string; greska: string }[] = [];
  for (let i = 0; i < poruke.length; i += 100) {
    const dio = poruke.slice(i, i + 100);
    try {
      const r = await fetch('https://api.resend.com/emails/batch', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${procitaj('RESEND_API_KEY')}`,
          'Content-Type': 'application/json',
          'Idempotency-Key': `${kljuc}-${i}`.slice(0, 256),
        },
        body: JSON.stringify(dio.map(tijelo)),
      });
      if (!r.ok) {
        const t = (await r.text()).slice(0, 300);
        console.error('resend batch', r.status, t);
        rez.push(...dio.map(() => ({ id: '', greska: `Resend ${r.status}: ${t}` })));
        continue;
      }
      const j = (await r.json()) as { data?: { id?: string }[] };
      rez.push(...dio.map((_, k) => ({ id: j.data?.[k]?.id ?? '', greska: j.data?.[k]?.id ? '' : 'Resend nije vratio id.' })));
    } catch (e) {
      rez.push(...dio.map(() => ({ id: '', greska: `Slanje nije uspjelo: ${String(e).slice(0, 200)}` })));
    }
  }
  return rez;
}

export const esc = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

// Pozivnica agenciji ili klijentu za pregled gostiju i odgovora (pristupi, migracija 002).
export function mailPristup(sto: string, poveznica: string) {
  const subject = `Pristup pregledu: ${sto}`;
  const uvod = `Dobili ste pristup pregledu gostiju i odgovora za: ${sto}. Prijavite se ovom adresom e-pošte, na stranici prijave odaberite slanje poveznice za prijavu:`;
  return {
    subject,
    text: `${uvod}\n\n${poveznica}`,
    html: `<p>${esc(uvod)}</p><p><a href="${esc(poveznica)}">${esc(poveznica)}</a></p>`,
  };
}
