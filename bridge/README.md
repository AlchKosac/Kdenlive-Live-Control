# Kdenlive live bridge

This folder contains the Windows live helper used by the extended
`mcp-kdenlive` server. It opens or reloads a `.kdenlive` project in the running
Kdenlive instance through Kdenlive's own Windows IPC, without mouse input. The
project-editing MCP tools remain the source of truth; the live tool is the
projection into the visible application.

The helper intentionally asks Kdenlive to open the project instead of replacing
a file that Kdenlive currently has in memory. This avoids the common failure
mode where Kdenlive later overwrites an externally edited project.
