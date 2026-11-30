# Kdenlive Live Control — help

## Co máme

| Vrstva | Účel | Stav |
| --- | --- | --- |
| `mcp-kdenlive` | Čte a zapisuje `.kdenlive` projekt, timeline, efekty, audio a render | Funkční, file-based |
| Windows bridge | Otevírá/reloaduje projekt v jedné instanci Kdenlive | Funkční |
| Video Match | Hledá nejbližší návazný snímek pomocí FFmpeg SSIM | Funkční |
| Adaptive Brightness Match | Porovnává luma a doporučí/aplikuje korekci jasu | Funkční |
| MLT capability catalog | Zjišťuje nativní filtry a přechody instalovaného MLT | Základ hotový |
| Generic track transition | Přidá MLT transition mezi dvě sequence tracks v určeném rozsahu | Funkční |
| MCP transition extension | Registruje `add_track_transition` a `apply_track_transition_live` v lokálním MCP serveru | Ověřeno v aktivním Python prostředí |

## Užitečné příkazy

Najít návazný snímek:

```powershell
.\bridge\find-video-match.ps1 `
  -Reference test\2\short_1.mp4 `
  -Candidate test\2\short_2.mp4 `
  -StartFrame 0 -EndFrame 80
```

Porovnat jas:

```powershell
.\bridge\adaptive-brightness-match.ps1 `
  -Reference test\2\short_1.mp4 `
  -Candidate test\2\short_2.mp4
```

Vypsat nativní MLT filtry a přechody:

```powershell
.\bridge\list-mlt-capabilities.ps1
```

Export katalogu do JSON:

```powershell
.\bridge\list-mlt-capabilities.ps1 -Json test\2\mlt-capabilities.json
```

Přidat přechod mezi tracky do bezpečné kopie projektu:

```powershell
.\bridge\add-track-transition.ps1 `
  -Project test\2\youtube_short_24fps_match_brightness.kdenlive `
  -Service luma -ATrack 1 -BTrack 2 -InFrame 237 -OutFrame 250
```

`add-track-transition.ps1` ve výchozím režimu vytvoří nový soubor
`.transition-<service>.kdenlive`. `-InPlace` použij jen vědomě, ideálně po zavření
projektu nebo kontrole revize, protože současný bridge je souborový a Kdenlive může
mít neuložené změny v paměti. Název `-Service` musí být nativní MLT service; ověř ho
přes `list-mlt-capabilities.ps1`.

MCP wrapper přidává dva nástroje:

- `add_track_transition` — zapíše přechod do nové projektové kopie.
- `apply_track_transition_live` — provede stejný zápis a následně kopii otevře v
  jediné viditelné instanci Kdenlive.

To stále není interní API Kdenlive: živé zobrazení se obnovuje standardní akcí Open,
ale editace a refresh jsou nyní jedna MCP operace.

## Jak probíhá editace

1. MCP provede bezpečnou změnu v kopii `.kdenlive` souboru.
2. Bridge načte výsledný projekt do jediné viditelné instance Kdenlive.
3. Kdenlive zobrazuje výsledek, ale zatím není přímým editorem řízeným MCP v paměti.

Neuložené změny v Kdenlive je nutné před reloadem uložit nebo vědomě zahodit.

## Další plán

1. Převést MLT capability catalog do MCP nástroje `list_capabilities`.
2. Zabalit obecný track transition helper přímo do MCP capability.
3. Zachovat jeden kanonický projekt a historii změn.
4. Prověřit skutečné live napojení; stock Kdenlive zatím neposkytuje spolehlivé veřejné API pro zápis živé timeline.
