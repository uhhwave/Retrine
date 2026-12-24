<p align="right"><a href="README.md">한국어</a> · <a href="README.en.md">English</a> · <b>Čeština</b></p>

<p align="center">
  <img src="docs/icon.png" width="128" alt="Ikona aplikace Retrine">
</p>

<h1 align="center">Retrine</h1>

<p align="center">
  <strong>Přehrávač ve stylu Liquid Glass, synchronizované texty skladeb a shadery Metal pro Spotify na iOS.</strong><br>
  Stačí si sestavit a podepsat vlastní IPA Spotify, jailbreak není potřeba.
</p>

<p align="center">
  <a href="https://github.com/oneulddu/Retrine/releases"><img src="https://img.shields.io/github/v/release/oneulddu/Retrine?label=Release&amp;color=1F6FEB" alt="GitHub Release"></a>
  <img src="https://img.shields.io/badge/Spotify-9.1.90%20%7C%209.2.0%20%7C%209.2.2%20%7C%209.2.4%20%7C%209.2.6%20%7C%209.2.10-16834B" alt="Spotify 9.1.90 | 9.2.0 | 9.2.2 | 9.2.4 | 9.2.6 | 9.2.10">
  <img src="https://img.shields.io/badge/Redesign-iOS%2026%2B-4B5363" alt="Redesign · iOS 26+">
  <img src="https://img.shields.io/badge/Native-iOS%2016.1%2B-4B5363" alt="Native · iOS 16.1+">
  <a href="#podporované-jazyky"><img src="https://img.shields.io/badge/Languages-8-526A86" alt="8 Languages"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-526A86" alt="GPL-3.0"></a>
  <a href="https://github.com/oneulddu/Retrine/issues"><img src="https://img.shields.io/github/issues/oneulddu/Retrine?label=Issues&amp;color=6E7781" alt="GitHub Issues"></a>
  <a href="https://discord.gg/mWHvvFhBrz"><img src="https://img.shields.io/badge/Discord-Join-5865F2?logo=discord&amp;logoColor=white" alt="Discord"></a>
  <a href="https://t.me/RetrineChat"><img src="https://img.shields.io/badge/Telegram-Join-26A5E4?logo=telegram&amp;logoColor=white" alt="Telegram"></a>
</p>

<p align="center">
  <a href="#snímky-obrazovky">Snímky obrazovky</a> ·
  <a href="#hlavní-funkce">Hlavní funkce</a> ·
  <a href="#dva-vzhledy">Dva vzhledy</a> ·
  <a href="#přehrávač-a-texty">Přehrávač a texty</a> ·
  <a href="#vlastní-sestavení">Sestavení</a> ·
  <a href="#podepsání-a-id-balíčku">Podepsání</a> ·
  <a href="docs/user-guide.en.md">Uživatelská příručka</a> ·
  <a href="docs/faq.en.md">Časté dotazy</a> ·
  <a href="#aktualizace-a-řešení-potíží">Řešení potíží</a> ·
  <a href="AGENTS.md">Pro vývojáře</a> ·
  <a href="https://discord.gg/mWHvvFhBrz">Discord</a> ·
  <a href="https://t.me/RetrineChat">Telegram</a> ·
  <a href="https://github.com/oneulddu/Retrine/issues/new/choose">Nahlásit chybu</a>
</p>

