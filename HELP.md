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
| Master Audio Sync | Najde posun audia take vůči hlavnímu audiu korelací PCM a vrátí JSON s offsetem a jistotou | První funkční vrstva |
| Take Folder Analyzer | Projde celou složku takeů a vytvoří lipsync manifest seřazený podle shody | Funkční audio vrstva |
| Scene Detector | Najde přirozené střihové body a scény pomocí FFmpeg scene score | Funkční fallback bez Python balíků |
| Keyframe Extractor | Vytvoří reprezentativní snímky pro obsahovou/vision analýzu | Funkční lokální vrstva |

### Versioned Kdenlive container

Živé otevírání projektu používá `bridge/kdenlive-container.ps1`. Podle verze
instalovaného Kdenlive vyhledá manifest v `container/versions/<verze>/`.
Side-by-side runtime spustí pouze tehdy, když je manifest povolený, runtime
existuje a případný hash základní instalace souhlasí. Instalaci Kdenlive nikdy
nepřepisuje. Pokud validní runtime není k dispozici, automaticky použije
stávající stock/file-backed launcher.

Kořen kontejneru lze změnit přes `KDENLIVE_MCP_CONTAINER_ROOT`.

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

Najít začátek take v hlavním audiu:

```powershell
.\bridge\match-master-audio.ps1 `
  -MasterAudio audio\master.wav `
  -TakeVideo video\take_07.mp4 `
  -WindowSeconds 4 `
  -OutputJson analysis\take_07.audio-sync.json
```

Výstup obsahuje `master_start_seconds`, `offset_seconds`, ekvivalent v 24 fps,
korelační skóre, `confidence` a skutečné `take_fps`. Tato první vrstva funguje tam, kde take obsahuje
stejný nebo dostatečně podobný referenční zvuk jako master. Vizuální korekční
vrstvu lze spustit přes `analyze-visual-lipsync.py`: detekuje obličej a
normalizovaný pohyb dolní části obličeje. Je to kandidátní signál pro zpřesnění
audio/WhisperX času, nikoli náhrada hlavních časových značek.

Pro celou složku takeů:

```powershell
.\bridge\analyze-take-folder.ps1 `
  -MasterAudio audio\master.wav `
  -TakesFolder video\takes `
  -OutputJson analysis\lipsync-manifest.json `
  -Recurse
```

Manifest rozlišuje `matched`, `low_confidence` a `unusable_audio`. Nízká korelace
se nepoužije jako automaticky potvrzený lipsync; zůstane kandidátem pro vizuální
analýzu nebo ruční kontrolu.

Při následném buildu se `take_fps` používá pro source-in/source-out a FPS projektu
se používá pro pozici na timeline. To zabraňuje posunu při kombinaci 24/25/30fps
materiálu.

Transcript backend:

```powershell
.\bridge\setup-lipsync.ps1
& .\.lipsync-venv\Scripts\python.exe .\bridge\transcribe-master-audio.py `
  audio\master.wav `
  --output-json analysis\master.transcript.json `
  --model tiny --device cpu --compute-type int8
```

Model lze stáhnout předem (váhy se necommitují do GitHubu):

```powershell
.\bridge\setup-lipsync.ps1 -DownloadModel -Model tiny `
  -ModelCache D:\ai-toolkit\models\huggingface -Language cs
```

Při offline použití lze místo názvu modelu předat lokální adresář přes
`--model-path`. Pokud Hugging Face není dostupný, setup prostředí stále projde;
selže pouze volitelný download krok.

Stejný cache adresář lze při zpracování předat transkriptoru přes
`--cache-dir D:\ai-toolkit\models\huggingface`.

Celé prostředí lze ověřit bez zápisu do projektu:

```powershell
.\bridge\diagnose-bridge.ps1 | ConvertFrom-Json | Format-List
```

Diagnostika uvádí také dostupné render backendy: Kdenlive CLI a fallback přes
MLT/melt.

## Render finálního videa

