# Handoff: Kdenlive Live Control

## Current project

- Local path: `G:\Projects\AI\Kdenlive-Live-Control`
- GitHub: `https://github.com/AlchKosac/Kdenlive-Live-Control`
- Git branch: `master`, published commit is already pushed
- Kdenlive executable: `C:\Program Files\Kdenlive\bin\kdenlive.exe`
- Kdenlive version: 26.08.3

## MCP configuration

The Codex MCP configuration is in `C:\Users\kosac\.codex\config.toml`.
The Kdenlive server needs these paths:

```text
KDENLIVE_MCP_ALLOWED_ROOTS=G:\Projects\AI\Black&White;G:\Projects\AI\Kdenlive-Live-Control
KDENLIVE_MCP_KDENLIVE=C:\Program Files\Kdenlive\bin\kdenlive.exe
KDENLIVE_MCP_MELT=C:\Program Files\Kdenlive\bin\melt.exe
KDENLIVE_MCP_LIVE_BRIDGE=G:\Projects\AI\Kdenlive-Live-Control\bridge\open-kdenlive-project.ps1
```

If `mcp__kdenlive` is missing, the Codex chat is still attached to the old
workspace path or needs to be opened as a new chat under the current project.

## Test media and requested edit

Input videos:

- `test\2\short_1.mp4`
- `test\2\short_2.mp4`

Both are 768x1376, 24 fps, about 10.125 s. The requested result is a YouTube
Short assembled on two visible video tracks, with the second clip aligned to
the matching continuation frame, a short visual fade/mix at the overlap, one
audible soundtrack with the second audio lowered, and overall loudness/light
normalization.

The first image-similarity pass found the strongest low-resolution visual
match near `short_1` frame 238 and `short_2` frame 17. This remains a legacy
fixture for verifying the match/fade workflow; generated test projects are not
the user's canonical project.

## Verification recipe for a fresh Codex session

1. Verify `mcp__kdenlive__diagnose_environment` reports `ready: true`.
2. Create a new project in `test\2`, preferably `youtube_short_test.kdenlive`.
3. Add both videos to the bin and place them on V1/V2.
4. Align around the candidate overlap, using a short mix/fade.
5. Lower or mute the second audio clip and keep one normalized audio result.
6. Open the result with `open_project_live` so the user can watch Kdenlive update.
7. Do not touch the user's main Kdenlive project.

## Development rule

- When the MCP is missing a needed project profile, effect, transition, or other
  editing capability, extend the MCP/tooling implementation instead of silently
  changing the source frame rate or using an unrelated workaround.
