// Jezici proizvoda. Stranice za goste prate jezik gosta (i ono što event nudi),
// a nadzorna ploča zasad je samo na hrvatskom.
export const JEZICI = ['hr', 'en'] as const;
export type Jezik = (typeof JEZICI)[number];
export const KOLACIC_JEZIK = 'ce_jezik';

export function jeJezik(v: unknown): v is Jezik {
  return v === 'hr' || v === 'en';
}

// Redoslijed: ?lang=, kolačić, Accept-Language, hrvatski.
export function jezikZahtjeva(url: URL, kolacic: string | undefined, acceptLanguage: string | null): Jezik {
  const izAdrese = url.searchParams.get('lang');
  if (jeJezik(izAdrese)) return izAdrese;
  if (jeJezik(kolacic)) return kolacic;
  const prvi = (acceptLanguage ?? '').split(',')[0]?.trim().slice(0, 2).toLowerCase();
  if (prvi === 'hr' || prvi === 'bs' || prvi === 'sr') return 'hr';
  if (prvi) return 'en';
  return 'hr';
}

// Jezik za stranicu eventa: željeni ako ga event nudi, inače prvi jezik eventa.
export function jezikEventa(zeljeni: Jezik, jezici: string[]): Jezik {
  if (jezici.includes(zeljeni)) return zeljeni;
  return jeJezik(jezici[0]) ? jezici[0] : 'hr';
}

const T = {
  hr: {
    registracija: 'Prijava na event',
    ime: 'Ime',
    prezime: 'Prezime',
    tvrtka: 'Tvrtka',
    email: 'Poslovni e-mail',
    posalji: 'Prijavi se',
    poslano: 'Poslali smo vam e-mail s osobnom poveznicom. Preko nje možete potvrditi i kasnije promijeniti prijavu.',
    zatvoreno: 'Registracija za ovaj event nije otvorena.',
    rok: 'Rok za prijavu je prošao.',
    popunjeno: 'Sva mjesta su popunjena.',
    greska: 'Prijava nije uspjela. Pokušajte ponovno.',
    robot: 'Provjera da niste robot nije uspjela. Pokušajte ponovno.',
    nema: 'Poveznica nije ispravna ili event više nije dostupan.',
    dolazite: 'Dolazite?',
    dolazim: 'Dolazim',
    neDolazim: 'Ne dolazim',
    napomena: 'Napomena za organizatora',
    spremi: 'Spremi odgovor',
    spremljeno: 'Odgovor je spremljen. Možete ga promijeniti preko iste poveznice.',
    da: 'Da',
    ne: 'Ne',
    kada: 'Kada',
    gdje: 'Gdje',
    obavezno: 'obavezno',
  },
  en: {
    registracija: 'Event registration',
    ime: 'First name',
    prezime: 'Last name',
    tvrtka: 'Company',
    email: 'Work email',
    posalji: 'Register',
    poslano: 'We have sent you an email with a personal link. Use it to confirm and later change your registration.',
    zatvoreno: 'Registration for this event is not open.',
    rok: 'The registration deadline has passed.',
    popunjeno: 'The event is full.',
    greska: 'Registration failed. Please try again.',
    robot: 'The bot check failed. Please try again.',
    nema: 'This link is not valid or the event is no longer available.',
    dolazite: 'Will you attend?',
    dolazim: 'I will attend',
    neDolazim: 'I will not attend',
    napomena: 'Note for the organiser',
    spremi: 'Save reply',
    spremljeno: 'Your reply has been saved. You can change it using the same link.',
    da: 'Yes',
    ne: 'No',
    kada: 'When',
    gdje: 'Where',
    obavezno: 'required',
  },
} as const satisfies Record<Jezik, Record<string, string>>;

export type Kljuc = keyof (typeof T)['hr'];

export function t(jezik: Jezik, kljuc: Kljuc): string {
  return T[jezik][kljuc];
}

// Datum i vrijeme eventa u zagrebačkoj zoni, u jeziku gosta.
export function datumVrijeme(iso: string | null, jezik: Jezik): string {
  if (!iso) return '';
  return new Intl.DateTimeFormat(jezik === 'hr' ? 'hr-HR' : 'en-GB', {
    dateStyle: 'long',
    timeStyle: 'short',
    timeZone: 'Europe/Zagreb',
  }).format(new Date(iso));
}

// Kraj eventa: na isti dan samo sat, inače puni datum.
export function krajEventa(pocetak: string | null, kraj: string | null, jezik: Jezik): string {
  if (!kraj) return '';
  const dan = (iso: string) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Zagreb' }).format(new Date(iso));
  if (pocetak && dan(pocetak) === dan(kraj)) {
    return new Intl.DateTimeFormat(jezik === 'hr' ? 'hr-HR' : 'en-GB', { timeStyle: 'short', timeZone: 'Europe/Zagreb' }).format(new Date(kraj));
  }
  return datumVrijeme(kraj, jezik);
}