Finální export už poskytuje upstream MCP vrstva. Nejprve lze použít
`list_render_presets`, potom synchronní `render_project` nebo asynchronní
`start_render` a následně `get_render_job`. Nastavení rozlišení, FPS, kodeku a
bitrate se volí přes konkrétní Kdenlive render preset; bridge proto nevytváří
nekompatibilní vlastní exportní formát.

Setup používá Python 3.12 a CPU build PyTorch, protože WhisperX/onnxruntime zatím
nemají kompatibilní wheels pro naše Python 3.15 MCP prostředí. Modelové váhy se
stahují do uživatelské cache a nejsou součástí GitHubu.

Do manifestu lze přidat také přirozené střihové body:

```powershell
.\bridge\analyze-take-folder.ps1 `
  -MasterAudio audio\master.wav `
  -TakesFolder video\takes `
  -OutputJson analysis\lipsync-manifest.json `
  -IncludeScenes -SceneThreshold 0.35
```

Samostatně lze analyzovat jeden soubor přes `detect-video-scenes.ps1`. Tato vrstva
není sémantické porozumění obsahu; pouze najde vizuální změny, které se hodí jako
bezpečné hranice pro další výběr záběrů.

Vytvořit reprezentativní snímky pro vision analýzu:

```powershell
.\bridge\extract-keyframes.ps1 `
  -Video video\takes\take_07.mp4 `
  -OutputDirectory analysis\keyframes\take_07 `
  -IntervalSeconds 2 `
  -Width 384 `
  -OutputJson analysis\take_07.keyframes.json
```

Keyframe manifest je záměrně oddělený od edit plánu: nejprve lze popsat obsah
záběrů (postavy, akce, nálada, směr pohybu) a teprve potom tyto popisy použít při
výběru podle scénáře.

Vision anotace lze do lipsync manifestu připojit deterministickým merge krokem:

```powershell
.\bridge\apply-content-annotations.ps1 `
  -Manifest analysis\lipsync-manifest.json `
  -Annotations analysis\vision-annotations.json `
  -OutputJson analysis\lipsync-manifest-content.json
```

Anotace se párují podle `file`, `path` nebo `name` a slučují pole `tags`,
`subjects` a `actions`. Stejnou operaci poskytuje MCP nástroj
`apply_content_annotations`.
Referenční vstupní formát je v `examples\vision-annotations.json`.
Anotace může obsahovat také pole `keyframes`; jejich `content` se při merge
sloučí do obsahu takeu a zachová se tak informace o objektech, které se objeví
jen v části záběru.

MCP wrapper přidává vlastní nástroje:

- `add_track_transition` — zapíše přechod do nové projektové kopie.
- `apply_track_transition_live` — provede stejný zápis a následně kopii otevře v
  jediné viditelné instanci Kdenlive.
- `plan_edit_from_scenario` — vytvoří `edit-plan.json` z manifestu a scénářových
  beatů a vrátí nevyřešené beaty místo náhodných výběrů.
- `apply_content_annotations` — připojí externí vision metadata k takeům podle
  cesty nebo názvu souboru.
- `prepare_lipsync_pipeline` — spustí celou přípravu manifestu, volitelnou
  transkripci, anotace a scénářový edit plan v jednom MCP volání.
- `prepare_and_build_lipsync_project` — po přípravě automaticky vytvoří
  Kdenlive projekt; unresolved beat nevyplní náhodným klipem.
- `list_capabilities` — vrátí nativní MLT filtry a přechody instalované v
  aktuálním Kdenlive, případně filtrované podle názvu.
- `validate_edit_plan` — read-only kontrola plánu před buildem bez zápisu do
  projektu.
- `diagnose_bridge` — read-only kontrola Kdenlive, MLT, FFmpeg, WhisperX a
  modelů na D:.
- `diagnose_live_control` — rozliší stock file-backed režim od volitelného
  custom scripting adapteru přes `KDENLIVE_MCP_LIVE_API`.
