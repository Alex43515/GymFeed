# Izvor novih GymFeed naloga

[Privatni izveštaj po danima](https://supabase.com/dashboard/project/bzinwojowkxavfzilvat/editor/32917?schema=acquisition) zahteva pristup projektu GymFeed u Supabase-u. U Table Editor-u izaberi šemu `acquisition` i prikaz `tiktok_daily`. Za pregled po izvoru služi `signup_sources_daily`. Datumi prate kreiranje naloga po beogradskom vremenu. Dana 20. decembra u izveštaj ulazi i deo dana pre početka oglasa.

| Kolona | Šta broji |
|---|---|
| signups | Sve nove naloge, uključujući nepotvrđene |
| confirmed | Potvrđene naloge |
| play_ad_tag | Potvrđene naloge sa Google Play oznakom TikTok oglasa |
| play_tiktok_unspecified | Potvrđene naloge sa oznakom TikToka bez podatka o plaćanju |
| reported_ad / reported_post | Korisnike koji su izabrali TikTok reklamu ili objavu i potvrdili nalog |
| mentioned_tiktok | Potvrđene naloge sa unosom TikTok u polju za poziv, bez preciznijeg odgovora |
| unique_with_ad_signal | Broj potvrđenih naloga u grupama play_ad_tag ili reported_ad zajedno, bez duplikata |
| no_source | Potvrđene naloge bez prepoznatog Play izvora ili odgovora u ovom izveštaju |

## Linkovi

- Za plaćeni oglas koristi `https://gymfeed.io/download/?utm_source=tiktok&utm_medium=paid_social`.
- Za TikTok bio koristi `https://gymfeed.io/download/?utm_source=tiktok`.
- Ne deli link oglasa u običnim objavama. Prosleđen link može zadržati oznaku oglasa. Sve TikTok oglase sa tom oznakom trenutno pratimo zajedno.
- Preusmerenje u prodavnicu meri se zasebno. Trošak kampanje podeljen brojem unique_with_ad_signal daje procenu po potvrđenom nalogu sa signalom oglasa za izabrani period. Rezultat može biti nepotpun jer korisnik može naknadno da potvrdi nalog.

## Uslovi i provera izdanja

Android čita [Google Play Install Referrer](https://developer.android.com/google/play/installreferrer/library) posle prijave. Razmak od početka instalacije do registracije mora biti između 0 i 7 dana. Prijava mora biti na prvom nalogu koji se prijavio u toj instalaciji i najkasnije 30 dana od registracije. Google Play mora da vrati prepoznatljiv izvor iz GymFeed linka. Podatak sa uređaja služi samo za analitiku. Ne daje pravo na popust ili nagradu.

Pri registraciji mejlom korisnik može dobrovoljno da navede izvor. iOS se oslanja na taj odgovor. Ako korisnik preskoči pitanje ili dođe drugim putem, izvor može ostati nepoznat. Pitanje o tome ko je pozvao korisnika ostaje nezavisno od ovog odgovora.

Za proveru pune putanje potreban je test kroz Google Play na fizičkom telefonu. Na posebnom testnom okruženju otvori označeni link, instaliraj iz prodavnice, potvrdi novi nalog i prijavi se. Proveri da su play_ad_tag i unique_with_ad_signal porasli po jedan čak i ako je korisnik izabrao TikTok reklamu. Ponovna prijava ne sme da promeni zbir. Za iOS proveri izbor obične objave i preskakanje pitanja. Testove SQL pravila pokretati samo u izolovanoj bazi.
