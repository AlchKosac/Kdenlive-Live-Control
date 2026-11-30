# Kdenlive Live Control — help

## Co máme

| Vrstva | Účel | Stav |
| --- | --- | --- |
| `mcp-kdenlive` | Čte a zapisuje `.kdenlive` projekt, timeline, efekty, audio a render | Funkční, file-based |
| Windows bridge | Otevírá/reloaduje projekt v jedné instanci Kdenlive | Funkční |
| Video Match | Hledá nejbližší návazný snímek pomocí FFmpeg SSIM | Funkční |
| Adaptive Brightness Match | Porovnává luma a doporučí/aplikuje korekci jasu | Funkční |
| MLT capability catalog | Zjišťuje nativní filtry a přechody instalovaného MLT | Základ hotový |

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

## Jak probíhá editace

1. MCP provede bezpečnou změnu v kopii `.kdenlive` souboru.
2. Bridge načte výsledný projekt do jediné viditelné instance Kdenlive.
3. Kdenlive zobrazuje výsledek, ale zatím není přímým editorem řízeným MCP v paměti.

Neuložené změny v Kdenlive je nutné před reloadem uložit nebo vědomě zahodit.

## Další plán

1. Převést MLT capability catalog do MCP nástroje `list_capabilities`.
2. Přidat obecné přechody mezi V1/V2, nejen same-track mix.
3. Zachovat jeden kanonický projekt a historii změn.
4. Prověřit skutečné live napojení; stock Kdenlive zatím neposkytuje spolehlivé veřejné API pro zápis živé timeline.