- `invoke_live_plugin` — pošle povolenou timeline operaci přes named pipe do
  vlastního Kdenlive buildu; bez pluginu vrátí jasnou konfigurační chybu.
- `create_speed_adjusted_media` — vytvoří slowmotion nebo zrychlenou kopii;
  `speed=0.5` zpomalí video na polovinu, `speed=2.0` ho zrychlí dvojnásobně.
- `create_logo_overlay_media` — vyrenderuje logo přes video s pozicí `x/y`,
  velikostí a průhledností; výsledný klip lze vložit do projektu.
- Pro nativní samostatný overlay track použij upstream nástroje
  `add_media_to_bin`, `add_track(kind="video")` a `insert_clip`; obrázek tak
  zůstane samostatným klipem v timeline a nemusí se vypálit do zdrojového videa.
- `normalize_audio_media` — normalizuje finální nebo master audio na cílové
  LUFS, true peak a loudness range.
- `get_project_history` — read-only vrátí poslední buildy projektu z jeho
  `.history.json`, nejnovější záznamy jsou první.

Barevná korekce, postprocessing, výřezy a maskování se řeší přes upstream MCP
nástroje `list_effects`, `add_effect`, `update_effect` a `remove_effect`.
Přesný název služby a parametry je vhodné nejprve ověřit v katalogu efektů,
protože se liší podle instalace MLT/Kdenlive.

Textové overlaye a hlasitost už mají přímé upstream nástroje:

- `add_title` — text na video tracku, pozice přes `align`/`vertical` nebo přesné `x/y`.
- `set_clip_volume` — konstantní hlasitost v dB (`0` beze změny, záporné hodnoty ztlumí).
- `set_clip_fades` — fade-in a fade-out klipu v rámech.
- `build_kdenlive_project_from_plan` — vloží naplánované takey do skutečného
  Kdenlive projektu; master audio zůstává na A1 a video jde na V1. Parametr
  `mix_duration` přidá mix mezi sousedními beaty a `open_live=true` výsledek
  rovnou otevře v jediné instanci Kdenlive.

To stále není interní API Kdenlive: živé zobrazení se obnovuje standardní akcí Open,
ale editace a refresh jsou nyní jedna MCP operace.

## Master audio a lipsync

Master audio je časová osa. Pro každý take se nejdříve hledá jeho zvukový offset,
potom se teprve rozhoduje o střihu podle scénáře. Plánovaná pipeline je:

1. `match-master-audio.ps1` — rychlé nalezení audio offsetu.
2. Transkript a word/phoneme timestamps — přesnější body pro dialog nebo zpěv.
3. Vizuální kontrola rtů a skóre jistoty — nutné u take bez použitelného audia.
4. `plan_edit_from_scenario` — výběr záběrů podle scénáře a lipsync skóre.
5. `build_kdenlive_project_from_plan` — oddělené video/audio tracky a master audio.

Z audio manifestu lze vytvořit první edit plan podle scénářových beatů:

```powershell
.\bridge\plan-edit-from-scenario.ps1 `
  -Manifest analysis\lipsync-manifest.json `
  -Scenario examples\lipsync-scenario.json `
  -OutputJson analysis\edit-plan.json `
  -Fps 24
```

Celou přípravu lze spustit jedním příkazem:

```powershell
.\bridge\prepare-lipsync-pipeline.ps1 `
  -MasterAudio video\master.wav `
  -TakesFolder video\takes `
  -Scenario examples\lipsync-scenario.json `
  -OutputDirectory analysis\run-01 `
  -IncludeScenes -TranscribeMaster -Language cs `
  -Annotations analysis\vision-annotations.json -ExtractKeyframes
```

