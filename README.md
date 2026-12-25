# Dugout (Lite Edition)

**100% offline PC Career Mode companion dashboard for EA SPORTS FC 26.**

Built as a student side project to turn your FC 26 Career Mode save into a living football world — running locally on `http://localhost:8726` with zero telemetry, zero external scraping, and zero bundled third-party images.

- **Download:** Grab the latest `Dugout_vX.Y.Z_Lite.zip` from the **Releases** tab on the right.
- **Community & Support:** [Discord](https://discord.gg/xUfBFfPzz)
- **Full Edition:** [Ko-fi](https://ko-fi.com/rydenood)

---

## Lite Edition vs. Full Edition

| Feature | Lite Edition (Free) | Full Edition ([Ko-fi](https://ko-fi.com/rydenood)) |
| :--- | :---: | :---: |
| **Overview, Club Inspector & Club Squad (Skill Radar)** | Live | Live |
| **Manager Profile & Multi-Save Profiles** | Live | Live |
| **Global Wiki & Career History Tracker** | Live | Live |
| **Matchday Press Wire (Fictional Media Desk)** | Live | Live |
| **Custom Local Portraits, Club Badges & Custom Labels** | Live | Live |
| **Awards Race & Ceremony Gala** | Static Preview | Live Sync |
| **All-Time GOAT Tier & Era Dynasties** | Static Preview | Live Sync |
| **Museum, Trophy Cabinet & Yearbook** | Static Preview | Live Sync |
| **22-Persona Fan Pulse, Pub Debates & Legend Combos** | — | Live Sync |

---

## Requirements

- **EA SPORTS FC 26 (PC)** — Offline Career Mode
- **FC 26 Live Editor** matching your current game version (tested on `v26.3.x`).
  - Live Editor is **not** included in this repository — get the official release directly from [xAranaktu on Patreon](https://www.patreon.com/xAranaktu).

---

## 2-Step Install

1. Download the latest **`Dugout_vX.Y.Z_Lite.zip`** from **Releases** (or clone this repo), extract it anywhere on your PC (e.g., `C:\Games\Dugout`), and double-click **`Install.bat`**.
   - Select your FC 26 Live Editor folder when prompted.
   - The installer copies the 2 Lua scripts into `<LiveEditor>\lua\autorun\` and creates a **Dugout** Desktop shortcut.
2. Launch **FC 26** through Live Editor, load your Career Mode save, and double-click **Dugout** (or `Start_Dashboard.bat`).
   - Your browser opens `http://localhost:8726` automatically.
   - Starting a brand-new save? Create or switch a Save Profile in the **System** tab first, then run `tools\02_sync_world_evo_now.lua` once in Live Editor.

---

## Custom Local Assets & Labels (Optional)

Dugout renders clean built-in shields and initials by default. To add your own local PNGs on your PC:

- **Player portraits:** `custom_assets\faces\{player_id}.png` (or `p{player_id}.png`)
- **Club badges:** `custom_assets\badges\{club_slug}.png` (e.g. `fc_barcelona.png`)
- **In-app upload:** Click your Manager avatar or a regen portrait in the dashboard to upload any local image.
- **Custom labels:** Rename `custom_assets\custom_labels.example.json` to `custom_labels.json`, edit any award or media desk name, and refresh (`Ctrl + F5`).

---

## Troubleshooting

- **Windows SmartScreen ("Windows protected your PC"):** Click **More info -> Run anyway** (standard for unsigned `.bat`/`.ps1` scripts).
- **Dashboard shows "WAITING FOR SAVE":** Make sure FC 26 was launched via Live Editor, load your Career Mode save, and advance 1 in-game day (or run `tools\02_sync_world_evo_now.lua` in Live Editor).
- **Need help or found a bug?** Hop into the [Discord server](https://discord.gg/xUfBFfPzz).

---

## License & Disclaimer

Personal, non-commercial use only — see [LICENSE](LICENSE).

This project is not endorsed by or affiliated with Electronic Arts Inc. or its licensors. All media outlets, journalists, and studio pundits in the News Desk are fictional personas created for entertainment.
