# Kdenlive live bridge

This folder contains the Windows live helper used by the extended
`mcp-kdenlive` server. It opens or reloads a `.kdenlive` project in the running
Kdenlive instance through Kdenlive's own Windows IPC, without mouse input. The
project-editing MCP tools remain the source of truth; the live tool is the
projection into the visible application.

The launcher reuses an existing visible Kdenlive instance through its normal
Open action. It starts Kdenlive only when no usable instance is running, so
repeated live updates do not create a new process for every project copy.

The helper intentionally asks Kdenlive to open the project instead of replacing
a file that Kdenlive currently has in memory. This avoids the common failure
mode where Kdenlive later overwrites an externally edited project.

## Finding a matching cut frame

For repeated edits, `find-video-match.ps1` compares the last frame of a
reference clip with a frame range in the next clip using FFmpeg SSIM. It keeps
the source frame rate and reports the best candidate frames:

```powershell
.\find-video-match.ps1 -Reference ..\test\2\short_1.mp4 -Candidate ..\test\2\short_2.mp4 -StartFrame 0 -EndFrame 80
```

Use the reported frame as a candidate, then verify the actual overlap in
Kdenlive. SSIM is a fast ranking method; it does not replace the final visual
check when objects move independently.

## Adaptive brightness matching

`adaptive-brightness-match.ps1` compares median luma values and reports the
Brightness factor to apply to the candidate clip. It suppresses corrections
below the configured tolerance:

```powershell
.\adaptive-brightness-match.ps1 -Reference ..\test\2\short_1.mp4 -Candidate ..\test\2\short_2.mp4
```
