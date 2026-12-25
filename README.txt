====================================================================
  DUGOUT v1.0.13 (LITE EDITION) - PC CAREER MODE COMPANION
====================================================================

LITE EDITION vs FULL EDITION
----------------------------
Included Live in Lite Edition:
  - Overview, Club Inspector, Club & Squad (with Skill Radar), Manager,
    Global Wiki, Matchday Press Wire, Custom Assets & Custom Labels.
Static Preview Only in Lite Edition (Full Edition adds live sync):
  - Awards Race & Ceremony Gala, All-Time GOAT Tier, Museum & Yearbook,
    22-Persona Fan Pulse, Pub Debates, Legend Combos & Historic Run Alerts.
Full Edition: https://ko-fi.com/rydenood

100% OFFLINE LOCAL COMPANION
----------------------------
Dugout runs completely locally on your PC (http://localhost:8726).
It does not bundle third-party images, scrape external websites, or send
your save data anywhere online.

REQUIREMENTS
------------
- PC copy of EA SPORTS FC 26 (Offline Career Mode)
- FC 26 Live Editor matching your current game version (tested on the
  latest v26.3.x builds; older v26.1.x builds may lack some Lua API
  features).
  Note: Live Editor is NOT included in this download -- grab the
  official version for your game build separately:
  https://www.patreon.com/xAranaktu
  (Never download Live Editor from unofficial re-upload sites.)

2-STEP INSTALL
--------------
1. Extract this ZIP anywhere on your PC (e.g., C:\Games\Dugout)
   and double-click Install.bat.
   - Pick your FC 26 Live Editor folder when prompted.
   - The installer copies the 2 Lua scripts into <LiveEditor>\lua\autorun\
     and places a "Dugout" shortcut on your Desktop.
2. Launch FC 26 through Live Editor, load your Career Mode save, and
   double-click "Dugout" (or Start_Dashboard.bat).
   - Your browser will open http://localhost:8726 automatically.
   - Starting a brand-new save? Create/switch a Save Profile in the System
     tab first, then run tools\02_sync_world_evo_now.lua once in Live Editor.

OPTIONAL: BRING YOUR OWN CUSTOM ASSETS & LABELS
-----------------------------------------------
The dashboard renders clean built-in shields and initials by default.
If you want to add your own local PNGs on your PC:
  - Player portraits : custom_assets\faces\{player_id}.png or p{player_id}.png
  - Club badges      : custom_assets\badges\{club_slug}.png (e.g. fc_barcelona.png)
  - In-app upload    : Click your Manager avatar (or a regen portrait) in
                       the dashboard to upload any local image.

Want to rename award titles or media desks locally?
  - Rename custom_assets\custom_labels.example.json -> custom_labels.json
  - Edit any value inside and refresh the browser (Ctrl + F5).

TROUBLESHOOTING
---------------
- Windows SmartScreen / "Windows protected your PC":
  Click "More info" -> "Run anyway" (standard for unsigned .bat/.ps1 tools).
- Browser shows "Site can't be reached" or port 8726 conflict:
  Close any old PowerShell window, or run in PowerShell:
    Get-NetTCPConnection -LocalPort 8726 -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force }
  Then run Start_Dashboard.bat again.
- Dashboard says "WAITING FOR SAVE":
  Make sure FC 26 was launched via Live Editor, load your Career Mode save,
  and advance 1 day (or run tools\02_sync_world_evo_now.lua in Live Editor).

BUG REPORT TEMPLATE (DISCORD: https://discord.gg/xUfBFfPzz)
-------------------------------------------------------------
- Dugout Version       : v1.0.13
- Live Editor Version  :
- What happened        :
- Steps to reproduce   :
- Browser / OS         : (e.g., Chrome / Windows 11)

DISCLAIMER
----------
This project is not endorsed by or affiliated with EA or its licensors.
All media outlets, journalists, and studio pundits in the News Desk are
fictional personas created for entertainment.