Výstup obsahuje `lipsync-manifest.json`, případný `transcript.json` a
`edit-plan.json`. Pokud je předán `-Annotations`, vznikne také obohacený
`lipsync-manifest-content.json`. Samotné vytvoření Kdenlive projektu z plánu
zůstává oddělené, aby šel plán nejprve zkontrolovat.
Při `-ExtractKeyframes` přibude také složka `keyframes` s JSON manifestem pro
každý take.
Při `-IncludeVisualLipsync` přibude složka `visual-lipsync`; každý take dostane
časované vzorky pohybu dolní části obličeje jako korekční signál k audio/WhisperX.
Parametrem `-NormalizeMasterAudio` lze před matchingem a WhisperX vytvořit
normalizovaný master; cíle se nastavují přes `-IntegratedLoudness`, `-TruePeak`
a `-LoudnessRange`.

WhisperX transcript lze převést na titulkový soubor:

```powershell
& .\.lipsync-venv\Scripts\python.exe .\bridge\transcript-to-srt.py `
  analysis\run-01\transcript.json `
  --output analysis\run-01\subtitles.srt `
  --alignment 2 --position-x 960 --position-y 1000
```

`alignment` používá ASS kotvy 1–9; `position-x/y` jsou souřadnice v pixelech
projektu. Kdenlive upstream `import_subtitles` tyto ASS override tagy zachová.

Plán bezpečně označí beaty bez dostatečně jistého synchronizovaného take jako
`unresolved`; nevyplňuje je náhodným klipem. `preferred_files` je volitelná nápověda
ze scénáře, později ji nahradí sémantické tagy z vision analyzátoru.

Beat může obsahovat také `tags`, `subjects` a `actions`. Pokud má take v manifestu
obsahové pole se stejnými hodnotami, planner přidá shodu do `content_matches` a
upřednostní ho před časově podobným, ale obsahově nevhodným takeem.
Planner pro tuto shodu prohledává také `content.keyframes[*].content` a používá
čas keyframu relativně k takeu, takže tag se započítá jen v intervalu daného beatu.

Následné vytvoření projektu probíhá přes MCP nástroj:

```text
build_kdenlive_project_from_plan(
  plan="G:\\Projects\\AI\\Kdenlive-Live-Control\\analysis\\edit-plan.json",
  destination="G:\\Projects\\AI\\Kdenlive-Live-Control\\analysis\\auto-edit.kdenlive",
  profile="hdv_1080_25p",
  mix_duration=6,
  open_live=true
)
```

Parametr `profile` má výchozí hodnotu `auto`: bridge podle prvního plánovaného
videa zvolí nejbližší dostupný stock profil pro rozlišení, orientaci a FPS.
Pro skutečně vlastní rozměry lze stále předat existující custom projekt přes
`template`; výsledek vrací `profile_info` s metadaty a případnými odchylkami.

## Jak probíhá editace

1. MCP provede bezpečnou změnu v kopii `.kdenlive` souboru.
2. Bridge načte výsledný projekt do jediné viditelné instance Kdenlive.
3. Kdenlive zobrazuje výsledek, ale zatím není přímým editorem řízeným MCP v paměti.

Neuložené změny v Kdenlive je nutné před reloadem uložit nebo vědomě zahodit.

## Stav plánu

Implementační plán je uzavřený. Kanonický projekt, historie změn, automatická
analýza, lipsync, střih, audio, efekty, titulky, overlaye, render a single-instance
refresh jsou hotové a ověřené.

Přímé in-memory ovládání živé timeline bylo prověřeno na nainstalovaném Kdenlive
26.08.3. Jeho CLI nabízí otevření/import/render, ale neposkytuje veřejný příkaz
pro zápis timeline v běžící instanci. Proto zůstává podporovaným a bezpečným
řešením file-backed editace s následným refresh v jediné instanci Kdenlive.
Přímé řízení by vyžadovalo vlastní patch/fork Kdenlive s exportovaným scripting
API; to není součást stock instalace ani tohoto repozitáře.

Pro tento směr je v `plugin/` připravený Qt 6 IPC skeleton. Používá
`QLocalServer`/`QLocalSocket`, token na instanci a JSON řádky; vlastní Kdenlive
fork do něj doplní backend napojený na GUI thread a `TimelineModel`.
