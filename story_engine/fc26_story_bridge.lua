-- =====================================================================
-- FC 26 LIVE STORY BRIDGE v5.1.5 (EXACT VERIFIED FC 26 SCHEMA)
-- Reads career_users + career_managerhistory + career_managerinfo
-- Live Standings via currenttableposition | ZERO GetRecordFieldValue Errors
-- =====================================================================
require 'imports/career_mode/enums'
require 'imports/career_mode/helpers'
require 'imports/other/helpers'

local STORY_DIR    = os.getenv("USERPROFILE") .. "\\Documents\\FC26_StoryEngine\\"
local function resolve_server_ps1()
    local f = io.open(STORY_DIR .. "suite_root.txt", "r")
    if not f then return "" end
    local root = (f:read("*l") or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("\\+$", "")
    f:close()
    if root == "" then return "" end
    return root .. "\\dashboard\\dashboard_server.ps1"
end
local SERVER_PS1   = resolve_server_ps1()
local SERVER_UP    = false
local LAST_DAY              = 0
local LAST_FULL_EXPORT_DAY  = 0
local LAST_SQUAD_SIG        = ""
local LAST_MGR_SIG          = ""
local LAST_FULL_JSON        = nil
local FULL_EXPORT_CADENCE   = 4
local COL_CACHE             = {}
local META_CACHE            = { tid = 0, month = 0, data = nil }
local LEAGUE_NAMES          = {}

local function json_esc(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\"):gsub("\"", "\\\""):gsub("\r", " "):gsub("\n", " ")
    return s
end

local function trim_str(s)
    return tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function fmt_yyyymmdd(n)
    n = tonumber(n) or 0
    if n >= 10000000 then
        return string.format("%04d-%02d-%02d", math.floor(n / 10000), math.floor(n / 100) % 100, n % 100)
    end
    return ""
end

local function atomic_write(path, content)
    local tmp = path .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then return false end
    f:write(content); f:close()
    os.remove(path)
    if os.rename(tmp, path) then return true end
    local f2 = io.open(path, "w")
    if f2 then f2:write(content); f2:close(); os.remove(tmp); return true end
    return false
end

local function get_valid(tname, tbl, rec, cols)
    local c = COL_CACHE[tname]
    if not c then
        c = {}
        for _, col in ipairs(cols) do
            local ok, val = pcall(tbl.GetRecordFieldValue, tbl, rec, col)
            c[col] = (ok and val ~= nil)
        end
        COL_CACHE[tname] = c
    end
    return c
end

local function fget(tbl, rec, v, col, def)
    if v[col] then
        local val = tbl:GetRecordFieldValue(rec, col)
        if val ~= nil then return val end
    end
    return def or 0
end

local function safe_team_name(tid)
    if not tid or tid <= 0 then return "" end
    local ok, nm = pcall(GetTeamName, tid)
    return (ok and nm and nm ~= "") and nm or ("Club #" .. tostring(tid))
end

local function ensure_dashboard_server()
    if SERVER_UP then return end
    SERVER_UP = true
    pcall(os.execute, 'start "" /b powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' .. SERVER_PS1 .. '"')
end

local function to_set(raw)
    local s = {}
    if type(raw) ~= "table" then return s end
    for k, v in pairs(raw) do if type(v) == "number" then s[v] = true elseif v then s[k] = true end end
    return s
end

local function get_age(bday, cur_date)
    local d = DATE:new(); d:FromGregorianDays(bday)
    local age = cur_date.year - d.year
    if (cur_date.month < d.month) or (cur_date.month == d.month and cur_date.day < d.day) then age = age - 1 end
    return age
end

local function get_league_name(lid)
    if not lid or lid <= 0 then return "Domestic League" end
    if LEAGUE_NAMES[lid] then return LEAGUE_NAMES[lid] end
    local ok, ltbl = pcall(LE.db.GetTable, LE.db, "leagues")
    if ok and ltbl then
        local first = ltbl:GetFirstRecord()
        if first > 0 then
            local v = get_valid("leagues", ltbl, first, { "leagueid", "leaguename" })
            local rec = ltbl:GetFirstRecord()
            while rec > 0 do
                if fget(ltbl, rec, v, "leagueid", 0) == lid then
                    local nm = tostring(fget(ltbl, rec, v, "leaguename", "") or "")
                    if nm ~= "" then LEAGUE_NAMES[lid] = nm; return nm end
                    break
                end
                rec = ltbl:GetNextValidRecord()
            end
        end
    end
    return "Domestic League"
end

local function decode_sq_avg(raw_avg, app)
    raw_avg = tonumber(raw_avg) or 0
    if raw_avg <= 0 then return 0 end
    if raw_avg <= 10.0 then return raw_avg end
    if app and app > 0 then
        local cand = (raw_avg / app) / 10.0
        if cand >= 3.0 and cand <= 10.0 then return cand end
        if raw_avg <= 100.0 then return raw_avg / 10.0 end
        return math.max(4.0, math.min(10.0, cand))
    end
    return (raw_avg <= 100.0) and (raw_avg / 10.0) or 0
end

local function add_sq_stat(map, pid, st)
    if not pid or pid <= 0 or type(st) ~= "table" then return end
    local apps = tonumber(st.app or st.apps or st.appearances or st.games_played or st.matches_played or st.games or st.matches or 0) or 0
    local g    = tonumber(st.goals or 0) or 0
    local a    = tonumber(st.assists or 0) or 0
    local cs   = tonumber(st.clean_sheets or st.cleansheets or 0) or 0
    local gc   = tonumber(st.goals_conceded or st.goalsconceded or 0) or 0
    local yc   = tonumber(st.yellow or st.yellow_cards or st.yellowcards or 0) or 0
    local rc   = tonumber(st.red or st.red_cards or st.redcards or 0) or 0
    local avg  = decode_sq_avg(st.avg or st.AVG or st.avg_rating or st.rating or 0, apps)
    if apps == 0 and (g > 0 or a > 0 or cs > 0 or gc > 0 or avg > 0) then
        apps = math.max(1, cs + math.floor(gc / 2))
    end
    if apps == 0 and g == 0 and a == 0 and cs == 0 and avg == 0 then return end
    local e = map[pid]
    if not e then e = { apps=0, goals=0, assists=0, cs=0, gc=0, yc=0, rc=0, avg_sum=0, avg_n=0, avg=0 }; map[pid] = e end
    e.apps, e.goals, e.assists, e.cs, e.gc, e.yc, e.rc = e.apps + apps, e.goals + g, e.assists + a, e.cs + cs, e.gc + gc, e.yc + yc, e.rc + rc
    if avg > 0 then
        local w = (apps > 0) and apps or 1
        e.avg_sum = e.avg_sum + (avg * w)
        e.avg_n   = e.avg_n + w
    end
end

local function collect_squad_stats(uid_set)
    local map = {}
    if type(GetPlayersStats) ~= "function" then return map end
    local ok, all_stats = pcall(GetPlayersStats)
    if not ok or type(all_stats) ~= "table" then return map end

    for k, v in pairs(all_stats) do
        if type(v) == "table" then
            local direct_pid = tonumber(v.playerid or v.player_id or 0) or 0
            if direct_pid > 0 and uid_set[direct_pid] then
                add_sq_stat(map, direct_pid, v)
            else
                local key_pid = tonumber(k) or 0
                if key_pid > 0 and uid_set[key_pid] then
                    if v.app ~= nil or v.goals ~= nil or v.assists ~= nil or v.avg ~= nil or v.clean_sheets ~= nil then
                        add_sq_stat(map, key_pid, v)
                    else
                        for _, sub in pairs(v) do
                            if type(sub) == "table" then add_sq_stat(map, key_pid, sub) end
                        end
                    end
                end
            end
        end
    end
    for _, e in pairs(map) do
        e.avg = (e.avg_n > 0) and (math.floor((e.avg_sum / e.avg_n) * 10 + 0.5) / 10) or 0
    end
    return map
end

local function read_club_meta(tid, cur_month, force_refresh)
    if not force_refresh and tid > 0 and META_CACHE.tid == tid and META_CACHE.month == cur_month and META_CACHE.data then
        return META_CACHE.data
    end
    local meta = {
        p1 = {30, 144, 255}, p2 = {240, 196, 25}, p3 = {255, 255, 255},
        ovr = 75, att = 75, mid = 75, def = 75,
        dom_prestige = 12, intl_prestige = 10, worth = 0, ucl = 0, uel = 0, rival_id = 0, rival_name = ""
    }
    if not tid or tid <= 0 then return meta end
    local ok, t = pcall(LE.db.GetTable, LE.db, "teams")
    if not ok or not t then return meta end
    local first = t:GetFirstRecord()
    if first <= 0 then return meta end
    local v = get_valid("teams", t, first, {
        "teamid", "teamcolor1r", "teamcolor1g", "teamcolor1b",
        "teamcolor2r", "teamcolor2g", "teamcolor2b",
        "teamcolor3r", "teamcolor3g", "teamcolor3b",
        "overallrating", "attackrating", "midfieldrating", "defenserating",
        "domesticprestige", "internationalprestige", "clubworth",
        "uefa_cl_wins", "uefa_el_wins", "rivalteam"
    })
    local rec = t:GetFirstRecord()
    while rec > 0 do
        if fget(t, rec, v, "teamid", 0) == tid then
            if v.teamcolor1r then meta.p1 = { fget(t, rec, v, "teamcolor1r", 30), fget(t, rec, v, "teamcolor1g", 144), fget(t, rec, v, "teamcolor1b", 255) } end
            if v.teamcolor2r then meta.p2 = { fget(t, rec, v, "teamcolor2r", 240), fget(t, rec, v, "teamcolor2g", 196), fget(t, rec, v, "teamcolor2b", 25) } end
            if v.teamcolor3r then meta.p3 = { fget(t, rec, v, "teamcolor3r", 255), fget(t, rec, v, "teamcolor3g", 255), fget(t, rec, v, "teamcolor3b", 255) } end
            meta.ovr           = fget(t, rec, v, "overallrating", 75)
            meta.att           = fget(t, rec, v, "attackrating", 75)
            meta.mid           = fget(t, rec, v, "midfieldrating", 75)
            meta.def           = fget(t, rec, v, "defenserating", 75)
            meta.dom_prestige  = fget(t, rec, v, "domesticprestige", 12)
            meta.intl_prestige = fget(t, rec, v, "internationalprestige", 10)
            meta.worth         = fget(t, rec, v, "clubworth", 0)
            meta.ucl           = fget(t, rec, v, "uefa_cl_wins", 0)
            meta.uel           = fget(t, rec, v, "uefa_el_wins", 0)
            meta.rival_id      = fget(t, rec, v, "rivalteam", 0)
            if meta.rival_id > 0 then meta.rival_name = safe_team_name(meta.rival_id) end
            break
        end
        rec = t:GetNextValidRecord()
    end
    META_CACHE = { tid = tid, month = cur_month or 0, data = meta }
    return meta
end

-- ---- EXACT VERIFIED MANAGER TELEMETRY (ZERO FIELD ERRORS!) ----
local function read_manager_telemetry(user_tid)
    local out = {
        name = "", source = "", league_id = 0, season_count = 1,
        db_wins = 0, db_draws = 0, db_losses = 0, db_played = 0,
        db_gf = 0, db_ga = 0, db_pts = 0,
        db_league_titles = 0, db_cup_wins = 0, db_cont_wins = 0,
        db_seasons = 0, db_popularity = 0,
        wage = 0, total_earnings = 0,
        big_win = "", big_win_date = "",
        big_loss = "", big_loss_date = "",
        big_buy_name = "", big_buy_amt = 0,
        big_sell_name = "", big_sell_amt = 0,
        cur_season = nil,
        history = {}
    }

    -- 1. career_users (verified columns: clubteamid, leagueid, firstname, surname, commonname, seasoncount, wage)
    local ok_u, utbl = pcall(LE.db.GetTable, LE.db, "career_users")
    if ok_u and utbl then
        local first = utbl:GetFirstRecord()
        if first > 0 then
            local vu = get_valid("career_users", utbl, first, {
                "clubteamid", "leagueid", "firstname", "surname", "commonname", "seasoncount", "wage"
            })
            local chosen = first
            if user_tid > 0 and vu.clubteamid then
                local r = utbl:GetFirstRecord()
                while r > 0 do
                    if fget(utbl, r, vu, "clubteamid", 0) == user_tid then chosen = r; break end
                    r = utbl:GetNextValidRecord()
                end
            end
            local function ustr(col)
                if not vu[col] then return "" end
                local val = utbl:GetRecordFieldValue(chosen, col)
                if type(val) ~= "string" then return "" end
                val = trim_str(val)
                return (val ~= "" and not string.match(val, "^%d+$")) and val or ""
            end
            local fn, sn, cn = ustr("firstname"), ustr("surname"), ustr("commonname")
            if fn ~= "" and sn ~= "" then out.name = fn .. " " .. sn; out.source = "career_users"
            elseif cn ~= "" then out.name = cn; out.source = "career_users"
            elseif sn ~= "" then out.name = sn; out.source = "career_users"
            elseif fn ~= "" then out.name = fn; out.source = "career_users" end
            out.league_id    = fget(utbl, chosen, vu, "leagueid", 0)
            out.season_count = math.max(1, fget(utbl, chosen, vu, "seasoncount", 1))
            out.wage         = fget(utbl, chosen, vu, "wage", 0)
        end
    end

    -- 2. career_managerinfo (verified columns: bigwin*, bigloss*, wage, totalearnings)
    local ok_m, mtbl = pcall(LE.db.GetTable, LE.db, "career_managerinfo")
    if ok_m and mtbl then
        local first = mtbl:GetFirstRecord()
        if first > 0 then
            local vm = get_valid("career_managerinfo", mtbl, first, {
                "bigwinoppteamid", "bigwinuserscore", "bigwinoppscore", "bigwindate",
                "biglossoppteamid", "biglossuserscore", "biglossoppscore", "biglossdate",
                "wage", "totalearnings"
            })
            local bw_opp = fget(mtbl, first, vm, "bigwinoppteamid", 0)
            local bw_us  = fget(mtbl, first, vm, "bigwinuserscore", 0)
            local bw_os  = fget(mtbl, first, vm, "bigwinoppscore", 0)
            if bw_opp > 0 and bw_us > bw_os then
                out.big_win      = string.format("%d-%d vs %s", bw_us, bw_os, safe_team_name(bw_opp))
                out.big_win_date = fmt_yyyymmdd(fget(mtbl, first, vm, "bigwindate", 0))
            end
            local bl_opp = fget(mtbl, first, vm, "biglossoppteamid", 0)
            local bl_us  = fget(mtbl, first, vm, "biglossuserscore", 0)
            local bl_os  = fget(mtbl, first, vm, "biglossoppscore", 0)
            if bl_opp > 0 and bl_os > bl_us then
                out.big_loss      = string.format("%d-%d vs %s", bl_us, bl_os, safe_team_name(bl_opp))
                out.big_loss_date = fmt_yyyymmdd(fget(mtbl, first, vm, "biglossdate", 0))
            end
            local mw = fget(mtbl, first, vm, "wage", 0)
            if mw > 0 then out.wage = mw end
            out.total_earnings = fget(mtbl, first, vm, "totalearnings", 0)
        end
    end

    -- 3. career_managerhistory (THE GOLDMINE: exact season-by-season W/D/L, GF/GA, Pts, Trophies, Transfers!)
    local ok_h, htbl = pcall(LE.db.GetTable, LE.db, "career_managerhistory")
    if ok_h and htbl then
        local first = htbl:GetFirstRecord()
        if first > 0 then
            local vh = get_valid("career_managerhistory", htbl, first, {
                "season", "teamid", "leagueid", "games_played", "wins", "draws", "losses",
                "goals_for", "goals_against", "points", "tableposition",
                "leaguetrophies", "domesticcuptrophies", "continentalcuptrophies",
                "jobsecurityscore", "bigbuyplayername", "bigbuyamount", "bigsellplayername", "bigsellamount"
            })
            local r = htbl:GetFirstRecord()
            while r > 0 do
                local snum = fget(htbl, r, vh, "season", 0)
                local htid = fget(htbl, r, vh, "teamid", 0)
                local hlid = fget(htbl, r, vh, "leagueid", 0)
                local gp   = fget(htbl, r, vh, "games_played", 0)
                local w    = fget(htbl, r, vh, "wins", 0)
                local d    = fget(htbl, r, vh, "draws", 0)
                local l    = fget(htbl, r, vh, "losses", 0)
                local gf   = fget(htbl, r, vh, "goals_for", 0)
                local ga   = fget(htbl, r, vh, "goals_against", 0)
                local pts  = fget(htbl, r, vh, "points", 0)
                local tpos = fget(htbl, r, vh, "tableposition", 0)
                local lt   = fget(htbl, r, vh, "leaguetrophies", 0)
                local dct  = fget(htbl, r, vh, "domesticcuptrophies", 0)
                local cct  = fget(htbl, r, vh, "continentalcuptrophies", 0)
                local sec  = fget(htbl, r, vh, "jobsecurityscore", 0)
                local bbn  = trim_str(fget(htbl, r, vh, "bigbuyplayername", ""))
                local bba  = tonumber(fget(htbl, r, vh, "bigbuyamount", 0)) or 0
                local bsn  = trim_str(fget(htbl, r, vh, "bigsellplayername", ""))
                local bsa  = tonumber(fget(htbl, r, vh, "bigsellamount", 0)) or 0

                if htid > 0 or gp > 0 or snum > 0 then
                    out.db_wins          = out.db_wins + w
                    out.db_draws         = out.db_draws + d
                    out.db_losses        = out.db_losses + l
                    out.db_played        = out.db_played + math.max(gp, w + d + l)
                    out.db_gf            = out.db_gf + gf
                    out.db_ga            = out.db_ga + ga
                    out.db_pts           = out.db_pts + pts
                    out.db_league_titles = out.db_league_titles + lt
                    out.db_cup_wins      = out.db_cup_wins + dct
                    out.db_cont_wins     = out.db_cont_wins + cct
                    out.db_seasons       = out.db_seasons + 1
                    if sec > 0 then out.db_popularity = sec end

                    if bba > out.big_buy_amt and bbn ~= "" then out.big_buy_amt = bba; out.big_buy_name = bbn end
                    if bsa > out.big_sell_amt and bsn ~= "" then out.big_sell_amt = bsa; out.big_sell_name = bsn end

                    local row = {
                        season = snum, team_id = htid, club = safe_team_name(htid),
                        league_id = hlid, league_name = get_league_name(hlid),
                        played = math.max(gp, w + d + l), w = w, d = d, l = l,
                        gf = gf, ga = ga, pts = pts, pos = tpos,
                        lt = lt, dct = dct, cct = cct, sec = sec,
                        buy_name = bbn, buy_amt = bba, sell_name = bsn, sell_amt = bsa
                    }
                    out.history[#out.history + 1] = row
                    if not out.cur_season or snum >= out.cur_season.season then out.cur_season = row end
                end
                r = htbl:GetNextValidRecord()
            end
            table.sort(out.history, function(a, b) return a.season > b.season end)
        end
    end
    return out
end

-- ---- LIVE MEMORY STANDINGS & FIXTURE FORM READER (FC 26 FCEDataManager) ----
local function get_fce_memory_ctx()
    if type(IsInCM) == "function" and not IsInCM() then return nil, nil, "not_in_cm" end
    local ok_m, mem = pcall(require, "imports/core/memory")
    if not ok_m or not mem then mem = _G.MEMORY end
    if not mem then return nil, nil, "no_memory_mod" end
    pcall(require, "imports/other/helpers")
    pcall(require, "imports/services/enums")
    if type(GetPlugin) ~= "function" then return nil, nil, "no_GetPlugin" end
    if not ENUM_djb2IFCEInterface_CLSS then return nil, nil, "no_IFCE_enum" end

    local ok_dm, dm = pcall(function()
        local iface = GetPlugin(ENUM_djb2IFCEInterface_CLSS)
        if not iface or iface == 0 then return 0 end
        return mem:ReadMultilevelPointer(iface, {0x18, 0x10, 0x08, 0x00})
    end)
    if not ok_dm or not dm or dm == 0 then return nil, nil, "no_dm_ptr" end
    return mem, dm, "ok"
end

local function u8_byte(v)
    v = tonumber(v) or 0
    if v < 0 then v = v + 256 end
    return v
end

local function u16_short(v)
    v = tonumber(v) or 0
    if v < 0 then v = v + 65536 end
    return v
end

local function read_mem_standings()
    local mem, dm, status = get_fce_memory_ctx()
    if not mem then return nil, status end

    local ok_read, result = pcall(function()
        local list = mem:ReadPointer(dm + 0x88)
        if not list or list == 0 then return nil end
        local mBegin = mem:ReadPointer(list + 0x28)
        local count  = mem:ReadInt(list + 0x1C)
        if not mBegin or mBegin == 0 or not count or count <= 0 or count > 20000 then return nil end

        local itemSize = 0x18
        local rows = {}
        for i = 0, count - 1 do
            local cur = mBegin + (itemSize * i)
            local is_used = mem:ReadBool(cur + 0x16)
            local tid = mem:ReadInt(cur + 0x04)
            if is_used and tid and tid > 0 then
                local hw  = u8_byte(mem:ReadChar(cur + 0x09))
                local hd  = u8_byte(mem:ReadChar(cur + 0x0A))
                local hl  = u8_byte(mem:ReadChar(cur + 0x0B))
                local hgf = u8_byte(mem:ReadChar(cur + 0x0C))
                local hga = u8_byte(mem:ReadChar(cur + 0x0D))
                local aw  = u8_byte(mem:ReadChar(cur + 0x0E))
                local ad  = u8_byte(mem:ReadChar(cur + 0x0F))
                local al  = u8_byte(mem:ReadChar(cur + 0x10))
                local agf = u8_byte(mem:ReadChar(cur + 0x11))
                local aga = u8_byte(mem:ReadChar(cur + 0x12))
                local raw_pts = tonumber(mem:ReadShort(cur + 0x14)) or 0
                local comp    = u16_short(mem:ReadShort(cur + 0x02))
                local w = hw + aw
                local d = hd + ad
                local l = hl + al
                rows[#rows + 1] = {
                    comp   = comp,
                    tid    = tid,
                    played = w + d + l,
                    w      = w,
                    d      = d,
                    l      = l,
                    gf     = hgf + agf,
                    ga     = hga + aga,
                    pts    = raw_pts
                }
            end
        end
        return rows
    end)
    if ok_read and type(result) == "table" and #result > 0 then
        return result, "ok:" .. tostring(#result)
    end
    return nil, ok_read and "empty_standings" or ("err:" .. tostring(result))
end

local function read_mem_recent_form(user_tid)
    if not user_tid or user_tid <= 0 then return {} end
    local mem, dm = get_fce_memory_ctx()
    if not mem then return {} end

    local ok_read, result = pcall(function()
        local stList = mem:ReadPointer(dm + 0x88)
        local fxList = mem:ReadPointer(dm + 0x60)
        if not stList or stList == 0 or not fxList or fxList == 0 then return {} end

        local stBegin = mem:ReadPointer(stList + 0x28)
        local stCount = mem:ReadInt(stList + 0x1C)
        local fxBegin = mem:ReadPointer(fxList + 0x28)
        local fxCount = mem:ReadInt(fxList + 0x1C)
        if not stBegin or stBegin == 0 or not fxBegin or fxBegin == 0 then return {} end
        if not stCount or stCount <= 0 or stCount > 20000 then return {} end
        if not fxCount or fxCount <= 0 or fxCount > 60000 then return {} end

        local itemSize = 0x18
        local matches = {}
        for i = 0, fxCount - 1 do
            local cur = fxBegin + (itemSize * i)
            local is_used   = mem:ReadBool(cur + 0x14)
            local completed = mem:ReadBool(cur + 0x13)
            if is_used and completed then
                local hIdx = u16_short(mem:ReadShort(cur + 0x0A))
                local aIdx = u16_short(mem:ReadShort(cur + 0x0C))
                if hIdx >= 0 and hIdx < stCount and aIdx >= 0 and aIdx < stCount then
                    local hTid = mem:ReadInt(stBegin + (itemSize * hIdx) + 0x04)
                    local aTid = mem:ReadInt(stBegin + (itemSize * aIdx) + 0x04)
                    if (hTid == user_tid or aTid == user_tid) and hTid > 0 and aTid > 0 and hTid ~= aTid then
                        local hs = u8_byte(mem:ReadChar(cur + 0x0F))
                        local hp = u8_byte(mem:ReadChar(cur + 0x10))
                        local as = u8_byte(mem:ReadChar(cur + 0x11))
                        local ap = u8_byte(mem:ReadChar(cur + 0x12))
                        if hs <= 30 and as <= 30 then
                            local isHome = (hTid == user_tid)
                            local gf     = isHome and hs or as
                            local ga     = isHome and as or hs
                            local oppTid = isHome and aTid or hTid
                            local res    = (gf > ga) and "W" or ((gf < ga) and "L" or "D")
                            local pen    = false
                            if res == "D" and hp <= 30 and ap <= 30 and (hp > 0 or ap > 0) and hp ~= ap then
                                local usP   = isHome and hp or ap
                                local themP = isHome and ap or hp
                                res = (usP > themP) and "W" or "L"
                                pen = true
                            end
                            local compId = u16_short(mem:ReadShort(cur + 0x08))
                            local compName = ""
                            if type(GetCompetitionNameByObjID) == "function" then
                                local ok_cn, cn = pcall(GetCompetitionNameByObjID, compId)
                                if ok_cn and type(cn) == "string" then compName = cn end
                            end
                            matches[#matches + 1] = {
                                date_raw = tonumber(mem:ReadInt(cur + 0x00)) or 0,
                                time_raw = u16_short(mem:ReadShort(cur + 0x04)),
                                fid      = u16_short(mem:ReadShort(cur + 0x06)),
                                res      = res,
                                gf       = gf,
                                ga       = ga,
                                opp      = safe_team_name(oppTid),
                                comp     = compName,
                                home     = isHome,
                                pen      = pen
                            }
                        end
                    end
                end
            end
        end

        table.sort(matches, function(a, b)
            if a.date_raw ~= b.date_raw then return a.date_raw < b.date_raw end
            if a.time_raw ~= b.time_raw then return a.time_raw < b.time_raw end
            return a.fid < b.fid
        end)

        local last10 = {}
        local start_i = math.max(1, #matches - 9)
        for i = start_i, #matches do
            last10[#last10 + 1] = matches[i]
        end
        return last10
    end)

    if ok_read and type(result) == "table" then return result end
    return {}
end

-- ---- LIVE 2-PASS LEAGUE CONTEXT (LIVE MEMORY STANDINGS + DB FALLBACK) ----
local function read_league_context(user_tid, pref_lid, cur_season)
    local out = { league_id=pref_lid or 0, league_name=get_league_name(pref_lid or 0), rank=0, total=0, played=0, w=0, d=0, l=0, pts=0, gf=0, ga=0, above="", below="", leader="", has_table_stats=false, mem_debug="init", table_rows={} }
    if not user_tid or user_tid <= 0 then return out end
    local ok, lt = pcall(LE.db.GetTable, LE.db, "leagueteamlinks")
    if not ok or not lt then return out end
    local first = lt:GetFirstRecord()
    if first <= 0 then return out end
    local v = get_valid("leagueteamlinks", lt, first, {
        "leagueid", "teamid", "currenttableposition", "points",
        "homewins", "homedraws", "homelosses", "homegf", "homega",
        "awaywins", "awaydraws", "awaylosses", "awaygf", "awayga"
    })

    local rows_by_league, user_lid = {}, pref_lid or 0
    local rec = lt:GetFirstRecord()
    while rec > 0 do
        local lid  = fget(lt, rec, v, "leagueid", 0)
        local tid  = fget(lt, rec, v, "teamid", 0)
        if lid > 0 and tid > 0 and lid ~= 78 and lid ~= 2136 then
            local cpos = fget(lt, rec, v, "currenttableposition", 0)
            local w = fget(lt, rec, v, "homewins", 0) + fget(lt, rec, v, "awaywins", 0)
            local d = fget(lt, rec, v, "homedraws", 0) + fget(lt, rec, v, "awaydraws", 0)
            local l = fget(lt, rec, v, "homelosses", 0) + fget(lt, rec, v, "awaylosses", 0)
            local played = w + d + l
            local gf = fget(lt, rec, v, "homegf", 0) + fget(lt, rec, v, "awaygf", 0)
            local ga = fget(lt, rec, v, "homega", 0) + fget(lt, rec, v, "awayga", 0)
            local pr = fget(lt, rec, v, "points", 0)
            local pts = (pr > 0) and pr or (w * 3 + d)
            rows_by_league[lid] = rows_by_league[lid] or {}
            table.insert(rows_by_league[lid], { tid=tid, cpos=cpos, played=played, w=w, d=d, l=l, pts=pts, gf=gf, ga=ga })
            if tid == user_tid and user_lid == 0 then user_lid = lid end
        end
        rec = lt:GetNextValidRecord()
    end

    local tbl = rows_by_league[user_lid]
    if not tbl or #tbl == 0 then return out end

    local league_tids, cpos_by_tid = {}, {}
    for _, r in ipairs(tbl) do
        league_tids[r.tid] = true
        cpos_by_tid[r.tid] = r.cpos or 0
    end

    local mem_rows, mem_status = read_mem_standings()
    out.mem_debug = tostring(mem_status)
    if mem_rows then
        local by_comp = {}
        for _, mr in ipairs(mem_rows) do
            local grp = by_comp[mr.comp]
            if not grp then grp = {}; by_comp[mr.comp] = grp end
            local prev = grp[mr.tid]
            if not prev or mr.played > prev.played or (mr.played == prev.played and mr.pts > prev.pts) then
                grp[mr.tid] = mr
            end
        end

        local best_grp, best_comp, best_score = nil, 0, -1
        local min_match = math.max(4, math.floor(#tbl * 0.7))
        for cid, grp in pairs(by_comp) do
            if grp[user_tid] then
                local in_lg, out_lg, sum_gp, sum_pts = 0, 0, 0, 0
                for tid, mr in pairs(grp) do
                    if league_tids[tid] then in_lg = in_lg + 1 else out_lg = out_lg + 1 end
                    sum_gp = sum_gp + mr.played
                    sum_pts = sum_pts + mr.pts
                end
                if in_lg >= min_match and out_lg <= 2 then
                    local score = (in_lg * 100000) - (out_lg * 50000) + (sum_gp * 10) + (sum_pts > 0 and 1 or 0)
                    if score > best_score then
                        best_score = score
                        best_grp   = grp
                        best_comp  = cid
                    end
                end
            end
        end

        if best_grp then
            local any_pts_field = false
            for _, mr in pairs(best_grp) do
                if mr.pts ~= 0 then any_pts_field = true; break end
            end
            local new_tbl = {}
            for _, mr in pairs(best_grp) do
                local pts = any_pts_field and mr.pts or (mr.w * 3 + mr.d)
                new_tbl[#new_tbl + 1] = {
                    tid    = mr.tid,
                    cpos   = cpos_by_tid[mr.tid] or 0,
                    played = mr.played,
                    w      = mr.w,
                    d      = mr.d,
                    l      = mr.l,
                    pts    = pts,
                    gf     = mr.gf,
                    ga     = mr.ga
                }
            end
            if #new_tbl > 0 then
                tbl = new_tbl
                out.mem_debug = string.format("matched:comp=%d,teams=%d", best_comp, #new_tbl)
            end
        else
            out.mem_debug = tostring(mem_status) .. ":no_comp_match"
        end
    end

    local has_pts = false
    for _, r in ipairs(tbl) do if r.played > 0 or r.pts > 0 then has_pts = true; break end end
    table.sort(tbl, function(a, b)
        if has_pts then
            if a.pts ~= b.pts then return a.pts > b.pts end
            local gda, gdb = a.gf - a.ga, b.gf - b.ga
            if gda ~= gdb then return gda > gdb end
            if a.gf ~= b.gf then return a.gf > b.gf end
            if a.w ~= b.w then return a.w > b.w end
            return safe_team_name(a.tid) < safe_team_name(b.tid)
        else
            local pa = (a.cpos and a.cpos > 0) and a.cpos or 999
            local pb = (b.cpos and b.cpos > 0) and b.cpos or 999
            if pa ~= pb then return pa < pb end
            return a.tid < b.tid
        end
    end)

    out.league_id       = user_lid
    out.league_name     = get_league_name(user_lid)
    out.total           = #tbl
    out.has_table_stats = has_pts
    if tbl[1] then out.leader = safe_team_name(tbl[1].tid) end

    for i, r in ipairs(tbl) do
        if r.tid == user_tid then
            out.rank = i
            out.played, out.w, out.d, out.l, out.pts, out.gf, out.ga = r.played, r.w, r.d, r.l, r.pts, r.gf, r.ga
            if not has_pts and out.played == 0 and cur_season and cur_season.played > 0 then
                out.played = cur_season.played
                out.w      = cur_season.w
                out.d      = cur_season.d
                out.l      = cur_season.l
                out.pts    = cur_season.pts
                out.gf     = cur_season.gf
                out.ga     = cur_season.ga
                r.played, r.pts, r.gf, r.ga = out.played, out.pts, out.gf, out.ga
            end
            if i > 1 then out.above = safe_team_name(tbl[i - 1].tid) end
            if i < #tbl then out.below = safe_team_name(tbl[i + 1].tid) end
            break
        end
    end
    for i, r in ipairs(tbl) do
        if i <= 6 or (out.rank > 0 and math.abs(i - out.rank) <= 1) or r.tid == user_tid then
            table.insert(out.table_rows, { rank=i, club=safe_team_name(r.tid), played=r.played, pts=r.pts, gd=r.gf - r.ga, is_u=(r.tid == user_tid) })
        end
    end
    return out
end
local function process_pending_actions()
    local f = io.open(STORY_DIR .. "pending_actions.txt", "r")
    if not f then return false end
    local lines = {}
    for line in f:lines() do if line ~= "" then lines[#lines + 1] = line end end
    f:close()
    if #lines == 0 then return false end
    os.remove(STORY_DIR .. "pending_actions.txt")

    local user_ids = GetUserSeniorTeamPlayerIDs()
    for _, line in ipairs(lines) do
        local cmd, a1 = string.match(line, "^([^|]+)|([^|]*)")
        if cmd == "MORALE_ALL" then
            local val = math.max(10, math.min(99, tonumber(a1) or 75))
            if type(user_ids) == "table" and type(PlayerSetMorale) == "function" then
                for _, pid in pairs(user_ids) do
                    if type(pid) == "number" then pcall(PlayerSetMorale, pid, val) end
                end
            end
        elseif cmd == "BUDGET_ADD" then
            local delta = tonumber(a1) or 0
            if delta ~= 0 and type(AddTransferBudget) == "function" then
                pcall(AddTransferBudget, delta)
            end
        end
    end
    return true
end

local function compute_squad_sig(uid_set)
    local ids = {}
    for pid in pairs(uid_set) do
        if type(pid) == "number" and pid > 0 then ids[#ids + 1] = pid end
    end
    table.sort(ids)
    return table.concat(ids, ",")
end

local function compute_mgr_sig()
    local ok_h, htbl = pcall(LE.db.GetTable, LE.db, "career_managerhistory")
    if not ok_h or not htbl then return "" end
    local first = htbl:GetFirstRecord()
    if not first or first <= 0 then return "" end
    local vh = get_valid("career_managerhistory_sig", htbl, first, {
        "games_played", "wins", "draws", "losses", "goals_for", "goals_against",
        "leaguetrophies", "domesticcuptrophies", "continentalcuptrophies"
    })
    local gp, w, d, l, gf, ga, lt, dct, cct = 0, 0, 0, 0, 0, 0, 0, 0, 0
    local r = htbl:GetFirstRecord()
    while r and r > 0 do
        gp  = gp  + fget(htbl, r, vh, "games_played", 0)
        w   = w   + fget(htbl, r, vh, "wins", 0)
        d   = d   + fget(htbl, r, vh, "draws", 0)
        l   = l   + fget(htbl, r, vh, "losses", 0)
        gf  = gf  + fget(htbl, r, vh, "goals_for", 0)
        ga  = ga  + fget(htbl, r, vh, "goals_against", 0)
        lt  = lt  + fget(htbl, r, vh, "leaguetrophies", 0)
        dct = dct + fget(htbl, r, vh, "domesticcuptrophies", 0)
        cct = cct + fget(htbl, r, vh, "continentalcuptrophies", 0)
        r = htbl:GetNextValidRecord()
    end
    return string.format("%d|%d|%d|%d|%d|%d|%d|%d|%d", gp, w, d, l, gf, ga, lt, dct, cct)
end

local function fast_patch_live_date(d)
    if not LAST_FULL_JSON then return false end
    local date_str = string.format("%04d-%02d-%02d", d.year, d.month, d.day)
    local new_hdr = string.format('  "version": "5.1.9", "timestamp": "%s", "date": "%s", "year": %d, "month": %d, "day": %d,', os.date("%Y-%m-%d %H:%M:%S"), date_str, d.year, d.month, d.day)
    local patched, n = LAST_FULL_JSON:gsub('  "version": "[^"]+", "timestamp": "[^"]+", "date": "[^"]+", "year": %-?%d+, "month": %-?%d+, "day": %-?%d+,', new_hdr, 1)
    if n and n > 0 then
        LAST_FULL_JSON = patched
        atomic_write(STORY_DIR .. "live_state.json", patched)
        return true
    end
    return false
end

local function read_active_teamsheet(tid, slot_map)
    local out = { source = "none", formation_id = 0, starters = {} }
    if not tid or tid <= 0 then return out end

    -- 1) Primary: live Career Mode active XI from teamplayerlinks.position (0..27 = starter slot)
    local valid_slots = 0
    if type(slot_map) == "table" then
        local live_xi = {}
        for pid, pos in pairs(slot_map) do
            if pos >= 0 and pos <= 27 then
                valid_slots = valid_slots + 1
                live_xi[#live_xi + 1] = { id = pid, pos = pos }
            end
        end
        if #live_xi >= 11 then
            table.sort(live_xi, function(a, b)
                if a.pos ~= b.pos then return a.pos < b.pos end
                return a.id < b.id
            end)
            if #live_xi > 11 then
                local trimmed = {}
                for i = 1, 11 do trimmed[i] = live_xi[i] end
                live_xi = trimmed
            end
            out.source = "teamplayerlinks"
            out.starters = live_xi
            pcall(LOGGER.LogInfo, LOGGER, string.format(
                "[StoryBridge v5.2.0] teamsheet source=teamplayerlinks starters=%d slots=%d tid=%d",
                #out.starters, valid_slots, tid
            ))
            return out
        end
    end

    -- 2) Fallback: teamsheets / default_teamsheets (FC 26 has teamid + playerid0..10; NO formationid/position0..10)
    local sheet_cols = { "teamid" }
    for i = 0, 10 do
        sheet_cols[#sheet_cols + 1] = "playerid" .. tostring(i)
    end
    for _, tname in ipairs({ "teamsheets", "default_teamsheets" }) do
        local ok_t, tbl = pcall(LE.db.GetTable, LE.db, tname)
        if ok_t and tbl then
            local ok_f, first = pcall(tbl.GetFirstRecord, tbl)
            if ok_f and first and first > 0 then
                local v = get_valid(tname, tbl, first, sheet_cols)
                if v.teamid and v.playerid0 then
                    local rec = first
                    while rec and rec > 0 do
                        if fget(tbl, rec, v, "teamid", 0) == tid then
                            local st = {}
                            for i = 0, 10 do
                                local pid = fget(tbl, rec, v, "playerid" .. tostring(i), 0)
                                if pid > 0 then
                                    local sp = (slot_map and slot_map[pid] ~= nil and slot_map[pid] >= 0 and slot_map[pid] <= 27)
                                        and slot_map[pid] or -1
                                    st[#st + 1] = { id = pid, pos = sp }
                                end
                            end
                            if #st >= 11 then
                                out.source = tname
                                out.starters = st
                                pcall(LOGGER.LogInfo, LOGGER, string.format(
                                    "[StoryBridge v5.2.0] teamsheet source=%s starters=%d slots=%d tid=%d",
                                    tname, #out.starters, valid_slots, tid
                                ))
                                return out
                            end
                            break
                        end
                        rec = tbl:GetNextValidRecord()
                    end
                end
            end
        end
    end

    pcall(LOGGER.LogInfo, LOGGER, string.format(
        "[StoryBridge v5.2.0] teamsheet source=none starters=0 slots=%d tid=%d",
        valid_slots, tid
    ))
    return out
end

local function export_live_state(force_meta)
    if not IsInCM() then return end
    ensure_dashboard_server()
    process_pending_actions()

    local d = GetCurrentDate()
    local date_str = string.format("%04d-%02d-%02d", d.year, d.month, d.day)
    local uid_set  = to_set(GetUserSeniorTeamPlayerIDs())

    local tid = 0
    if type(GetUserTeamID) == "function" then
        local ok, id = pcall(GetUserTeamID)
        if ok and id and id > 0 then tid = id end
    end

    local kit_map, slot_map = {}, {}
    local ok_tp, tp = pcall(LE.db.GetTable, LE.db, "teamplayerlinks")
    if ok_tp and tp then
        local first = tp:GetFirstRecord()
        if first > 0 then
            local vtp = get_valid("teamplayerlinks", tp, first, { "playerid", "teamid", "jerseynumber", "position" })
            -- FC26_TWO_PASS_KIT_MAP: resolve true club teamid before assigning jersey numbers & active XI slots
            local rows, counts, best_c = {}, {}, 0
            local need_tid = (tid == 0)
            local r = tp:GetFirstRecord()
            while r > 0 do
                local pid = fget(tp, r, vtp, "playerid", 0)
                if uid_set[pid] then
                    local cid = fget(tp, r, vtp, "teamid", 0)
                    local jn = vtp.jerseynumber and fget(tp, r, vtp, "jerseynumber", 0) or 0
                    local pos = vtp.position and fget(tp, r, vtp, "position", -1) or -1
                    rows[#rows + 1] = { pid = pid, cid = cid, jn = jn, pos = pos }
                    if need_tid and cid > 0 and cid ~= 111592 then
                        counts[cid] = (counts[cid] or 0) + 1
                        if counts[cid] > best_c then best_c = counts[cid]; tid = cid end
                    end
                end
                r = tp:GetNextValidRecord()
            end
            for i = 1, #rows do
                local row = rows[i]
                if row.cid == tid then
                    if row.jn > 0 then kit_map[row.pid] = row.jn end
                    if row.pos >= 0 then slot_map[row.pid] = row.pos end
                end
            end
        end
    end

    local teamsheet = read_active_teamsheet(tid, slot_map)

    local club_name = safe_team_name(tid)
    if club_name == "" then club_name = "Your Club" end

    local budget = 0
    if type(GetUserTransferBudget) == "function" then
        local ok_b, b = pcall(GetUserTransferBudget)
        if ok_b and b then budget = tonumber(b) or 0 end
    elseif type(GetTransferBudget) == "function" then
        local ok_b, b = pcall(GetTransferBudget)
        if ok_b and b then budget = tonumber(b) or 0 end
    end

    local meta   = read_club_meta(tid, d.month, force_meta)
    local mgr    = read_manager_telemetry(tid)
    local league = read_league_context(tid, mgr.league_id, mgr.cur_season)
    local sstats = collect_squad_stats(uid_set)

    -- Fill live table position into current season history row if tableposition==0
    if mgr.cur_season and mgr.cur_season.pos == 0 and league.rank > 0 then
        mgr.cur_season.pos = league.rank
    end

    local tbl, squad = LE.db:GetTable("players"), {}
    local all_goals, all_assists, all_gk_cs, max_sq_apps = 0, 0, 0, 0
    local first = tbl:GetFirstRecord()
    if first > 0 then
        local vp = get_valid("players", tbl, first, {
            "playerid", "overallrating", "potential", "birthdate", "preferredposition1"
        })
        local rec = tbl:GetFirstRecord()
        while rec > 0 do
            local pid = fget(tbl, rec, vp, "playerid", 0)
            if uid_set[pid] then
                local ok_pn, pn = pcall(GetPlayerName, pid)
                local pos = fget(tbl, rec, vp, "preferredposition1", 14)
                local st  = sstats[pid] or { apps=0, goals=0, assists=0, cs=0, yc=0, rc=0, avg=0 }
                all_goals   = all_goals + st.goals
                all_assists = all_assists + st.assists
                if pos == 0 then all_gk_cs = all_gk_cs + st.cs end
                if st.apps > max_sq_apps then max_sq_apps = st.apps end
                squad[#squad + 1] = {
                    id=pid,
                    name=(ok_pn and pn and pn ~= "") and pn or ("Player_" .. tostring(pid)),
                    ovr=fget(tbl, rec, vp, "overallrating", 65),
                    pot=fget(tbl, rec, vp, "potential", 70),
                    age=get_age(fget(tbl, rec, vp, "birthdate", 147811), d),
                    pos=pos, slot=(slot_map[pid] ~= nil and slot_map[pid] or -1), kit=kit_map[pid] or 0,
                    apps=st.apps, goals=st.goals, assists=st.assists, cs=st.cs, yc=st.yc, rc=st.rc, avg=st.avg
                }
            end
            rec = tbl:GetNextValidRecord()
        end
    end
    table.sort(squad, function(a, b) return a.ovr > b.ovr end)

    local sq_parts = {}
    for _, p in ipairs(squad) do
        sq_parts[#sq_parts + 1] = string.format(
            '{"id":%d,"name":"%s","ovr":%d,"pot":%d,"age":%d,"pos":%d,"slot":%d,"kit":%d,"apps":%d,"goals":%d,"assists":%d,"cs":%d,"yc":%d,"rc":%d,"avg":%.1f}',
            p.id, json_esc(p.name), p.ovr, p.pot, p.age, p.pos, p.slot, p.kit, p.apps, p.goals, p.assists, p.cs, p.yc, p.rc, p.avg)
    end

    local ts_parts = {}
    for _, st in ipairs(teamsheet.starters) do
        ts_parts[#ts_parts + 1] = string.format('{"id":%d,"pos":%d}', st.id, st.pos)
    end

    local tbl_parts, seen_rank = {}, {}
    for _, tr in ipairs(league.table_rows) do
        if not seen_rank[tr.rank] then
            seen_rank[tr.rank] = true
            tbl_parts[#tbl_parts + 1] = string.format(
                '{"rank":%d,"club":"%s","played":%d,"pts":%d,"gd":%d,"is_u":%s}',
                tr.rank, json_esc(tr.club), tr.played, tr.pts, tr.gd, tr.is_u and "true" or "false")
        end
    end

    local hist_parts = {}
    for _, h in ipairs(mgr.history) do
        hist_parts[#hist_parts + 1] = string.format(
            '{"season":%d,"club":"%s","league":"%s","pos":%d,"played":%d,"w":%d,"d":%d,"l":%d,"gf":%d,"ga":%d,"pts":%d,"lt":%d,"dct":%d,"cct":%d,"sec":%d,"buy_name":"%s","buy_amt":%d,"sell_name":"%s","sell_amt":%d}',
            h.season, json_esc(h.club), json_esc(h.league_name), h.pos, h.played, h.w, h.d, h.l,
            h.gf, h.ga, h.pts, h.lt, h.dct, h.cct, h.sec,
            json_esc(h.buy_name), math.floor(h.buy_amt), json_esc(h.sell_name), math.floor(h.sell_amt))
    end

    local rform_list = read_mem_recent_form(tid)
    local rform_parts = {}
    for _, rf in ipairs(rform_list) do
        rform_parts[#rform_parts + 1] = string.format(
            '{"res":"%s","gf":%d,"ga":%d,"opp":"%s","comp":"%s","home":%s,"pen":%s}',
            rf.res, rf.gf, rf.ga, json_esc(rf.opp), json_esc(rf.comp),
            rf.home and "true" or "false", rf.pen and "true" or "false")
    end
    local blocks = {
        '{',
        string.format('  "version": "5.1.9", "timestamp": "%s", "date": "%s", "year": %d, "month": %d, "day": %d,',
            os.date("%Y-%m-%d %H:%M:%S"), date_str, d.year, d.month, d.day),
        string.format('  "team_id": %d, "club": "%s", "manager_name": "%s", "manager_source": "%s", "rival_club": "%s", "budget": %d,',
            tid, json_esc(club_name), json_esc(mgr.name), json_esc(mgr.source), json_esc(meta.rival_name), math.floor(budget)),
        string.format('  "manager_db": {"wins":%d,"draws":%d,"losses":%d,"played":%d,"gf":%d,"ga":%d,"pts":%d,"league_titles":%d,"cup_wins":%d,"cont_wins":%d,"seasons":%d,"popularity":%d},',
            mgr.db_wins, mgr.db_draws, mgr.db_losses, mgr.db_played, mgr.db_gf, mgr.db_ga, mgr.db_pts,
            mgr.db_league_titles, mgr.db_cup_wins, mgr.db_cont_wins, math.max(mgr.db_seasons, mgr.season_count), mgr.db_popularity),
        string.format('  "manager_records": {"wage":%d,"earnings":%d,"big_win":"%s","big_win_date":"%s","big_loss":"%s","big_loss_date":"%s","big_buy_name":"%s","big_buy_amt":%d,"big_sell_name":"%s","big_sell_amt":%d},',
            math.floor(mgr.wage), math.floor(mgr.total_earnings),
            json_esc(mgr.big_win), json_esc(mgr.big_win_date),
            json_esc(mgr.big_loss), json_esc(mgr.big_loss_date),
            json_esc(mgr.big_buy_name), math.floor(mgr.big_buy_amt),
            json_esc(mgr.big_sell_name), math.floor(mgr.big_sell_amt)),
        '  "manager_history": [' .. table.concat(hist_parts, ",") .. '],',
        string.format('  "all_comps": {"goals":%d,"assists":%d,"gk_cs":%d,"max_apps":%d},',
            all_goals, all_assists, all_gk_cs, max_sq_apps),
        string.format('  "club_colors": {"p1":[%d,%d,%d],"p2":[%d,%d,%d],"p3":[%d,%d,%d]},',
            meta.p1[1], meta.p1[2], meta.p1[3], meta.p2[1], meta.p2[2], meta.p2[3], meta.p3[1], meta.p3[2], meta.p3[3]),
        string.format('  "club_meta": {"ovr":%d,"att":%d,"mid":%d,"def":%d,"dom_prestige":%d,"intl_prestige":%d,"worth":%d,"ucl_wins":%d,"uel_wins":%d},',
            meta.ovr, meta.att, meta.mid, meta.def, meta.dom_prestige, meta.intl_prestige, meta.worth, meta.ucl, meta.uel),
        string.format('  "league": {"league_id":%d,"league_name":"%s","rank":%d,"total":%d,"played":%d,"w":%d,"d":%d,"l":%d,"pts":%d,"gf":%d,"ga":%d,"above":"%s","below":"%s","leader":"%s","has_table_stats":%s,"table":[%s]},',
            league.league_id, json_esc(league.league_name), league.rank, league.total, league.played,
            league.w, league.d, league.l, league.pts, league.gf, league.ga,
            json_esc(league.above), json_esc(league.below), json_esc(league.leader), league.has_table_stats and "true" or "false", table.concat(tbl_parts, ",")),
        '  "recent_form": [' .. table.concat(rform_parts, ",") .. '],',
        '  "mem_debug": "' .. json_esc(league.mem_debug or "") .. '",',
        string.format('  "teamsheet": {"source":"%s","formation_id":%d,"starters":[%s]},',
            json_esc(teamsheet.source), teamsheet.formation_id, table.concat(ts_parts, ",")),
        '  "squad": [' .. table.concat(sq_parts, ",") .. ']',
        '}'
    }
    local payload = table.concat(blocks, "\n")
    LAST_FULL_JSON       = payload
    LAST_FULL_EXPORT_DAY = d:ToInt()
    LAST_SQUAD_SIG       = compute_squad_sig(uid_set)
    LAST_MGR_SIG         = compute_mgr_sig()
    atomic_write(STORY_DIR .. "live_state.json", payload)
end

_G.FC26_STORYBRIDGE_VER = "5.2.1"
_G.FC26_StoryBridge_ExportNow = function() export_live_state(true) end

_G.FC26_StoryBridge_OnEvent = function(em, eid, ev)
    if not IsInCM() then return end
    if eid == ENUM_CM_EVENT_MSG_POST_LOAD_PREPARE or eid == ENUM_CM_EVENT_MSG_PREMATCH
        or (ENUM_CM_EVENT_MSG_POST_MATCH and eid == ENUM_CM_EVENT_MSG_POST_MATCH) then
        if eid == ENUM_CM_EVENT_MSG_POST_LOAD_PREPARE then LAST_FULL_JSON = nil end
        export_live_state(eid == ENUM_CM_EVENT_MSG_POST_LOAD_PREPARE)
        return
    end
    if eid == ENUM_CM_EVENT_MSG_DAY_PASSED then
        local d  = GetCurrentDate()
        local di = d:ToInt()
        if di ~= LAST_DAY then
            LAST_DAY = di
            ensure_dashboard_server()
            local had_actions = process_pending_actions()
            local need_full = had_actions
                or (LAST_FULL_JSON == nil)
                or (d.day == 1) or (d.day == 15)
                or (math.abs(di - LAST_FULL_EXPORT_DAY) >= FULL_EXPORT_CADENCE)
            if not need_full then
                local cur_sq = compute_squad_sig(to_set(GetUserSeniorTeamPlayerIDs()))
                if cur_sq ~= LAST_SQUAD_SIG then need_full = true end
            end
            if not need_full then
                local cur_mg = compute_mgr_sig()
                if cur_mg ~= LAST_MGR_SIG then need_full = true end
            end
            if need_full then
                export_live_state(false)
            elseif not fast_patch_live_date(d) then
                export_live_state(false)
            end
        end
    end
end

if not _G.FC26_StoryBridge_Hooked then
    _G.FC26_StoryBridge_Hooked = true
    AddEventHandler("post__CareerModeEvent", function(em, eid, ev)
        if type(_G.FC26_StoryBridge_OnEvent) == "function" then
            pcall(_G.FC26_StoryBridge_OnEvent, em, eid, ev)
        end
    end)
end
pcall(LOGGER.LogInfo, LOGGER, "[StoryBridge v5.2.0] Loaded cleanly")