> [!NOTE]
> Retrine je open source tweak pro Theos (Objective-C + Logos), který vznikl jako fork projektu [Vitrine](https://github.com/My-Name-Is-Jeff/vitrine). **Hotová IPA ani `.deb` se nevydávají.** Připrav si vlastní dešifrovanou IPA podporované verze Spotify a sestav ji přes GitHub Actions nebo na Macu či Linuxu.

## Snímky obrazovky

<table align="center">
  <tr>
    <td align="center"><a href="docs/screenshots/now-playing.webp"><img src="docs/screenshots/now-playing.webp" width="192" alt="Text na celou obrazovku"></a><br><sub>Text na celou obrazovku</sub></td>
    <td align="center"><a href="docs/screenshots/album.webp"><img src="docs/screenshots/album.webp" width="192" alt="Album"></a><br><sub>Album</sub></td>
    <td align="center"><a href="docs/screenshots/playlist.webp"><img src="docs/screenshots/playlist.webp" width="192" alt="Playlist"></a><br><sub>Playlist</sub></td>
  </tr>
  <tr>
    <td align="center"><a href="docs/screenshots/queue.webp"><img src="docs/screenshots/queue.webp" width="192" alt="Fronta přehrávání"></a><br><sub>Fronta přehrávání</sub></td>
    <td align="center"><a href="docs/screenshots/live-activity.webp"><img src="docs/screenshots/live-activity.webp" width="192" alt="Živá aktivita na zamykací obrazovce"></a><br><sub>Živá aktivita na zamykací obrazovce</sub></td>
    <td align="center"><a href="docs/screenshots/home.webp"><img src="docs/screenshots/home.webp" width="192" alt="Domů"></a><br><sub>Domů</sub></td>
  </tr>
</table>

## Hlavní funkce

| Oblast | Co Retrine přidává |
|---|---|
| **Nový vzhled Liquid Glass** | Na iOS 26 a novějším skleněná lišta panelů, vyhledávací pole a miniaturní přehrávač ve stylu Apple Music, přehlednější Domů, alba a knihovna, rozdělené zobrazení na iPadu a 48 alternativních ikon aplikace. Na iOS 16.1 a novějším navíc úpravy původních obrazovek Spotify. |
| **Pozadí přehrávače a shadery Metal** | Statické, Barevné, Tekuté (i s plynulým stylem kresleným na GPU), animovaný obal (Canvas a obaly z Apple Music), 7 vizualizérů, které reagují na zvuk nebo text, Čistě černé, Tvoje fotka a vlastní shadery Metal/WGSL díky Cloveru. |
| **Synchronizované texty, karaoke, překlad a PiP** | 17 zdrojů textů (synchronizace po slovech a řádcích, kde ji zdroj nabízí, a jako záloha Genius bez časování), ukládání offline, ztišení vokálů přímo v zařízení (karaoke), výslovnost (latinka, hangul, japonština), překlad v zařízení i přes AI s kulturními poznámkami a plovoucí text v režimu obraz v obraze. |
| **Zamykací obrazovka a Živá aktivita** | Na iOS 26 a novějším pohyblivý obal a text na celou obrazovku (6 rozložení a možnost ponechat ve widgetu původní obal), na iOS 17 a novějším Živé aktivity na zamykací obrazovce a v Dynamic Islandu. |
| **Vlastní obaly, místní knihovna a FLAC** | Jako obal alba si vybereš jinou animovanou edici z Apple Music nebo fotku či video z aplikace Fotky. Importuješ a procházíš místní zvukové soubory, stream ze Spotify nahradíš místními soubory FLAC/ALAC, upravíš si nabídky `⋯` a použiješ rozšíření **Otevřít v Retrine** pro Safari. |
| **Zvukový engine, gesta a haptika** | Grafický ekvalizér, AutoEq, Konvolver, dozvuk, crossfeed, Liveprog (EEL2), rychlost a výška tónu, společné nastavení Automixu a prolínání, zóny pro dvojité klepnutí, gesta hlavou s AirPods a hudební haptika iOS, která funguje i na pozadí. |
| **Soukromí a průhledné sestavení** | Statistiky poslechu zůstávají v zařízení a klíče API v Klíčence iOS. K tomu blokování telemetrie, odebrání sledovacích parametrů ze sdílených odkazů, skrytí reklam a nabídek Premium, volitelný WireGuard/proxy jen pro aplikaci a experimentální nativní stahování v Pixie. |
| **8 vestavěných jazyků** | Kompletní překlad aplikace, nastavení i rozšíření pro Safari: Čeština, 한국어, English, Español, Tiếng Việt, Русский, 简体中文 a Українська. |

## Dva vzhledy

Vzhled si vybereš v **Nastavení modu → Nový vzhled**, pak Spotify znovu otevři. Nastavení modu otevřeš tak, že **podržíš Domů v liště panelů**, klepneš na první řádek v postranním panelu, nebo sjedeš na poslední řádek v nastavení Spotify.

| | Nový vzhled | Vlastní vzhled Spotify |
|---|---|---|
| Platforma | iOS 26 a novější · Liquid Glass | iOS 16.1 a novější · původní obrazovky Spotify |
| Navigace | Skleněná lišta panelů, vyhledávací pole a lišta přehrávání, Oddělené panely | Přepínače pro skrytí prvků rozhraní, skleněná tlačítka v záhlaví |
| Procházení | Jednodušší Domů, kategorie vyhledávání na tónovaném skle a knihovna s jedním velkým nadpisem (volitelně Kompaktní knihovna). Na stránkách alb, playlistů a interpretů je vždy po ruce tlačítko `⋯`, které otevře systémovou nabídku. | Zvlášť si zvolíš barevný přechod na domovské stránce, režim AMOLED a barvu zvýraznění. |
| Přehrávač | Texty ve stylu Apple Music, volitelná fronta ve stylu Apple Music, černé plochy a barva zvýraznění podle Spotify, podle Apple Music, nebo vlastní | Zůstává přehrávač i navigace Spotify. |

Nový vzhled vypíná úpravy určené pro původní obrazovky. Oba vzhledy mají společné nastavení reklam a soukromí, zdroje textů, gesta, seznamy blokovaných skladeb a interpretů, vibrace, rychlost a výšku tónu a Živou aktivitu.

Konkrétní volbu najdeš rovnou hledáním v Nastavení modu, nebo si projdi jeho šest částí: **Vzhled a navigace**, **Obrazovky**, **Zvuk a přehrávání**, **Mimo Spotify a zařízení**, **Soukromí, síť a stahování** a **Pokročilé a informace**.

Ze 48 **ikon aplikace** si vybereš v části **Vzhled → Ikona aplikace**. Seznam a postup výroby ikon popisuje [icons/README.md](icons/README.md).

<p align="center">
  <img src="icons/Retrine.png" width="56" alt="Retrine">
  <img src="icons/Retrine_Glacier.png" width="56" alt="Retrine Glacier">
  <img src="icons/Retrine_Emerald.png" width="56" alt="Retrine Emerald">
  <img src="icons/Retrine_Ember.png" width="56" alt="Retrine Ember">
  <img src="icons/Retrine_Twilight.png" width="56" alt="Retrine Twilight">
  <img src="icons/Retrine_Smoke.png" width="56" alt="Retrine Smoke">
  <img src="icons/Retrine_Crimson.png" width="56" alt="Retrine Crimson">
  <img src="icons/20th_Anniversary.png" width="56" alt="20th Anniversary">
</p>

## Přehrávač a texty

V novém přehrávači máš obal, text i frontu na jedné obrazovce. Stránka s textem má vždy styl Apple Music a velikost písma, řádkování, rozostření, záři a vlnu upravíš předvolbami a s živým náhledem.

### Pozadí přehrávače a shadery Metal

| Pozadí přehrávače | Co uvidíš |
|---|---|
| **Statické · Barevné** | Statické drží na místě rozostřený obal. Barevné pomalu pohybuje barvami, které si z obalu vzalo. |
| **Tekuté** | Obal plyne a při pozastavení se zastaví. Na podporovaných zařízeních si můžeš vybrat styl Plynulé, který kreslí GPU. |
| **Animované** | Přehrává Canvas skladby ze Spotify nebo animovaný obal alba z Apple Music. Pro skladby bez klipu si vybereš obal na Tekutém pozadí, obal na celou obrazovku, nebo Vizualizér. |
| **Vizualizér** | Kopce, Sloupce, Mlhovina a Halo reagují na zvuk. Text, Plakát a Střih sledují synchronizovaný text. |
| **Čistě černé · Tvoje fotka** | Čistě černá plocha, nebo tvoje vlastní fotka, ztmavená tak, aby šel text dobře číst. |
| **Shadery Metal (Clover)** | Kromě výchozí sady se přímo v zařízení zkompilují i importované ZIPy s koncepty WGSL, balíčky JSON z Workshopu a soubory Metal. Efekty přehrávače a textu mají režimy Automaticky, Úspora baterie, Vyvážený a Kvalita a pozastaví se v režimu nízké spotřeby, nebo když je zařízení příliš horké. Na zamykací obrazovku si vybereš šestisekundovou smyčku, nebo kartu se synchronizovaným textem. Vestavěný vzhled kreslí karty jen podle potřeby; u každého souboru si můžeš zapnout původní vzhled přes WebKit. |

### Fronta, navigace a iPad

- **Fronta ve stylu Apple Music.** Na iPhonu má fronta ve výchozím stavu rozložení Spotify. V **Nastavení modu → Přehrávač → Fronta** vyber **Apple Music** a restartuj Spotify. Přímo v přehrávači pak ovládáš náhodné přehrávání, opakování, časovač spánku a AutoMix a skladby přeskládáš tažením za úchyt.
- **Fronta DJ a paměť přehrávání.** V obou vzhledech zapni **Fronta DJ** a restartuj Spotify. Ve frontě pak uvidíš skladby, které DJ teprve pustí, a můžeš je přeskládat nebo odebrat. **Další DJ set** přeskočí na další část, nebo si řekne o nový mix. **Pamatovat rychlost a výšku tónu** po novém otevření Spotify obnoví poslední hodnoty.
- **Drobnosti v přehrávači a při procházení.** Se zapnutou volbou **Ikony aplikace Hudba** ukazuje nový přehrávač současné výstupní zařízení a jeho tlačítko může mít barvu zvýraznění. V nastavení vyhledávání zapni **Kódy Spotify** a kód naskenuješ přímo ze záhlaví. V Tvojí knihovně otevřeš klepnutím na `+` nabídku Vytvořit. V pátek má okraj tlačítka vpravo v záhlaví domovské stránky barvu podle New Music Friday (podle banneru, jinak podle obalu karty, a když chybí obojí, je růžový a fialový).
- **Nedávno přehrané.** Ve stejném nastavení přehrávače zobrazíš nebo skryješ nedávno přehrané skladby. **Vymazat** ve frontě skryje jen položky, které tam jsou vidět, a historii poslechu v účtu Spotify nechá být.
- **Rozložení na iPadu.** Na dostatečně široké obrazovce je na výšku i na šířku na jedné straně obal s ovládáním a na druhé text nebo fronta. Miniaturní přehrávač ve tvaru kapsle má vedle obalu, názvu a tlačítka přehrávání i náhodné přehrávání, opakování, text a frontu.

### Texty, karaoke, překlad a obraz v obraze

- **Synchronizované texty z více zdrojů:** Zdroje se prohledávají postupně, nebo všechny najednou. Když zdroj dodá časování slov, sleduješ text slovo po slovu. Zdroj pro současnou skladbu změníš v nabídce `⋯` nového přehrávače, nebo si text sám vyhledáš v LRCLIB a ALSong a připneš ho. Nechybí ani text na šířku a sdílení karty s textem.
- **Ukládání offline:** Texty si uložíš do zařízení a přečteš i offline. Můžeš také importovat nebo vložit vlastní soubory LRC, TTML, XML a TXT. S Pixie se texty můžou ukládat automaticky i ke staženým skladbám.
- **Výslovnost a překlad:** Výslovnost se offline zobrazí latinkou nebo v hangulu (u japonštiny jako romaji nebo hiragana) a pravidla zobrazení se ukládají pro každý jazyk zvlášť. Překládat můžeš přímo v zařízení přes **Apple Translate**, přes **Apple Intelligence**, **Překladač Google**, **Bing Translator** a **DeepL**, nebo s vlastním klíčem API přes **Gemini**, **Claude** a služby **kompatibilní s OpenAI**. Součástí je i výslovnost přes AI, kulturní poznámky, vlastní zadání, hromadný překlad alb a playlistů a export a import uložených překladů v JSON/ZIP. Klíče API zůstávají v Klíčence tvého iPhonu.
- **Karaoke (Sing):** Přímo v zařízení ztiší vokály modelem Mel-Band RoFormer a zvládne výstup Spotify až 96 kHz.
- **Obraz v obraze (PiP):** Zapni **Nastavení modu → Obraz v obraze** a synchronizovaný text (i s výslovností a překladem) se bude vznášet nad ostatními aplikacemi. Rozložení na výšku nebo na šířku a velikost textu upravíš s živým náhledem.

<details>
<summary>Podporované zdroje textů (17)</summary>

Importované texty (LRC, TTML, XML, TXT), BiniLyrics, [AMLL](https://github.com/amll-dev/amll-ttml-db), Open Lyrics, LyricsPlus, Musixmatch, Unison, NetEase, LRCLIB, Bugs, Genie, ALSong, PetitLyrics, Spicy Lyrics, QQ Music, KuGou, Deezer a Genius.

</details>

### Zamykací obrazovka a Živá aktivita

- **Obal na celou zamykací obrazovku (iOS 26 a novější):** Zobrazí Canvas ze Spotify nebo animovaný obal z Apple Music, text na celou obrazovku, nebo obojí najednou. Na výběr je šest rozložení textu (Na střed, Vlevo, Zprávy, Přes obal, Plakát, Vinyl), volba **Ponechat ve widgetu původní obal** a přepínání mezi pohyblivým obalem a textem hvězdičkou ve widgetu.
- **Jeden řádek textu na zamykací obrazovce:** Současný řádek textu se na zamykací obrazovce zobrazí i ve starších verzích iOS.
- **Živá aktivita (iOS 17 a novější):** Na zamykací obrazovce a v Dynamic Islandu ukazuje současný řádek textu, další skladby, nebo ovládání přehrávání, fronty a časovače spánku.

### Vlastní obaly, místní knihovna a společné funkce

| Funkce | Co s ní můžeš dělat |
|---|---|
| **Obaly a nástroje knihovny** | Na stránce alba si vybereš jinou animovanou edici z Apple Music, nebo jako vlastní obal použiješ fotku či video z aplikace Fotky. Nechybí text o albu, počty přehrání, skrývání a řazení položek v nabídkách `⋯` u skladeb, alb a playlistů ani výběr více skladeb najednou v Oblíbených skladbách. |
| **Místní hudba a bezeztrátový FLAC** | Zvukové soubory importuješ ze Souborů do Místních souborů ve Spotify a procházíš je podle interpretů, alb nebo složek. Vlastní soubory FLAC nebo ALAC vlož do `Soubory › Spotify › Lossless` a u odpovídající skladby se místo streamu ze Spotify přehraje místní soubor. |
| **Zvukové efekty a přehrávání** | Nastavíš grafický ekvalizér s předvolbami, které jde sdílet, korekce sluchátek AutoEq, Konvolver (IR), dozvuk, crossfeed, Liveprog (skripty EEL2), rychlost a výšku tónu. Automix a prolínání ze Spotify jsou na jedné stránce. |
| **Gesta a vibrace** | Zóny přehrávače pro dvojité klepnutí, gesta hlavou s AirPods, haptická odezva ovládání a hudební haptika iOS, která funguje i na pozadí. |
| **Blokování a soukromí** | Přeskakuje blokované interprety a skladby. SponsorBlock pro podcasty je ve výchozím stavu vypnutý. Statistiky poslechu zůstávají v zařízení, telemetrii můžeš zablokovat a ze sdílených odkazů odebrat sledovací parametry. |
| **Reklamy a stav Premium** | Přepínač **Bez reklam** v úvodní prohlídce zapne najednou Skrýt reklamy, Skrýt nabídky Premium a Předstírat Premium. Skrýt nabídky Premium odfiltruje i nabídky předplatného přímo v aplikaci. Předstírat Premium zpřístupní karty SongDNA, možnosti hudebních videí a **Přidat do fronty** na stránkách alb (DJ hlídá server, takže funguje jen se skutečným účtem Premium). |
| **Síť** | Provoz Spotify můžeš vést přes WireGuard nebo proxy jen uvnitř aplikace. Nejdřív je potřeba je nastavit a zapnout. [Co pokrývají a co ne](#wireguard-a-proxy) |

## Podporované jazyky

Rozhraní Retrine, Nastavení modu i rozšíření **Otevřít v Retrine** pro Safari jsou kompletně přeložené do 8 jazyků:

`Čeština` · `한국어` · `English` · `Español` · `Tiếng Việt` · `Русский` · `简体中文` · `Українська`

## Požadavky

| Součást | Podporované verze |
|---|---|
| **Spotify** | Dešifrované IPA verzí **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4**, **9.2.6** (základ vydání a hlavní cíl pro Pixie) a **9.2.10** (experimentální kompatibilita). U jiných verzí se IPA při sestavení prověří a Pixie i WireGuard se jí automaticky přizpůsobí. Když některá kontrola neprojde, sestavení se zastaví. Ve verzích mimo seznam se zobrazí upozornění, ale spuštění aplikace to nebrání. |
| **Nový vzhled a obal na celou zamykací obrazovku** | **iOS 26 a novější** |
| **Vlastní vzhled Spotify** | iOS 16.1 a novější |
| **Živá aktivita** | iOS 17 a novější |
| **WireGuard / proxy** | IPA Spotify, která při sestavení projde kontrolou síťového přenosu; směrování přes proxy vyžaduje iOS 17 a novější |

Retrine se napojuje na interní třídy Spotify, které se mezi verzemi mění. Verze mimo seznam se proto může podařit sestavit, ale za běhu v ní nemusí všechno fungovat. Nový vzhled používá `UIGlassEffect`, který je až od iOS 26. Na starším iOS musíš při zapnutí Nového vzhledu potvrdit upozornění, že tam není vyzkoušený. Když se s ním aplikace při spuštění zasekne, příště se sama vrátí k vlastnímu vzhledu Spotify a všechny ostatní funkce Retrine zůstanou zapnuté.

## Vlastní sestavení

Potřebuješ dešifrovanou IPA podporované verze Spotify. U verze 9.2.6 vznikne ve výchozím nastavení `retrine-<version>-pixie.ipa`, kterou podepíšeš přes SideStore, Feather nebo jiný podepisovací nástroj a nainstaluješ.

Vydání neobsahují ani `.deb`. Samotnému tweaku vloženému ručně by totiž chyběly úpravy aplikace, které potřebuje nový vzhled (skleněná lišta panelů), Živá aktivita, hudební haptika na pozadí a hledání místních zařízení přes Connect. Vždycky proto sestav celou IPA.

### Přes GitHub Actions (bez Macu)

1. Udělej si fork tohoto repozitáře a ve svém forku na kartě **Actions** povol workflow.
2. Ve forku otevři **Actions → Build IPA from your own Spotify IPA → Run workflow**.
3. Vyplň vstupy podle tabulky níže a spusť běh.
4. S výchozím nastavením si z dokončeného běhu stáhni **Artifacts → retrine.ipa** a rozbal ho. U volby `filebin` otevři odkaz ke stažení v souhrnu běhu.

| Vstup | Výchozí | Popis |
|---|---|---|
| Decrypted Spotify IPA URL | (povinné) | Přímý odkaz ke stažení tvojí dešifrované IPA (fungují i sdílené odkazy z Dropboxu a Google Drive). V záznamech běhu se automaticky skryje. |
| Where to put the result | `artifacts` | `artifacts`, `filebin`, nebo `both`. S volbou `filebin` najdeš v souhrnu běhu odkaz na filebin.net, který se po pár dnech bez použití smaže. |
| Remove every app extension (PlugIns/) | Vypnuto | Odebere z IPA všechna rozšíření aplikace. Viz [Podepsání a ID balíčku](#podepsání-a-id-balíčku). |
| Include app-local WireGuard / proxy | Zapnuto | Požadavky na směrování a omezení popisuje [WireGuard a proxy](#wireguard-a-proxy). |
| Include Pixie native downloads | Zapnuto | U verze Spotify bez připraveného profilu se místa pro úpravu v IPA vyhledají automaticky. Když se některé nepodaří ověřit, sestavení selže. |
| Bundle ID | `app.retrine.player` | Musí být stejné jako App ID, kterým podepisuješ; ID rozšíření se řídí podle něj. Když chceš zachovat ID Spotify, napiš `com.spotify.client`. |
| macOS runner | `macos-latest` | `macos-latest` (Apple Silicon) i `macos-26-intel` (Intel) používají Xcode 26.6. Když se runner nepřidělí do 30 sekund, sestavení zkusí stejný commit na tom druhém. Po pěti přepnutích už počká na poslední z nich. |

Stažený soubor se před sestavením zkontroluje, takže přihlašovací stránka v HTML nebo neúplné stažení skončí chybou hned.

<details>
<summary><b>Sestavení na Macu a Linuxu (předem sestavená sada)</b></summary>

<br>

#### Sestavení ze zdrojového kódu na Macu

Theos nainstaluj do `~/theos` a přes `xcode-select` vyber Xcode, které má SDK pro iPhoneOS 26 nebo novější. Když použiješ jen SDK z `~/theos/sdks`, musíš sestavovat s `PIXIE=0` a přijdeš o rozšíření Živá aktivita a Otevřít v Retrine.

```sh
brew install make ldid zsign libimobiledevice
uv tool install "cyan @ git+https://github.com/asdfzxcvbn/pyzule-rw"
```

- **WireGuard:** Je součástí výchozího sestavení IPA a potřebuje přesně tu verzi Go, kterou určuje `WireGuard/go.mod`. S `WIREGUARD=0` se vynechá a Go nepotřebuješ.
- **Shadery Clover:** Výchozí sestavení obsahuje shadery založené na [SpyGdev/Clover](https://github.com/SpyGdev/Clover/tree/c259ed9d9b3ccd7a41011f5e074bc5ec5693838c) (GPL-3.0). Sestavení ze zdrojového kódu potřebuje Rust, Cargo a cíl `aarch64-apple-ios`. S `CLOVER=0` se Clover vynechá a Rust nepotřebuješ. Předem sestavené sady Clover obsahují.

Dešifrovanou `.ipa` vlož do `ipa/` (když tam je `Spotify-9.2.6.ipa`, má přednost; jinou vybereš přes `IPA=`) a spusť:

```sh
make release                 # 9.2.6: out/retrine-<version>-pixie.ipa
make release PIXIE=0         # bez Pixie: out/retrine-<version>.ipa
make release NO_PLUGINS=1    # odebere všechna rozšíření aplikace
make install                 # sestaví, podepíše tvým certifikátem a nainstaluje do zařízení
```

Na Macu si IPA z `make release` nechá ID Spotify `com.spotify.client`, pokud nenastavíš jiné: `BUNDLE_ID=<tvoje App ID> make release` (výchozí hodnota v GitHub Actions je `BUNDLE_ID=app.retrine.player`).

`make install` čte `SIGN_P12`, `SIGN_PROFILE` a `SIGN_P12_PASSWORD` ze souboru `.signing.env`; zkopíruj `.signing.env.example` a vyplň ho. První sestavení asi minutu čte z IPA příznaky Spotify. Znovu je vytvoříš přes `make flags`.

#### Složení na Linuxu z předem sestavené sady

Na Linuxu složíš IPA bez kompilace. Z vydání si do stejné složky stáhni `retrine-prebuilt-kit.tar.gz` a `retrine-prebuilt-kit.tar.gz.sha256` (tvoje kopie zdrojového kódu musí odpovídat tagu tohoto vydání). Potřebuješ `python3`, `unzip`, `ldid` (`bash scripts/install-ldid.sh <složka>`) a `cyan`, na arm64 Linuxu navíc `lief` v prostředí `cyan`. GitHub Actions postupuje stejně: nejdřív skládá na Linuxu a na macOS kompiluje, jen když sada neodpovídá.

```sh
python3 -B scripts/prebuilt_kit.py verify-extract retrine-prebuilt-kit.tar.gz --out kit --check-inputs
make release PREBUILT=kit
```

#### Rozšíření pro Safari (Otevřít v Retrine)

V **Nastavení > Safari > Rozšíření** zapni **Otevřít v Retrine** a povol ho na `open.spotify.com`, `spotify.link` a `spotify.app.link`. Když otevřeš přímo stránku skladby, alba, interpreta, playlistu, podcastu nebo epizody, rozšíření ji jednou zkusí otevřít v Retrine. Když zůstaneš v Safari, klepni vpravo dole na **Otevřít v Retrine**. Na stránkách profilů (`user`), vložených přehrávačů (`embed`) a pozvánek do Jamu (`socialsession`) funguje jen tlačítko.

Když v Safari zůstane adresa `spotify.link` nebo `spotify.app.link`, klepni na tlačítko. Pokud tě krátký odkaz přesměruje na stránku s hudbou dřív, než se rozšíření spustí, chová se stejně jako každá přímo otevřená stránka. Rozšíření potřebuje vlastní App ID, takže ho nepoužiješ po sestavení s `NO_PLUGINS=1`, ani když rozšíření odebere podepisovací nástroj s bezplatným účtem.

#### Zachování aplikace pro Apple Watch (experimentální)

`scripts/pipeline.sh <ipa> --no-flex --keep-watch` zachová aplikaci Spotify pro Apple Watch (**nevyzkoušeno**). Při dešifrování na iPhonu z ní zůstane jen část pro arm64, takže potřebuješ Apple Watch Series 9, Ultra 2 nebo novější. K tomu je potřeba podepisovací nástroj, který změní ID aplikace pro Watch podle tvého App ID a podepíše ji samostatným profilem s podporou Watch. `make install` to zatím neumí.

</details>

## Podepsání a ID balíčku

| ID balíčku | Co se stane při instalaci |
|---|---|
| `app.retrine.player` · výchozí v GitHub Actions | Nainstaluje se vedle Spotify. Přihlášení, nastavení a stažené skladby z instalace se starým výchozím ID zůstanou v původní aplikaci. |
| `com.spotify.client` · výchozí pro `make release` na Macu | Nahradí Spotify, pokud je výsledné ID při podpisu `com.spotify.client`. S tímto ID podepisuj i aktualizace Retrine, které máš nainstalované se starým výchozím ID. |

Na Macu `make install` aplikaci znovu podepíše přesným App ID z tvého provisioning profilu. S profilem typu wildcard zůstane ID balíčku z IPA.

**ID balíčku musí být stejné jako App ID tvého podpisového certifikátu.** ID rozšíření se řídí podle něj. Když se liší, aplikace poběží, ale klepnutí na přehrávač na zamykací obrazovce ji neotevře. Které ID použít, ti ukáže upozornění při prvním spuštění.

<details>
<summary>Podepisovací nástroje a bezplatné Apple ID</summary>

- Ve Feather zadej App ID do pole **Identifier** a **PPQ protection** nech vypnuté. AltStore, SideStore a Sideloadly to nastaví samy.
- Podpis s bezplatným Apple ID platí **7 dní**. Datum konce platnosti najdeš v Nastavení modu.
- Bezplatné účty mají nízký limit na počet App ID a každé rozšíření potřebuje vlastní, takže většinou musíš zapnout **Remove every app extension**. Přijdeš tím i o Živou aktivitu, akci Otevřít v Retrine v nabídce sdílení a rozšíření Spotify pro widgety, Siri a oznámení.
- Když s bezplatným Apple ID podepíšeš `com.spotify.client`, zaregistruje se toto ID na tvůj účet Apple. Výchozí ID v GitHub Actions se změnilo, protože přibývalo hlášení, že bezplatné účty přišly o možnost podepisovat. Přesná příčina není potvrzená.

</details>

## WireGuard a proxy

> [!WARNING]
> Tohle **není VPN pro celé zařízení a nezaručuje, že nic neunikne.** Přes tunel nebo proxy vede jen prověřené cesty Spotify, a když to nejde, hlídané cesty zablokuje. Nepovažuj to za bezpečnostní hranici.

- Je součástí výchozího sestavení, ale zůstane vypnuté, dokud neimportuješ `.conf` nebo neuložíš proxy, nezapneš ho a nerestartuješ Spotify.
- Nepokrývá: relace na pozadí, přihlášení přes web, `AVURLAsset`, provoz před spuštěním tweaku, výjimky pro místní síť a přehrávání na jiných zařízeních Connect.
- WireGuard se na síť napojí, jen když spuštěné soubory Spotify odpovídají těm, které se prověřily při sestavení. Ve verzích nevyzkoušených na skutečném zařízení může část provozu tunel obejít.
- Sestavení bez WireGuardu (`WIREGUARD=0`) nic nesměruje ani neblokuje, i když byl předtím zapnutý.

Celý návrh, pokrytí a omezení: [docs/wireguard.md](docs/wireguard.md) (anglicky)

## Nativní stahování v Pixie (experimentální)

Sestavená IPA ve výchozím stavu obsahuje nativního správce stahování Pixie včetně offline zálohy a automatického ukládání textů. Verze Spotify **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4**, **9.2.6** a **9.2.10** používají profily z repozitáře. U ostatních se místa pro úpravu vyhledají a ověří v IPA při sestavení. Když se některé nepodaří ověřit, nic se neodhaduje a sestavení se zastaví. Pixie vynecháš přes `PIXIE=0` (`--no-pixie` v pipeline).

- **9.2.0 a 9.2.2:** Na skutečném zařízení je ověřené stažení skladby, zachování po restartu aplikace a smazání. U 9.2.2 také stahování alb, offline přehrávání a export do M4A a Ogg.
- **9.2.4 a 9.2.6:** Na skutečném zařízení je ověřené stahování skladeb, u 9.2.6 také zachování po restartu, offline přehrávání a export.
- **9.2.10 (experimentální kompatibilita):** Pole s limity a rezervacemi se přesunula za ukazatele a profil i běhový adaptér se tomu přizpůsobily. Na telefonu je ověřené stahování a offline přehrávání v letovém režimu. Offline přehrávání po studeném startu a export zatím ověřené nejsou.
- Dlouhodobé obnovování offline licence zatím není ověřené.

Podporované verze a omezení: [docs/pixie.md](docs/pixie.md) (anglicky)

## Aktualizace a řešení potíží

### Aktualizace

**Nastavení modu → Mod → Aktualizace** kontroluje [GitHub Releases](https://github.com/oneulddu/Retrine/releases) tohoto repozitáře a ukazuje seznam změn všech novějších vydání. Když vyjde nové vydání, pár sekund po otevření Spotify se zobrazí okno s aktualizací, pro každé vydání jednou. Beta verze se kontrolují, jen když je zapnuté **Včetně beta verzí** (v beta verzích je zapnuté už ve výchozím stavu).

K vydáním se IPA nepřikládá. Aktualizuješ tak, že synchronizuješ svůj fork (**Sync fork**) a znovu spustíš workflow, nebo si na Macu stáhneš nejnovější zdrojový kód a spustíš `make release`.

### Rychlé řešení potíží

Všechny nabídky a výchozí hodnoty popisuje [uživatelská příručka](docs/user-guide.en.md) (anglicky), další odpovědi najdeš v [častých dotazech a řešení potíží](docs/faq.en.md) (anglicky).

| Příznak | Co zkontrolovat |
|---|---|
| Klepnutí na přehrávač na zamykací obrazovce neotevře Spotify | Ověř, že **Bundle ID** v IPA je stejné jako App ID tvého podpisového certifikátu. Ve Feather nech **PPQ protection** vypnuté. |
| Bezplatné Apple ID narazí na limit App ID | Při sestavení IPA zapni **Remove every app extension** (`NO_PLUGINS=1`). |
| Nový vzhled se na iOS starším než 26 zasekne | Otevři aplikaci znovu. Retrine se samo vrátí k vlastnímu vzhledu Spotify a všechny ostatní funkce zůstanou zapnuté. |
| Hudební haptika iOS se na pozadí zastaví | Místo ručního vložení `.deb` sestav celou IPA Retrine, která obsahuje potřebné oprávnění pro běh na pozadí. |
| Po zapnutí WireGuardu/proxy je provoz zablokovaný | V upozornění na obnovení vyber **Vypnout VPN v aplikaci** a restartuj Spotify. |

### Komunita, hlášení chyb a návrhy funkcí

S dotazy, pomocí s nastavením i novinkami o vydáních se připoj ke komunitě na [Discordu](https://discord.gg/mWHvvFhBrz) nebo [Telegramu](https://t.me/RetrineChat).

V [Issues](https://github.com/oneulddu/Retrine/issues/new/choose) založ hlášení podle šablony **Bug report** nebo **Feature request**. Verzi modu a Spotify najdeš v **Nastavení modu → Mod**. Když přiložíš i soubor z volby **Exportovat nastavení** na stejné stránce, chyby závislé na konkrétním nastavení se najdou mnohem snáz.

## Pro vývojáře

- [AGENTS.md](AGENTS.md): vrstvy zdrojového kódu, kontroly a příkazy pro sestavení
- [docs/tweaks.md](docs/tweaks.md): architektura zdrojového kódu a mapa modulů v `tweak/Sources/`
- [CHANGELOG.md](CHANGELOG.md): úplná historie vydání
- [docs/wireguard.md](docs/wireguard.md): architektura a ověření WireGuardu / proxy
- [docs/pixie.md](docs/pixie.md): cíle a omezení nativního stahování v Pixie
- [icons/README.md](icons/README.md): katalog alternativních ikon aplikace a návod na jejich vytvoření

## Poděkování

Retrine staví na projektu [Vitrine](https://github.com/My-Name-Is-Jeff/vitrine), který vznikl jako fork [spoti.pw](https://github.com/skopevoj/spoti.pw) od Vojtěcha Škopka. Výchozím bodem byla verze 0.21.1 (commit `c790445`, 2026-09-23), poslední vydaná pod licencí GPL-3.0.

- O vložení tweaku se stará [cyan](https://github.com/asdfzxcvbn/pyzule-rw), sestavuje ho [Theos](https://theos.dev) a strukturu obrazovek (view tree) prohlíží [FLEX](https://github.com/FLEXTool/FLEX) (sestavení AutoFLEX od hopeless ve `vendor/`).
- Blokování reklam, stav Premium a několik alternativních ikon aplikace pochází z [EeveeSpotify Reincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated).
- Nativní stahování v Pixie pochází z [Glongq/Vitrine-Pixie](https://github.com/Glongq/Vitrine-Pixie); úplné uvedení autorů je v [docs/pixie.md](docs/pixie.md).
- Zpracování shaderů Metal a karty s textem na zamykací obrazovce staví na [SpyGdev/Clover](https://github.com/SpyGdev/Clover/tree/c259ed9d9b3ccd7a41011f5e074bc5ec5693838c) (GPL-3.0).
- Kód třetích stran pro zvukové efekty a jeho licence uvádí [vendor/audio/README.md](vendor/audio/README.md). Oddělení vokálů v karaoke používá Mel-Band RoFormer (MIT).

## Licence

[GPL-3.0](LICENSE). Projekt není nijak spojený se Spotify.
