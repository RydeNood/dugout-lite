-- =====================================================================
-- FC 26 AUTONOMOUS WORLD EVOLUTION ENGINE v5.1.2 (ALL-IN-ONE STANDALONE)
-- True CB/GK/CDM World Player of the Year Parity | Cross-League Normalization
-- July 1 Regen Month/Day Fix | Exact League Names | Manager Award Bridge
-- =====================================================================
require 'imports/career_mode/enums'
require 'imports/career_mode/helpers'
require 'imports/other/helpers'
require 'imports/other/playstyles_enum'

local CFG = {
    VERSION            = "5.1.11",
    DRY_RUN            = false,
    ROOT_DIR           = os.getenv("USERPROFILE") .. "\\Documents\\FC26_WorldEvo\\",
    PROFILE            = "default",
    DATA_DIR           = os.getenv("USERPROFILE") .. "\\Documents\\FC26_WorldEvo\\saves\\default\\",
    VETERAN_MIN_AGE    = 30,
    HOF_REGEN_MIN_PEAK    = 86,
    SON_CHANCE_PCT        = 40,
    SECOND_SON_CHANCE_PCT = 15,
    MAX_EVENTS_KEEP       = 300,
    IQ_FIELDS          = {
        "composure", "positioning", "vision",
        "reactions", "interceptions", "shortpassing", "freekickaccuracy"
    },
    ICON_TECH_FIELDS   = {
        "ballcontrol", "dribbling", "finishing", "curve", "longpassing", "standingtackle"
    },
    ICON_GK_FIELDS     = {
        "gkpositioning", "gkhandling", "gkreflexes"
    }
}

local function read_active_profile_name()
    local f = io.open(CFG.ROOT_DIR .. "active_save.txt", "r")
    if not f then return "default" end
    local raw = (f:read("*l") or ""):gsub("[^%w_%-]", "_"):gsub("^_+", ""):gsub("_+$", ""):lower()
    f:close()
    if raw == "" then return "default" end
    return raw
end

local function refresh_profile_paths()
    local prof = read_active_profile_name()
    local changed = (prof ~= CFG.PROFILE)
    CFG.PROFILE = prof
    CFG.DATA_DIR = CFG.ROOT_DIR .. "saves\\" .. prof .. "\\"
    pcall(function() os.execute('if not exist "' .. CFG.DATA_DIR .. '" mkdir "' .. CFG.DATA_DIR .. '" >nul 2>&1') end)
    return changed, prof
end
refresh_profile_paths()

local STATE = {
    last_date_int = 0,
    iq_floor      = {},
    ovr_history   = {},
    known_ids     = {},
    legends       = {},
    watchlist     = {},
    ledger        = {},
    prev_ranks    = {},
    recent_events = {},
    dob_cache     = {},
    col_cache     = {},
    comp_cache    = {}
}

local SON_FALLBACK_FIRST = { "Lucas", "Mateo", "Hugo", "Thiago", "Enzo", "Marco", "Nico", "Leo", "Julian", "Rafael" }

local PUNDITS = {
    { name = "CONOR DOYLE",       outlet = "TOUCHLINE SPORTS",       voice = "blunt" },
    { name = "DECLAN HARPER",    outlet = "TOUCHLINE SPORTS",       voice = "culture" },
    { name = "CALLUM REID", outlet = "TOUCHLINE SPORTS · MATCHNIGHT", voice = "tactical" },
    { name = "LAURENT MOREAU",   outlet = "MATCHNIGHT LIVE",       voice = "elegance" },
    { name = "DEVON COLE",  outlet = "MATCHNIGHT · MATCHDAY STUDIO",  voice = "hype" },
    { name = "GRAHAM VANCE",    outlet = "MATCHDAY STUDIO", voice = "striker" },
    { name = "MARCUS GRANT",      outlet = "BBC · STUDIO LIVE",  voice = "passion" },
    { name = "DARIUS KNOX",   outlet = "PRIMEPITCH TV",       voice = "mentality" }
}

local TOP5_LEAGUE_IDS  = { [13]=true, [16]=true, [19]=true, [31]=true, [53]=true }
local TIER2_LEAGUE_IDS = { [4]=true, [10]=true, [14]=true, [39]=true, [50]=true, [68]=true, [80]=true, [308]=true, [350]=true, [353]=true }

local function has_bit(m, f) return m and f and f > 0 and (math.floor(m / f) % 2 == 1) end
local function set_bit(m, f) m = m or 0; if not f or f <= 0 then return m end; return has_bit(m, f) and m or (m + f) end
local function clear_bit(m, f) m = m or 0; if not f or f <= 0 then return m end; return has_bit(m, f) and (m - f) or m end
local function clean_str(s) return tostring(s or ""):gsub("|", " "):gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "") end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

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

local function log_evo(msg)
    pcall(LOGGER.LogInfo, LOGGER, "[WorldEvo v5.1.11] " .. msg)
    local f = io.open(CFG.DATA_DIR .. "world_evo_log.txt", "a")
    if f then f:write(os.date("%Y-%m-%d %H:%M:%S ") .. msg .. "\n"); f:close() end
end

local function log_manager_award(year, club, kind, award_label, player_name, pid, detail)
    local f = io.open(CFG.DATA_DIR .. "manager_awards.txt", "a")
    if f then
        f:write(string.format("%d|%s|%s|%s|%s|%d|%s\n",
            tonumber(year) or 2026, clean_str(club), clean_str(kind),
            clean_str(award_label), clean_str(player_name), tonumber(pid) or 0, clean_str(detail)))
        f:close()
    end
end

local function load_club_trophies()
    STATE.club_trophy_keys = {}
    local f = io.open(CFG.DATA_DIR .. "club_trophies.txt", "r")
    if not f then return end
    for line in f:lines() do
        local p = {}
        for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
        if #p >= 4 then
            local k = string.lower(p[1] .. "|" .. p[2] .. "|" .. p[3] .. "|" .. p[4])
            STATE.club_trophy_keys[k] = true
        end
    end
    f:close()
end

local function log_club_trophy(year, club, kind, comp_name)
    local c = clean_str(club)
    local comp = clean_str(comp_name)
    if c == "" or comp == "" then return end
    if not STATE.club_trophy_keys then load_club_trophies() end
    local yr = tonumber(year) or 2026
    local kd = clean_str(kind)
    local k = string.lower(string.format("%d|%s|%s|%s", yr, c, kd, comp))
    if STATE.club_trophy_keys[k] then return end
    STATE.club_trophy_keys[k] = true
    local f = io.open(CFG.DATA_DIR .. "club_trophies.txt", "a")
    if f then
        f:write(string.format("%d|%s|%s|%s\n", yr, c, kd, comp))
        f:close()
    end
end

local function save_era_rosters(year, era_club_rosters)
    local yr = tonumber(year) or 0
    if yr <= 0 or not era_club_rosters or not next(era_club_rosters) then return 0 end
    local path = CFG.DATA_DIR .. "era_rosters.txt"
    local kept = {}
    local rf = io.open(path, "r")
    if rf then
        for line in rf:lines() do
            local ly = tonumber(line:match("^(%d+)|")) or 0
            -- Keep strictly older years (overwrites current year and auto-prunes future years after save reloads)
            if ly > 0 and ly < yr then
                kept[#kept + 1] = line
            end
        end
        rf:close()
    end
    local added = 0
    for _, plist in pairs(era_club_rosters) do
        if #plist > 0 then
            local active_cnt = 0
            for _, pl in ipairs(plist) do
                if (pl.apps or 0) > 0 then active_cnt = active_cnt + 1 end
            end
            table.sort(plist, function(a, b)
                local aa = (a.apps or 0) > 0 and 1 or 0
                local ba = (b.apps or 0) > 0 and 1 or 0
                if aa ~= ba then return aa > ba end
                local sa = (a.ovr or 0) + math.min(18, (a.apps or 0) * 0.45) + ((a.goals or 0) + (a.assists or 0)) * 0.35
                local sb = (b.ovr or 0) + math.min(18, (b.apps or 0) * 0.45) + ((b.goals or 0) + (b.assists or 0)) * 0.35
                if sa ~= sb then return sa > sb end
                return (a.ovr or 0) > (b.ovr or 0)
            end)
            local lim = math.min(18, #plist)
            for i = 1, lim do
                local pl = plist[i]
                if active_cnt < 11 or (pl.apps or 0) > 0 or i <= 11 then
                    kept[#kept + 1] = string.format("%d|%s|%d|%s|%d|%d|%d|%d|%d|%d|%d",
                        yr, clean_str(pl.club or ""), pl.pid or 0, clean_str(pl.name or ""),
                        pl.pos or 0, pl.ovr or 0, pl.peak or pl.ovr or 0,
                        pl.apps or 0, pl.goals or 0, pl.assists or 0, pl.cs or 0)
                    added = added + 1
                end
            end
        end
    end
    local wf = io.open(path, "w")
    if wf then
        if #kept > 0 then wf:write(table.concat(kept, "\n") .. "\n") end
        wf:close()
    end
    return added
end

local INTL_CUP_CFG = {
    [980]  = { name = "UEFA European Championship", base_year = 2028, step = 4 },
    [990]  = { name = "FIFA World Cup",             base_year = 0,    step = 0 },
    [1991] = { name = "FIFA World Cup",             base_year = 2026, step = 4 },
    [2136] = { name = "FIFA Women's World Cup",     base_year = 2027, step = 4 }
}

local function load_intl_champs()
    STATE.intl_last_tid = STATE.intl_last_tid or {}
    STATE.intl_awarded  = STATE.intl_awarded  or {}
    if STATE.intl_champs_loaded then return end
    STATE.intl_champs_loaded = true
    local f = io.open(CFG.DATA_DIR .. "intl_champs.txt", "r")
    if not f then return end
    for line in f:lines() do
        local p = {}
        for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
        if p[1] == "LAST" and #p >= 3 then
            local cid, tid = tonumber(p[2]) or 0, tonumber(p[3]) or 0
            if cid > 0 and tid > 0 then STATE.intl_last_tid[cid] = tid end
        elseif p[1] == "AWARD" and #p >= 4 then
            local cid, yr, tid = tonumber(p[2]) or 0, tonumber(p[3]) or 0, tonumber(p[4]) or 0
            if cid > 0 and yr > 0 and tid > 0 then
                STATE.intl_awarded[cid .. "|" .. yr] = tid
            end
        end
    end
    f:close()
end

local function save_intl_champs()
    local buf = {}
    for cid, tid in pairs(STATE.intl_last_tid or {}) do
        if tonumber(cid) and tonumber(tid) and tonumber(tid) > 0 then
            buf[#buf + 1] = string.format("LAST|%d|%d", tonumber(cid), tonumber(tid))
        end
    end
    for k, tid in pairs(STATE.intl_awarded or {}) do
        local cid, yr = k:match("^(%d+)|(%d+)$")
        if cid and yr and tonumber(tid) and tonumber(tid) > 0 then
            local cfg = INTL_CUP_CFG[tonumber(cid)]
            buf[#buf + 1] = string.format("AWARD|%s|%s|%d|%s", cid, yr, tonumber(tid), clean_str(cfg and cfg.name or "International Cup"))
        end
    end
    atomic_write(CFG.DATA_DIR .. "intl_champs.txt", table.concat(buf, "\n"))
end

local function check_international_cups(cur_date, seed_only)
    if not cur_date then return 0 end
    load_intl_champs()
    local yr, mo, dy = cur_date.year or 0, cur_date.month or 0, cur_date.day or 0
    local ok_ct, ct = pcall(function() return LE.db:GetTable("competition") end)
    if not ok_ct or not ct then return 0 end

    local dirty = false
    local intl_new_champs = {}
    local crec = ct:GetFirstRecord()
    while crec > 0 do
        local comp_id = tonumber(ct:GetRecordFieldValue(crec, "competitionid")) or 0
        local cfg = INTL_CUP_CFG[comp_id]
        if cfg then
            local win_tid = tonumber(ct:GetRecordFieldValue(crec, "competitionchampionid")) or 0
            if win_tid > 0 then
                local prev_tid = STATE.intl_last_tid[comp_id]
                local aw_key = comp_id .. "|" .. yr
                local is_sched_year = (cfg.step > 0 and yr >= cfg.base_year and ((yr - cfg.base_year) % cfg.step == 0))
                local is_post_final = (mo == 7 and dy >= 15) or (mo == 8)
                if prev_tid == nil then
                    STATE.intl_last_tid[comp_id] = win_tid
                    dirty = true
                    if not seed_only and is_sched_year and is_post_final and not STATE.intl_awarded[aw_key] then
                        STATE.intl_awarded[aw_key] = win_tid
                        intl_new_champs[win_tid] = intl_new_champs[win_tid] or {}
                        intl_new_champs[win_tid][#intl_new_champs[win_tid] + 1] = cfg.name
                    end
                elseif not seed_only and not STATE.intl_awarded[aw_key] and ((prev_tid ~= win_tid) or (is_sched_year and is_post_final)) then
                    STATE.intl_last_tid[comp_id] = win_tid
                    STATE.intl_awarded[aw_key] = win_tid
                    dirty = true
                    intl_new_champs[win_tid] = intl_new_champs[win_tid] or {}
                    intl_new_champs[win_tid][#intl_new_champs[win_tid] + 1] = cfg.name
                end
            end
        end
        crec = ct:GetNextValidRecord()
    end

    local awarded = 0
    if next(intl_new_champs) then
        local ok_tpl, tpl = pcall(function() return LE.db:GetTable("teamplayerlinks") end)
        if ok_tpl and tpl then
            local trec = tpl:GetFirstRecord()
            while trec > 0 do
                local t_tid = tonumber(tpl:GetRecordFieldValue(trec, "teamid")) or 0
                local t_pid = tonumber(tpl:GetRecordFieldValue(trec, "playerid")) or 0
                local cups = intl_new_champs[t_tid]
                if cups and t_pid > 0 and STATE.ledger and STATE.ledger[t_pid] then
                    for _, inm in ipairs(cups) do
                        STATE.ledger[t_pid].cup_log = inc_title_log(STATE.ledger[t_pid].cup_log, inm)
                        STATE.ledger[t_pid].titles = (STATE.ledger[t_pid].titles or 0) + 1
                        awarded = awarded + 1
                    end
                end
                trec = tpl:GetNextValidRecord()
            end
            if awarded > 0 then
                save_ledger()
                local ds = string.format("%04d-%02d-%02d", yr, mo, dy)
                for w_tid, cups in pairs(intl_new_champs) do
                    local ok_tn, w_nm = pcall(GetTeamName, w_tid)
                    local tlabel = (ok_tn and w_nm and w_nm ~= "") and clean_str(w_nm) or ("Nation #" .. tostring(w_tid))
                    for _, inm in ipairs(cups) do
                        push_event(ds, "AWARDS", "WORLD", "FIFA · TOUCHLINE SPORTS",
                            string.format("%s CHAMPIONS %d: %s lift the trophy!", string.upper(inm), yr, tlabel),
                            string.format("%s have been crowned %d %s champions, with every squad member credited in the World Wiki.", tlabel, yr, inm))
                    end
                end
                log_evo(string.format("International cups awarded for %d (%d player-trophy updates).", yr, awarded))
            end
        end
    end
    if dirty then save_intl_champs() end
    return awarded
end

local UTF8_FOLD = {
    ["Á"]="a", ["À"]="a", ["Â"]="a", ["Ã"]="a", ["Ä"]="a", ["Å"]="a", ["Ā"]="a", ["Ă"]="a", ["Ą"]="a",
    ["á"]="a", ["à"]="a", ["â"]="a", ["ã"]="a", ["ä"]="a", ["å"]="a", ["ā"]="a", ["ă"]="a", ["ą"]="a",
    ["É"]="e", ["È"]="e", ["Ê"]="e", ["Ë"]="e", ["Ē"]="e", ["Ĕ"]="e", ["Ė"]="e", ["Ę"]="e", ["Ě"]="e",
    ["é"]="e", ["è"]="e", ["ê"]="e", ["ë"]="e", ["ē"]="e", ["ĕ"]="e", ["ė"]="e", ["ę"]="e", ["ě"]="e",
    ["Í"]="i", ["Ì"]="i", ["Î"]="i", ["Ï"]="i", ["Ī"]="i", ["Į"]="i", ["İ"]="i",
    ["í"]="i", ["ì"]="i", ["î"]="i", ["ï"]="i", ["ī"]="i", ["į"]="i", ["ı"]="i",
    ["Ó"]="o", ["Ò"]="o", ["Ô"]="o", ["Õ"]="o", ["Ö"]="o", ["Ø"]="o", ["Ō"]="o", ["Ő"]="o",
    ["ó"]="o", ["ò"]="o", ["ô"]="o", ["õ"]="o", ["ö"]="o", ["ø"]="o", ["ō"]="o", ["ő"]="o",
    ["Ú"]="u", ["Ù"]="u", ["Û"]="u", ["Ü"]="u", ["Ū"]="u", ["Ů"]="u", ["Ű"]="u",
    ["ú"]="u", ["ù"]="u", ["û"]="u", ["ü"]="u", ["ū"]="u", ["ů"]="u", ["ű"]="u",
    ["Ñ"]="n", ["ñ"]="n", ["Ń"]="n", ["ń"]="n", ["Ň"]="n", ["ň"]="n",
    ["Ç"]="c", ["ç"]="c", ["Ć"]="c", ["ć"]="c", ["Č"]="c", ["č"]="c",
    ["Ś"]="s", ["ś"]="s", ["Š"]="s", ["š"]="s", ["Ş"]="s", ["ş"]="s", ["Ș"]="s", ["ș"]="s",
    ["Ź"]="z", ["ź"]="z", ["Ż"]="z", ["ż"]="z", ["Ž"]="z", ["ž"]="z",
    ["Ł"]="l", ["ł"]="l", ["Ğ"]="g", ["ğ"]="g", ["Ý"]="y", ["ý"]="y", ["Ÿ"]="y", ["ÿ"]="y",
    ["Ð"]="d", ["ð"]="d", ["Đ"]="d", ["đ"]="d", ["Ř"]="r", ["ř"]="r", ["Ť"]="t", ["ť"]="t", ["Ţ"]="t", ["ţ"]="t",
    ["ß"]="ss"
}

local function norm_name_key(s)
    if not s or s == "" then return "" end
    local folded = tostring(s):gsub("[\194-\244][\128-\191]+", UTF8_FOLD)
    return (string.lower(folded):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "))
end

local ICON_HERO_NAMES = {
    ["lionel messi"]=94, ["cristiano ronaldo"]=94, ["neymar jr"]=92, ["neymar"]=92,
    ["luka modric"]=91, ["luka modrić"]=91, ["kevin de bruyne"]=91, ["mohamed salah"]=91,
    ["robert lewandowski"]=92, ["karim benzema"]=91, ["manuel neuer"]=91, ["virgil van dijk"]=91,
    ["harry kane"]=91, ["thibaut courtois"]=91, ["antoine griezmann"]=90, ["jan oblak"]=90,
    ["thomas muller"]=89, ["thomas müller"]=89, ["toni kroos"]=90, ["sergio ramos"]=90,
    ["luis suarez"]=91, ["luis suárez"]=91, ["angel di maria"]=89, ["ángel di maría"]=89,
    ["sergio busquets"]=89, ["jordi alba"]=88, ["edinson cavani"]=89, ["casemiro"]=89,
    ["dani carvajal"]=89, ["alisson"]=90, ["alisson becker"]=90, ["ederson"]=89,
    ["joshua kimmich"]=90, ["bernardo silva"]=90, ["ilkay gundogan"]=89, ["İlkay gündoğan"]=89,
    ["heung-min son"]=90, ["son heung-min"]=90, ["marquinhos"]=89, ["rodri"]=92,
    ["kylian mbappe"]=94, ["kylian mbappé"]=94, ["erling haaland"]=94, ["vini jr."]=93,
    ["vinicius jr"]=93, ["vinicius junior"]=93, ["vinícius júnior"]=93, ["jude bellingham"]=93, ["pedri"]=92,
    ["lamine yamal"]=94, ["bukayo saka"]=91, ["federico valverde"]=91, ["david de gea"]=90,
    ["marc-andre ter stegen"]=90, ["marc-andré ter stegen"]=90, ["gianluigi donnarumma"]=91,
    ["lautaro martinez"]=90, ["lautaro martínez"]=90, ["bruno fernandes"]=90, ["martin odegaard"]=90,
    ["martin ødegaard"]=90, ["phil foden"]=91, ["jamal musiala"]=92, ["florian wirtz"]=92,
    ["cole palmer"]=91, ["achraf hakimi"]=90, ["theo hernandez"]=89, ["theo hernández"]=89,
    ["trent alexander-arnold"]=90, ["ruben dias"]=90, ["rúben dias"]=90, ["william saliba"]=91,
    ["alessandro bastoni"]=90, ["declan rice"]=90, ["nicolo barella"]=89, ["nicolò barella"]=89,
    ["ousmane dembele"]=91, ["ousmane dembélé"]=91, ["raphinha"]=90, ["rodrygo"]=90
}

local function load_legacy_heirs()
    STATE.legacy_heir_pids = {}
    local f = io.open(CFG.DATA_DIR .. "legacy_heirs.txt", "r")
    if not f then return end
    for line in f:lines() do
        local hpid = line:match("^(%d+)|")
        if hpid then STATE.legacy_heir_pids[tonumber(hpid)] = true end
    end
    f:close()
end

local function log_legacy_heir(heir_pid, heir_name, orig_pid, orig_name, is_son, year, peak)
    local hp = tonumber(heir_pid) or 0
    if hp <= 0 then return end
    if not STATE.legacy_heir_pids then load_legacy_heirs() end
    if STATE.legacy_heir_pids[hp] then return end
    STATE.legacy_heir_pids[hp] = true
    local f = io.open(CFG.DATA_DIR .. "legacy_heirs.txt", "a")
    if f then
        f:write(string.format("%d|%s|%d|%s|%d|%d|%d\n",
            hp, clean_str(heir_name), tonumber(orig_pid) or 0, clean_str(orig_name),
            is_son and 1 or 0, tonumber(year) or 2026, tonumber(peak) or 88))
        f:close()
    end
end

-- Custom multi-heir / sibling bloodline blueprints (keyed by legend playerid)
-- PlayStyle1 bits: 1=Finesse, 4=PowerShot, 64=LowDriven/Clinical, 128=Gamechanger, 256=IncisivePass, 2048=TikiTaka, 1048576=Technical, 4194304=FirstTouch, 8388608=Trickster, 16777216=PressProven, 33554432=QuickStep, 67108864=Relentless
local EXTRA_HEIRS = {
    [158023] = {
        -- Lionel Messi: Ciro (100% primary regen, Left foot, 16y, explosive 1v1 dribbling + bursts)
        primary = { foot = 2, target_age = 16, bonus_bits = { 1048576, 8388608, 33554432 } },
        siblings = {
            -- Thiago Messi: 93% POT, Right foot, 19y, CM/CAM, composed link-up play & vision
            {
                first = "Thiago", last = "Messi", jersey = "MESSI",
                pot_pct = 0.93, foot = 1, sm = 4, wf = 4, target_age = 19,
                pos_csv = "14,18,10,13,15",
                trait1 = 256 + 2048 + 4194304 + 16777216, trait2 = 0
            },
            -- Mateo Messi: 93% POT, Right foot, 17y, Forward/CAM, aggressive goal-scoring & competitiveness
            {
                first = "Mateo", last = "Messi", jersey = "MESSI",
                pot_pct = 0.93, foot = 1, sm = 4, wf = 4, target_age = 17,
                pos_csv = "25,21,18,23,27",
                trait1 = 1 + 4 + 64 + 128 + 67108864, trait2 = 0
            }
        }
    }
}

local function load_recent_events()
    STATE.recent_events = {}
    local f = io.open(CFG.DATA_DIR .. "auto_events.txt", "r")
    if not f then return end
    for line in f:lines() do
        local p = {}
        for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
        if #p >= 5 then STATE.recent_events[p[1] .. "|" .. p[5]] = true end
    end
    f:close()
end

local function trim_events_file()
    local f = io.open(CFG.DATA_DIR .. "auto_events.txt", "r")
    if not f then return end
    local all = {}
    for line in f:lines() do if line ~= "" then all[#all + 1] = line end end
    f:close()
    if #all > CFG.MAX_EVENTS_KEEP then
        local kept = {}
        for i = #all - CFG.MAX_EVENTS_KEEP + 1, #all do kept[#kept + 1] = all[i] end
        atomic_write(CFG.DATA_DIR .. "auto_events.txt", table.concat(kept, "\n") .. "\n")
    end
end

local function push_event(date_str, category, scope, source, headline, body)
    local ds, hl = clean_str(date_str), clean_str(headline)
    local dedup_key = ds .. "|" .. hl
    if STATE.recent_events[dedup_key] then return false end
    STATE.recent_events[dedup_key] = true
    local f = io.open(CFG.DATA_DIR .. "auto_events.txt", "a")
    if f then
        f:write(string.format("%s|%s|%s|%s|%s|%s\n",
            ds, clean_str(category), clean_str(scope), clean_str(source), hl, clean_str(body)))
        f:close()
        return true
    end
    return false
end

local function get_valid_cols(tname, tbl, rec, cols)
    local c = STATE.col_cache[tname]
    if not c then
        c = {}
        for _, col in ipairs(cols) do
            local ok, val = pcall(tbl.GetRecordFieldValue, tbl, rec, col)
            c[col] = (ok and val ~= nil)
        end
        STATE.col_cache[tname] = c
    end
    return c
end

local function fast_get(tbl, rec, valid, field, fallback)
    if valid[field] then
        local v = tbl:GetRecordFieldValue(rec, field)
        if v ~= nil then return v end
    end
    return fallback or 0
end

local function to_id_set(raw)
    local s = {}
    if type(raw) ~= "table" then return s end
    for k, v in pairs(raw) do if type(v) == "number" then s[v] = true elseif v then s[k] = true end end
    return s
end

local function get_career_gender(tbl, v, user_ids)
    if not v.gender then return 0 end
    local rec = tbl:GetFirstRecord()
    while rec > 0 do
        local pid = fast_get(tbl, rec, v, "playerid", 0)
        if user_ids[pid] then return fast_get(tbl, rec, v, "gender", 0) end
        rec = tbl:GetNextValidRecord()
    end
    return 0
end

local function get_dob(bday)
    local dob = STATE.dob_cache[bday]
    if not dob then
        local d = DATE:new(); d:FromGregorianDays(bday)
        dob = { d.year, d.month, d.day }
        STATE.dob_cache[bday] = dob
    end
    return dob
end

local function get_age(bday, cur_date)
    local dob = get_dob(bday)
    local age = cur_date.year - dob[1]
    if (cur_date.month < dob[2]) or (cur_date.month == dob[2] and cur_date.day < dob[3]) then age = age - 1 end
    return age
end

local function shift_bday_to_age(bday, cur_date, target_age)
    local want = math.max(16, math.min(23, tonumber(target_age) or 17))
    local cur_age = get_age(bday, cur_date)
    if cur_age == want then return bday end
    local cand = bday + (cur_age - want) * 365
    for _ = 1, 24 do
        local a = get_age(cand, cur_date)
        if a == want then return cand end
        cand = cand + ((a > want) and 30 or -30)
    end
    return cand
end

local function pos_group(pos)
    if pos == 0 then return "GK" end
    if pos == 5 or pos == 4 or pos == 6 then return "CB" end
    if pos == 2 or pos == 3 or pos == 7 or pos == 8 then return "Fullback" end
    if pos == 9 or pos == 10 or pos == 11 or pos == 13 or pos == 14 or pos == 15 then return "Midfielder" end
    if pos == 17 or pos == 18 or pos == 19 then return "CAM" end
    if pos == 12 or pos == 16 or pos == 23 or pos == 27 then return "Winger" end
    return "Striker"
end

local function make_team_name_cache()
    local cache = {}
    return function(tid)
        if not tid or tid <= 0 then return "Free Agent" end
        local hit = cache[tid]
        if hit then return hit end
        local ok, nm = pcall(GetTeamName, tid)
        hit = (ok and nm and nm ~= "") and clean_str(nm) or ("Club #" .. tostring(tid))
        cache[tid] = hit
        return hit
    end
end

local function load_edited_player_names()
    local map = {}
    if not STATE.legacy_heir_pids then load_legacy_heirs() end
    local ok_t, epn = pcall(LE.db.GetTable, LE.db, "editedplayernames")
    if ok_t and epn then
        local rec = epn:GetFirstRecord()
        while rec and rec > 0 do
            local ok_p, pid = pcall(epn.GetRecordFieldValue, epn, rec, "playerid")
            pid = tonumber(pid) or 0
            if ok_p and pid > 0 then
                local ok_c, cn = pcall(epn.GetRecordFieldValue, epn, rec, "commonname")
                local ok_f, fn = pcall(epn.GetRecordFieldValue, epn, rec, "firstname")
                local ok_s, sn = pcall(epn.GetRecordFieldValue, epn, rec, "surname")
                cn = (ok_c and cn) and tostring(cn) or ""
                fn = (ok_f and fn) and tostring(fn) or ""
                sn = (ok_s and sn) and tostring(sn) or ""
                local full = (fn ~= "" and sn ~= "") and (fn .. " " .. sn) or (sn ~= "" and sn or fn)
                -- Auto-clean legacy heir rows whose commonname was set to full name so match HUD shows surname only
                if not CFG.DRY_RUN and STATE.legacy_heir_pids and STATE.legacy_heir_pids[pid] and cn ~= "" and fn ~= "" and sn ~= "" and cn == full then
                    pcall(epn.SetRecordFieldValue, epn, rec, "commonname", "")
                    cn = ""
                end
                local nm = (cn ~= "") and cn or full
                if nm ~= "" then map[pid] = clean_str(nm) end
            end
            rec = epn:GetNextValidRecord()
        end
    end
    STATE.edited_names = map
end

local function safe_player_name(pid)
    local en = STATE.edited_names and STATE.edited_names[pid]
    if en and en ~= "" then return en end
    local ok, nm = pcall(GetPlayerName, pid)
    return (ok and nm and nm ~= "") and clean_str(nm) or ("Player_" .. tostring(pid))
end

local function split_name(full)
    local first, last = string.match(full or "", "^(.-)%s+([^%s]+)$")
    if first and last then return first, last end
    return "", (full or "")
end

local function history_has_club(hist, club)
    if not hist or hist == "" or not club or club == "" then return false end
    return string.find("," .. hist .. ",", "," .. club .. ",", 1, true) ~= nil
end

local function get_user_team_id_safe(user_ids, player_club)
    if type(GetUserTeamID) == "function" then
        local ok, tid = pcall(GetUserTeamID)
        if ok and tid and tid > 0 then return tid end
    end
    if user_ids and player_club then
        local counts, best_tid, best_c = {}, 0, 0
        for pid, _ in pairs(user_ids) do
            local cid = player_club[pid]
            if cid and cid > 0 then
                counts[cid] = (counts[cid] or 0) + 1
                if counts[cid] > best_c then best_c = counts[cid]; best_tid = cid end
            end
        end
        if best_tid > 0 then return best_tid end
    end
    return 0
end

local function set_attr_safe(tbl, rec, pid, field, val, user_ids)
    val = math.max(1, math.min(99, math.floor(val)))
    if CFG.DRY_RUN then return end
    tbl:SetRecordFieldValue(rec, field, val)
    if user_ids[pid] then
        local ok_dp, has_dp = pcall(PlayerHasDevelopementPlan, pid)
        if ok_dp and has_dp then pcall(PlayerSetValueInDevelopementPlan, pid, field, val) end
    end
end

-- ---- LEAGUE TIER & COMPETITION CLASSIFIER ----
local function get_league_names_map()
    local names = {}
    local ok_lg, ltbl = pcall(LE.db.GetTable, LE.db, "leagues")
    if ok_lg and ltbl then
        local lfirst = ltbl:GetFirstRecord()
        if lfirst > 0 then
            local vl = get_valid_cols("leagues", ltbl, lfirst, { "leagueid", "leaguename" })
            local lrec = ltbl:GetFirstRecord()
            while lrec > 0 do
                local lid = fast_get(ltbl, lrec, vl, "leagueid", 0)
                local lnm = tostring(fast_get(ltbl, lrec, vl, "leaguename", "") or "")
                if lid > 0 and lnm ~= "" then names[lid] = clean_str(lnm) end
                lrec = ltbl:GetNextValidRecord()
            end
        end
    end
    return names
end

local function get_league_tier(lid, league_names)
    if not lid or lid <= 0 then return 3, 0.72, 0.4 end
    if TOP5_LEAGUE_IDS[lid] then return 1, 1.00, 2.8 end
    if TIER2_LEAGUE_IDS[lid] then return 2, 0.86, 1.4 end
    local u = string.upper(league_names[lid] or "")
    if (u:find("PREMIER LEAGUE", 1, true) and not u:find("SCOTTISH", 1, true) and not u:find("UKRAIN", 1, true))
        or (u:find("LALIGA", 1, true) and not u:find("HYPERMOTION", 1, true) and not u:find("2", 1, true))
        or (u:find("BUNDESLIGA", 1, true) and not u:find("2.", 1, true) and not u:find("AUSTRIAN", 1, true))
        or u:find("SERIE A", 1, true)
        or u:find("LIGUE 1", 1, true) then
        return 1, 1.00, 2.8
    end
    if u:find("LIGA PORTUGAL", 1, true) or u:find("PRIMEIRA", 1, true) or u:find("EREDIVISIE", 1, true)
        or u:find("SUPER LIG", 1, true) or u:find("CHAMPIONSHIP", 1, true) or u:find("MLS", 1, true)
        or u:find("SAUDI", 1, true) or u:find("ROSHN", 1, true) or u:find("BELGIAN", 1, true) then
        return 2, 0.86, 1.4
    end
    return 3, 0.72, 0.4
end

local function classify_comp_name(name)
    local u = string.upper(name or "")
    if u:find("WORLD CUP", 1, true) or u:find("MUNDIAL", 1, true) then return "WC", 1.85 end
    if (u:find("EURO", 1, true) and not u:find("EUROPA", 1, true)) or u:find("COPA AMERICA", 1, true) then return "EURO", 1.55 end
    if u:find("CHAMPIONS", 1, true) or u:find("UCL", 1, true) then return "UCL", 1.30 end
    if u:find("EUROPA LEAGUE", 1, true) or u:find("UEL", 1, true) or u:find("LIBERTADORES", 1, true) then return "UEL", 1.12 end
    if u:find("CONFERENCE", 1, true) then return "UECL", 1.05 end
    if u:find("CUP", 1, true) or u:find("COPA", 1, true) or u:find("POKAL", 1, true) or u:find("COUPE", 1, true) or u:find("SHIELD", 1, true) or u:find("TROPHY", 1, true) then return "CUP", 0.75 end
    return "LEAGUE", 1.00
end

local function get_comp_info(compobjid, explicit_name)
    if explicit_name and explicit_name ~= "" then return classify_comp_name(explicit_name) end
    if not compobjid or compobjid <= 0 then return "LEAGUE", 1.00 end
    local hit = STATE.comp_cache[compobjid]
    if hit then return hit[1], hit[2] end

    local cname = ""
    local fns = { GetCompetitionNameByObjID, GetCompetitionNameByID, GetCompName, GetCompetitionName }
    for _, fn in ipairs(fns) do
        if type(fn) == "function" then
            local ok, res = pcall(fn, compobjid)
            if ok and type(res) == "string" and res ~= "" then cname = res; break end
        end
    end
    local kind, mult = "LEAGUE", 1.00
    if cname ~= "" then kind, mult = classify_comp_name(cname) end
    STATE.comp_cache[compobjid] = { kind, mult }
    return kind, mult
end

-- ---- FIXED SEASON STATS AGGREGATOR (stat.app & (avg/app)/10) ----
local function empty_stat()
    return {
        apps=0, goals=0, assists=0, cs=0, gc=0, motm=0,
        avg_sum=0, avg_n=0, avg=0,
        dom_g=0, dom_a=0, dom_cs=0, dom_motm=0,
        intl_wg=0, intl_wa=0, intl_wcs=0, intl_wmotm=0,
        ucl_ga=0, ucl_cs=0, ucl_apps=0,
        intl_ga=0, intl_cs=0, intl_apps=0
    }
end

local function decode_real_avg(raw_avg, app)
    raw_avg = tonumber(raw_avg) or 0
    if raw_avg <= 0 then return 0 end
    if raw_avg <= 10.0 then return raw_avg end
    if app and app > 0 then
        local cand = (raw_avg / app) / 10.0
        if cand >= 3.0 and cand <= 10.0 then return cand end
        if raw_avg <= 100.0 then return raw_avg / 10.0 end
        return clamp(cand, 4.0, 10.0)
    end
    return (raw_avg <= 100.0) and (raw_avg / 10.0) or 0
end

local function add_stat_entry(map, pid, st)
    if not pid or pid <= 0 or type(st) ~= "table" then return end
    local app  = tonumber(st.app or st.apps or st.appearances or st.games_played or st.matches_played or st.games or st.matches or 0) or 0
    local g    = tonumber(st.goals or 0) or 0
    local a    = tonumber(st.assists or 0) or 0
    local cs   = tonumber(st.clean_sheets or st.cleansheets or 0) or 0
    local gc   = tonumber(st.goals_conceded or st.goalsconceded or 0) or 0
    local motm = tonumber(st.motm or st.MOTMs or 0) or 0
    local avg  = decode_real_avg(st.avg or st.AVG or st.avg_rating or st.rating or 0, app)

    if app == 0 and (g > 0 or a > 0 or cs > 0 or gc > 0 or avg > 0) then
        app = math.max(1, cs + math.floor(gc / 2))
    end
    if app == 0 and g == 0 and a == 0 and cs == 0 and avg == 0 then return end

    local kind, mult = get_comp_info(tonumber(st.compobjid or 0) or 0, st.compname or st.competition)

    local e = map[pid]
    if not e then e = empty_stat(); map[pid] = e end

    e.apps    = e.apps + app
    e.goals   = e.goals + g
    e.assists = e.assists + a
    e.cs      = e.cs + cs
    e.gc      = e.gc + gc
    e.motm    = e.motm + motm

    if kind == "LEAGUE" or kind == "CUP" then
        e.dom_g    = e.dom_g + (g * mult)
        e.dom_a    = e.dom_a + (a * mult)
        e.dom_cs   = e.dom_cs + (cs * mult)
        e.dom_motm = e.dom_motm + (motm * mult)
    else
        e.intl_wg    = e.intl_wg + (g * mult)
        e.intl_wa    = e.intl_wa + (a * mult)
        e.intl_wcs   = e.intl_wcs + (cs * mult)
        e.intl_wmotm = e.intl_wmotm + (motm * mult)
    end

    if kind == "UCL" then
        e.ucl_ga   = e.ucl_ga + g + a
        e.ucl_cs   = e.ucl_cs + cs
        e.ucl_apps = e.ucl_apps + app
    elseif kind == "WC" or kind == "EURO" then
        e.intl_ga   = e.intl_ga + g + a
        e.intl_cs   = e.intl_cs + cs
        e.intl_apps = e.intl_apps + app
    end

    if avg > 0 then
        local w = (app > 0) and app or 1
        e.avg_sum = e.avg_sum + (avg * w)
        e.avg_n   = e.avg_n + w
    end
end

local function collect_season_stats()
    local map, active_players, max_apps = {}, 0, 0
    if type(GetPlayersStats) ~= "function" then return map, 0, 0 end
    local ok, all_stats = pcall(GetPlayersStats)
    if not ok or type(all_stats) ~= "table" then return map, 0, 0 end

    for k, v in pairs(all_stats) do
        if type(v) == "table" then
            local direct_pid = tonumber(v.playerid or v.player_id or 0) or 0
            if direct_pid > 0 then
                add_stat_entry(map, direct_pid, v)
            else
                local key_pid = tonumber(k) or 0
                if key_pid > 0 then
                    if v.app ~= nil or v.goals ~= nil or v.assists ~= nil or v.avg ~= nil or v.clean_sheets ~= nil then
                        add_stat_entry(map, key_pid, v)
                    else
                        for _, sub in pairs(v) do
                            if type(sub) == "table" then add_stat_entry(map, key_pid, sub) end
                        end
                    end
                end
            end
        end
    end

    for _, e in pairs(map) do
        e.avg = (e.avg_n > 0) and (math.floor((e.avg_sum / e.avg_n) * 10 + 0.5) / 10) or 0
        if e.apps > max_apps then max_apps = e.apps end
        if e.apps > 0 or e.goals > 0 or e.assists > 0 or e.cs > 0 then active_players = active_players + 1 end
    end
    return map, active_players, max_apps
end

-- Zero-error FC 26 leagueteamlinks schema
local LT_COLS = {
    "leagueid", "teamid", "currenttableposition", "points",
    "homewins", "homedraws", "homelosses", "homegf", "homega",
    "awaywins", "awaydraws", "awaylosses", "awaygf", "awayga"
}

local function read_league_row(lt, rec, v)
    local w = fast_get(lt, rec, v, "homewins", 0) + fast_get(lt, rec, v, "awaywins", 0)
    local d = fast_get(lt, rec, v, "homedraws", 0) + fast_get(lt, rec, v, "awaydraws", 0)
    local l = fast_get(lt, rec, v, "homelosses", 0) + fast_get(lt, rec, v, "awaylosses", 0)
    local played = w + d + l
    local gf = fast_get(lt, rec, v, "homegf", 0) + fast_get(lt, rec, v, "awaygf", 0)
    local ga = fast_get(lt, rec, v, "homega", 0) + fast_get(lt, rec, v, "awayga", 0)
    local pr = fast_get(lt, rec, v, "points", 0)
    local pts = (pr > 0) and pr or (w * 3 + d)
    return played, w, d, l, pts, gf, ga
end

-- ---- LIVE MEMORY STANDINGS READER (FC 26 FCEDataManager -> StandingsDataList) ----
local function we_u8(v)
    v = tonumber(v) or 0
    if v < 0 then v = v + 256 end
    return v
end

local function we_u16(v)
    v = tonumber(v) or 0
    if v < 0 then v = v + 65536 end
    return v
end

local function read_mem_standings_by_league(club_league, league_sizes)
    if type(IsInCM) == "function" and not IsInCM() then return nil end
    local ok_m, mem = pcall(require, "imports/core/memory")
    if not ok_m or not mem then mem = _G.MEMORY end
    if not mem then return nil end
    pcall(require, "imports/other/helpers")
    pcall(require, "imports/services/enums")
    if type(GetPlugin) ~= "function" or not ENUM_djb2IFCEInterface_CLSS then return nil end

    local ok_read, by_league = pcall(function()
        local iface = GetPlugin(ENUM_djb2IFCEInterface_CLSS)
        if not iface or iface == 0 then return nil end
        local dm = mem:ReadMultilevelPointer(iface, {0x18, 0x10, 0x08, 0x00})
        if not dm or dm == 0 then return nil end
        local list = mem:ReadPointer(dm + 0x88)
        if not list or list == 0 then return nil end
        local mBegin = mem:ReadPointer(list + 0x28)
        local count  = mem:ReadInt(list + 0x1C)
        if not mBegin or mBegin == 0 or not count or count <= 0 or count > 20000 then return nil end

        local itemSize = 0x18
        local by_comp = {}
        for i = 0, count - 1 do
            local cur = mBegin + (itemSize * i)
            local is_used = mem:ReadBool(cur + 0x16)
            local tid = mem:ReadInt(cur + 0x04)
            if is_used and tid and tid > 0 then
                local hw  = we_u8(mem:ReadChar(cur + 0x09))
                local hd  = we_u8(mem:ReadChar(cur + 0x0A))
                local hl  = we_u8(mem:ReadChar(cur + 0x0B))
                local hgf = we_u8(mem:ReadChar(cur + 0x0C))
                local hga = we_u8(mem:ReadChar(cur + 0x0D))
                local aw  = we_u8(mem:ReadChar(cur + 0x0E))
                local ad  = we_u8(mem:ReadChar(cur + 0x0F))
                local al  = we_u8(mem:ReadChar(cur + 0x10))
                local agf = we_u8(mem:ReadChar(cur + 0x11))
                local aga = we_u8(mem:ReadChar(cur + 0x12))
                local raw_pts = tonumber(mem:ReadShort(cur + 0x14)) or 0
                local comp    = we_u16(mem:ReadShort(cur + 0x02))
                local w = hw + aw
                local d = hd + ad
                local l = hl + al
                local played = w + d + l
                local grp = by_comp[comp]
                if not grp then grp = {}; by_comp[comp] = grp end
                local prev = grp[tid]
                if not prev or played > prev.played or (played == prev.played and raw_pts > prev.pts) then
                    grp[tid] = {
                        tid = tid, played = played, w = w, d = d, l = l,
                        gf = hgf + agf, ga = hga + aga, pts = raw_pts
                    }
                end
            end
        end

        local best_for_lid, best_score_lid = {}, {}
        for _, grp in pairs(by_comp) do
            local lid_hits, total_t, sum_gp, sum_pts = {}, 0, 0, 0
            for tid, mr in pairs(grp) do
                total_t = total_t + 1
                sum_gp  = sum_gp + mr.played
                sum_pts = sum_pts + mr.pts
                local lid = club_league[tid]
                if lid then lid_hits[lid] = (lid_hits[lid] or 0) + 1 end
            end
            local dom_lid, dom_hits = nil, 0
            for lid, cnt in pairs(lid_hits) do
                if cnt > dom_hits then dom_hits = cnt; dom_lid = lid end
            end
            if dom_lid then
                local lg_size = league_sizes[dom_lid] or 0
                local out_lg = total_t - dom_hits
                local min_match = math.max(4, math.floor(lg_size * 0.7))
                if lg_size >= 4 and dom_hits >= min_match and out_lg <= 2 then
                    local score = (dom_hits * 100000) - (out_lg * 50000) + (sum_gp * 10) + (sum_pts > 0 and 1 or 0)
                    if not best_score_lid[dom_lid] or score > best_score_lid[dom_lid] then
                        best_score_lid[dom_lid] = score
                        best_for_lid[dom_lid]   = grp
                    end
                end
            end
        end

        local out = {}
        for lid, grp in pairs(best_for_lid) do
            local any_pts = false
            for _, mr in pairs(grp) do if mr.pts ~= 0 then any_pts = true; break end end
            local rows = {}
            for _, mr in pairs(grp) do
                local pts = any_pts and mr.pts or (mr.w * 3 + mr.d)
                rows[#rows + 1] = {
                    tid = mr.tid, played = mr.played, w = mr.w, d = mr.d, l = mr.l,
                    pts = pts, gf = mr.gf, ga = mr.ga, gd = mr.gf - mr.ga
                }
            end
            if #rows > 0 then out[lid] = rows end
        end
        return out
    end)

    if ok_read and type(by_league) == "table" then return by_league end
    return nil
end

local function build_club_maps()
    local club_league, league_rows, club_rank, club_ga_pg, club_played = {}, {}, {}, {}, {}
    local league_sizes, cpos_by_tid = {}, {}
    local ok_lt, lt = pcall(LE.db.GetTable, LE.db, "leagueteamlinks")
    if ok_lt and lt then
        local rec = lt:GetFirstRecord()
        if rec > 0 then
            local v = get_valid_cols("leagueteamlinks", lt, rec, LT_COLS)
            while rec > 0 do
                local tid = fast_get(lt, rec, v, "teamid", 0)
                local lid = fast_get(lt, rec, v, "leagueid", 0)
                if tid > 0 and lid > 0 and lid ~= 78 and lid ~= 2136 then
                    if not club_league[tid] then
                        club_league[tid] = lid
                        league_sizes[lid] = (league_sizes[lid] or 0) + 1
                    end
                    local cpos = fast_get(lt, rec, v, "currenttableposition", 0)
                    cpos_by_tid[tid] = cpos
                    local played, _, _, _, pts, gf, ga = read_league_row(lt, rec, v)
                    if played >= 3 or cpos > 0 then
                        if played >= 3 then
                            club_played[tid] = played
                            club_ga_pg[tid]  = ga / played
                        end
                        league_rows[lid] = league_rows[lid] or {}
                        table.insert(league_rows[lid], { tid=tid, cpos=cpos, played=played, pts=pts, gd=gf-ga, gf=gf })
                    end
                end
                rec = lt:GetNextValidRecord()
            end
        end
    end

    -- Overlay live standings from FC 26 memory (StandingsDataList) for all domestic leagues
    local mem_leagues = read_mem_standings_by_league(club_league, league_sizes)
    if mem_leagues then
        for lid, mrows in pairs(mem_leagues) do
            local mem_has_played = false
            for _, mr in ipairs(mrows) do
                if mr.played > 0 or mr.pts > 0 then mem_has_played = true; break end
            end
            if mem_has_played then
                local new_rows = {}
                for _, mr in ipairs(mrows) do
                    if mr.played >= 3 then
                        club_played[mr.tid] = mr.played
                        club_ga_pg[mr.tid]  = mr.ga / mr.played
                    end
                    new_rows[#new_rows + 1] = {
                        tid    = mr.tid,
                        cpos   = cpos_by_tid[mr.tid] or 0,
                        played = mr.played,
                        pts    = mr.pts,
                        gd     = mr.gd,
                        gf     = mr.gf
                    }
                end
                league_rows[lid] = new_rows
            end
        end
    end
    local leader_set, league_top2 = {}, {}
    for lid, rows in pairs(league_rows) do
        local has_pts = false
        for _, r in ipairs(rows) do if r.played >= 3 or r.pts > 0 then has_pts = true; break end end
        table.sort(rows, function(a, b)
            if has_pts then
                if a.pts ~= b.pts then return a.pts > b.pts end
                if a.gd ~= b.gd then return a.gd > b.gd end
                return a.gf > b.gf
            else
                local pa = (a.cpos and a.cpos > 0) and a.cpos or 999
                local pb = (b.cpos and b.cpos > 0) and b.cpos or 999
                if pa ~= pb then return pa < pb end
                return a.tid < b.tid
            end
        end)
        for idx, r in ipairs(rows) do club_rank[r.tid] = (not has_pts and r.cpos > 0) and r.cpos or idx end
        if rows[1] and (rows[1].pts > 0 or rows[1].cpos == 1) then leader_set[rows[1].tid] = true end
        if rows[1] and rows[2] then league_top2[lid] = { rows[1], rows[2] } end
    end

    local club_prestige = {}
    local club_captain = {}
    local ok_tm, tm = pcall(LE.db.GetTable, LE.db, "teams")
    if ok_tm and tm then
        local first = tm:GetFirstRecord()
        if first > 0 then
            local vt = get_valid_cols("teams", tm, first, { "teamid", "domesticprestige", "internationalprestige", "captainid" })
            local r = tm:GetFirstRecord()
            while r > 0 do
                local tid = fast_get(tm, r, vt, "teamid", 0)
                if tid > 0 then
                    local dp = fast_get(tm, r, vt, "domesticprestige", 0)
                    local ip = fast_get(tm, r, vt, "internationalprestige", 0)
                    local cap_id = fast_get(tm, r, vt, "captainid", 0)
                    if cap_id > 0 then club_captain[tid] = cap_id end
                    if dp > 0 then
                        club_prestige[tid] = (dp <= 10 and ip > 0) and (dp + ip) or (dp <= 10 and (dp * 2) or dp)
                    else
                        club_prestige[tid] = 16
                    end
                end
                r = tm:GetNextValidRecord()
            end
        end
    end

    local player_club = {}
    local ok_tp, tp = pcall(LE.db.GetTable, LE.db, "teamplayerlinks")
    if ok_tp and tp then
        local rec = tp:GetFirstRecord()
        if rec > 0 then
            local v = get_valid_cols("teamplayerlinks", tp, rec, { "playerid", "teamid" })
            while rec > 0 do
                local pid = fast_get(tp, rec, v, "playerid", 0)
                local tid = fast_get(tp, rec, v, "teamid", 0)
                if pid > 0 and tid > 0 then
                    if club_league[tid] then player_club[pid] = tid
                    elseif not player_club[pid] and tid ~= 111592 then player_club[pid] = tid end
                end
                rec = tp:GetNextValidRecord()
            end
        end
    end
    return club_league, player_club, leader_set, league_top2, club_rank, club_prestige, club_ga_pg, club_played, club_captain
end

-- ---- CALIBRATED WORLD PLAYER OF THE YEAR ENGINE v5.1.2 (TRUE CB/GK/CDM PARITY + DARK HORSE) ----
local function effective_ga_pg(p)
    local st = p.st
    local apps = st.apps or 0
    if p.pos == 0 and apps >= 3 and ((st.cs or 0) + (st.gc or 0) > 0) then
        return (st.gc or 0) / apps
    end
    return p.club_ga_pg
end

local function effective_def_cs(p)
    local real_cs = p.st.cs or 0
    if p.pos == 0 then return real_cs end
    local apps = p.st.apps or 0
    local ga_pg = p.club_ga_pg
    if apps >= 3 and ga_pg and ga_pg < 1.45 then
        local est_cs = apps * clamp(math.exp(-ga_pg) * 1.02, 0.14, 0.68)
        return math.max(real_cs, est_cs)
    end
    return real_cs
end

local function compute_bdor_score(p, ctx, is_final_vote)
    local st = p.st
    local apps = st.apps or 0
    local min_apps = ctx.min_apps
    local season_prog = ctx.season_prog
    local tier, lg_mult, lg_stage = p.tier, p.lg_mult, p.lg_stage
    local is_gk  = (p.pos == 0)
    local is_cb  = (p.grp == "CB")
    local is_fb  = (p.grp == "Fullback")
    local is_def = is_cb or is_fb
    local is_cdm = (p.pos == 9 or p.pos == 10 or p.pos == 11 or p.pos == 13 or p.pos == 14 or p.pos == 15)

    local base_ovr = (p.ovr - 75) * 0.65 + lg_stage

    local wg      = (st.dom_g or 0) * lg_mult + (st.intl_wg or 0)
    local wa      = (st.dom_a or 0) * lg_mult + (st.intl_wa or 0)
    local raw_wcs = (st.dom_cs or 0) * lg_mult + (st.intl_wcs or 0)
    local eff_cs  = effective_def_cs(p)
    local wcs     = is_gk and raw_wcs or math.max(raw_wcs, eff_cs * lg_mult)
    local wmotm   = (st.dom_motm or 0) * lg_mult + (st.intl_wmotm or 0)
    local ga_pg   = effective_ga_pg(p)

    local perf_pts, avg_pts, dark_horse_pts = 0, 0, 0
    local is_fairytale, is_dark_horse = false, false

    local club_apps = (ctx.club_max_apps and p.cid and ctx.club_max_apps[p.cid]) or 0
    local club_lg   = (ctx.club_played and p.cid and ctx.club_played[p.cid]) or 0
    local club_ref  = math.max(club_apps, club_lg)
    if club_ref <= 0 then club_ref = ctx.max_apps or 0 end
    local play_pct  = (club_ref > 0) and clamp(apps / club_ref, 0.0, 1.0) or 0.0

    local is_other_top5 = (tier == 1 and ctx.user_lid > 0 and p.lid > 0 and p.lid ~= ctx.user_lid)
    local missing_dom_frac = 0
    local club_sim_low = (club_apps < (ctx.max_apps * 0.55))
    if is_other_top5 and ctx.max_apps >= 8 and club_sim_low then
        local avail_club_pct = (club_apps > 0) and (apps / club_apps) or 0
        if club_apps == 0 then
            missing_dom_frac = 1.0
        elseif avail_club_pct >= 0.55 then
            missing_dom_frac = clamp(1.0 - (club_apps / (ctx.max_apps * 0.78)), 0.0, 0.78)
        end
    end

    local avail_scale = 1.0
    if missing_dom_frac == 0 and club_ref >= 6 then
        if play_pct >= 0.68 then
            avail_scale = 1.0
        elseif play_pct >= 0.50 then
            avail_scale = 0.62 + ((play_pct - 0.50) / 0.18) * 0.38
        else
            local r = play_pct / 0.50
            avail_scale = r * r * 0.55
        end
    elseif missing_dom_frac == 0 and club_ref > 0 then
        avail_scale = clamp(play_pct, 0.35, 1.0)
    end
    local meets_avail_bar = (missing_dom_frac > 0) or (club_ref < 10) or (play_pct >= 0.50)

    if apps > 0 then
        local vol = 0
        if is_gk then
            vol = math.min(20.5, (wcs * 0.88) + (wmotm * 0.80))
        elseif is_cb then
            vol = math.min(20.5, (wcs * 0.72) + (wg * 0.75) + (wa * 0.55) + (wmotm * 0.80))
        elseif is_fb then
            vol = math.min(21.0, (wcs * 0.48) + (wg * 0.60) + (wa * 0.52) + (wmotm * 0.65))
        elseif is_cdm then
            vol = math.min(21.5, (wg * 0.50) + (wa * 0.44) + (wcs * 0.34) + (wmotm * 0.70))
        else
            vol = math.min(22.0, (wg * 0.42) + (wa * 0.34) + (wmotm * 0.42))
        end

        local eff, tight_pts = 0, 0
        local req_apps = (missing_dom_frac > 0 and apps >= 3) and 3 or math.min(min_apps, math.max(3, math.floor(club_ref * 0.45)))
        if apps >= req_apps then
            local sample_scale = math.min(1.0, apps / math.max(req_apps, 9)) * avail_scale
            local eff_mult = (st.ucl_apps > 0 or st.intl_apps > 0) and math.max(lg_mult, 0.95) or lg_mult

            if is_gk then
                eff = math.min(9.0, (eff_cs / apps) * 15.0 * eff_mult) * sample_scale
            elseif is_cb then
                eff = math.min(9.0, ((eff_cs / apps) * 14.0 + ((st.goals + st.assists) / apps) * 5.5) * eff_mult) * sample_scale
            elseif is_fb then
                eff = math.min(9.2, ((eff_cs / apps) * 10.5 + ((st.goals + st.assists) / apps) * 6.5) * eff_mult) * sample_scale
            elseif is_cdm then
                eff = math.min(9.2, (((st.goals + st.assists * 0.9) / apps) * 7.2 + (eff_cs / apps) * 7.2) * eff_mult) * sample_scale
            else
                eff = math.min(9.5, ((st.goals + st.assists * 0.85) / apps) * 7.5 * eff_mult) * sample_scale
            end

            if (is_gk or is_cb) and ga_pg and ga_pg < 1.05 then
                tight_pts = math.min(2.5, (1.05 - ga_pg) * 7.0 * eff_mult) * sample_scale
            elseif is_fb and ga_pg and ga_pg < 1.00 then
                tight_pts = math.min(1.5, (1.00 - ga_pg) * 5.0 * eff_mult) * sample_scale
            end

            if is_gk or is_cb then
                if st.avg > 6.30 then avg_pts = math.min(9.5, (st.avg - 6.30) * 6.5) * sample_scale end
            elseif is_fb or is_cdm then
                if st.avg > 6.35 then avg_pts = math.min(9.5, (st.avg - 6.35) * 6.2) * sample_scale end
            else
                if st.avg > 6.55 then avg_pts = math.min(8.5, (st.avg - 6.55) * 5.4) * sample_scale end
            end
        end
        perf_pts = vol + eff + tight_pts
    end

    if missing_dom_frac > 0 and p.ovr >= 85 then
        local stand_proxy = (p.club_rank == 1) and 3.6 or ((p.club_rank > 0 and p.club_rank <= 3) and 1.8 or 0.4)
        local def_proxy   = ((is_gk or is_def) and ga_pg and ga_pg <= 0.95) and 3.2 or 0
        local form_boost  = (apps >= 3 and st.avg >= 7.1) and ((st.avg - 6.8) * 3.8) or 0
        local dom_vol_est = (((p.ovr - 81) * 1.95) + stand_proxy + def_proxy + form_boost) * season_prog * missing_dom_frac
        perf_pts = math.min(30.5, perf_pts + dom_vol_est)
        if avg_pts == 0 then
            avg_pts = (((p.ovr - 82) * 0.65) + (stand_proxy * 0.4)) * season_prog * missing_dom_frac
        end
    end

    local team_pts = 0
    local is_underdog = (p.prestige > 0 and p.prestige <= 13)
    if p.is_champ or p.club_rank == 1 then
        if tier == 1 then team_pts = is_final_vote and 5.0 or 3.8
        elseif tier == 2 then team_pts = is_final_vote and 2.8 or 2.0
        else team_pts = 1.0 end
    elseif tier == 1 and p.club_rank == 2 then
        team_pts = is_final_vote and 2.0 or 1.5
    elseif tier == 1 and p.club_rank > 2 and p.club_rank <= 4 then
        team_pts = is_final_vote and 1.0 or 0.7
    elseif tier == 2 and p.club_rank == 2 then
        team_pts = is_final_vote and 1.0 or 0.7
    end
    team_pts = team_pts * avail_scale

    local indiv_pts = 0
    if p.pid == ctx.boot_id and st.goals >= 6 then indiv_pts = indiv_pts + 3.4
    elseif ctx.boot_top3[p.pid] then indiv_pts = indiv_pts + 1.5 end

    if p.pid == ctx.pm_id and st.assists >= 4 then indiv_pts = indiv_pts + 2.9
    elseif ctx.pm_top3[p.pid] then indiv_pts = indiv_pts + 1.3 end

    if is_gk and p.pid == ctx.glove_id and st.cs >= 5 then indiv_pts = indiv_pts + 3.4
    elseif is_gk and ctx.glove_top3[p.pid] then indiv_pts = indiv_pts + 1.5 end

    if is_def and p.pid == ctx.def_id then indiv_pts = indiv_pts + 3.2
    elseif is_def and ctx.def_top3 and ctx.def_top3[p.pid] then indiv_pts = indiv_pts + 1.5 end

    if is_cdm and p.pid == ctx.mid_id then indiv_pts = indiv_pts + 2.8
    elseif is_cdm and ctx.mid_top3 and ctx.mid_top3[p.pid] then indiv_pts = indiv_pts + 1.3 end

    local intl_pts = (st.intl_ga >= 3) and math.min(4.0, (st.intl_ga - 1) * 0.75) or 0
    local ucl_pts  = (st.ucl_ga >= 5)  and math.min(2.2, (st.ucl_ga - 3) * 0.35)  or 0
    if is_gk or is_def then
        if st.intl_cs >= 3 then intl_pts = math.max(intl_pts, math.min(4.0, (st.intl_cs - 1) * 0.90)) end
        if st.ucl_cs >= 5  then ucl_pts  = math.max(ucl_pts,  math.min(2.2, (st.ucl_cs - 3) * 0.45))  end
    elseif is_cdm then
        if st.intl_cs >= 3 then intl_pts = math.min(4.0, intl_pts + (st.intl_cs - 1) * 0.40) end
        if st.ucl_cs >= 5  then ucl_pts  = math.min(2.2, ucl_pts + (st.ucl_cs - 3) * 0.25)   end
    end
    local stage_hero = intl_pts + ucl_pts

    local dh_min = math.max(min_apps, 8)
    if apps >= dh_min and tier == 1 and meets_avail_bar and (club_ref < 10 or play_pct >= 0.55) then
        local ga_rate = (st.goals + st.assists) / apps
        local elite_year =
            (is_gk  and (p.pid == ctx.glove_id or (st.avg >= 7.35 and (st.cs / apps) >= 0.48)))
            or (is_def and (st.avg >= 7.35 or (p.pid == ctx.def_id and is_underdog)))
            or (is_cdm and (st.avg >= 7.50 or ga_rate >= 0.60))
            or (not is_gk and not is_def and not is_cdm and (ga_rate >= 0.85 or st.avg >= 7.80 or p.pid == ctx.boot_id or p.pid == ctx.pm_id))

        if p.ovr <= 83 and elite_year then
            dark_horse_pts = dark_horse_pts + math.min(2.5, (85 - p.ovr) * 0.35 + 0.8)
            is_dark_horse = true
        end
        if is_underdog and p.club_rank == 1 and (elite_year or st.avg >= 7.20) then
            dark_horse_pts = dark_horse_pts + 2.8
            is_fairytale = true
        elseif is_underdog and p.club_rank == 2 and elite_year then
            dark_horse_pts = dark_horse_pts + 1.4
            is_fairytale = true
        end
    end

    -- Media Narrative & Storyline Swing (replaces blind RNG)
    local led = (STATE and STATE.ledger and STATE.ledger[p.pid]) or nil
    local past_bdor    = (led and led.bdor) or 0
    local past_titles  = (led and led.titles) or 0
    local led_breakout = (led and led.breakout) or 0
    local nm_low = tostring(p.name or ""):lower()
    local real_bdor = 0
    if p.pid == 158023 or nm_low:find("lionel messi", 1, true) or nm_low:find("l. messi", 1, true) then real_bdor = 8
    elseif p.pid == 20801 or nm_low:find("cristiano ronaldo", 1, true) or nm_low:find("c. ronaldo", 1, true) then real_bdor = 5
    elseif nm_low:find("luka modri", 1, true) or nm_low:find("karim benzema", 1, true) or nm_low == "rodri" or nm_low:find("rodri ", 1, true) or nm_low:find("ousmane demb", 1, true) then real_bdor = 1 end
    local total_bdor   = past_bdor + real_bdor
    local ga_rate_pg   = (apps and apps > 0) and (((st.goals or 0) + (st.assists or 0)) / apps) or 0
    local is_last_dance    = (((total_bdor >= 1 and (p.age or 0) >= 33) or ((p.age or 0) >= 36 and (p.ovr or 0) >= 84)) and (apps or 0) >= (min_apps or 0) and (st.avg or 0) >= 7.20)
    local is_dynasty_chase = (total_bdor >= 2 and (p.age or 99) < 33 and (apps or 0) >= (min_apps or 0) and (st.avg or 0) >= 7.35)
    local is_overdue_vet   = (not is_last_dance and (p.age or 99) >= 30 and (p.ovr or 0) >= 85 and total_bdor == 0 and past_titles <= 1)
    local is_prodigy_hype  = ((p.age or 99) <= 21 and (apps or 0) >= (min_apps or 0) and (ga_rate_pg >= 0.65 or (st.avg or 0) >= 7.55))
    local is_breakout_star = (led_breakout >= 1 and (p.age or 99) <= 25 and (apps or 0) >= (min_apps or 0))

    local narrative_pts = 0
    if is_last_dance    then narrative_pts = narrative_pts + 1.45 end -- Last Dance (Messi / CR7 / aging icon)
    if is_overdue_vet   then narrative_pts = narrative_pts + 2.2 end  -- Kane effect
    if is_prodigy_hype  then narrative_pts = narrative_pts + 1.35 end -- Yamal effect
    if is_breakout_star then narrative_pts = narrative_pts + 0.90 end -- Breakout Star momentum
    if past_bdor >= 2   then narrative_pts = narrative_pts - 0.75 end -- voter fatigue
    if is_underdog and p.club_rank > 0 and p.club_rank <= 4 then narrative_pts = narrative_pts + 0.6 end

    local noise = is_final_vote
        and (math.random(-60, 120) / 100.0)
        or  ((((p.pid * 19 + ctx.year * 13 + ctx.month * 7) % 100) / 100.0) * 0.9 - 0.35)
    local swing = narrative_pts + noise

    local total = base_ovr + perf_pts + avg_pts + team_pts + indiv_pts + stage_hero + dark_horse_pts + swing
    if not meets_avail_bar then
        total = total * (0.35 + 0.65 * avail_scale)
    end

    local tag = "Contender"
    if is_fairytale then tag = "Fairytale Run"
    elseif is_dark_horse then tag = "Dark Horse Surge"
    elseif st.intl_ga >= 4 or ((is_gk or is_def) and st.intl_cs >= 4) then tag = "World Stage Hero"
    elseif p.pid == ctx.boot_id and st.goals >= 6 then tag = "Golden Boot Pace"
    elseif p.pid == ctx.pm_id and st.assists >= 4 then tag = "Playmaker Pace"
    elseif is_gk and (p.pid == ctx.glove_id or (apps >= min_apps and st.cs >= 8)) then tag = "Clean Sheet Wall"
    elseif is_def and (p.pid == ctx.def_id or (apps >= min_apps and st.avg >= 7.25)) then tag = "Defensive Wall"
    elseif is_cdm and (p.pid == ctx.mid_id or (apps >= min_apps and st.avg >= 7.40)) then tag = "Midfield Maestro"
    elseif is_last_dance then tag = "Last Dance"
    elseif is_dynasty_chase then tag = "Dynasty Chase"
    elseif is_overdue_vet and (apps >= min_apps and st.avg >= 7.20) then tag = "Maiden Crown"
    elseif is_prodigy_hype then tag = "Media Darling"
    elseif (ctx.ucl_top2 and ctx.ucl_top2[p.pid] and (st.ucl_ga or 0) >= 11) or ((is_gk or is_def) and ctx.ucl_cs_top2 and ctx.ucl_cs_top2[p.pid] and (st.ucl_cs or 0) >= 7) then tag = "UCL Titan"
    elseif is_breakout_star then tag = "Breakout Star"
    elseif p.age <= 21 then tag = "Young Phenomenon"
    elseif p.club_rank == 1 and tier == 1 then tag = "Title Charge"
    elseif st.avg >= 7.6 and apps >= min_apps then tag = "Unstoppable Form" end

    return total, tag
end

-- ---- PERSISTENT LEDGERS ----
local function load_legends()
    STATE.legends = {}
    local f = io.open(CFG.ROOT_DIR .. "legends_peak.txt", "r")
    if not f then return end
    for line in f:lines() do
        local pid, fn, ln, jn, peak, arch = string.match(line, "^(%d+)|([^|]+)|([^|]+)|([^|]+)|(%d+)|([^|]+)$")
        if pid then STATE.legends[tonumber(pid)] = { first=fn, last=ln, jersey=jn, peak=tonumber(peak), arch=arch } end
    end
    f:close()
end

-- Real-life past Best U21 Player winners (active in FC26) pre-seeded with gboy=1 so they cannot win a duplicate
local REAL_GOLDEN_BOY_WINNERS = {
    [271421] = true, -- Desire Doue (2025)
    [277643] = true, -- Lamine Yamal (2024)
    [252371] = true, -- Jude Bellingham (2023)
    [264240] = true, -- Gavi (2022)
    [251854] = true, -- Pedri (2021)
    [239085] = true, -- Erling Haaland (2020)
    [242444] = true, -- Joao Felix (2019)
    [235243] = true, -- Matthijs de Ligt (2018)
    [231747] = true, -- Kylian Mbappe (2017)
    [230767] = true, -- Renato Sanches (2016)
    [202652] = true, -- Raheem Sterling (2014)
    [195864] = true, -- Paul Pogba (2013)
    [197781] = true, -- Isco (2012)
    [192318] = true  -- Mario Gotze (2011)
}

local function load_ledger()
    STATE.ledger = {}
    local f = io.open(CFG.DATA_DIR .. "career_ledger.txt", "r")
    if not f then return end
    for line in f:lines() do
        local p = {}
        for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
        if #p >= 11 then
            local pid = tonumber(p[1])
            if pid then
                local gb_val = tonumber(p[8]) or 0
                if REAL_GOLDEN_BOY_WINNERS[pid] and gb_val == 0 then gb_val = 1 end
                STATE.ledger[pid] = {
                    peak=tonumber(p[2]) or 0, seasons=tonumber(p[3]) or 0, club_id=tonumber(p[4]) or 0,
                    club_name=p[5] or "Free Agent", titles=tonumber(p[6]) or 0, bdor=tonumber(p[7]) or 0,
                    gboy=gb_val, pos_best=tonumber(p[9]) or 0, breakout=tonumber(p[10]) or 0,
                    history=p[11] or "",
                    gboot=tonumber(p[12]) or 0, pmaker=tonumber(p[13]) or 0, gglove=tonumber(p[14]) or 0,
                    -- FC26_POTY_ACCOLADE_LINK
                title_log=p[15] or "", ts_log=p[16] or "", ta_log=p[17] or "", cup_log=p[18] or "", poty_log=p[19] or "",
                c_apps=tonumber(p[20]) or 0, c_goals=tonumber(p[21]) or 0, c_assists=tonumber(p[22]) or 0,
                c_cs=tonumber(p[23]) or 0, c_motm=tonumber(p[24]) or 0,
                best_g=tonumber(p[25]) or 0, best_a=tonumber(p[26]) or 0,
                best_cs=tonumber(p[27]) or 0, best_motm=tonumber(p[28]) or 0,
                rec_log=p[29] or ""
                }
            end
        end
    end
    f:close()
end

local function save_ledger()
    local buf = {}
    for pid, d in pairs(STATE.ledger) do
        buf[#buf + 1] = string.format("%d|%d|%d|%d|%s|%d|%d|%d|%d|%d|%s|%d|%d|%d|%s|%s|%s|%s",
            pid, d.peak or 0, d.seasons or 0, d.club_id or 0, clean_str(d.club_name),
            d.titles or 0, d.bdor or 0, d.gboy or 0, d.pos_best or 0, d.breakout or 0, clean_str(d.history),
            d.gboot or 0, d.pmaker or 0, d.gglove or 0, clean_str(d.title_log or ""), clean_str(d.ts_log or ""), clean_str(d.ta_log or ""),
            clean_str(d.cup_log or "") .. "|" .. clean_str(d.poty_log or "")
            .. "|" .. tostring(d.c_apps or 0) .. "|" .. tostring(d.c_goals or 0) .. "|" .. tostring(d.c_assists or 0)
            .. "|" .. tostring(d.c_cs or 0) .. "|" .. tostring(d.c_motm or 0)
            .. "|" .. tostring(d.best_g or 0) .. "|" .. tostring(d.best_a or 0)
            .. "|" .. tostring(d.best_cs or 0) .. "|" .. tostring(d.best_motm or 0)
            .. "|" .. clean_str(d.rec_log or ""))
    end
    atomic_write(CFG.DATA_DIR .. "career_ledger.txt", table.concat(buf, "\n"))
end

-- ---- AUTO-RECORDS & CAREER MILESTONES ENGINE ----
local RECORD_DEFAULTS = {
    season_goals   = { label = "Single-Season Goals Record",        val = 36,  pid = 0, name = "Benchmark", club = "", year = 0 },
    season_assists = { label = "Single-Season Assists Record",      val = 21,  pid = 0, name = "Benchmark", club = "", year = 0 },
    season_ga      = { label = "Single-Season G+A Record",          val = 50,  pid = 0, name = "Benchmark", club = "", year = 0 },
    season_cs      = { label = "Single-Season Clean Sheets Record", val = 22,  pid = 0, name = "Benchmark", club = "", year = 0 },
    season_motm    = { label = "Single-Season MOTM Record",         val = 12,  pid = 0, name = "Benchmark", club = "", year = 0 },
    career_goals   = { label = "All-Time Career Goals Record",      val = 150, pid = 0, name = "Benchmark", club = "", year = 0 },
    career_assists = { label = "All-Time Career Assists Record",    val = 80,  pid = 0, name = "Benchmark", club = "", year = 0 },
    career_apps    = { label = "All-Time Appearances Record",       val = 250, pid = 0, name = "Benchmark", club = "", year = 0 },
    career_cs      = { label = "All-Time Clean Sheets Record",      val = 90,  pid = 0, name = "Benchmark", club = "", year = 0 },
    career_motm    = { label = "All-Time MOTM Record",              val = 35,  pid = 0, name = "Benchmark", club = "", year = 0 }
}

local function load_world_records()
    local recs = {}
    for k, d in pairs(RECORD_DEFAULTS) do
        recs[k] = { label = d.label, val = d.val, pid = d.pid, name = d.name, club = d.club, year = d.year }
    end
    local f = io.open(CFG.DATA_DIR .. "world_records.txt", "r")
    if f then
        for line in f:lines() do
            local p = {}
            for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
            local k = p[1]
            if k and recs[k] then
                recs[k].val  = tonumber(p[2]) or recs[k].val
                recs[k].pid  = tonumber(p[3]) or 0
                recs[k].name = p[4] or ""
                recs[k].club = p[5] or ""
                recs[k].year = tonumber(p[6]) or 0
            end
        end
        f:close()
    end
    return recs
end

local function save_world_records(recs)
    local keys = {
        "season_goals", "season_assists", "season_ga", "season_cs", "season_motm",
        "career_goals", "career_assists", "career_apps", "career_cs", "career_motm"
    }
    local buf = {}
    for _, k in ipairs(keys) do
        local r = recs[k]
        if r then
            buf[#buf + 1] = string.format("%s|%d|%d|%s|%s|%d", k, r.val or 0, r.pid or 0, clean_str(r.name or ""), clean_str(r.club or ""), r.year or 0)
        end
    end
    atomic_write(CFG.DATA_DIR .. "world_records.txt", table.concat(buf, "\n"))
end

local function add_rec_tag(led, tag)
    if not led or not tag or tag == "" then return false end
    local clean_tag = clean_str(tag)
    local cur = led.rec_log or ""
    if cur == "" then
        led.rec_log = clean_tag
        return true
    end
    for tok in string.gmatch(cur .. ";", "(.-);") do
        if tok == clean_tag then return false end
    end
    led.rec_log = cur .. ";" .. clean_tag
    return true
end

local function update_career_records_and_milestones(cur_date, sstats)
    local recs = load_world_records()
    local date_str = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)
    local broke_count = 0

    -- Collect season winners for each record first so we only announce the true highest breaker per season
    local best_season = {}
    for pid, st in pairs(sstats or {}) do
        local led = STATE.ledger[pid]
        if led and ((st.apps or 0) > 0 or (st.goals or 0) > 0 or (st.assists or 0) > 0 or (st.cs or 0) > 0) then
            local g    = st.goals or 0
            local a    = st.assists or 0
            local apps = st.apps or 0
            local cs   = st.cs or 0
            local motm = st.motm or 0
            local ga   = g + a

            led.c_apps    = (led.c_apps or 0) + apps
            led.c_goals   = (led.c_goals or 0) + g
            led.c_assists = (led.c_assists or 0) + a
            led.c_cs      = (led.c_cs or 0) + cs
            led.c_motm    = (led.c_motm or 0) + motm

            if g > (led.best_g or 0) then led.best_g = g end
            if a > (led.best_a or 0) then led.best_a = a end
            if cs > (led.best_cs or 0) then led.best_cs = cs end
            if motm > (led.best_motm or 0) then led.best_motm = motm end

            -- Career & single-season milestone badges
            if g >= 40 then add_rec_tag(led, "40+ Goal Season") elseif g >= 30 then add_rec_tag(led, "30+ Goal Season") end
            if a >= 20 then add_rec_tag(led, "20+ Assist Season") elseif a >= 15 then add_rec_tag(led, "15+ Assist Season") end
            if cs >= 20 then add_rec_tag(led, "20+ CS Season") end
            if motm >= 10 then add_rec_tag(led, "10+ MOTM Season") end

            if led.c_goals >= 300 then add_rec_tag(led, "300+ Career Goals")
            elseif led.c_goals >= 200 then add_rec_tag(led, "200+ Career Goals")
            elseif led.c_goals >= 100 then add_rec_tag(led, "100+ Career Goals")
            elseif led.c_goals >= 50 then add_rec_tag(led, "50+ Career Goals") end

            if led.c_assists >= 100 then add_rec_tag(led, "100+ Career Assists")
            elseif led.c_assists >= 50 then add_rec_tag(led, "50+ Career Assists") end

            if led.c_cs >= 100 then add_rec_tag(led, "100+ Career CS")
            elseif led.c_cs >= 50 then add_rec_tag(led, "50+ Career CS") end

            if led.c_apps >= 400 then add_rec_tag(led, "400+ Career Apps")
            elseif led.c_apps >= 250 then add_rec_tag(led, "250+ Career Apps")
            elseif led.c_apps >= 100 then add_rec_tag(led, "100+ Career Apps") end

            if led.c_motm >= 50 then add_rec_tag(led, "50+ Career MOTM")
            elseif led.c_motm >= 25 then add_rec_tag(led, "25+ Career MOTM") end

            local checks = {
                { k = "season_goals",   v = g },
                { k = "season_assists", v = a },
                { k = "season_ga",      v = ga },
                { k = "season_cs",      v = cs },
                { k = "season_motm",    v = motm },
                { k = "career_goals",   v = led.c_goals },
                { k = "career_assists", v = led.c_assists },
                { k = "career_apps",    v = led.c_apps },
                { k = "career_cs",      v = led.c_cs },
                { k = "career_motm",    v = led.c_motm }
            }
            for _, c in ipairs(checks) do
                if c.v > (recs[c.k].val or 0) then
                    local cur_best = best_season[c.k]
                    if not cur_best or c.v > cur_best.val then
                        best_season[c.k] = { pid = pid, val = c.v, club = led.club_name or "" }
                    end
                end
            end
        end
    end

    for k, win in pairs(best_season) do
        local r = recs[k]
        local prev_val = r.val or 0
        local prev_nm = (r.name and r.name ~= "" and r.name ~= "Benchmark") and r.name or nil
        local nm = safe_player_name(win.pid)
        local led = STATE.ledger[win.pid]
        r.val = win.val; r.pid = win.pid; r.name = nm; r.club = win.club; r.year = cur_date.year
        if led then
            add_rec_tag(led, string.format("%s (%d)", r.label, win.val))
        end
        broke_count = broke_count + 1
        -- Announce headline records (skip tiny initial career baselines)
        local is_season_rec = string.sub(k, 1, 7) == "season_"
        local min_announce = is_season_rec and 1 or (k == "career_goals" and 40 or k == "career_assists" and 25 or k == "career_apps" and 100 or k == "career_cs" and 25 or 15)
        if win.val >= min_announce then
            local headline = string.format("RECORD BROKEN! %s sets new %s (%d)", nm, r.label, win.val)
            local body = prev_nm
                and string.format("With %d in %d, %s (%s) surpasses %s's previous mark of %d.", win.val, cur_date.year, nm, win.club, prev_nm, prev_val)
                or string.format("With %d in %d, %s (%s) establishes a new benchmark for the save.", win.val, cur_date.year, nm, win.club)
            push_event(date_str, "RECORD", "WORLD", "STATPULSE ARCHIVE", headline, body)
        end
    end

    save_world_records(recs)
    log_evo(string.format("Records updated (%d new marks set in %d)", broke_count, cur_date.year))
end

local function load_kv_tables()
    local f = io.open(CFG.DATA_DIR .. "iq_floor.txt", "r")
    if f then
        for line in f:lines() do
            local pid, field, val = string.match(line, "^(%d+)|([^|]+)|(%d+)$")
            if pid then pid = tonumber(pid); STATE.iq_floor[pid] = STATE.iq_floor[pid] or {}; STATE.iq_floor[pid][field] = tonumber(val) end
        end
        f:close()
    end
    local fh = io.open(CFG.DATA_DIR .. "ovr_history.txt", "r")
    if fh then
        for line in fh:lines() do
            local pid, ovr = string.match(line, "^(%d+)|(%d+)$")
            if pid then STATE.ovr_history[tonumber(pid)] = tonumber(ovr) end
        end
        fh:close()
    end
    local fr = io.open(CFG.DATA_DIR .. "ballon_dor_ranking.txt", "r")
    if fr then
        STATE.prev_ranks = {}
        for line in fr:lines() do
            local r, pid = string.match(line, "^(%d+)|(%d+)|")
            if r and pid then STATE.prev_ranks[tonumber(pid)] = tonumber(r) end
        end
        fr:close()
    end
    local fw = io.open(CFG.DATA_DIR .. "retiring_watchlist.txt", "r")
    if fw then
        STATE.watchlist = {}
        for line in fw:lines() do
            local p = {}
            for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
            if #p >= 13 then
                table.insert(STATE.watchlist, {
                    birthdate=tonumber(p[1]) or 0, nationality=tonumber(p[2]) or 0, pos=tonumber(p[3]) or 0, peak=tonumber(p[4]) or 88,
                    first=p[5] or "", last=p[6] or "", jersey=p[7] or "",
                    foot=tonumber(p[8]) or 1, sm=tonumber(p[9]) or 3, wf=tonumber(p[10]) or 3,
                    trait1=tonumber(p[11]) or 0, icontrait1=tonumber(p[12]) or 0, orig_name=p[13] or "",
                    trait2=tonumber(p[14]) or 0, height=tonumber(p[15]) or 0, weight=tonumber(p[16]) or 0,
                    bodytype=tonumber(p[17]) or 0, is_son=(tonumber(p[18]) == 1), orig_pid=tonumber(p[19]) or 0,
                    match_mode=(p[20] and p[20] ~= "") and p[20] or "exact", pos_csv=p[21] or "", target_age=tonumber(p[22]) or 0,
                    spawn_year=tonumber(p[23]) or 0, dna=p[24] or "", matched=false
                })
            end
        end
        fw:close()
    end
end

local function save_iq_floor()
    local buf = {}
    for pid, fields in pairs(STATE.iq_floor) do
        for field, val in pairs(fields) do buf[#buf + 1] = string.format("%d|%s|%d", pid, field, val) end
    end
    atomic_write(CFG.DATA_DIR .. "iq_floor.txt", table.concat(buf, "\n"))
end

local function save_ovr_history()
    local buf = {}
    for pid, ovr in pairs(STATE.ovr_history) do buf[#buf + 1] = string.format("%d|%d", pid, ovr) end
    atomic_write(CFG.DATA_DIR .. "ovr_history.txt", table.concat(buf, "\n"))
end

local function save_watchlist()
    local buf = {}
    for _, w in ipairs(STATE.watchlist) do
        if not w.matched then
            buf[#buf + 1] = string.format("%d|%d|%d|%d|%s|%s|%s|%d|%d|%d|%d|%d|%s|%d|%d|%d|%d|%d|%d|%s|%s|%d|%d|%s",
                w.birthdate, w.nationality, w.pos, w.peak, w.first or "", w.last or "", w.jersey or "",
                w.foot or 1, w.sm or 3, w.wf or 3, w.trait1 or 0, w.icontrait1 or 0, clean_str(w.orig_name),
                w.trait2 or 0, w.height or 0, w.weight or 0, w.bodytype or 0, w.is_son and 1 or 0, w.orig_pid or 0,
                w.match_mode or "exact", w.pos_csv or "", w.target_age or 0, w.spawn_year or 0, w.dna or "")
        end
    end
    atomic_write(CFG.DATA_DIR .. "retiring_watchlist.txt", table.concat(buf, "\n"))
end

local function capture_face_dna(tbl, rec, v)
    local hc    = v.headclasscode and fast_get(tbl, rec, v, "headclasscode", -1) or -1
    local ht    = v.headtypecode  and fast_get(tbl, rec, v, "headtypecode", -1)  or -1
    local skin  = v.skintonecode  and fast_get(tbl, rec, v, "skintonecode", -1)  or -1
    local hair  = v.haircolorcode and fast_get(tbl, rec, v, "haircolorcode", -1) or -1
    local eye   = v.eyecolorcode  and fast_get(tbl, rec, v, "eyecolorcode", -1)  or -1
    local brow  = v.eyebrowcode   and fast_get(tbl, rec, v, "eyebrowcode", -1)   or -1
    local htype = v.hairtypecode  and fast_get(tbl, rec, v, "hairtypecode", -1)  or -1
    return string.format("%d:%d:%d:%d:%d:%d:%d", hc, ht, skin, hair, eye, brow, htype)
end

local function pick_handsome_template(pool, nat, skin, hair, used)
    if not pool then return nil end
    local function pick_bucket(b)
        if not b or #b == 0 then return nil end
        local start = math.random(1, #b)
        for off = 0, #b - 1 do
            local cand = b[((start + off - 1) % #b) + 1]
            if cand and cand.headassetid and (not used or not used[cand.headassetid]) then
                return cand
            end
        end
        return nil
    end
    local tpl = nil
    if nat and nat > 0 and skin and skin >= 1 then
        if hair and hair >= 0 and hair <= 9 and pool.by_nsh then
            tpl = pick_bucket(pool.by_nsh[nat .. ":" .. skin .. ":" .. hair])
               or pick_bucket(pool.by_nsh[nat .. ":" .. (skin - 1) .. ":" .. hair])
               or pick_bucket(pool.by_nsh[nat .. ":" .. (skin + 1) .. ":" .. hair])
        end
        if not tpl and pool.by_ns then
            tpl = pick_bucket(pool.by_ns[nat .. ":" .. skin])
               or pick_bucket(pool.by_ns[nat .. ":" .. (skin - 1)])
               or pick_bucket(pool.by_ns[nat .. ":" .. (skin + 1)])
        end
    end
    if not tpl and skin and skin >= 1 and hair and hair >= 0 and hair <= 9 and pool.by_sh then
        tpl = pick_bucket(pool.by_sh[skin .. ":" .. hair])
           or pick_bucket(pool.by_sh[(skin - 1) .. ":" .. hair])
           or pick_bucket(pool.by_sh[(skin + 1) .. ":" .. hair])
    end
    if not tpl and skin and skin >= 1 and pool.by_skin then
        tpl = pick_bucket(pool.by_skin[skin])
           or pick_bucket(pool.by_skin[skin - 1])
           or pick_bucket(pool.by_skin[skin + 1])
    end
    if not tpl then tpl = pick_bucket(pool._all) end
    if not tpl and pool._all and #pool._all > 0 then
        tpl = pool._all[math.random(1, #pool._all)]
    end
    if tpl and used and tpl.headassetid then used[tpl.headassetid] = true end
    return tpl
end

local function apply_face_dna(tbl, rec, v, dna_str, age, handsome_pool, used_head_assets, target_nat)
    local hc, ht, skin, hair, eye, brow, htype = -1, -1, -1, -1, -1, -1, -1
    if dna_str and dna_str ~= "" then
        local d = {}
        for tok in string.gmatch(dna_str .. ":", "(.-):") do d[#d + 1] = tonumber(tok) or -1 end
        hc, ht, skin, hair, eye, brow, htype = d[1] or -1, d[2] or -1, d[3] or -1, d[4] or -1, d[5] or -1, d[6] or -1, d[7] or -1
    end
    local lookup_nat  = (target_nat and target_nat > 0) and target_nat or (v.nationality and fast_get(tbl, rec, v, "nationality", -1) or -1)
    local lookup_skin = (skin >= 1) and skin or (v.skintonecode and fast_get(tbl, rec, v, "skintonecode", -1) or -1)
    local lookup_hair = (hair >= 0 and hair <= 9) and hair or (v.haircolorcode and fast_get(tbl, rec, v, "haircolorcode", -1) or -1)
    local tpl = pick_handsome_template(handsome_pool, lookup_nat, lookup_skin, lookup_hair, used_head_assets)
    if tpl and tpl.headassetid and tpl.headassetid > 0 and v.headassetid then
        -- Apply genuine 3D face scan (headclasscode = 0) from an obscure young real player
        if v.headclasscode      then pcall(tbl.SetRecordFieldValue, tbl, rec, "headclasscode", 0) end
        if v.hashighqualityhead then pcall(tbl.SetRecordFieldValue, tbl, rec, "hashighqualityhead", 1) end
        pcall(tbl.SetRecordFieldValue, tbl, rec, "headassetid", math.floor(tpl.headassetid))
        if v.headtypecode       then pcall(tbl.SetRecordFieldValue, tbl, rec, "headtypecode", 0) end
        -- Match body skin tone to the 3D head scan to avoid any neck color seam
        local use_skin = (tpl.skintonecode and tpl.skintonecode >= 1) and tpl.skintonecode or skin
        if use_skin >= 1 and v.skintonecode then pcall(tbl.SetRecordFieldValue, tbl, rec, "skintonecode", math.floor(use_skin)) end
        return
    end
    -- Fallback if no 3D scan pool is available: keep generic headtypecode intact (never zero it)
    if skin  >= 1 and v.skintonecode then pcall(tbl.SetRecordFieldValue, tbl, rec, "skintonecode", math.floor(skin)) end
    if hair  >= 0 and hair <= 9 and v.haircolorcode then pcall(tbl.SetRecordFieldValue, tbl, rec, "haircolorcode", math.floor(hair)) end
    if eye   >= 1 and v.eyecolorcode then pcall(tbl.SetRecordFieldValue, tbl, rec, "eyecolorcode", math.floor(eye)) end
    if brow  >= 1 and v.eyebrowcode  then pcall(tbl.SetRecordFieldValue, tbl, rec, "eyebrowcode", math.floor(brow)) end
    if htype >= 1 and v.hairtypecode then pcall(tbl.SetRecordFieldValue, tbl, rec, "hairtypecode", math.floor(htype)) end
    if hc == 1 and ht > 0 and v.headtypecode then pcall(tbl.SetRecordFieldValue, tbl, rec, "headtypecode", math.floor(ht)) end
    if age and age <= 18 then
        if v.facialhairtypecode then pcall(tbl.SetRecordFieldValue, tbl, rec, "facialhairtypecode", 0) end
        if v.skintypecode       then pcall(tbl.SetRecordFieldValue, tbl, rec, "skintypecode", 0) end
    end
end

local function sibling_pos_csv(pos)
    local grp = pos_group(pos)
    if grp == "GK" then return "0" end
    if grp == "CB" then return "5,4,6,3,7,10,14" end
    if grp == "Fullback" then return "3,7,2,8,12,16,5,14" end
    if grp == "Midfielder" then return "14,18,10,13,15,12,16,3,7" end
    if grp == "CAM" then return "18,14,23,27,25,21,12,16" end
    if grp == "Winger" then return "23,27,12,16,18,25,21" end
    return "25,21,23,27,18,12,16"
end

local function pick_wildcard_traits(t1, pos)
    local bits = {}
    local p = 1
    for _ = 1, 30 do
        if has_bit(t1, p) then bits[#bits + 1] = p end
        p = p * 2
    end
    for i = #bits, 2, -1 do
        local j = math.random(1, i)
        bits[i], bits[j] = bits[j], bits[i]
    end
    local out = 0
    local keep = math.min(#bits, math.random(2, 3))
    for i = 1, keep do out = set_bit(out, bits[i]) end
    local grp = pos_group(pos)
    if grp ~= "GK" and math.random(1, 100) <= 45 then
        local pool
        if grp == "CB" or grp == "Fullback" then
            pool = { 16384, 65536, 131072, 524288, 268435456 }
        elseif grp == "Midfielder" or grp == "CAM" then
            pool = { 256, 1024, 2048, 4194304, 16777216, 67108864 }
        else
            pool = { 1, 4, 64, 1048576, 8388608, 33554432 }
        end
        out = set_bit(out, pool[math.random(1, #pool)])
    end
    return out
end

local function inc_title_log(log_str, comp_name)
    local cname = clean_str(comp_name or "League Title"):gsub("[:;]", " ")
    if cname == "" then cname = "League Title" end
    local counts, order = {}, {}
    if log_str and log_str ~= "" then
        for entry in string.gmatch(log_str, "[^;]+") do
            local nm, cnt = string.match(entry, "^(.-):(%d+)$")
            if nm and nm ~= "" then
                if not counts[nm] then order[#order + 1] = nm end
                counts[nm] = (counts[nm] or 0) + (tonumber(cnt) or 1)
            end
        end
    end
    if not counts[cname] then order[#order + 1] = cname end
    counts[cname] = (counts[cname] or 0) + 1
    local out = {}
    for _, nm in ipairs(order) do out[#out + 1] = nm .. ":" .. tostring(counts[nm]) end
    return table.concat(out, ";")
end

local function ensure_ledger(pid, ovr, club_id, club_name)
    local e = STATE.ledger[pid]
    if not e then
        e = {
            peak=ovr, seasons=1, club_id=club_id, club_name=club_name,
            titles=0, bdor=0, gboy=(REAL_GOLDEN_BOY_WINNERS[pid] and 1 or 0), pos_best=0, breakout=0, history=club_name,
            gboot=0, pmaker=0, gglove=0, title_log="", ts_log="", ta_log="", cup_log="", poty_log=""
        }
        STATE.ledger[pid] = e
    else
        if ovr > (e.peak or 0) then e.peak = ovr end
        if REAL_GOLDEN_BOY_WINNERS[pid] and (e.gboy or 0) == 0 then e.gboy = 1 end
    end
    return e
end

local PLAYER_COLS = {
    "playerid", "gender", "birthdate", "nationality", "overallrating", "potential", "preferredposition1",
    "preferredfoot", "skillmoves", "weakfootabilitytypecode", "isretiring",
    "height", "weight", "bodytypecode",
    "headclasscode", "hashighqualityhead", "headassetid", "headtypecode", "skintonecode", "haircolorcode", "eyecolorcode", "eyebrowcode", "hairtypecode", "facialhairtypecode", "skintypecode",
    "trait1", "trait2", "icontrait1", "icontrait2",
    "composure", "positioning", "vision", "reactions", "interceptions", "shortpassing", "freekickaccuracy",
    "dribbling", "agility", "ballcontrol", "finishing", "shotpower", "longshots", "curve",
    "longpassing", "crossing", "sprintspeed", "acceleration", "stamina", "strength",
    "standingtackle", "slidingtackle", "headingaccuracy", "jumping",
    "gkdiving", "gkreflexes", "gkpositioning", "gkhandling", "gkkicking"
}

-- ---- POSITION-AWARE PUNDIT STUDIO ----
local function fire_pundit_column(cur_date, date_str, bdor_pool, club_league, league_top2, user_tid, get_tname)
    local p_idx  = ((cur_date.month * 3 + cur_date.year + cur_date.day) % #PUNDITS) + 1
    local pundit = PUNDITS[p_idx]
    local src    = pundit.name .. " · " .. pundit.outlet
    local user_lid = club_league[user_tid]
    local top2 = user_lid and league_top2[user_lid] or nil

    if top2 and (cur_date.day == 15) then
        local t1, t2 = top2[1], top2[2]
        local n1, n2 = get_tname(t1.tid), get_tname(t2.tid)
        local gap = t1.pts - t2.pts
        local scope = (t1.tid == user_tid or t2.tid == user_tid) and "CLUB" or "WORLD"
        local gap_str = (gap == 0) and "locked level on points" or (gap == 1 and "separated by a single point" or string.format("separated by %d points", gap))
        local headline, body
        if pundit.voice == "blunt" then
            headline = string.format("CONOR DOYLE: '%s vs %s is about pure nerve — no excuses, no hiding'", n1, n2)
            body = string.format("Conor Doyle didn't blink on %s with %s and %s %s at the summit. 'Forget the social media clips and pretty passing. When the legs go heavy in the run-in, we see which dressing room actually has real leaders.'", pundit.outlet, n1, n2, gap_str)
        elseif pundit.voice == "culture" then
            headline = string.format("DECLAN HARPER: 'This is the moment %s prove they have championship mentality'", n1)
            body = string.format("Speaking on %s, Declan Harper zoomed in on the psychological war between %s and %s, currently %s. 'You can feel the tension rising every single weekend now — one sloppy away draw and the whole narrative flips.'", pundit.outlet, n1, n2, gap_str)
        elseif pundit.voice == "tactical" then
            headline = string.format("CALLUM REID: 'Why %s still cannot afford to blink with %s right behind them'", n1, n2)
            body = string.format("At the %s touchscreen, Callum Reid broke down the title race with %s and %s %s. 'The margins are paper-thin. Both managers know one tactical tweak or set-piece lapse could swing the entire trophy.'", pundit.outlet, n1, n2, gap_str)
        elseif pundit.voice == "elegance" then
            headline = string.format("LAURENT MOREAU: '%s and %s are forcing each other into perfection'", n1, n2)
            body = string.format("In the %s studio, Laurent Moreau savoured the relentless standard set by %s and %s, %s. 'Great rivalries elevate everyone. Neither side can afford an off day because the other will punish it immediately.'", pundit.outlet, n1, n2, gap_str)
        elseif pundit.voice == "hype" then
            headline = string.format("DEVON COLE: 'Strap in — %s vs %s is going all the way to the wire!'", n1, n2)
            body = string.format("Bringing full studio energy on %s, Devon Cole hyped up the summit clash with %s and %s %s. 'This is why we love football! Both squads are flying and neither of them looks ready to drop points.'", pundit.outlet, n1, n2, gap_str)
        elseif pundit.voice == "striker" then
            headline = string.format("GRAHAM VANCE: 'Clinical finishing will decide %s vs %s'", n1, n2)
            body = string.format("On %s, Graham Vance pointed straight to the penalty boxes with %s and %s %s. 'Title races aren't won with 70%% possession — they're won by the striker who buries that one half-chance in the 84th minute.'", pundit.outlet, n1, n2, gap_str)
        elseif pundit.voice == "passion" then
            headline = string.format("MARCUS GRANT: 'The atmosphere around %s vs %s is electric right now'", n1, n2)
            body = string.format("Marcus Grant couldn't hide his excitement on %s with %s and %s %s. 'Every single matchday feels like a cup final! You can see how much it means to the players and the supporters.'", pundit.outlet, n1, n2, gap_str)
        else
            headline = string.format("DARIUS KNOX: '%s and %s are locked in a heavyweight title fight'", n1, n2)
            body = string.format("Analysing the table on %s, Darius Knox praised the steel shown by %s and %s, currently %s. 'At this level, it's all about who stays ice-cold when the pressure cranks up to ten.'", pundit.outlet, n1, n2, gap_str)
        end
        push_event(date_str, "PUNDIT", scope, src, headline, body)
        return
    end

    if #bdor_pool < 2 then return end
    local c1, c2 = bdor_pool[1], bdor_pool[2]
    local scope = (c1.is_u or c2.is_u) and "CLUB" or "WORLD"

    local function fmt_contender_stat(c)
        if c.pos == "GK" then
            return string.format("%d clean sheets%s", c.cs or 0, (c.avg and c.avg > 0) and string.format(" (%.1f avg)", c.avg) or "")
        elseif c.pos == "CB" or c.pos == "Fullback" then
            local cs_s = (c.cs and c.cs > 0) and (tostring(c.cs) .. " clean sheets and ") or ""
            return string.format("%s%d goals/%d assists%s", cs_s, c.goals or 0, c.assists or 0, (c.avg and c.avg > 0) and string.format(" (%.1f avg)", c.avg) or "")
        else
            return string.format("%d goals and %d assists", c.goals or 0, c.assists or 0)
        end
    end

    local stats_clause = ""
    if (c1.apps or 0) > 0 or (c2.apps or 0) > 0 then
        stats_clause = string.format(" %s has posted %s so far, while %s answers back with %s.",
            c1.name, fmt_contender_stat(c1), c2.name, fmt_contender_stat(c2))
    end

    local h, b
    if pundit.voice == "elegance" then
        h = string.format("LAURENT MOREAU: '%s and %s are playing a different sport right now'", c1.name, c2.name)
        b = string.format("In the %s studio, Laurent Moreau broke down football's defining individual duel between %s (%s) and %s (%s). 'The composure they show in big moments separates great seasons from immortal ones — though World Player of the Year nights always love a surprise.'%s",
            pundit.outlet, c1.name, c1.club, c2.name, c2.club, stats_clause)
    elseif pundit.voice == "striker" then
        h = string.format("GRAHAM VANCE: 'If I'm voting today, %s just edges %s — barely'", c1.name, c2.name)
        b = string.format("Weighing in on %s, Graham Vance highlighted the razor-thin margin atop the World Player of the Year shortlist. '%s is setting the pace at %s, yet %s has been relentless for %s. Silverware in June will settle this argument.'%s",
            pundit.outlet, c1.name, c1.club, c2.name, c2.club, stats_clause)
    elseif pundit.voice == "hype" then
        h = string.format("DEVON COLE: 'Do not write off %s in this World Player of the Year race!'", c2.name)
        b = string.format("Sparking fierce studio debate on %s, Devon Cole insisted %s can still overhaul %s before the Paris ceremony. 'Everyone is crowning %s early, but big-game nights change everything!'%s",
            pundit.outlet, c2.name, c1.name, c1.name, stats_clause)
    elseif pundit.voice == "blunt" then
        h = string.format("CONOR DOYLE: 'Stop handing %s the World Player of the Year before the trophies are won'", c1.name)
        b = string.format("Conor Doyle poured cold water on the early hype on %s as %s (%s) and %s (%s) battle for #1. 'Great numbers, brilliant players — now go win the biggest matches in May and June, then we'll talk.'%s",
            pundit.outlet, c1.name, c1.club, c2.name, c2.club, stats_clause)
    elseif pundit.voice == "tactical" then
        h = string.format("CALLUM REID: 'Look at the all-round impact of %s vs %s'", c1.name, c2.name)
        b = string.format("Breaking down the World Player of the Year Power Rankings on %s, Callum Reid compared %s (%s) and %s (%s). 'It's not just highlight reels — both are dictating entire matches for their clubs week after week.'%s",
            pundit.outlet, c1.name, c1.club, c2.name, c2.club, stats_clause)
    elseif pundit.voice == "passion" then
        h = string.format("MARCUS GRANT: 'Watching %s and %s go toe-to-toe is pure joy'", c1.name, c2.name)
        b = string.format("Glowing with praise on %s, Marcus Grant celebrated the World Player of the Year showdown between %s (%s) and %s (%s). 'Every time one drops a masterclass, the other responds 24 hours later. Special, special talent.'%s",
            pundit.outlet, c1.name, c1.club, c2.name, c2.club, stats_clause)
    elseif pundit.voice == "culture" then
        h = string.format("DECLAN HARPER: '%s is carrying the weight of %s like a true World Player of the Year winner'", c1.name, c1.club)
        b = string.format("Discussing the Golden Ball race on %s, Declan Harper backed %s's leadership while warning that %s (%s) is right on their heels. 'Consistency under pressure is what wins votes in Paris.'%s",
            pundit.outlet, c1.name, c2.name, c2.club, stats_clause)
    else
        h = string.format("DARIUS KNOX: '%s vs %s is box-office World Player of the Year theatre'", c1.name, c2.name)
        b = string.format("On %s, Darius Knox hailed the elite standard set by %s (%s) and %s (%s). 'When two world-class players push each other to this level, the whole sport wins.'%s",
            pundit.outlet, c1.name, c1.club, c2.name, c2.club, stats_clause)
    end
    push_event(date_str, "PUNDIT", scope, src, h, b)
end

local function build_race_leaders(candidates, min_apps)
    min_apps = min_apps or 5
    local goals_l, assists_l, cs_l, def_l, mid_l, ucl_l, ucl_cs_l = {}, {}, {}, {}, {}, {}, {}
    for _, c in ipairs(candidates) do
        local st = c.st
        if st.goals > 0 then goals_l[#goals_l + 1] = { pid=c.pid, v=st.goals * c.lg_mult } end
        if st.assists > 0 then assists_l[#assists_l + 1] = { pid=c.pid, v=st.assists * c.lg_mult } end
        if c.pos == 0 and st.cs > 0 then cs_l[#cs_l + 1] = { pid=c.pid, v=st.cs * c.lg_mult } end
        if (st.ucl_ga or 0) >= 11 then ucl_l[#ucl_l + 1] = { pid=c.pid, v=st.ucl_ga } end
        if (c.pos == 0 or c.grp == "CB" or c.grp == "Fullback") and (st.ucl_cs or 0) >= 7 then ucl_cs_l[#ucl_cs_l + 1] = { pid=c.pid, v=st.ucl_cs } end

        local is_def = (c.grp == "CB" or c.grp == "Fullback")
        local is_cdm = (c.pos == 9 or c.pos == 10 or c.pos == 11 or c.pos == 13 or c.pos == 14 or c.pos == 15)
        if is_def and st.apps >= min_apps and st.avg >= 6.80 then
            local eff_cs = effective_def_cs(c)
            if eff_cs >= 3 then
                local dv = (eff_cs * c.lg_mult) * 1.4 + ((st.avg - 6.5) * 12.0) + ((st.goals + st.assists) * 0.6)
                def_l[#def_l + 1] = { pid=c.pid, v=dv }
            end
        end
        if is_cdm and st.apps >= min_apps and st.avg >= 7.00 then
            local mv = ((st.avg - 6.6) * 18.0) + ((st.motm or 0) * c.lg_mult * 1.8) + ((st.goals + st.assists) * 0.65) + (effective_def_cs(c) * 0.25)
            mid_l[#mid_l + 1] = { pid=c.pid, v=mv }
        end
    end
    table.sort(goals_l,   function(a, b) return a.v > b.v end)
    table.sort(assists_l, function(a, b) return a.v > b.v end)
    table.sort(cs_l,      function(a, b) return a.v > b.v end)
    table.sort(def_l,     function(a, b) return a.v > b.v end)
    table.sort(mid_l,     function(a, b) return a.v > b.v end)
    table.sort(ucl_l,     function(a, b) return a.v > b.v end)
    table.sort(ucl_cs_l,  function(a, b) return a.v > b.v end)

    local boot_top3, pm_top3, glove_top3, def_top3, mid_top3, ucl_top2, ucl_cs_top2 = {}, {}, {}, {}, {}, {}, {}
    for i = 1, math.min(3, #goals_l)   do boot_top3[goals_l[i].pid] = true end
    for i = 1, math.min(3, #assists_l) do pm_top3[assists_l[i].pid] = true end
    for i = 1, math.min(3, #cs_l)      do glove_top3[cs_l[i].pid] = true end
    for i = 1, math.min(3, #def_l)     do def_top3[def_l[i].pid] = true end
    for i = 1, math.min(3, #mid_l)     do mid_top3[mid_l[i].pid] = true end
    for i = 1, math.min(2, #ucl_l)     do ucl_top2[ucl_l[i].pid] = true end
    for i = 1, math.min(2, #ucl_cs_l)  do ucl_cs_top2[ucl_cs_l[i].pid] = true end

    return {
        boot_id   = goals_l[1]   and goals_l[1].pid   or 0,
        pm_id     = assists_l[1] and assists_l[1].pid or 0,
        glove_id  = cs_l[1]      and cs_l[1].pid      or 0,
        def_id    = def_l[1]     and def_l[1].pid     or 0,
        mid_id    = mid_l[1]     and mid_l[1].pid     or 0,
        boot_top3 = boot_top3, pm_top3 = pm_top3, glove_top3 = glove_top3,
        def_top3  = def_top3,  mid_top3 = mid_top3,
        ucl_top2  = ucl_top2,  ucl_cs_top2 = ucl_cs_top2
    }
end

-- ---- FULL-DB WIKI, TRANSFERS & WORLD PLAYER OF THE YEAR POWER RANKING ----
-- FC26_TWO_SPEED_LUA_PIPELINE: persistent match_snap + live cup trophy detector
CFG.MAJOR_CUP_NAMES = CFG.MAJOR_CUP_NAMES or {
    [223]  = "UEFA Champions League",
    [224]  = "UEFA Europa League",
    [226]  = "UEFA Conference League",
    [232]  = "UEFA Super Cup",
    [1003] = "CONMEBOL Libertadores",
    [201]  = "FA Cup",
    [202]  = "EFL Carabao Cup",
    [204]  = "Coupe de France",
    [206]  = "DFB-Pokal",
    [208]  = "Copa del Rey",
    [210]  = "Coppa Italia",
    [207]  = "DFL-Supercup",
    [225]  = "Supercopa de España",
    [227]  = "UEFA Women's Champions League",
    [228]  = "FA Community Shield",
    [233]  = "Trophée des Champions",
    [1014] = "CONMEBOL Sudamericana",
    [1015] = "CONMEBOL Recopa",
    [3005] = "AFC Champions League Elite"
}
local LIVE_CUP_NAMES = CFG.MAJOR_CUP_NAMES

local function live_cup_label(cup_nm)
    local l = string.lower(cup_nm or "")
    if l:find("champions league") or l:find("europa league") or l:find("conference league")
        or l:find("libertadores") or l:find("sudamericana") then
        return cup_nm .. " Champions"
    end
    return cup_nm .. " Winners"
end

local function load_match_snap()
    STATE.match_snap = STATE.match_snap or {}
    local f = io.open(CFG.DATA_DIR .. "match_snap.txt", "r")
    if not f then return end
    for line in f:lines() do
        local pid_s, g_s, a_s, cs_s, ap_s = line:match("^(%d+)|(%d+)|(%d+)|(%d+)|(%d+)$")
        if pid_s then
            STATE.match_snap[tonumber(pid_s)] = {
                g = tonumber(g_s) or 0, a = tonumber(a_s) or 0,
                cs = tonumber(cs_s) or 0, apps = tonumber(ap_s) or 0
            }
        end
    end
    f:close()
end

local function save_match_snap()
    if not STATE or not STATE.match_snap then return end
    local buf = {}
    for pid, s in pairs(STATE.match_snap) do
        buf[#buf + 1] = string.format("%d|%d|%d|%d|%d", pid, s.g or 0, s.a or 0, s.cs or 0, s.apps or 0)
    end
    if #buf > 0 then atomic_write(CFG.DATA_DIR .. "match_snap.txt", table.concat(buf, "\n") .. "\n") end
end

local function load_cup_snap()
    STATE.last_cup_champ = STATE.last_cup_champ or {}
    STATE.cup_celebrated = STATE.cup_celebrated or {}
    local f = io.open(CFG.DATA_DIR .. "cup_champs_snap.txt", "r")
    if not f then return end
    for line in f:lines() do
        local cid_s, wid_s, cyr_s = line:match("^(%d+)|(%d+)|(%d+)$")
        if cid_s then
            local cid_n = tonumber(cid_s)
            STATE.last_cup_champ[cid_n] = tonumber(wid_s) or 0
            local cyr = tonumber(cyr_s) or 0
            if cyr > 0 then
                STATE.cup_celebrated[cid_n .. "_" .. cyr] = true
                STATE.cup_celebrated_name = STATE.cup_celebrated_name or {}
                if LIVE_CUP_NAMES[cid_n] then STATE.cup_celebrated_name[LIVE_CUP_NAMES[cid_n] .. "_" .. cyr] = true end
            end
        end
    end
    f:close()
end

local function save_cup_snap(cur_year)
    if not STATE or not STATE.last_cup_champ then return end
    local buf = {}
    for cid_n, wid in pairs(STATE.last_cup_champ) do
        local cyr = (cur_year and STATE.cup_celebrated and STATE.cup_celebrated[cid_n .. "_" .. cur_year]) and cur_year or 0
        buf[#buf + 1] = string.format("%d|%d|%d", cid_n, wid or 0, cyr)
    end
    if #buf > 0 then atomic_write(CFG.DATA_DIR .. "cup_champs_snap.txt", table.concat(buf, "\n") .. "\n") end
end

local function scan_live_cups(cur_date, date_str, user_tid, get_tname)
    local ok_ct, ct = pcall(function() return LE.db:GetTable("competition") end)
    if not ok_ct or not ct then return end
    STATE.last_cup_champ = STATE.last_cup_champ or {}
    STATE.cup_celebrated = STATE.cup_celebrated or {}
    local changed = false
    local crec = ct:GetFirstRecord()
    while crec and crec > 0 do
        local comp_id = tonumber(ct:GetRecordFieldValue(crec, "competitionid")) or 0
        local win_tid = tonumber(ct:GetRecordFieldValue(crec, "competitionchampionid")) or 0
        local cup_nm  = LIVE_CUP_NAMES[comp_id]
        if cup_nm and win_tid > 0 then
            local prev_win = STATE.last_cup_champ[comp_id]
            if prev_win == nil then
                STATE.last_cup_champ[comp_id] = win_tid
                changed = true
            elseif prev_win ~= win_tid then
                STATE.last_cup_champ[comp_id] = win_tid
                changed = true
                local ckey = comp_id .. "_" .. cur_date.year
                if not STATE.cup_celebrated[ckey] then
                    STATE.cup_celebrated[ckey] = true
                    STATE.cup_celebrated_name = STATE.cup_celebrated_name or {}
                    STATE.cup_celebrated_name[cup_nm .. "_" .. cur_date.year] = true
                    local wclub = get_tname(win_tid)
                    local lbl   = live_cup_label(cup_nm)
                    local is_u_win = (user_tid and user_tid > 0 and win_tid == user_tid)
                    if is_u_win then
                        local kind = (cup_nm:find("UEFA") or cup_nm:find("CONMEBOL") or cup_nm:find("AFC")) and "Continental Trophy" or "Domestic Cup Trophy"
                        log_manager_award(cur_date.year, wclub, "TROPHY", lbl, wclub, 0, kind)
                    end
                    -- Award cup trophy immediately to winning squad players so accolades update right after the final
                    STATE.cup_player_awarded = STATE.cup_player_awarded or {}
                    local pkey = comp_id .. "_" .. cur_date.year
                    if not STATE.cup_player_awarded[pkey] then
                        local awarded_set = {}
                        local ok_tpl, tpl = pcall(function() return LE.db:GetTable("teamplayerlinks") end)
                        if ok_tpl and tpl then
                            local trec = tpl:GetFirstRecord()
                            while trec and trec > 0 do
                                local t_tid = tonumber(tpl:GetRecordFieldValue(trec, "teamid")) or 0
                                local t_pid = tonumber(tpl:GetRecordFieldValue(trec, "playerid")) or 0
                                if t_tid == win_tid and t_pid > 0 then awarded_set[t_pid] = true end
                                trec = tpl:GetNextValidRecord()
                            end
                        end
                        if is_u_win and type(GetUserSeniorTeamPlayerIDs) == "function" then
                            local ulist = GetUserSeniorTeamPlayerIDs()
                            if type(ulist) == "table" then
                                for _, upid in pairs(ulist) do
                                    local n = tonumber(upid) or 0
                                    if n > 0 then awarded_set[n] = true end
                                end
                            end
                        end
                        local awarded_n = 0
                        for apid, _ in pairs(awarded_set) do
                            local led = ensure_ledger(apid, 60, win_tid, wclub)
                            led.titles = (led.titles or 0) + 1
                            led.cup_log = inc_title_log(led.cup_log, cup_nm)
                            awarded_n = awarded_n + 1
                        end
                        if awarded_n > 0 then
                            STATE.cup_player_awarded[pkey] = true
                            STATE.cup_player_awarded_name = STATE.cup_player_awarded_name or {}
                            STATE.cup_player_awarded_name[cup_nm .. "_" .. cur_date.year] = true
                            save_ledger()
                            log_evo(string.format("LIVE CUP ACCOLADES AWARDED: %s -> %d players (%s)", wclub, awarded_n, cup_nm))
                        end
                    end
                    push_event(date_str, "AWARDS", is_u_win and "CLUB" or "WORLD", "TOUCHLINE BREAKING",
                        string.format("%s! %s lift the %s!", string.upper(lbl), wclub, cup_nm),
                        string.format("Unforgettable scenes at full time as %s conquer the %d %s and hoist the silverware under the lights!", wclub, cur_date.year, cup_nm))
                    log_evo(string.format("LIVE CUP CROWNED: %s won %s (user=%s)", wclub, cup_nm, tostring(is_u_win)))
                end
            end
        end
        crec = ct:GetNextValidRecord()
    end
    if changed then save_cup_snap(cur_date.year) end
end

local function export_world_wiki_and_power_ranking(cur_date, detect_transfers, fire_pundit, fire_match_react)
    pcall(load_edited_player_names)
    local tbl = LE.db:GetTable("players")
    local first_rec = tbl:GetFirstRecord()
    if first_rec <= 0 then return 0, 0, "N/A" end

    local v = get_valid_cols("players", tbl, first_rec, PLAYER_COLS)
    local user_ids = to_id_set(GetUserSeniorTeamPlayerIDs())
    local target_gender = get_career_gender(tbl, v, user_ids)
    local club_league, player_club, leader_set, league_top2, club_rank, club_prestige, club_ga_pg, club_played, club_captain = build_club_maps()
    local league_names = get_league_names_map()
    local user_tid = get_user_team_id_safe(user_ids, player_club)
    local user_lid = club_league[user_tid] or 0
    local get_tname = make_team_name_cache()
    local sstats, stats_active, max_apps = collect_season_stats()

    local date_str = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)
    local lines, candidates = {}, {}
    local count, transfers_logged = 0, 0
    local rec = tbl:GetFirstRecord()

    while rec > 0 do
        local pid = fast_get(tbl, rec, v, "playerid", 0)
        local gen = fast_get(tbl, rec, v, "gender", 0)
        if pid > 0 and gen == target_gender then
            local ovr  = fast_get(tbl, rec, v, "overallrating", 50)
            local pot  = fast_get(tbl, rec, v, "potential", 50)
            local age  = get_age(fast_get(tbl, rec, v, "birthdate", 147811), cur_date)
            local pos  = fast_get(tbl, rec, v, "preferredposition1", 0)
            local t1   = fast_get(tbl, rec, v, "trait1", 0)
            local t2   = fast_get(tbl, rec, v, "trait2", 0)
            local it1  = fast_get(tbl, rec, v, "icontrait1", 0)
            local it2  = fast_get(tbl, rec, v, "icontrait2", 0)
            local comp = fast_get(tbl, rec, v, "composure", 0)
            local vis  = fast_get(tbl, rec, v, "vision", 0)
            local is_u = user_ids[pid] == true
            local cid  = player_club[pid] or (is_u and user_tid or 0)
            local lid  = club_league[cid] or 0
            local cnm  = get_tname(cid)
            local nm   = safe_player_name(pid)
            local prev = STATE.ovr_history[pid] or ovr
            local st   = sstats[pid] or empty_stat()

            local led = STATE.ledger[pid]
            if not led then
                led = ensure_ledger(pid, ovr, cid, cnm)
            else
                if ovr > led.peak then led.peak = ovr end
                if detect_transfers and cid > 0 and led.club_id > 0 and cid ~= led.club_id then
                    local old_club, old_cid = led.club_name, led.club_id
                    led.club_id, led.club_name, led.seasons = cid, cnm, 1
                    if led.history == "" then led.history = cnm
                    elseif not history_has_club(led.history, cnm) then led.history = led.history .. "," .. cnm end

                    local involves_user = (cid == user_tid or old_cid == user_tid or is_u)
                    if (ovr >= 79 or (age <= 21 and pot >= 84) or involves_user) and transfers_logged < 8 then
                        local scope = involves_user and "CLUB" or "WORLD"
                        local fab_hl, fab_body
                        if ovr >= 86 then
                            fab_hl = string.format("🚨 HERE WE GO! %s completes blockbuster move to %s", nm, cnm)
                            fab_body = string.format("Exclusive confirmed: %s have sealed a marquee deal for %s (%d OVR) from %s. Long-term contract signed, medical completed — a statement arrival that shakes up the market.", cnm, nm, ovr, old_club)
                        elseif age <= 21 and pot >= 84 then
                            fab_hl = string.format("💎 HERE WE GO! %s win the race for wonderkid %s", cnm, nm)
                            fab_body = string.format("Top talent on the move: %s (%d) leaves %s to join %s's project. Club scouts pushed hard to beat rival interest and lock in one of Europe's brightest prospects.", nm, age, old_club, cnm)
                        elseif old_cid == user_tid then
                            fab_hl = string.format("DONE DEAL: %s departs %s to sign for %s", nm, old_club, cnm)
                            fab_body = string.format("All paperwork sealed between %s and %s as %s begins a new chapter. Medical passed and official announcement wrapped up.", old_club, cnm, nm)
                        else
                            fab_hl = string.format("HERE WE GO: %s joins %s from %s", nm, cnm, old_club)
                            fab_body = string.format("Agreement reached and contracts signed — %s make the switch from %s to %s, adding proven quality to the squad immediately.", nm, old_club, cnm)
                        end
                        push_event(date_str, "TRANSFERS", scope, "MARCO BELLINI", fab_hl, fab_body)
                        transfers_logged = transfers_logged + 1
                    end
                elseif cid > 0 and led.club_id == 0 then
                    led.club_id, led.club_name, led.history = cid, cnm, cnm
                end
            end

            if ovr >= 76 and (ovr >= 85 or st.apps > 0) then
                if STATE and st and pid > 0 then
                    STATE.match_snap = STATE.match_snap or {}
                    local prev = STATE.match_snap[pid]
                    -- FC26_EXPANDED_MATCH_REACT
                    local g_now, a_now = tonumber(st.goals) or 0, tonumber(st.assists) or 0
                    local cs_now, apps_now = tonumber(st.cs) or 0, tonumber(st.apps) or 0
                    if prev and fire_match_react and is_u then
                        local dg = g_now - (prev.g or 0)
                        local da = a_now - (prev.a or 0)
                        local dcs = cs_now - (prev.cs or 0)
                        local dapps = apps_now - (prev.apps or 0)
                        local pgrp = pos_group(pos)
                        local pnm = (type(safe_player_name) == "function") and safe_player_name(pid) or tostring(pid)
                        local ds = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)
                        if dg >= 5 then
                            push_event(ds, "NEWS", "CLUB", "TOUCHLINE SPORTS · FAN PULSE",
                                string.format("%s just dropped %d goals in a single match for %s", pnm, dg, cnm),
                                string.format("Unbelievable scenes as %s bags %d goals (%d assists) in one game for %s.", pnm, dg, da, cnm))
                        elseif dg == 4 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE · THE PITCHSIDE",
                                string.format("%s runs riot with 4 goals for %s", pnm, cnm),
                                string.format("Terraces singing %s's name non-stop after a ruthless 4-goal display (%d assists).", pnm, da))
                        elseif dg == 3 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s takes home the match ball with a hat-trick for %s", pnm, cnm),
                                string.format("Clinical hat-trick (%d assists) from %s — proper baller display for %s.", da, pnm, cnm))
                        elseif dg == 2 and da >= 1 then
                            push_event(ds, "NEWS", "CLUB", "TOUCHLINE SPORTS · FAN PULSE",
                                string.format("%s puts up %d goals & %d assist%s for %s", pnm, dg, da, da == 1 and "" or "s", cnm),
                                string.format("Unplayable all game — %s tore the backline apart with a brace and %d assist%s.", pnm, da, da == 1 and "" or "s"))
                        elseif dg == 2 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s bags a brace for %s", pnm, cnm),
                                string.format("Two clinical finishes from %s — straight box office on matchday.", pnm))
                        elseif da >= 3 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE · THE PITCHSIDE",
                                string.format("%s racks up %d assists in one game for %s", pnm, da, cnm),
                                string.format("Seeing passes nobody else sees — %s finished with %d assists (%d goals) for %s.", pnm, da, dg, cnm))
                        elseif da == 2 and dg >= 1 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE · THE PITCHSIDE",
                                string.format("%s drops %dG + %dA on matchday for %s", pnm, dg, da, cnm),
                                string.format("Running the game on strings — %s lit it up with a goal and two assists for %s.", pnm, cnm))
                        elseif da == 2 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s unlocks the defence with 2 assists for %s", pnm, cnm),
                                string.format("Pure filth on the ball as %s carved out two huge goals for %s.", pnm, cnm))
                        elseif dg == 1 and da == 1 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s logs a goal and an assist for %s", pnm, cnm),
                                string.format("Proper baller shift — everything went through %s today (1G + 1A).", pnm))
                        elseif dg == 1 and (pgrp == "CB" or pgrp == "Fullback" or pos == 0) then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s pops up with a rare goal for %s", pnm, cnm),
                                string.format("Limbs in the stands as %s got on the scoresheet for %s.", pnm, cnm))
                        elseif dg == 1 and (prev.g or 0) == 0 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s scores his first goal of the season for %s", pnm, cnm),
                                string.format("%s is finally off the mark this campaign after burying one for %s.", pnm, cnm))
                        elseif dcs >= 1 and pos == 0 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s keeps another clean sheet for %s", pnm, cnm),
                                string.format("Brick wall between the sticks — %s moves onto %d clean sheets this season.", pnm, cs_now))
                        elseif dg == 1 and ovr >= 84 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s strikes again for %s (%dG this season)", pnm, cnm, g_now),
                                string.format("Ice cold again — %s moves onto %d goals for %s.", pnm, g_now, cnm))
                        elseif da == 1 and ovr >= 86 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s threads another assist for %s (%dA)", pnm, cnm, a_now),
                                string.format("Running the midfield on strings — %s moves onto %d assists for %s.", pnm, a_now, cnm))
                        elseif dapps >= 1 and (prev.apps or 0) == 0 then
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s gets his first minutes of the season for %s", pnm, cnm),
                                string.format("First appearance of the campaign for %s in %s colours.", pnm, cnm))
                        end
                    end
                    STATE.match_snap[pid] = { g = g_now, a = a_now, cs = cs_now, apps = apps_now }
                end
                local tier, lg_mult, lg_stage = get_league_tier(lid, league_names)
                candidates[#candidates + 1] = {
                    pid=pid, name=nm, club=cnm, cid=cid, lid=lid, pos=pos, grp=pos_group(pos),
                    age=age, ovr=ovr, is_u=is_u, is_lead=(cid > 0 and leader_set[cid]) == true,
                    is_champ=false, club_rank=club_rank[cid] or 0, prestige=club_prestige[cid] or 16,
                    club_ga_pg=club_ga_pg[cid], tier=tier, lg_mult=lg_mult, lg_stage=lg_stage, st=st
                }
            end

            local bl0, bl1, bl2, bl3, bl4, bl5
            local reac = fast_get(tbl, rec, v, "reactions", ovr)
            if pos == 0 then
                local gkd = fast_get(tbl, rec, v, "gkdiving", ovr)
                local gkr = fast_get(tbl, rec, v, "gkreflexes", ovr)
                local gkp = fast_get(tbl, rec, v, "gkpositioning", ovr)
                local gkh = fast_get(tbl, rec, v, "gkhandling", ovr)
                local gkk = fast_get(tbl, rec, v, "gkkicking", ovr)
                bl0 = clamp(math.floor(gkd * 0.60 + gkr * 0.40 + 0.5), 1, 99)
                bl1 = clamp(math.floor(gkp + 0.5), 1, 99)
                bl2 = clamp(math.floor(gkk + 0.5), 1, 99)
                bl3 = clamp(math.floor(gkd * 0.50 + gkh * 0.30 + gkp * 0.20 + 0.5), 1, 99)
                bl4 = clamp(math.floor(gkr * 0.60 + reac * 0.40 + 0.5), 1, 99)
                bl5 = clamp(math.floor(gkh + 0.5), 1, 99)
            else
                local spr = fast_get(tbl, rec, v, "sprintspeed", 60)
                local acc = fast_get(tbl, rec, v, "acceleration", 60)
                local itc = fast_get(tbl, rec, v, "interceptions", 50)
                local stk = fast_get(tbl, rec, v, "standingtackle", 50)
                local slk = fast_get(tbl, rec, v, "slidingtackle", 50)
                local hdg = fast_get(tbl, rec, v, "headingaccuracy", 50)
                local shp = fast_get(tbl, rec, v, "shortpassing", 60)
                local lgp = fast_get(tbl, rec, v, "longpassing", 55)
                local crs = fast_get(tbl, rec, v, "crossing", 55)
                local drb = fast_get(tbl, rec, v, "dribbling", 60)
                local bct = fast_get(tbl, rec, v, "ballcontrol", 60)
                local agi = fast_get(tbl, rec, v, "agility", 60)
                local fin = fast_get(tbl, rec, v, "finishing", 55)
                local shw = fast_get(tbl, rec, v, "shotpower", 60)
                local lgs = fast_get(tbl, rec, v, "longshots", 55)
                local crv = fast_get(tbl, rec, v, "curve", 55)
                local pst = fast_get(tbl, rec, v, "positioning", 60)
                bl0 = clamp(math.floor(spr * 0.55 + acc * 0.45 + 0.5), 1, 99)
                bl1 = clamp(math.floor(itc * 0.35 + stk * 0.35 + slk * 0.20 + hdg * 0.10 + 0.5), 1, 99)
                bl2 = clamp(math.floor(shp * 0.40 + vis * 0.25 + lgp * 0.20 + crs * 0.15 + 0.5), 1, 99)
                bl3 = clamp(math.floor(drb * 0.45 + bct * 0.35 + agi * 0.20 + 0.5), 1, 99)
                bl4 = clamp(math.floor(fin * 0.45 + shw * 0.25 + lgs * 0.20 + crv * 0.10 + 0.5), 1, 99)
                bl5 = clamp(math.floor(pst * 0.35 + comp * 0.25 + vis * 0.20 + reac * 0.20 + 0.5), 1, 99)
            end

            lines[#lines + 1] = string.format(
                "%d|%s|%d|%d|%d|%d|%d|%s|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%s|%d|%d|%d|%d|%d|%d|%d|%.1f|%s|%d|%d|%d|%d|%d|%d",
                pid, nm, ovr, pot, age, pos, is_u and 1 or 0, cnm,
                t1, t2, it1, it2, comp, vis, prev,
                led.peak, led.seasons, led.titles, led.bdor, led.gboy, led.pos_best, led.breakout, led.history,
                led.gboot or 0, led.pmaker or 0, led.gglove or 0,
                st.apps, st.goals, st.assists, st.cs, st.avg, clean_str(led.title_log or ""),
                bl0, bl1, bl2, bl3, bl4, bl5
            )
            local is_cap = (cid > 0 and club_captain and club_captain[cid] == pid) and 1 or 0
            local c_apps_t    = (led.c_apps or 0) + (st.apps or 0)
            local c_goals_t   = (led.c_goals or 0) + (st.goals or 0)
            local c_assists_t = (led.c_assists or 0) + (st.assists or 0)
            local c_cs_t      = (led.c_cs or 0) + (st.cs or 0)
            local c_motm_t    = (led.c_motm or 0) + (st.motm or 0)
            local p_sm    = fast_get(tbl, rec, v, "skillmoves", 3)
            local p_wf    = fast_get(tbl, rec, v, "weakfootabilitytypecode", 3)
            local p_foot  = fast_get(tbl, rec, v, "preferredfoot", 1)
            local p_ht    = fast_get(tbl, rec, v, "height", 180)
            local p_str   = fast_get(tbl, rec, v, "strength", 65)
            local p_stam  = fast_get(tbl, rec, v, "stamina", 65)
            local sub_pool = {}
            if pos == 0 then
                sub_pool = {
                    {"gkd", fast_get(tbl, rec, v, "gkdiving", 50)},
                    {"gkr", fast_get(tbl, rec, v, "gkreflexes", 50)},
                    {"gkp", fast_get(tbl, rec, v, "gkpositioning", 50)},
                    {"gkh", fast_get(tbl, rec, v, "gkhandling", 50)},
                    {"gkk", fast_get(tbl, rec, v, "gkkicking", 50)},
                    {"reac", reac},
                    {"jmp", fast_get(tbl, rec, v, "jumping", 50)}
                }
            else
                sub_pool = {
                    {"spr", fast_get(tbl, rec, v, "sprintspeed", 60)},
                    {"acc", fast_get(tbl, rec, v, "acceleration", 60)},
                    {"fin", fast_get(tbl, rec, v, "finishing", 55)},
                    {"shw", fast_get(tbl, rec, v, "shotpower", 60)},
                    {"lgs", fast_get(tbl, rec, v, "longshots", 55)},
                    {"crv", fast_get(tbl, rec, v, "curve", 55)},
                    {"fka", fast_get(tbl, rec, v, "freekickaccuracy", 50)},
                    {"vis", vis},
                    {"shp", fast_get(tbl, rec, v, "shortpassing", 60)},
                    {"lgp", fast_get(tbl, rec, v, "longpassing", 55)},
                    {"crs", fast_get(tbl, rec, v, "crossing", 55)},
                    {"drb", fast_get(tbl, rec, v, "dribbling", 60)},
                    {"bct", fast_get(tbl, rec, v, "ballcontrol", 60)},
                    {"agi", fast_get(tbl, rec, v, "agility", 60)},
                    {"itc", fast_get(tbl, rec, v, "interceptions", 50)},
                    {"stk", fast_get(tbl, rec, v, "standingtackle", 50)},
                    {"slk", fast_get(tbl, rec, v, "slidingtackle", 50)},
                    {"hdg", fast_get(tbl, rec, v, "headingaccuracy", 50)},
                    {"jmp", fast_get(tbl, rec, v, "jumping", 50)},
                    {"str", p_str},
                    {"stam", p_stam},
                    {"comp", comp},
                    {"reac", reac},
                    {"pst", fast_get(tbl, rec, v, "positioning", 60)}
                }
            end
            table.sort(sub_pool, function(a, b) return a[2] > b[2] end)
            local top_subs = {}
            for si = 1, math.min(5, #sub_pool) do
                top_subs[si] = sub_pool[si][1] .. ":" .. tostring(math.floor(sub_pool[si][2] + 0.5))
            end
            lines[#lines] = lines[#lines] .. "|" .. clean_str(led.ts_log or "") .. "|" .. clean_str(led.ta_log or "") .. "|" .. clean_str(led.cup_log or "") .. "|" .. clean_str(led.poty_log or "") .. "|" .. tostring(fast_get(tbl, rec, v, "nationality", 0)) .. "|" .. tostring(is_cap)
                .. "|" .. tostring(c_apps_t) .. "|" .. tostring(c_goals_t) .. "|" .. tostring(c_assists_t) .. "|" .. tostring(c_cs_t) .. "|" .. tostring(c_motm_t) .. "|" .. clean_str(led.rec_log or "")
                .. "|" .. tostring(p_sm) .. "|" .. tostring(p_wf) .. "|" .. tostring(p_foot) .. "|" .. tostring(p_ht) .. "|" .. tostring(p_str) .. "|" .. tostring(p_stam) .. "|" .. table.concat(top_subs, ";")
            count = count + 1
        elseif pid > 0 then
            STATE.ledger[pid] = nil
            STATE.ovr_history[pid] = nil
            STATE.iq_floor[pid] = nil
        end
        rec = tbl:GetNextValidRecord()
    end

    local club_max_apps = {}
    for pid_s, st_s in pairs(sstats) do
        local cid_s = player_club[pid_s]
        if (not cid_s or cid_s == 0) and user_ids[pid_s] then cid_s = user_tid end
        if cid_s and cid_s > 0 and (st_s.apps or 0) > (club_max_apps[cid_s] or 0) then
            club_max_apps[cid_s] = st_s.apps
        end
    end
    local min_apps = (max_apps >= 10) and math.max(5, math.floor(max_apps * 0.40)) or math.max(2, math.floor(max_apps * 0.6))
    local leaders = build_race_leaders(candidates, min_apps)
    local ctx = {
        min_apps      = min_apps,
        max_apps      = max_apps,
        user_lid      = user_lid,
        club_max_apps = club_max_apps,
        club_played   = club_played,
        season_prog = clamp(max_apps / 30.0, 0.15, 1.0),
        year        = cur_date.year,
        month       = cur_date.month,
        boot_id     = leaders.boot_id, pm_id = leaders.pm_id, glove_id = leaders.glove_id,
        def_id      = leaders.def_id,  mid_id = leaders.mid_id,
        boot_top3   = leaders.boot_top3, pm_top3 = leaders.pm_top3, glove_top3 = leaders.glove_top3,
        def_top3    = leaders.def_top3,  mid_top3 = leaders.mid_top3,
        ucl_top2    = leaders.ucl_top2,  ucl_cs_top2 = leaders.ucl_cs_top2
    }

    local bdor_pool = {}
    for _, c in ipairs(candidates) do
        local sc, tag = compute_bdor_score(c, ctx, false)
        bdor_pool[#bdor_pool + 1] = {
            pid=c.pid, name=c.name, club=c.club, pos=c.grp, age=c.age, ovr=c.ovr,
            goals=c.st.goals, assists=c.st.assists, cs=c.st.cs, avg=c.st.avg, apps=c.st.apps,
            is_u=c.is_u, is_lead=c.is_lead, tag=tag, score=sc
        }
    end
    table.sort(bdor_pool, function(a, b) return a.score > b.score end)

    local rk_lines, new_ranks, top5_dbg = {}, {}, {}
    local top_n = math.min(15, #bdor_pool)
    for i = 1, top_n do
        local c = bdor_pool[i]
        local prev_r = STATE.prev_ranks[c.pid]
        local delta  = prev_r and (prev_r - i) or 99
        new_ranks[c.pid] = i
        rk_lines[#rk_lines + 1] = string.format("%d|%d|%s|%s|%s|%d|%d|%d|%d|%d|%.1f|%.1f|%d|%d|%d|%s|%d",
            i, c.pid, c.name, c.club, c.pos, c.age, c.ovr,
            c.goals, c.assists, c.cs, c.avg, c.score, delta,
            c.is_u and 1 or 0, c.is_lead and 1 or 0, clean_str(c.tag), c.apps)
        if i <= 5 then
            top5_dbg[#top5_dbg + 1] = string.format("#%d %s (%s, %s, %dovr, %dapp)", i, c.name, c.club, c.pos, c.ovr, c.apps)
        end
    end
    STATE.prev_ranks = new_ranks
    atomic_write(CFG.DATA_DIR .. "ballon_dor_ranking.txt", table.concat(rk_lines, "\n"))

    if fire_pundit then
        fire_pundit_column(cur_date, date_str, bdor_pool, club_league, league_top2, user_tid, get_tname)
    end

    save_match_snap()
    pcall(scan_live_cups, cur_date, date_str, user_tid, get_tname)
    save_ledger()
    atomic_write(CFG.DATA_DIR .. "global_wiki_index.txt", table.concat(lines, "\n"))
    local top_name = top_n > 0 and bdor_pool[1].name or "N/A"
    log_evo(string.format("Wiki+Ranking v5.1.11 (gender=%d): %d players | stats=%d | min_apps=%d | Top5: %s",
        target_gender, count, stats_active, min_apps, table.concat(top5_dbg, " ; ")))
    return count, stats_active, top_name
end

-- ---- SMART VETERAN AGING & ICON RESURGENCE ----
local function is_icon_or_hero_vet(pid, ovr)
    local leg = STATE.legends[pid]
    if leg then return true, leg.peak or math.max(88, ovr) end
    local led = STATE.ledger[pid]
    if led and ((led.bdor or 0) >= 1 or (led.peak or 0) >= 88 or ((led.titles or 0) >= 3 and (led.peak or 0) >= 84) or (led.pos_best or 0) >= 2) then
        return true, math.max(led.peak or ovr, ovr)
    end
    if ovr >= 78 then
        local nm = safe_player_name(pid)
        local sp = nm ~= "" and ICON_HERO_NAMES[norm_name_key(nm)] or nil
        if sp then return true, math.max(sp, led and led.peak or 0, ovr) end
    end
    return false, (led and led.peak) or ovr
end

local function run_veteran_iq(cur_date, grant_seasonal_iq_boost, sstats, bdo_rank_by_pid)
    local tbl = LE.db:GetTable("players")
    local first_rec = tbl:GetFirstRecord()
    if first_rec <= 0 then return end
    local v             = get_valid_cols("players", tbl, first_rec, PLAYER_COLS)
    local user_ids      = to_id_set(GetUserSeniorTeamPlayerIDs())
    local target_gender = get_career_gender(tbl, v, user_ids)
    local date_str      = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)
    local restored, boosted, resurged, guarded = 0, 0, 0, 0
    local rec = tbl:GetFirstRecord()

    while rec > 0 do
        local pid = fast_get(tbl, rec, v, "playerid", 0)
        if pid > 0 and fast_get(tbl, rec, v, "gender", 0) == target_gender then
            local age = get_age(fast_get(tbl, rec, v, "birthdate", 147811), cur_date)
            local ovr = fast_get(tbl, rec, v, "overallrating", 60)
            if age >= CFG.VETERAN_MIN_AGE then
                local pos = fast_get(tbl, rec, v, "preferredposition1", 14)
                local pot = fast_get(tbl, rec, v, "potential", ovr)
                local is_icon, peak_ref = is_icon_or_hero_vet(pid, ovr)
                local pf_map = STATE.iq_floor[pid]
                if not pf_map then pf_map = {}; STATE.iq_floor[pid] = pf_map end

                -- 1) Universal 30+ IQ floor
                for _, field in ipairs(CFG.IQ_FIELDS) do
                    if v[field] then
                        local cur   = tbl:GetRecordFieldValue(rec, field)
                        local floor = pf_map[field]
                        if not floor or cur > floor then pf_map[field] = cur
                        elseif cur < floor then set_attr_safe(tbl, rec, pid, field, floor, user_ids); restored = restored + 1 end
                    end
                end
                if grant_seasonal_iq_boost and ovr >= 72 and age <= (is_icon and 40 or 38) then
                    local p1 = (pid % 2 == 0) and "composure" or "vision"
                    local p2 = (pid % 2 == 0) and "positioning" or "reactions"
                    for _, pf in ipairs({p1, p2}) do
                        if v[pf] then
                            local cur = tbl:GetRecordFieldValue(rec, pf)
                            if cur >= 50 and cur < 97 then
                                pf_map[pf] = cur + 1
                                set_attr_safe(tbl, rec, pid, pf, cur + 1, user_ids)
                                boosted = boosted + 1
                            end
                        end
                    end
                end

                -- 2) Seasonal Form-Driven Resurgence (June 28 with season stats)
                local st = sstats and sstats[pid] or nil
                local apps = st and (st.apps or 0) or 0
                local ga = st and ((st.goals or 0) + (st.assists or 0)) or 0
                local cs = st and (st.cs or 0) or 0
                local avg = st and (st.avg or 0) or 0
                local bdo_rk = bdo_rank_by_pid and bdo_rank_by_pid[pid] or nil
                local is_monster = (apps >= 15) and (avg >= 7.5 or ga >= 20 or (pos == 0 and cs >= 12) or (bdo_rk ~= nil))
                local is_solid   = (apps >= 12) and (avg >= 7.0 or ga >= 12 or (pos == 0 and cs >= 8))

                if grant_seasonal_iq_boost and sstats and is_monster then
                    if is_icon and age >= 33 and age <= 41 then
                        local cap = (age >= 39) and math.min(peak_ref - 1, 89) or math.min(peak_ref, 90)
                        cap = math.max(cap, ovr)
                        local elite_push = (avg >= 7.8 or ga >= 28 or (bdo_rk and bdo_rk <= 5))
                        local bump = (elite_push and (ovr + 2 <= cap)) and 2 or 1
                        local new_ovr = math.min(cap, ovr + bump)
                        if new_ovr > ovr and not CFG.DRY_RUN then
                            if v.overallrating then tbl:SetRecordFieldValue(rec, "overallrating", new_ovr) end
                            if v.potential then tbl:SetRecordFieldValue(rec, "potential", math.max(pot, new_ovr + 1)) end
                            pf_map["_ovr_floor"] = new_ovr
                            STATE.ovr_history[pid] = new_ovr
                            local grp = pos_group(pos)
                            local sig_stats = (grp == "GK") and { "gkreflexes", "gkpositioning", "gkhandling" }
                                or ((grp == "CB" or grp == "Fullback") and { "standingtackle", "interceptions", "composure" }
                                or { "finishing", "vision", "ballcontrol" })
                            for _, sf in ipairs(sig_stats) do
                                if v[sf] then
                                    local cur = tbl:GetRecordFieldValue(rec, sf)
                                    if cur >= 50 and cur < 97 then
                                        local nv = math.min(97, cur + bump)
                                        pf_map[sf] = math.max(pf_map[sf] or nv, nv)
                                        set_attr_safe(tbl, rec, pid, sf, nv, user_ids)
                                    end
                                end
                            end
                            ovr = new_ovr; pot = math.max(pot, new_ovr + 1); resurged = resurged + 1
                            if age >= 36 then
                                local nm = safe_player_name(pid)
                                push_event(date_str, "NEWS", user_ids[pid] and "CLUB" or "WORLD", "THE PITCHSIDE · STATPULSE",
                                    string.format("AGELESS GENIUS: At %d, %s defies time with a vintage resurgence", age, nm),
                                    string.format("Age is just a number for %s. After a vintage campaign (%d apps, %.1f avg), the %d-year-old legend rolls back the years and returns to peak form.", nm, apps, avg, age))
                            end
                        end
                    elseif (not is_icon) and age >= 32 and age <= 36 and ovr >= 75 and ovr < 86 and not CFG.DRY_RUN then
                        local new_ovr = math.min(86, ovr + 1)
                        if v.overallrating then tbl:SetRecordFieldValue(rec, "overallrating", new_ovr) end
                        if v.potential then tbl:SetRecordFieldValue(rec, "potential", math.max(pot, new_ovr)) end
                        pf_map["_ovr_floor"] = new_ovr
                        STATE.ovr_history[pid] = new_ovr
                        ovr = new_ovr; pot = math.max(pot, new_ovr); resurged = resurged + 1
                    end
                end

                -- 3) Icon/Hero Craft Floor & Anti-Snapback OVR/Potential Guard
                if is_icon then
                    local tech_fields = (pos == 0) and CFG.ICON_GK_FIELDS or CFG.ICON_TECH_FIELDS
                    for _, tf in ipairs(tech_fields) do
                        if v[tf] then
                            local cur = tbl:GetRecordFieldValue(rec, tf)
                            local floor = pf_map[tf]
                            if not floor or cur > floor then
                                pf_map[tf] = cur
                            else
                                if grant_seasonal_iq_boost and age >= 34 and (not is_monster) and (not is_solid) then
                                    floor = math.max(72, floor - 1)
                                    pf_map[tf] = floor
                                end
                                if cur < floor then
                                    set_attr_safe(tbl, rec, pid, tf, floor, user_ids)
                                    restored = restored + 1
                                end
                            end
                        end
                    end
                    local ovr_floor = pf_map["_ovr_floor"]
                    if not ovr_floor or ovr > ovr_floor then
                        pf_map["_ovr_floor"] = ovr
                        ovr_floor = ovr
                    else
                        if grant_seasonal_iq_boost and age >= 33 and (not is_monster) then
                            ovr_floor = math.max(76, ovr_floor - 1)
                            pf_map["_ovr_floor"] = ovr_floor
                        end
                        if ovr < ovr_floor and not CFG.DRY_RUN then
                            if v.overallrating then tbl:SetRecordFieldValue(rec, "overallrating", ovr_floor) end
                            ovr = ovr_floor; guarded = guarded + 1
                        end
                    end
                    if not CFG.DRY_RUN and v.potential and pot < ovr_floor then
                        tbl:SetRecordFieldValue(rec, "potential", ovr_floor)
                    end
                elseif pf_map["_ovr_floor"] and not CFG.DRY_RUN then
                    -- Preserve a regular veteran's resurgence OVR against mid-season snapback
                    if v.potential and pot < pf_map["_ovr_floor"] then
                        tbl:SetRecordFieldValue(rec, "potential", pf_map["_ovr_floor"])
                    end
                end
            end
        end
        rec = tbl:GetNextValidRecord()
    end
    save_iq_floor()
    log_evo(string.format("Veteran IQ & Longevity pass | restored=%d | iq_boosts=%d | resurged=%d | ovr_guarded=%d", restored, boosted, resurged, guarded))
end

-- ---- DYNAMIC PLAYSTYLES & TFL SOUL ----
local function evaluate_player_playstyles(tbl, rec, v, age)
    local pos  = fast_get(tbl, rec, v, "preferredposition1", 0)
    local ovr  = fast_get(tbl, rec, v, "overallrating", 60)
    local t1, t2 = fast_get(tbl, rec, v, "trait1", 0), fast_get(tbl, rec, v, "trait2", 0)
    local it1, it2 = fast_get(tbl, rec, v, "icontrait1", 0), fast_get(tbl, rec, v, "icontrait2", 0)

    if pos == 0 then
        local gkd, gkr, gkp, gkh, gkk = fast_get(tbl, rec, v, "gkdiving", 0), fast_get(tbl, rec, v, "gkreflexes", 0), fast_get(tbl, rec, v, "gkpositioning", 0), fast_get(tbl, rec, v, "gkhandling", 0), fast_get(tbl, rec, v, "gkkicking", 0)
        local gk_cands = {
            {ENUM_PLAYSTYLE2_GK_FOOTWORK, gkr, 83}, {ENUM_PLAYSTYLE2_GK_FAR_REACH, gkd, 83},
            {ENUM_PLAYSTYLE2_GK_DEFLECTOR, gkh, 82}, {ENUM_PLAYSTYLE2_GK_CROSS_CLAIMER, gkp, 82},
            {ENUM_PLAYSTYLE2_GK_RUSH_OUT, math.floor((gkr + gkp)/2), 82}, {ENUM_PLAYSTYLE2_GK_FAR_THROW, gkk, 82}
        }
        for _, c in ipairs(gk_cands) do if c[2] >= c[3] then t2 = set_bit(t2, c[1]) end end
        if ovr >= 85 then
            table.sort(gk_cands, function(a, b) return a[2] > b[2] end)
            for i = 1, math.min((ovr >= 88) and 2 or 1, #gk_cands) do
                if gk_cands[i][2] >= 84 then t2 = set_bit(t2, gk_cands[i][1]); it2 = set_bit(it2, gk_cands[i][1]) end
            end
        end
        return t1, t2, it1, it2
    end

    local drib, agil, bctrl, comp = fast_get(tbl, rec, v, "dribbling", 0), fast_get(tbl, rec, v, "agility", 0), fast_get(tbl, rec, v, "ballcontrol", 0), fast_get(tbl, rec, v, "composure", 0)
    local fin, spow, lshot, curve = fast_get(tbl, rec, v, "finishing", 0), fast_get(tbl, rec, v, "shotpower", 0), fast_get(tbl, rec, v, "longshots", 0), fast_get(tbl, rec, v, "curve", 0)
    local vis, spass, lpass, cross = fast_get(tbl, rec, v, "vision", 0), fast_get(tbl, rec, v, "shortpassing", 0), fast_get(tbl, rec, v, "longpassing", 0), fast_get(tbl, rec, v, "crossing", 0)
    local spd, acc, stam, str = fast_get(tbl, rec, v, "sprintspeed", 0), fast_get(tbl, rec, v, "acceleration", 0), fast_get(tbl, rec, v, "stamina", 0), fast_get(tbl, rec, v, "strength", 0)
    local stkl, sltkl, interc = fast_get(tbl, rec, v, "standingtackle", 0), fast_get(tbl, rec, v, "slidingtackle", 0), fast_get(tbl, rec, v, "interceptions", 0)
    local head, jump, fka, sm = fast_get(tbl, rec, v, "headingaccuracy", 0), fast_get(tbl, rec, v, "jumping", 0), fast_get(tbl, rec, v, "freekickaccuracy", 0), fast_get(tbl, rec, v, "skillmoves", 2)
    local pace = math.floor((spd + acc) / 2)

    if age >= 30 and pace < 80 then
        t1, it1 = clear_bit(t1, ENUM_PLAYSTYLE1_RAPID), clear_bit(it1, ENUM_PLAYSTYLE1_RAPID)
        t1, it1 = clear_bit(t1, ENUM_PLAYSTYLE1_QUICK_STEP), clear_bit(it1, ENUM_PLAYSTYLE1_QUICK_STEP)
        if vis >= 80 or spass >= 82 then t1 = set_bit(t1, ENUM_PLAYSTYLE1_INCISIVE_PASS) end
        if comp >= 82 and bctrl >= 80 then t1 = set_bit(t1, ENUM_PLAYSTYLE1_PRESS_PROVEN) end
        if spass >= 83 then t1 = set_bit(t1, ENUM_PLAYSTYLE1_TIKI_TAKA) end
    end

    if (drib >= 85 and agil >= 82 and sm >= 4) or (drib >= 89 and bctrl >= 88) then
        t1 = set_bit(set_bit(set_bit(t1, ENUM_PLAYSTYLE1_TECHNICAL), ENUM_PLAYSTYLE1_INVENTIVE), ENUM_PLAYSTYLE1_FIRST_TOUCH)
        if sm >= 4 and agil >= 84 then t1 = set_bit(t1, ENUM_PLAYSTYLE1_TRICKSTER) end
        if ovr >= 84 then t1 = set_bit(t1, ENUM_PLAYSTYLE1_GAMECHANGER) end
        if cross < 86 then t2 = clear_bit(t2, ENUM_PLAYSTYLE2_CPU_AI_EARLY_CROSSER) end
    end

    local candidates = {
        {ENUM_PLAYSTYLE1_TECHNICAL, math.floor((drib + bctrl + agil)/3), 84},
        {ENUM_PLAYSTYLE1_TRICKSTER, (sm >= 4) and math.floor((drib + agil)/2) or 0, 85},
        {ENUM_PLAYSTYLE1_INVENTIVE, (sm >= 4 or vis >= 86) and math.floor((drib + vis)/2) or 0, 84},
        {ENUM_PLAYSTYLE1_GAMECHANGER, math.floor((drib + comp + fin)/3), 85},
        {ENUM_PLAYSTYLE1_FINESSE_SHOT, math.floor((fin + curve)/2), 84},
        {ENUM_PLAYSTYLE1_POWER_SHOT, math.floor((spow + lshot)/2), 85},
        {ENUM_PLAYSTYLE1_LOW_DRIVEN_SHOT, math.floor((fin + comp)/2), 85},
        {ENUM_PLAYSTYLE1_DEAD_BALL, math.floor((fka + curve)/2), 85},
        {ENUM_PLAYSTYLE1_INCISIVE_PASS, math.floor((vis + spass)/2), 84},
        {ENUM_PLAYSTYLE1_TIKI_TAKA, math.floor((spass + bctrl)/2), 84},
        {ENUM_PLAYSTYLE1_LONG_BALL_PASS, lpass, 85},
        {ENUM_PLAYSTYLE1_WHIPPED_PASS, math.floor((cross + curve)/2), 85},
        {ENUM_PLAYSTYLE1_FIRST_TOUCH, bctrl, 85},
        {ENUM_PLAYSTYLE1_PRESS_PROVEN, math.floor((comp + bctrl)/2), 85},
        {ENUM_PLAYSTYLE1_RAPID, (age <= 29) and spd or 0, 88},
        {ENUM_PLAYSTYLE1_QUICK_STEP, (age <= 29) and acc or 0, 88},
        {ENUM_PLAYSTYLE1_RELENTLESS, stam, 89},
        {ENUM_PLAYSTYLE1_ANTICIPATE, stkl, 84},
        {ENUM_PLAYSTYLE1_INTERCEPT, interc, 84},
        {ENUM_PLAYSTYLE1_SLIDE_TACKLE, sltkl, 85},
        {ENUM_PLAYSTYLE1_JOCKEY, math.floor((stkl + agil)/2), 82},
        {ENUM_PLAYSTYLE1_BRUISER, math.floor((str + stkl)/2), 84},
        {ENUM_PLAYSTYLE1_AERIAL_FORTRESS, math.floor((head + jump)/2), 85}
    }

    local qualified = {}
    for _, c in ipairs(candidates) do
        if c[2] >= c[3] then t1 = set_bit(t1, c[1]); qualified[#qualified + 1] = c end
    end

    local target_plus = (ovr >= 89) and 3 or (ovr >= 85 and 2 or (ovr >= 82 and 1 or 0))
    if target_plus > 0 and #qualified > 0 then
        table.sort(qualified, function(a, b) return a[2] > b[2] end)
        local cur_plus = 0
        for _, c in ipairs(candidates) do if has_bit(it1, c[1]) then cur_plus = cur_plus + 1 end end
        for _, q in ipairs(qualified) do
            if cur_plus >= target_plus then break end
            if not has_bit(it1, q[1]) then t1 = set_bit(t1, q[1]); it1 = set_bit(it1, q[1]); cur_plus = cur_plus + 1 end
        end
    end
    if ovr < 79 and it1 > 0 then it1 = 0 end
    return t1, t2, it1, it2
end

local function run_dynamic_playstyles(cur_date)
    local tbl = LE.db:GetTable("players")
    local first_rec = tbl:GetFirstRecord()
    if first_rec <= 0 then return 0 end
    local v             = get_valid_cols("players", tbl, first_rec, PLAYER_COLS)
    local user_ids      = to_id_set(GetUserSeniorTeamPlayerIDs())
    local target_gender = get_career_gender(tbl, v, user_ids)
    local rec, updated  = tbl:GetFirstRecord(), 0

    while rec > 0 do
        if fast_get(tbl, rec, v, "gender", 0) == target_gender then
            local age = get_age(fast_get(tbl, rec, v, "birthdate", 147811), cur_date)
            local ot1, ot2 = fast_get(tbl, rec, v, "trait1", 0), fast_get(tbl, rec, v, "trait2", 0)
            local oit1, oit2 = fast_get(tbl, rec, v, "icontrait1", 0), fast_get(tbl, rec, v, "icontrait2", 0)
            local nt1, nt2, nit1, nit2 = evaluate_player_playstyles(tbl, rec, v, age)
            if not CFG.DRY_RUN and (nt1 ~= ot1 or nt2 ~= ot2 or nit1 ~= oit1 or nit2 ~= oit2) then
                if v.trait1 then tbl:SetRecordFieldValue(rec, "trait1", nt1) end
                if v.trait2 then tbl:SetRecordFieldValue(rec, "trait2", nt2) end
                if v.icontrait1 then tbl:SetRecordFieldValue(rec, "icontrait1", nit1) end
                if v.icontrait2 then tbl:SetRecordFieldValue(rec, "icontrait2", nit2) end
                updated = updated + 1
            end
        end
        rec = tbl:GetNextValidRecord()
    end
    log_evo(string.format("Dynamic PlayStyles pass | updated=%d", updated))
    return updated
end

local function detect_league_champions(league_names)
    local champs, best_by_league = {}, {}
    local club_league, league_sizes = {}, {}
    local ok_lt, lt = pcall(LE.db.GetTable, LE.db, "leagueteamlinks")
    if not ok_lt or not lt then return champs end
    local rec = lt:GetFirstRecord()
    if rec <= 0 then return champs end
    local v = get_valid_cols("leagueteamlinks", lt, rec, LT_COLS)

    while rec > 0 do
        local lid = fast_get(lt, rec, v, "leagueid", 0)
        local tid = fast_get(lt, rec, v, "teamid", 0)
        if lid > 0 and tid > 0 and lid ~= 78 and lid ~= 2136 then
            if not club_league[tid] then
                club_league[tid] = lid
                league_sizes[lid] = (league_sizes[lid] or 0) + 1
            end
            local cpos = fast_get(lt, rec, v, "currenttableposition", 0)
            local played, _, _, _, pts, gf, ga = read_league_row(lt, rec, v)
            if played >= 15 and pts > 0 then
                local score = pts * 100000 + (gf - ga + 500) * 100 + gf
                if not best_by_league[lid] or score > best_by_league[lid].score then
                    best_by_league[lid] = { tid = tid, score = score }
                end
            elseif cpos == 1 and not best_by_league[lid] then
                best_by_league[lid] = { tid = tid, score = 1 }
            end
        end
        rec = lt:GetNextValidRecord()
    end

    local mem_leagues = read_mem_standings_by_league(club_league, league_sizes)
    if mem_leagues then
        for lid, mrows in pairs(mem_leagues) do
            local best = nil
            for _, mr in ipairs(mrows) do
                if mr.played >= 15 and mr.pts > 0 then
                    local score = mr.pts * 100000 + (mr.gd + 500) * 100 + mr.gf
                    if not best or score > best.score then
                        best = { tid = mr.tid, score = score }
                    end
                end
            end
            if best then best_by_league[lid] = best end
        end
    end

    for lid, best in pairs(best_by_league) do champs[best.tid] = league_names[lid] or "League Title" end
    return champs
end
-- ---- JUNE 28 GLOBAL AWARDS, MANAGER AWARD BRIDGE & DYNAMIC HOF ----
local function run_season_close(cur_date)
    load_legends()
    local tbl = LE.db:GetTable("players")
    local first_rec = tbl:GetFirstRecord()
    if first_rec <= 0 then return end

    local v = get_valid_cols("players", tbl, first_rec, PLAYER_COLS)
    local user_ids = to_id_set(GetUserSeniorTeamPlayerIDs())
    local target_gender = get_career_gender(tbl, v, user_ids)
    local club_league, player_club, _, _, club_rank, club_prestige, club_ga_pg, club_played = build_club_maps()
    local league_names = get_league_names_map()
    local champs = detect_league_champions(league_names)
    -- FC26_FULL_TROPHY_TITLES
    local MAJOR_CUP_NAMES = CFG.MAJOR_CUP_NAMES
    local function cup_champion_label(cup_nm)
        local l = string.lower(cup_nm or "")
        if l:find("champions league") or l:find("europa league") or l:find("conference league")
            or l:find("libertadores") or l:find("sudamericana") or l:find("world cup") or l:find("championship") then
            return cup_nm .. " Champions"
        end
        return cup_nm .. " Winners"
    end
    local cup_champs = {}
    do
        local ok_ct, ct = pcall(function() return LE.db:GetTable("competition") end)
        if ok_ct and ct then
            local crec = ct:GetFirstRecord()
            while crec > 0 do
                local comp_id = tonumber(ct:GetRecordFieldValue(crec, "competitionid")) or 0
                local win_tid = tonumber(ct:GetRecordFieldValue(crec, "competitionchampionid")) or 0
                local cup_nm  = MAJOR_CUP_NAMES[comp_id]
                if cup_nm and win_tid > 0 then
                    cup_champs[win_tid] = cup_champs[win_tid] or {}
                    cup_champs[win_tid][#cup_champs[win_tid] + 1] = cup_nm
                end
                crec = ct:GetNextValidRecord()
            end
        end
    end
    pcall(check_international_cups, cur_date, false)
    local user_tid = get_user_team_id_safe(user_ids, player_club)
    local user_lid = club_league[user_tid] or 0
    local get_tname = make_team_name_cache()
    local sstats, _, max_apps = collect_season_stats()
    local date_str = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)

    -- Record every club's league & cup trophies across the world to club_trophies.txt (deduplicated)
    local club_trophies_logged = 0
    for tid, lg_nm in pairs(champs) do
        local cname = get_tname(tid)
        if cname and cname ~= "" then
            log_club_trophy(cur_date.year, cname, "LEAGUE", lg_nm)
            club_trophies_logged = club_trophies_logged + 1
        end
    end
    for tid, cup_list in pairs(cup_champs) do
        local cname = get_tname(tid)
        if cname and cname ~= "" then
            for _, cup_nm in ipairs(cup_list) do
                log_club_trophy(cur_date.year, cname, "CUP", cup_nm)
                club_trophies_logged = club_trophies_logged + 1
            end
        end
    end
    if club_trophies_logged > 0 then
        log_evo(string.format("Logged %d world club trophy record(s) for %d.", club_trophies_logged, cur_date.year))
    end

    local pot_up, pot_down, retiring_captured = 0, 0, 0
    local candidates = {}
    local best_gboy, best_breakout, gboy_pool = nil, nil, {}
    local best_boot, best_pmaker, best_glove = nil, nil, nil
    -- FC26_LEAGUE_POTY_AWARD
    local lg_top_scorer, lg_top_assister, lg_poty = {}, {}, {}
    local era_club_rosters = {}
    STATE.known_ids = {}

    if user_tid > 0 and champs[user_tid] then
        local uclub = get_tname(user_tid)
        log_manager_award(cur_date.year, uclub, "TROPHY", champs[user_tid] .. " Champions", uclub, 0, "Domestic League Trophy")
        push_event(date_str, "AWARDS", "CLUB", "TOUCHLINE BREAKING",
            string.format("CHAMPIONS! %s crowned %s Champions!", uclub, champs[user_tid]),
            string.format("Trophy ribbons tied and celebrations spilling into the night as %s lift the %d %s crown.", uclub, cur_date.year, champs[user_tid]))
    end
    if user_tid > 0 and cup_champs[user_tid] then
        local uclub = get_tname(user_tid)
        for _, cup_nm in ipairs(cup_champs[user_tid]) do
            local already_live = STATE.cup_celebrated_name and STATE.cup_celebrated_name[cup_nm .. "_" .. cur_date.year]
            if not already_live then
                local lbl = cup_champion_label(cup_nm)
                local kind = (cup_nm:find("UEFA") or cup_nm:find("CONMEBOL") or cup_nm:find("AFC")) and "Continental Trophy" or "Domestic Cup Trophy"
                log_manager_award(cur_date.year, uclub, "TROPHY", lbl, uclub, 0, kind)
                push_event(date_str, "AWARDS", "CLUB", "TOUCHLINE BREAKING",
                    string.format("%s! %s lift the %s!", string.upper(lbl), uclub, cup_nm),
                    string.format("Historic scenes as %s capture the %d %s and add another major trophy to the cabinet.", uclub, cur_date.year, cup_nm))
            end
        end
    end

    math.randomseed(cur_date.year * 1000 + cur_date.month * 31 + cur_date.day)

    local rec = tbl:GetFirstRecord()
    while rec > 0 do
        local pid = fast_get(tbl, rec, v, "playerid", 0)
        if pid > 0 and fast_get(tbl, rec, v, "gender", 0) == target_gender then
            local bday = fast_get(tbl, rec, v, "birthdate", 147811)
            local age  = get_age(bday, cur_date)
            local ovr  = fast_get(tbl, rec, v, "overallrating", 60)
            local pot  = fast_get(tbl, rec, v, "potential", 60)
            local pos  = fast_get(tbl, rec, v, "preferredposition1", 0)
            local ret  = fast_get(tbl, rec, v, "isretiring", 0)
            local it1  = fast_get(tbl, rec, v, "icontrait1", 0)
            local is_u = user_ids[pid] == true
            local cid  = player_club[pid] or (is_u and user_tid or 0)
            local lid  = club_league[cid] or 0
            local cnm  = get_tname(cid)
            local st   = sstats[pid] or empty_stat()
            local tier, lg_mult, lg_stage = get_league_tier(lid, league_names)
            STATE.known_ids[pid] = true

            local led = ensure_ledger(pid, ovr, cid, cnm)
            if cid == led.club_id and cid > 0 then led.seasons = (led.seasons or 0) + 1 end
            if cid > 0 and champs[cid] then
                led.titles = (led.titles or 0) + 1
                led.title_log = inc_title_log(led.title_log, champs[cid])
            end
            if cid > 0 and cup_champs[cid] then
                for _, cup_nm in ipairs(cup_champs[cid]) do
                    local already_awarded = STATE.cup_player_awarded_name and STATE.cup_player_awarded_name[cup_nm .. "_" .. cur_date.year]
                    if not already_awarded then
                        led.titles = (led.titles or 0) + 1
                        led.cup_log = inc_title_log(led.cup_log, cup_nm)
                    end
                end
            end
            if cid > 0 and cnm ~= "" and (champs[cid] or cup_champs[cid] or cid == user_tid) then
                local er = era_club_rosters[cid]
                if not er then er = {}; era_club_rosters[cid] = er end
                er[#er + 1] = {
                    pid = pid, club = cnm, name = safe_player_name(pid), pos = pos,
                    ovr = ovr, peak = math.max(led.peak or ovr, ovr),
                    apps = st.apps or 0, goals = st.goals or 0, assists = st.assists or 0, cs = st.cs or 0
                }
            end

            local prev_ovr = STATE.ovr_history[pid] or ovr
            local growth   = ovr - prev_ovr
            if STATE.ovr_history[pid] and age <= 26 then
                local new_pot = pot
                if growth >= 4 then new_pot = math.min(95, pot + math.min(5, growth))
                elseif growth >= 2 and ovr >= pot - 2 then new_pot = math.min(94, pot + 2)
                elseif growth <= 0 and age >= 22 and (pot - ovr) >= 8 then new_pot = math.max(ovr + 2, pot - 2) end
                if not CFG.DRY_RUN and new_pot ~= pot and v.potential then
                    tbl:SetRecordFieldValue(rec, "potential", new_pot)
                    if new_pot > pot then pot_up = pot_up + 1 else pot_down = pot_down + 1 end
                end
            end
            STATE.ovr_history[pid] = ovr

            if st.goals >= 8 then
                local sc = (st.goals * lg_mult) * 1000 + st.assists * 10 + ovr
                if not best_boot or sc > best_boot.score then
                    best_boot = { pid=pid, club=cnm, pos=pos_group(pos), age=age, ovr=ovr, growth=growth, goals=st.goals, assists=st.assists, cs=st.cs or 0, apps=st.apps or 0, avg=st.avg or 0, is_u=is_u, score=sc }
                end
            end
            if st.assists >= 5 then
                local sc = (st.assists * lg_mult) * 1000 + st.goals * 10 + ovr
                if not best_pmaker or sc > best_pmaker.score then
                    best_pmaker = { pid=pid, club=cnm, pos=pos_group(pos), age=age, ovr=ovr, growth=growth, assists=st.assists, goals=st.goals, cs=st.cs or 0, apps=st.apps or 0, avg=st.avg or 0, is_u=is_u, score=sc }
                end
            end
            if pos == 0 and st.cs >= 6 then
                local sc = (st.cs * lg_mult) * 1000 + math.floor(st.avg * 10) + ovr
                if not best_glove or sc > best_glove.score then
                    best_glove = { pid=pid, club=cnm, pos="GK", age=age, ovr=ovr, growth=growth, goals=st.goals or 0, assists=st.assists or 0, cs=st.cs, apps=st.apps or 0, avg=st.avg or 0, is_u=is_u, score=sc }
                end
            end
            if lid > 0 and league_names[lid] and league_names[lid] ~= "" then
                local lnm = league_names[lid]
                if st.goals >= 5 then
                    local lsc = st.goals * 1000 + st.assists * 10 + ovr
                    if not lg_top_scorer[lid] or lsc > lg_top_scorer[lid].score then
                        lg_top_scorer[lid] = { pid=pid, league=lnm, score=lsc }
                    end
                end
                if st.assists >= 4 then
                    local lac = st.assists * 1000 + st.goals * 10 + ovr
                    if not lg_top_assister[lid] or lac > lg_top_assister[lid].score then
                        lg_top_assister[lid] = { pid=pid, league=lnm, score=lac }
                    end
                end
                if st.apps >= 5 and ovr >= 75 then
                    local p_cs = (pos == 0) and (st.cs * 2.5) or 0
                    local p_avg = (st.avg > 6.0) and ((st.avg - 6.0) * 14.0) or 0
                    local p_champ = (cid > 0 and champs[cid] ~= nil) and 8.0 or 0
                    local p_sc = (st.goals * 2.2) + (st.assists * 1.8) + p_cs + p_avg + (ovr * 0.65) + p_champ
                    if not lg_poty[lid] or p_sc > lg_poty[lid].score then
                        lg_poty[lid] = { pid=pid, league=lnm, club=cnm, goals=st.goals, assists=st.assists, cs=st.cs, pos=pos, avg=st.avg, is_u=is_u, is_user_lg=(lid == user_lid), score=p_sc }
                    end
                end
            end

            local title_b = (cid > 0 and champs[cid] and tier == 1) and 3.5 or ((cid > 0 and champs[cid]) and 1.5 or 0)
            local stat_b  = (st.goals * 0.35 + st.assists * 0.30) * lg_mult + ((st.apps >= 5 and st.avg > 6.5) and ((st.avg - 6.5) * 3.0) or 0)
            -- One-time career awards: Best U21 Player & Breakout Star cannot be won twice
            if age <= 21 and ovr >= 75 and (led.gboy or 0) == 0 then
                local gbs = ovr + stat_b + (growth * 2.2) + title_b + (math.random(0, 260) / 100.0)
                local gb_item = {
                    pid=pid, name=safe_player_name(pid), age=age, ovr=ovr, growth=growth,
                    club=cnm, pos=pos_group(pos), goals=st.goals or 0, assists=st.assists or 0,
                    cs=st.cs or 0, apps=st.apps or 0, avg=st.avg or 0, is_u=is_u, score=gbs
                }
                gboy_pool[#gboy_pool + 1] = gb_item
                if not best_gboy or gbs > best_gboy.score then
                    best_gboy = gb_item
                end
            end
            if growth >= 4 and ovr >= 75 and (led.breakout or 0) == 0 then
                local brs = (growth * 5.2) + ovr + stat_b + (math.random(0, 180) / 100.0)
                if not best_breakout or brs > best_breakout.score then
                    best_breakout = { pid=pid, club=cnm, pos=pos_group(pos), age=age, ovr=ovr, growth=growth, goals=st.goals or 0, assists=st.assists or 0, cs=st.cs or 0, apps=st.apps or 0, avg=st.avg or 0, is_u=is_u, score=brs }
                end
            end

            if ovr >= 76 and (ovr >= 85 or st.apps >= 5) then
                candidates[#candidates + 1] = {
                    pid=pid, name=safe_player_name(pid), club=cnm, cid=cid, lid=lid, pos=pos, grp=pos_group(pos),
                    age=age, ovr=ovr, is_u=is_u, is_champ=(cid > 0 and champs[cid] ~= nil),
                    club_rank=club_rank[cid] or 0, prestige=club_prestige[cid] or 16,
                    club_ga_pg=club_ga_pg[cid], tier=tier, lg_mult=lg_mult, lg_stage=lg_stage, st=st
                }
            end

            local leg = STATE.legends[pid]
            local orig_name = (ret == 1) and safe_player_name(pid) or ""
            local seed_peak = (ret == 1) and ICON_HERO_NAMES[norm_name_key(orig_name)] or nil
            local is_earned_hof = (seed_peak ~= nil) or (led.bdor >= 1) or (led.peak >= CFG.HOF_REGEN_MIN_PEAK)
                or ((led.titles or 0) >= 3 and led.peak >= 83) or ((led.pos_best or 0) >= 2)
                or ((led.gboot or 0) >= 1) or ((led.pmaker or 0) >= 1) or ((led.gglove or 0) >= 1)
            if ret == 1 and (leg ~= nil or is_earned_hof) then
                local already_queued = false
                for _, ew in ipairs(STATE.watchlist) do
                    if (ew.orig_pid and ew.orig_pid == pid) or (ew.orig_name == orig_name and ew.birthdate == bday) then
                        already_queued = true; break
                    end
                end
                if not already_queued then
                    local peak_pot  = leg and leg.peak or math.min(95, math.max(seed_peak or 88, pot, led.peak + 2))
                    local is_son    = (leg ~= nil) or (math.random(1, 100) <= CFG.SON_CHANCE_PCT)
                    local _, orig_last = split_name(orig_name)
                    local target_first  = leg and leg.first or ""
                    local target_last   = leg and leg.last or (is_son and orig_last or "")
                    local target_jersey = leg and leg.jersey or (is_son and orig_last or "")
                    local p_nat         = fast_get(tbl, rec, v, "nationality", 0)
                    local p_foot        = fast_get(tbl, rec, v, "preferredfoot", 1)
                    local p_t1          = fast_get(tbl, rec, v, "trait1", 0)
                    local p_t2          = fast_get(tbl, rec, v, "trait2", 0)
                    local p_ht          = fast_get(tbl, rec, v, "height", 180)
                    local p_wt          = fast_get(tbl, rec, v, "weight", 75)
                    local p_bt          = fast_get(tbl, rec, v, "bodytypecode", 0)
                    local p_dna         = capture_face_dna(tbl, rec, v)
                    local p_tage        = 0
                    local extra_cfg     = EXTRA_HEIRS[pid]
                    if extra_cfg and extra_cfg.primary then
                        local po = extra_cfg.primary
                        if po.foot then p_foot = po.foot end
                        if po.target_age then p_tage = po.target_age end
                        for _, b in ipairs(po.bonus_bits or {}) do p_t1 = set_bit(p_t1, b) end
                    end

                    table.insert(STATE.watchlist, {
                        birthdate=bday, nationality=p_nat, pos=pos, peak=peak_pot,
                        first=target_first, last=target_last, jersey=target_jersey,
                        foot=p_foot, sm=fast_get(tbl, rec, v, "skillmoves", 3),
                        wf=fast_get(tbl, rec, v, "weakfootabilitytypecode", 3),
                        trait1=p_t1, icontrait1=it1, orig_name=orig_name,
                        trait2=p_t2, height=p_ht, weight=p_wt, bodytype=p_bt,
                        is_son=is_son, orig_pid=pid, match_mode="exact", pos_csv="", target_age=p_tage,
                        spawn_year=0, dna=p_dna, matched=false
                    })
                    if extra_cfg and extra_cfg.siblings then
                        for _, sib in ipairs(extra_cfg.siblings) do
                            local sib_pot = math.max(82, math.min(93, math.floor(peak_pot * (sib.pot_pct or 0.93) + 0.5)))
                            table.insert(STATE.watchlist, {
                                birthdate=bday, nationality=p_nat, pos=pos, peak=sib_pot,
                                first=sib.first or "", last=sib.last or orig_last, jersey=sib.jersey or orig_last,
                                foot=sib.foot or 1, sm=sib.sm or 4, wf=sib.wf or 4,
                                trait1=sib.trait1 or 0, icontrait1=0, orig_name=orig_name,
                                trait2=sib.trait2 or 0, height=p_ht, weight=p_wt, bodytype=p_bt,
                                is_son=true, orig_pid=pid, match_mode="sibling", pos_csv=sib.pos_csv or "",
                                target_age=sib.target_age or 0, spawn_year=0, dna=p_dna, matched=false
                            })
                        end
                    elseif leg == nil and extra_cfg == nil and orig_last ~= "" and math.random(1, 100) <= CFG.SECOND_SON_CHANCE_PCT then
                        local sib_pot
                        if math.random(1, 100) <= 15 then
                            sib_pot = math.min(96, peak_pot + math.random(1, 3))
                        else
                            local wc_pct = math.random(78, 95) / 100.0
                            sib_pot = math.max(70, math.min(95, math.floor(peak_pot * wc_pct + 0.5)))
                        end
                        local sib_foot = (math.random(1, 100) <= 75) and p_foot or (p_foot == 1 and 2 or 1)
                        local base_sm  = fast_get(tbl, rec, v, "skillmoves", 3)
                        local base_wf  = fast_get(tbl, rec, v, "weakfootabilitytypecode", 3)
                        table.insert(STATE.watchlist, {
                            birthdate=bday, nationality=p_nat, pos=pos, peak=sib_pot,
                            first="", last=orig_last, jersey=orig_last,
                            foot=sib_foot, sm=math.max(2, math.min(5, base_sm + math.random(-1, 1))),
                            wf=math.max(2, math.min(5, base_wf + math.random(-1, 1))),
                            trait1=pick_wildcard_traits(p_t1, pos), icontrait1=0, orig_name=orig_name,
                            trait2=0, height=p_ht, weight=p_wt, bodytype=p_bt,
                            is_son=true, orig_pid=pid, match_mode="sibling", pos_csv=sibling_pos_csv(pos),
                            target_age=16, spawn_year=cur_date.year + math.random(1, 2), dna=p_dna, matched=false
                        })
                    end
                    retiring_captured = retiring_captured + 1
                    push_event(date_str, "NEWS", is_u and "CLUB" or "WORLD", "THE PITCHSIDE",
                        string.format("END OF AN ERA: %s retires after glittering career", orig_name),
                        string.format("Standing ovations across world football as %s hangs up his boots with %d league titles and %d World Player of the Year crowns to his name.",
                            orig_name, led.titles, led.bdor))
                end
            end
        end
        rec = tbl:GetNextValidRecord()
    end
    local era_rows_saved = save_era_rosters(cur_date.year, era_club_rosters)
    if era_rows_saved > 0 then
        log_evo(string.format("Snapshotted %d era roster player rows for %d.", era_rows_saved, cur_date.year))
    end

    local club_max_apps = {}
    for pid_s, st_s in pairs(sstats) do
        local cid_s = player_club[pid_s]
        if (not cid_s or cid_s == 0) and user_ids[pid_s] then cid_s = user_tid end
        if cid_s and cid_s > 0 and (st_s.apps or 0) > (club_max_apps[cid_s] or 0) then
            club_max_apps[cid_s] = st_s.apps
        end
    end
    local min_apps = (max_apps >= 10) and math.max(5, math.floor(max_apps * 0.40)) or math.max(2, math.floor(max_apps * 0.6))
    local leaders = build_race_leaders(candidates, min_apps)
    local ctx = {
        min_apps      = min_apps,
        max_apps      = max_apps,
        user_lid      = user_lid,
        club_max_apps = club_max_apps,
        club_played   = club_played,
        season_prog = 1.0,
        year        = cur_date.year,
        month       = cur_date.month,
        boot_id     = best_boot and best_boot.pid or leaders.boot_id,
        pm_id       = best_pmaker and best_pmaker.pid or leaders.pm_id,
        glove_id    = best_glove and best_glove.pid or leaders.glove_id,
        def_id      = leaders.def_id,  mid_id = leaders.mid_id,
        boot_top3   = leaders.boot_top3, pm_top3 = leaders.pm_top3, glove_top3 = leaders.glove_top3,
        def_top3    = leaders.def_top3,  mid_top3 = leaders.mid_top3,
        ucl_top2    = leaders.ucl_top2,  ucl_cs_top2 = leaders.ucl_cs_top2
    }

    local best_bdor, best_pos, bdor_final_pool = nil, {}, {}
    for _, c in ipairs(candidates) do
        local sc = compute_bdor_score(c, ctx, true)
        local item = {
            pid=c.pid, name=c.name, club=c.club, pos=c.grp, age=c.age or 0, ovr=c.ovr or 0,
            goals=c.st.goals or 0, assists=c.st.assists or 0, cs=c.st.cs or 0,
            apps=c.st.apps or 0, avg=c.st.avg or 0, is_u=c.is_u, score=sc
        }
        bdor_final_pool[#bdor_final_pool + 1] = item
        if not best_bdor or sc > best_bdor.score then
            best_bdor = item
        end
        if not best_pos[c.grp] or sc > best_pos[c.grp].score then
            best_pos[c.grp] = { pid=c.pid, name=c.name, grp=c.grp, club=c.club, is_u=c.is_u, score=sc }
        end
    end
    table.sort(bdor_final_pool, function(a, b) return a.score > b.score end)

    local function queue_pending_ceremony(entry)
        STATE.pending_ceremonies = STATE.pending_ceremonies or {}
        STATE.pending_ceremonies[#STATE.pending_ceremonies + 1] = entry
    end

    if best_bdor and STATE.ledger[best_bdor.pid] then
        local nm = best_bdor.name
        local prev_rank = STATE.prev_ranks[best_bdor.pid] or 0
        queue_pending_ceremony({
            kind = "bdor", year = cur_date.year, rel_m = 9, rel_d = 22,
            pid = best_bdor.pid, name = nm, club = best_bdor.club, is_u = best_bdor.is_u,
            m1 = best_bdor.pos or "", m2 = best_bdor.goals or 0, m3 = best_bdor.assists or 0,
            m4 = best_bdor.cs or 0, m5 = prev_rank
        })
        for rk_i = 1, math.min(3, #bdor_final_pool) do
            local fp = bdor_final_pool[rk_i]
            queue_pending_ceremony({
                kind = "bdor_pod", year = cur_date.year, rel_m = 9, rel_d = 22,
                pid = fp.pid, name = fp.name, club = fp.club, is_u = fp.is_u,
                m1 = string.format("%d,%s,%d", rk_i, fp.pos or "", fp.age or 0),
                m2 = string.format("%d,0", fp.ovr or 0),
                m3 = string.format("%d,%d", fp.goals or 0, fp.assists or 0),
                m4 = string.format("%d,%d", fp.cs or 0, fp.apps or 0),
                m5 = string.format("%.2f,%.1f", fp.avg or 0, fp.score or 0)
            })
        end
        log_evo(string.format("Queued World Player of the Year %d (%s) for Sep 22 gala", cur_date.year, nm))
    end
    for _, w in pairs(lg_top_scorer) do
        if STATE.ledger[w.pid] then
            STATE.ledger[w.pid].ts_log = inc_title_log(STATE.ledger[w.pid].ts_log, w.league)
        end
    end
    for _, w in pairs(lg_top_assister) do
        if STATE.ledger[w.pid] then
            STATE.ledger[w.pid].ta_log = inc_title_log(STATE.ledger[w.pid].ta_log, w.league)
        end
    end
    for _, w in pairs(lg_poty) do
        if STATE.ledger[w.pid] then STATE.ledger[w.pid].poty_log = inc_title_log(STATE.ledger[w.pid].poty_log, w.league) end
        local nm = safe_player_name(w.pid)
        local stat_note = (w.pos == 0) and (w.cs .. " CS") or string.format("%dG / %dA", w.goals, w.assists)
        if w.is_u then
            log_manager_award(cur_date.year, w.club, "PLAYER_AWARD", w.league .. " Player of the Year", nm, w.pid, stat_note)
        end
        if w.is_u or w.is_user_lg then
            push_event(date_str, "AWARDS", w.is_u and "CLUB" or "WORLD", "LEAGUE AWARDS · TOUCHLINE SPORTS",
                string.format("%s PLAYER OF THE YEAR %d: %s takes the crown!", string.upper(w.league), cur_date.year, nm),
                string.format("%s (%s) is named %d %s Player of the Year after a standout campaign (%s).", nm, w.club, cur_date.year, w.league, stat_note))
        end
    end
    local function archive_award_winner(aw_id, yr, w_obj, w_name)
        STATE.ceremony_history = STATE.ceremony_history or {}
        local entry = {
            award = aw_id, year = yr, rank = 1,
            pid = w_obj.pid or 0, name = w_name or "Player", club = w_obj.club or "World Football",
            pos = w_obj.pos or "FWD", age = w_obj.age or 0, ovr = w_obj.ovr or 0,
            goals = w_obj.goals or 0, assists = w_obj.assists or 0, cs = w_obj.cs or 0,
            apps = w_obj.apps or 0, avg = w_obj.avg or 0, growth = w_obj.growth or 0,
            score = w_obj.score or 0, is_u = w_obj.is_u and true or false
        }
        local replaced = false
        for idx, ex in ipairs(STATE.ceremony_history) do
            if ex.award == aw_id and ex.year == yr and ex.rank == 1 then
                STATE.ceremony_history[idx] = entry; replaced = true; break
            end
        end
        if not replaced then STATE.ceremony_history[#STATE.ceremony_history + 1] = entry end
    end
    if best_boot and STATE.ledger[best_boot.pid] then
        local nm = safe_player_name(best_boot.pid)
        STATE.ledger[best_boot.pid].gboot = (STATE.ledger[best_boot.pid].gboot or 0) + 1
        archive_award_winner("boot", cur_date.year, best_boot, nm)
        if best_boot.is_u then log_manager_award(cur_date.year, best_boot.club, "PLAYER_AWARD", "Golden Boot", nm, best_boot.pid, best_boot.goals .. " Goals") end
        push_event(date_str, "AWARDS", best_boot.is_u and "CLUB" or "WORLD", "TOUCHLINE NEWS",
            string.format("GOLDEN BOOT %d: Clinical %s finishes top of the scoring charts", cur_date.year, nm),
            string.format("%s (%s) secures the %d Golden Boot after firing %d goals across the campaign.", nm, best_boot.club, cur_date.year, best_boot.goals))
    end
    if best_pmaker and STATE.ledger[best_pmaker.pid] then
        local nm = safe_player_name(best_pmaker.pid)
        STATE.ledger[best_pmaker.pid].pmaker = (STATE.ledger[best_pmaker.pid].pmaker or 0) + 1
        archive_award_winner("pmaker", cur_date.year, best_pmaker, nm)
        if best_pmaker.is_u then log_manager_award(cur_date.year, best_pmaker.club, "PLAYER_AWARD", "Playmaker Award", nm, best_pmaker.pid, best_pmaker.assists .. " Assists") end
        push_event(date_str, "AWARDS", best_pmaker.is_u and "CLUB" or "WORLD", "THE PITCHSIDE",
            string.format("PLAYMAKER AWARD %d: %s crowned Europe's premier creator", cur_date.year, nm),
            string.format("Carving defences open all season, %s (%s) takes home the %d Playmaker Award with %d assists.", nm, best_pmaker.club, cur_date.year, best_pmaker.assists))
    end
    if best_glove and STATE.ledger[best_glove.pid] then
        local nm = safe_player_name(best_glove.pid)
        STATE.ledger[best_glove.pid].gglove = (STATE.ledger[best_glove.pid].gglove or 0) + 1
        archive_award_winner("glove", cur_date.year, best_glove, nm)
        if best_glove.is_u then log_manager_award(cur_date.year, best_glove.club, "PLAYER_AWARD", "Golden Glove", nm, best_glove.pid, best_glove.cs .. " Clean Sheets") end
        push_event(date_str, "AWARDS", best_glove.is_u and "CLUB" or "WORLD", "MATCHDAY STUDIO",
            string.format("GOLDEN GLOVE %d: Imperious %s takes top goalkeeper honour", cur_date.year, nm),
            string.format("%s (%s) locks down the %d Golden Glove after posting %d clean sheets between the sticks.", nm, best_glove.club, cur_date.year, best_glove.cs))
    end
    if best_gboy and STATE.ledger[best_gboy.pid] then
        local nm = safe_player_name(best_gboy.pid)
        queue_pending_ceremony({
            kind = "gboy", year = cur_date.year, rel_m = 11, rel_d = 20,
            pid = best_gboy.pid, name = nm, club = best_gboy.club, is_u = best_gboy.is_u,
            m1 = best_gboy.age or 0, m2 = best_gboy.goals or 0, m3 = best_gboy.assists or 0,
            m4 = best_gboy.cs or 0, m5 = best_gboy.pos or ""
        })
        table.sort(gboy_pool, function(a, b) return a.score > b.score end)
        for rk_i = 1, math.min(3, #gboy_pool) do
            local gp = gboy_pool[rk_i]
            queue_pending_ceremony({
                kind = "gboy_pod", year = cur_date.year, rel_m = 11, rel_d = 20,
                pid = gp.pid, name = gp.name, club = gp.club, is_u = gp.is_u,
                m1 = string.format("%d,%s,%d", rk_i, gp.pos or "U21", gp.age or 0),
                m2 = string.format("%d,%d", gp.ovr or 0, gp.growth or 0),
                m3 = string.format("%d,%d", gp.goals or 0, gp.assists or 0),
                m4 = string.format("%d,%d", gp.cs or 0, gp.apps or 0),
                m5 = string.format("%.2f,%.1f", gp.avg or 0, gp.score or 0)
            })
        end
        log_evo(string.format("Queued Best U21 Player %d (%s) for Nov 20 gala", cur_date.year, nm))
    end
    if best_breakout and STATE.ledger[best_breakout.pid] then
        local nm = safe_player_name(best_breakout.pid)
        STATE.ledger[best_breakout.pid].breakout = (STATE.ledger[best_breakout.pid].breakout or 0) + 1
        archive_award_winner("breakout", cur_date.year, best_breakout, nm)
        if best_breakout.is_u then log_manager_award(cur_date.year, best_breakout.club, "PLAYER_AWARD", "Breakout Star", nm, best_breakout.pid, string.format("+%d OVR", best_breakout.growth or 0)) end
        push_event(date_str, "AWARDS", best_breakout.is_u and "CLUB" or "WORLD", "THE PITCHSIDE",
            string.format("BREAKOUT STAR %d: %s takes world football by storm", cur_date.year, nm),
            string.format("Delivering a sensational breakthrough campaign for %s, %s is voted Breakout Player of the Year.", best_breakout.club, nm))
    end

    local xi_queued = 0
    for grp, info in pairs(best_pos) do
        if STATE.ledger[info.pid] then
            queue_pending_ceremony({
                kind = "worldxi_pos", year = cur_date.year, rel_m = 12, rel_d = 16,
                pid = info.pid, name = info.name, club = info.club, is_u = info.is_u,
                m1 = grp, m2 = 0, m3 = 0, m4 = 0, m5 = 0
            })
            xi_queued = xi_queued + 1
        end
    end

    -- Snapshot full 11-man 3-4-3 World XI (3 FWD · 4 MID · 3 DEF · 1 GK) for Dec 16 gala & year archive
    local scored_xi = {}
    for _, c in ipairs(candidates) do
        scored_xi[#scored_xi + 1] = { c = c, score = compute_bdor_score(c, ctx, true) }
    end
    table.sort(scored_xi, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return (a.c.ovr or 0) > (b.c.ovr or 0)
    end)
    local bdo_rank_by_pid = {}
    for idx, item in ipairs(scored_xi) do
        if idx <= 15 then bdo_rank_by_pid[item.c.pid] = idx end
    end
    local xi_used = {}
    local function pick_xi(pred, limit)
        local out = {}
        for _, item in ipairs(scored_xi) do
            if #out >= limit then break end
            local c = item.c
            if not xi_used[c.pid] and pred(c) then
                xi_used[c.pid] = true
                out[#out + 1] = c
            end
        end
        return out
    end
    local xi_gk  = pick_xi(function(c) return c.grp == "GK" end, 1)
    local xi_cbs = pick_xi(function(c) return c.grp == "CB" end, 1)
    local xi_fbs = pick_xi(function(c) return c.grp == "Fullback" end, 2)
    local xi_def = {}
    if #xi_fbs >= 2 and #xi_cbs >= 1 then
        xi_def = { xi_fbs[1], xi_cbs[1], xi_fbs[2] }
    else
        for _, x in ipairs(xi_cbs) do xi_def[#xi_def + 1] = x end
        for _, x in ipairs(xi_fbs) do xi_def[#xi_def + 1] = x end
    end
    if #xi_def < 3 then
        for _, x in ipairs(pick_xi(function(c) return c.grp == "CB" or c.grp == "Fullback" end, 3 - #xi_def)) do
            xi_def[#xi_def + 1] = x
        end
    end
    local xi_mid = pick_xi(function(c) return c.grp == "Midfielder" or c.grp == "CAM" end, 4)
    local xi_fwd = pick_xi(function(c) return c.grp == "Striker" or c.grp == "Winger" end, 3)

    local full_xi_rows = {
        { row = "FWD", list = xi_fwd },
        { row = "MID", list = xi_mid },
        { row = "DEF", list = xi_def },
        { row = "GK",  list = xi_gk  }
    }
    local slot_idx = 0
    for _, grp_pack in ipairs(full_xi_rows) do
        for _, c in ipairs(grp_pack.list) do
            slot_idx = slot_idx + 1
            local st = c.st or {}
            local rk = bdo_rank_by_pid[c.pid] or 0
            queue_pending_ceremony({
                kind = "worldxi_slot", year = cur_date.year, rel_m = 12, rel_d = 16,
                pid = c.pid, name = c.name, club = c.club, is_u = c.is_u,
                m1 = grp_pack.row .. "," .. (c.grp or grp_pack.row),
                m2 = tostring(c.ovr or 0),
                m3 = tostring(grp_pack.row == "GK" and (st.cs or 0) or (st.goals or 0)),
                m4 = tostring(st.assists or 0),
                m5 = string.format("%.1f,%d,%d", st.avg or 0, rk, slot_idx)
            })
        end
    end
    if xi_queued > 0 or slot_idx > 0 then
        log_evo(string.format("Queued World XI %d (%d positions, %d full XI slots) for Dec 16 gala", cur_date.year, xi_queued, slot_idx))
    end

    if type(update_career_records_and_milestones) == "function" then update_career_records_and_milestones(cur_date, sstats) end
    if type(update_and_promote_retired_managers) == "function" then
        pcall(update_and_promote_retired_managers, cur_date, club_league, club_rank, club_prestige, champs, cup_champs, user_tid, get_tname)
    end
    if type(save_pending_ceremonies) == "function" then save_pending_ceremonies() end
    if type(save_ceremony_history) == "function" then save_ceremony_history() end
    run_veteran_iq(cur_date, true, sstats, bdo_rank_by_pid)
    save_ovr_history(); save_watchlist(); save_ledger()
    trim_events_file()
    run_dynamic_playstyles(cur_date)
    export_world_wiki_and_power_ranking(cur_date, true, false)
    log_evo(string.format("June 28 complete | pot_up=%d | pot_down=%d | hof=%d", pot_up, pot_down, retiring_captured))
end

-- ---- LEGENDS ON THE TOUCHLINE (RETIRED PLAYER MANAGERS) ----
local function load_retired_managers()
    local list = {}
    local f = io.open(CFG.DATA_DIR .. "retired_managers.txt", "r")
    if f then
        for line in f:lines() do
            local p = {}
            for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
            local pid = tonumber(p[1]) or 0
            if pid > 0 then
                list[#list + 1] = {
                    pid = pid, name = p[2] or "Legend", club_id = tonumber(p[3]) or 0, club = p[4] or "Free Agent",
                    rep = tonumber(p[5]) or 3, archetype = p[6] or "Possession Tactician",
                    start_year = tonumber(p[7]) or 0, seasons = tonumber(p[8]) or 1,
                    trophies = tonumber(p[9]) or 0, last_pos = tonumber(p[10]) or 0, history = p[11] or ""
                }
            end
        end
        f:close()
    end
    return list
end

local function save_retired_managers(list)
    local buf = {}
    for _, m in ipairs(list or {}) do
        buf[#buf + 1] = string.format("%d|%s|%d|%s|%d|%s|%d|%d|%d|%d|%s",
            m.pid or 0, clean_str(m.name or ""), m.club_id or 0, clean_str(m.club or ""),
            m.rep or 3, clean_str(m.archetype or ""), m.start_year or 0, m.seasons or 1,
            m.trophies or 0, m.last_pos or 0, clean_str(m.history or ""))
    end
    atomic_write(CFG.DATA_DIR .. "retired_managers.txt", table.concat(buf, "\n"))
end

local function manager_archetype_for_pos(pos)
    local grp = pos_group(pos or 14)
    if grp == "GK" then return "Defensive Organizer"
    elseif grp == "CB" or grp == "Fullback" then return "Defensive Pragmatist"
    elseif grp == "Winger" or grp == "Striker" then return "Attacking Press"
    else return "Possession Tactician" end
end

local function rep_label(rep)
    if rep >= 5 then return "Iconic Boss"
    elseif rep == 4 then return "World-Class"
    elseif rep == 3 then return "Elite"
    else return "Rising" end
end

function update_and_promote_retired_managers(cur_date, club_league, club_rank, club_prestige, champs, cup_champs, user_tid, get_tname)
    local managers = load_retired_managers()
    local existing_pids, occupied_cids = {}, {}
    for _, m in ipairs(managers) do
        existing_pids[m.pid] = true
        if (m.club_id or 0) > 0 then occupied_cids[m.club_id] = true end
    end
    local date_str = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)

    -- 1. Advance existing legend managers using their club's real in-game finish
    for _, m in ipairs(managers) do
        local cid = m.club_id or 0
        local rk = (cid > 0 and club_rank[cid]) or 0
        local won_lg = (cid > 0 and champs[cid] ~= nil)
        local won_cup = (cid > 0 and cup_champs[cid] ~= nil and #cup_champs[cid] > 0)
        m.seasons = (m.seasons or 0) + 1
        if rk > 0 then m.last_pos = rk end
        if won_lg then m.trophies = (m.trophies or 0) + 1 end
        if won_cup then m.trophies = (m.trophies or 0) + #cup_champs[cid] end

        local prest = (cid > 0 and club_prestige[cid]) or 14
        if won_lg or won_cup or (rk > 0 and rk <= 4) then
            m.rep = math.min(5, (m.rep or 3) + 1)
        elseif rk >= 14 and prest >= 14 then
            m.rep = math.max(2, (m.rep or 3) - 1)
        end

        -- Fast climb to top clubs: Elite+ (rep >= 3) at a non-giant club can earn a move to an underperforming giant
        if (m.rep or 3) >= 3 and prest < 17 and (won_lg or won_cup or (rk > 0 and rk <= 6) or m.seasons >= 2) then
            local target_tid, target_prest = 0, 0
            for t_id, p_val in pairs(club_prestige or {}) do
                local trk = club_rank[t_id] or 0
                if t_id ~= user_tid and not occupied_cids[t_id] and club_league[t_id] and p_val >= 17 and trk >= 5 then
                    if p_val > target_prest or (p_val == target_prest and trk > (club_rank[target_tid] or 0)) then
                        target_tid, target_prest = t_id, p_val
                    end
                end
            end
            if target_tid > 0 then
                occupied_cids[cid] = nil
                occupied_cids[target_tid] = true
                local old_club = m.club
                local new_club = get_tname(target_tid)
                m.club_id = target_tid; m.club = new_club; m.seasons = 1
                m.history = (m.history and m.history ~= "") and (m.history .. "," .. new_club) or new_club
                push_event(date_str, "MANAGER", "WORLD", "THE PITCHSIDE",
                    string.format("BIG MOVE! %s appointed head coach of %s!", m.name, new_club),
                    string.format("After impressing at %s (%s reputation), %s steps up to take the reins at %s following their disappointing finish.", old_club, rep_label(m.rep), m.name, new_club))
                log_evo(string.format("MANAGER PROMOTED: %s (%s -> %s, rep=%d)", m.name, old_club, new_club, m.rep))
            end
        end
    end

    -- 2. Promote newly retiring legends (captured on June 28 in STATE.watchlist) straight in at Elite (3) or World-Class (4)
    local small_pool = {}
    for t_id, p_val in pairs(club_prestige or {}) do
        if t_id ~= user_tid and not occupied_cids[t_id] and club_league[t_id] and p_val >= 10 and p_val <= 15 then
            small_pool[#small_pool + 1] = t_id
        end
    end

    local added = 0
    for _, w in ipairs(STATE.watchlist or {}) do
        local pid = tonumber(w.pid) or 0
        local led = pid > 0 and STATE.ledger and STATE.ledger[pid] or nil
        local peak = math.max(tonumber(w.peak) or 0, led and (led.peak or 0) or 0)
        local titles = led and (led.titles or 0) or 0
        local bdor = led and (led.bdor or 0) or 0
        if pid > 0 and not existing_pids[pid] and (peak >= 85 or titles >= 3 or bdor >= 1) and #small_pool > 0 then
            local pick_idx = math.random(1, #small_pool)
            local start_tid = small_pool[pick_idx]
            table.remove(small_pool, pick_idx)
            occupied_cids[start_tid] = true
            existing_pids[pid] = true

            local start_club = get_tname(start_tid)
            local start_rep = (peak >= 90 or bdor >= 1 or titles >= 8) and 4 or 3 -- World-Class (4) or Elite (3)
            local nm = safe_player_name(pid)
            local arch = manager_archetype_for_pos(w.pos)
            managers[#managers + 1] = {
                pid = pid, name = nm, club_id = start_tid, club = start_club,
                rep = start_rep, archetype = arch, start_year = cur_date.year,
                seasons = 1, trophies = 0, last_pos = club_rank[start_tid] or 0, history = start_club
            }
            push_event(date_str, "MANAGER", "WORLD", "TOUCHLINE BREAKING",
                string.format("TOUCHLINE DEBUT: %s named head coach of %s!", nm, start_club),
                string.format("Fresh off retiring as a player, %s begins life in the dugout at %s with an %s reputation and a %s philosophy.", nm, start_club, rep_label(start_rep), arch))
            added = added + 1
        end
    end

    save_retired_managers(managers)
    if added > 0 then
        log_evo(string.format("Retired legends turned managers: +%d new (total=%d)", added, #managers))
    end
end

-- ---- JULY 1 HEIRS (EXACT BIRTH MONTH/DAY MATCH + RESTART-SAFE) ----
local function rename_player_safe(pid, first, last, jersey)
    if not last or last == "" then return false end
    local ok_t, epn = pcall(LE.db.GetTable, LE.db, "editedplayernames")
    if not ok_t or not epn then return false end
    local full = (first and first ~= "") and (first .. " " .. last) or last
    local rec = epn:GetFirstRecord()
    while rec > 0 do
        local ok_p, cur_pid = pcall(epn.GetRecordFieldValue, epn, rec, "playerid")
        if ok_p and cur_pid == pid then
            if first and first ~= "" then pcall(epn.SetRecordFieldValue, epn, rec, "firstname", first) end
            pcall(epn.SetRecordFieldValue, epn, rec, "surname", last)
            -- Leave commonname empty so EA match HUD displays surname only (e.g. 'Messi', 'Ronaldo Jr.')
            pcall(epn.SetRecordFieldValue, epn, rec, "commonname", "")
            pcall(epn.SetRecordFieldValue, epn, rec, "playerjerseyname", (jersey and jersey ~= "") and jersey or last)
            if not STATE.edited_names then STATE.edited_names = {} end
            STATE.edited_names[pid] = clean_str(full)
            return true
        end
        rec = epn:GetNextValidRecord()
    end
    local ok_ins = pcall(InsertDBTableRow, "editedplayernames", {
        playerid=pid, firstname=(first or ""), surname=last, commonname="",
        playerjerseyname=((jersey and jersey ~= "") and jersey or last)
    })
    if ok_ins then
        if not STATE.edited_names then STATE.edited_names = {} end
        STATE.edited_names[pid] = clean_str(full)
    end
    return ok_ins
end

local function pos_in_csv(pos, csv)
    if not csv or csv == "" then return false end
    for tok in string.gmatch(csv, "(%d+)") do
        if tonumber(tok) == pos then return true end
    end
    return false
end

local function run_july_1_heirs(cur_date)
    if #STATE.watchlist == 0 then return end
    if not STATE.legacy_heir_pids then load_legacy_heirs() end
    local tbl = LE.db:GetTable("players")
    local first_rec = tbl:GetFirstRecord()
    if first_rec <= 0 then return end
    local v             = get_valid_cols("players", tbl, first_rec, PLAYER_COLS)
    local user_ids      = to_id_set(GetUserSeniorTeamPlayerIDs())
    local target_gender = get_career_gender(tbl, v, user_ids)
    local rec, transformed = tbl:GetFirstRecord(), 0
    local date_str = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)
    math.randomseed(cur_date.year * 997 + 701)

    local new_regens = {}
    local handsome_pool = { by_nsh = {}, by_ns = {}, by_sh = {}, by_skin = {}, _all = {} }
    local used_head_assets = {}
    while rec > 0 do
        local pid   = fast_get(tbl, rec, v, "playerid", 0)
        local bday  = fast_get(tbl, rec, v, "birthdate", 0)
        local g     = fast_get(tbl, rec, v, "gender", 0)
        local p_age = get_age(bday, cur_date)
        if pid > 0 and g == target_gender then
            local ovr = fast_get(tbl, rec, v, "overallrating", 0)
            -- Collect real 3D face scans (headclasscode == 0) from lesser-known young players (OVR 58-74)
            if pid < 400000 and p_age >= 17 and p_age <= 25 and ovr >= 58 and ovr <= 74 and v.headassetid then
                local hc = fast_get(tbl, rec, v, "headclasscode", -1)
                local ha = fast_get(tbl, rec, v, "headassetid", 0)
                if hc == 0 and ha > 0 then
                    local nat  = fast_get(tbl, rec, v, "nationality", -1)
                    local skin = fast_get(tbl, rec, v, "skintonecode", -1)
                    local hair = fast_get(tbl, rec, v, "haircolorcode", -1)
                    local tpl  = { headassetid = ha, nat = nat, skintonecode = skin, haircolorcode = hair }
                    if skin >= 1 then
                        if not handsome_pool.by_skin[skin] then handsome_pool.by_skin[skin] = {} end
                        handsome_pool.by_skin[skin][#handsome_pool.by_skin[skin] + 1] = tpl
                        if hair >= 0 and hair <= 9 then
                            local k = skin .. ":" .. hair
                            if not handsome_pool.by_sh[k] then handsome_pool.by_sh[k] = {} end
                            handsome_pool.by_sh[k][#handsome_pool.by_sh[k] + 1] = tpl
                        end
                        if nat > 0 then
                            local kn = nat .. ":" .. skin
                            if not handsome_pool.by_ns[kn] then handsome_pool.by_ns[kn] = {} end
                            handsome_pool.by_ns[kn][#handsome_pool.by_ns[kn] + 1] = tpl
                            if hair >= 0 and hair <= 9 then
                                local knh = nat .. ":" .. skin .. ":" .. hair
                                if not handsome_pool.by_nsh[knh] then handsome_pool.by_nsh[knh] = {} end
                                handsome_pool.by_nsh[knh][#handsome_pool.by_nsh[knh] + 1] = tpl
                            end
                        end
                    end
                    handsome_pool._all[#handsome_pool._all + 1] = tpl
                end
            end
            local is_already_heir = STATE.legacy_heir_pids and STATE.legacy_heir_pids[pid]
            local is_regen_pid = (pid >= 400000)
            local is_existing = STATE.known_ids[pid] or (STATE.ledger[pid] ~= nil)
            if not is_already_heir and p_age <= 22 and (is_regen_pid or not is_existing) then
                new_regens[#new_regens + 1] = {
                    rec = rec, pid = pid, bday = bday,
                    nat = fast_get(tbl, rec, v, "nationality", -1),
                    pos = fast_get(tbl, rec, v, "preferredposition1", -1),
                    pot = fast_get(tbl, rec, v, "potential", 0),
                    ovr = ovr,
                    dob = get_dob(bday)
                }
            end
        end
        rec = tbl:GetNextValidRecord()
    end

    local function apply_heir_transform(c, w)
        if not CFG.DRY_RUN then
            if v.potential then tbl:SetRecordFieldValue(c.rec, "potential", math.floor(w.peak)) end
            if v.preferredfoot then tbl:SetRecordFieldValue(c.rec, "preferredfoot", math.floor(w.foot)) end
            if v.skillmoves then tbl:SetRecordFieldValue(c.rec, "skillmoves", math.floor(math.max(3, w.sm))) end
            if v.weakfootabilitytypecode then tbl:SetRecordFieldValue(c.rec, "weakfootabilitytypecode", math.floor(math.max(3, w.wf))) end
            if w.trait1 > 0 and v.trait1 then tbl:SetRecordFieldValue(c.rec, "trait1", math.floor(w.trait1)) end
            if w.trait2 > 0 and v.trait2 then tbl:SetRecordFieldValue(c.rec, "trait2", math.floor(w.trait2)) end
            if w.target_age and w.target_age >= 16 and v.birthdate then
                tbl:SetRecordFieldValue(c.rec, "birthdate", math.floor(shift_bday_to_age(c.bday, cur_date, w.target_age)))
            end
            if w.height and w.height >= 155 and v.height then
                tbl:SetRecordFieldValue(c.rec, "height", math.floor(math.max(155, math.min(206, w.height + math.random(-2, 2)))))
            end
            if w.weight and w.weight >= 55 and v.weight then
                tbl:SetRecordFieldValue(c.rec, "weight", math.floor(math.max(55, math.min(105, w.weight - math.random(4, 8)))))
            end
            if w.bodytype and w.bodytype > 0 and v.bodytypecode then
                tbl:SetRecordFieldValue(c.rec, "bodytypecode", math.floor(w.bodytype))
            end
            local eff_age = (w.target_age and w.target_age >= 16) and w.target_age or get_age(c.bday, cur_date)
            local eff_nat = (w.nat and w.nat > 0) and w.nat or c.nat
            apply_face_dna(tbl, c.rec, v, (w.is_son and w.dna) or "", eff_age, handsome_pool, used_head_assets, eff_nat)

            local ea_name = safe_player_name(c.pid)
            local ea_first, _ = split_name(ea_name)
            local display_name = ea_name

            if w.is_son and w.last ~= "" then
                local use_first = (w.first ~= "") and w.first or ea_first
                if use_first == "" then
                    use_first = (ea_name ~= "" and ea_name ~= w.last and not ea_name:find(" "))
                        and ea_name or SON_FALLBACK_FIRST[(c.pid % #SON_FALLBACK_FIRST) + 1]
                end
                rename_player_safe(c.pid, use_first, w.last, w.jersey ~= "" and w.jersey or w.last)
                display_name = use_first .. " " .. w.last
                if w.match_mode == "sibling" and (w.spawn_year or 0) > 0 then
                    push_event(date_str, "HEIR", "WORLD", "SCOUTING NETWORK · TOUCHLINE SPORTS",
                        string.format("FAMILY DYNASTY: Teenage wildcard %s breaks through to follow %s's footsteps", display_name, w.orig_name),
                        string.format("Another chapter opens for the %s name. At just 16, %s has broken into senior football as an intriguing wildcard prospect looking to carve out his own legacy alongside %s.",
                            w.last, display_name, w.orig_name))
                else
                    push_event(date_str, "HEIR", "WORLD", "SCOUTING NETWORK · TOUCHLINE SPORTS",
                        string.format("SON OF A LEGEND: %s breaks through to carry his father's legacy", display_name),
                        string.format("Football's famous bloodline continues. %s, son of Hall of Famer %s, has surfaced in senior football showing the unmistakable frame, balance, and natural instincts of his father.",
                            display_name, w.orig_name))
                end
            else
                push_event(date_str, "HEIR", "WORLD", "SCOUTING NETWORK",
                    string.format("GENERATIONAL SUCCESSOR: Teen prodigy %s draws comparisons to %s", display_name, w.orig_name),
                    string.format("Scouts across Europe are buzzing over %s, a teenage prodigy whose natural frame, movement, and flair have drawn immediate comparisons to the recently retired %s.",
                        display_name, w.orig_name))
            end
            log_legacy_heir(c.pid, display_name, w.orig_pid or 0, w.orig_name, w.is_son, cur_date.year, w.peak)
        end
        w.matched = true; transformed = transformed + 1
    end

    local claimed = {}
    -- Pass 1: exact EA regens (DOB month/day + nationality + position)
    for _, c in ipairs(new_regens) do
        for _, w in ipairs(STATE.watchlist) do
            if not w.matched and (w.match_mode or "exact") ~= "sibling" and ((w.spawn_year or 0) == 0 or cur_date.year >= w.spawn_year) then
                local w_dob = get_dob(w.birthdate)
                if w_dob[2] == c.dob[2] and w_dob[3] == c.dob[3] and w.nationality == c.nat and w.pos == c.pos then
                    apply_heir_transform(c, w)
                    claimed[c.pid] = true
                    break
                end
            end
        end
    end
    -- Pass 1b: fallback for exact legends when EA shifted/randomized the regen DOB (pick highest-POT unclaimed generated regen of same nationality + position)
    for _, w in ipairs(STATE.watchlist) do
        if not w.matched and (w.match_mode or "exact") ~= "sibling" and ((w.spawn_year or 0) == 0 or cur_date.year >= w.spawn_year) then
            local best = nil
            for _, c in ipairs(new_regens) do
                if not claimed[c.pid] and c.pid >= 400000 and c.nat == w.nationality and c.pos == w.pos then
                    if not best or (c.pot > best.pot) or (c.pot == best.pot and c.ovr > best.ovr) then
                        best = c
                    end
                end
            end
            if best then
                apply_heir_transform(best, w)
                claimed[best.pid] = true
            end
        end
    end
    -- Pass 2: sibling / secondary heirs (adopt unclaimed same-nationality teenage regen in matching role)
    for _, w in ipairs(STATE.watchlist) do
        if not w.matched and w.match_mode == "sibling" and ((w.spawn_year or 0) == 0 or cur_date.year >= w.spawn_year) then
            local pick = nil
            for _, c in ipairs(new_regens) do
                if not claimed[c.pid] and c.nat == w.nationality and pos_in_csv(c.pos, w.pos_csv) then
                    pick = c; break
                end
            end
            if not pick then
                for _, c in ipairs(new_regens) do
                    if not claimed[c.pid] and c.nat == w.nationality and (w.pos == 0 or c.pos ~= 0) then
                        pick = c; break
                    end
                end
            end
            if pick then
                apply_heir_transform(pick, w)
                claimed[pick.pid] = true
            end
        end
    end

    save_watchlist()
    local remaining = {}
    for _, w in ipairs(STATE.watchlist) do
        if not w.matched then remaining[#remaining + 1] = w end
    end
    STATE.watchlist = remaining
    if transformed > 0 then
        export_world_wiki_and_power_ranking(cur_date, false, false)
    end
    log_evo(string.format("July 1 Heirs (%s) | transformed=%d | remaining=%d", date_str, transformed, #STATE.watchlist))
end

_G.FC26_RunHeirsNow = function()
    if not IsInCM() then return end
    run_july_1_heirs(GetCurrentDate())
end

-- ============================================================================
-- DAILY SQUAD INJURY & COMEBACK WATCHER (Feeds auto_events.txt -> Supporter Pulse)
-- ============================================================================
local function load_active_injuries()
    STATE.active_injuries = {}
    local f = io.open(CFG.DATA_DIR .. "active_injuries.txt", "r")
    if not f then return end
    for line in f:lines() do
        local pid_s, nm = line:match("^(%d+)|(.*)$")
        if pid_s then STATE.active_injuries[tonumber(pid_s)] = nm end
    end
    f:close()
end

local function save_active_injuries()
    local lines = {}
    for pid, nm in pairs(STATE.active_injuries or {}) do
        lines[#lines + 1] = tostring(pid) .. "|" .. clean_str(nm)
    end
    atomic_write(CFG.DATA_DIR .. "active_injuries.txt", table.concat(lines, "\n") .. (#lines > 0 and "\n" or ""))
end

local function scan_user_injuries(cur_date)
    if type(GetUserSeniorTeamPlayerIDs) ~= "function" then return end
    local ok_ids, pids = pcall(GetUserSeniorTeamPlayerIDs)
    if not ok_ids or type(pids) ~= "table" then return end

    local squad_set = {}
    for _, pid in pairs(pids) do
        local n = tonumber(pid)
        if n and n > 0 then squad_set[n] = true end
    end

    local inj_name = "career_injuries"
    local ok_t, inj_tbl = pcall(function() return LE.db:GetTable("career_injuries") end)
    if not ok_t or not inj_tbl then
        inj_name = "injuries"
        ok_t, inj_tbl = pcall(function() return LE.db:GetTable("injuries") end)
    end
    if not ok_t or not inj_tbl then
        if not STATE.inj_diag_logged then
            STATE.inj_diag_logged = true
            log_evo("Injury scan: no career_injuries/injuries table found in Live Editor DB")
        end
        return
    end

    local cur_inj, total_rows, pid_col_ok = {}, 0, false
    local rec = inj_tbl:GetFirstRecord()
    while rec and rec > 0 do
        total_rows = total_rows + 1
        local ok_p, pid_v = pcall(inj_tbl.GetRecordFieldValue, inj_tbl, rec, "playerid")
        if ok_p and pid_v ~= nil then pid_col_ok = true end
        local pid = tonumber(pid_v)
        if ok_p and pid and squad_set[pid] then
            local nm = (type(safe_player_name) == "function" and safe_player_name(pid))
                or (type(GetPlayerName) == "function" and select(2, pcall(GetPlayerName, pid)))
                or ("Player_" .. tostring(pid))
            local sev_ok, sev = pcall(inj_tbl.GetRecordFieldValue, inj_tbl, rec, "severity")
            cur_inj[pid] = { name = tostring(nm or ("Player_" .. pid)), sev = sev_ok and tonumber(sev) or 0 }
        end
        rec = inj_tbl:GetNextValidRecord()
    end

    if not STATE.inj_diag_logged then
        STATE.inj_diag_logged = true
        local c_cnt = 0
        for _ in pairs(cur_inj) do c_cnt = c_cnt + 1 end
        log_evo(string.format("Injury scan OK | table=%s | rows=%d | pid_col=%s | squad_injured=%d",
            inj_name, total_rows, tostring(pid_col_ok), c_cnt))
    end
    STATE.active_injuries = STATE.active_injuries or {}
    local ds = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)
    local changed = false

    for pid, info in pairs(cur_inj) do
        if not STATE.active_injuries[pid] then
            STATE.active_injuries[pid] = info.name
            changed = true
            local tag = (info.sev and info.sev >= 3) and "MAJOR INJURY BLOW" or "INJURY BLOW"
            push_event(ds, "INJURY", "CLUB", "CLUB MEDICAL DESK",
                tag .. ": " .. info.name .. " sidelined",
                info.name .. " has entered the treatment room after picking up an injury.")
        end
    end

    for pid, nm in pairs(STATE.active_injuries) do
        if not cur_inj[pid] then
            STATE.active_injuries[pid] = nil
            changed = true
            push_event(ds, "INJURY", "CLUB", "CLUB MEDICAL DESK",
                "FITNESS BOOST: " .. nm .. " cleared to return",
                nm .. " has recovered from injury and returned to full squad availability.")
        end
    end

    if changed then save_active_injuries() end
end
_G.FC26_WORLDEVO_VER = CFG.VERSION
_G.FC26_WorldEvo_ManualSync = function()
    if not IsInCM() then MessageBox("World Evolution v5.1.11", "Load a Manager Career save first!"); return end
    local t0 = os.clock()
    local d  = GetCurrentDate()
    run_veteran_iq(d, false)
    local ps_count = run_dynamic_playstyles(d)
    local wiki_count, stats_active, top_bdor = export_world_wiki_and_power_ranking(d, true, true)
    pcall(scan_user_injuries, d)
    local dt = os.clock() - t0
    MessageBox("Autopilot Suite v5.1.11 Synced",
        string.format("Synced cleanly in %.2fs!\n\n* Male Database Indexed: %d players\n* Live Season Stats Decoded: %d players\n* TFL PlayStyles Synced: %d players\n* World Player of the Year #1 Leader: %s\n\nSave your career in-game to keep changes.", dt, wiki_count, stats_active, ps_count, top_bdor))
end

-- FC26_FAST_DAILY_ARCH_V52: ~5ms daily user-squad + live-cup scanner (keeps 18k wiki on 1st/15th)
local function load_user_roster_meta()
    STATE.user_roster_meta = {}
    local f = io.open(CFG.DATA_DIR .. "global_wiki_index.txt", "r")
    if not f then return end
    for line in f:lines() do
        if line:find("|1|", 1, true) then
            local p = {}
            for tok in (line .. "|"):gmatch("([^|]*)|") do
                p[#p + 1] = tok
                if #p >= 8 then break end
            end
            if p[7] == "1" then
                local pid = tonumber(p[1]) or 0
                if pid > 0 then
                    STATE.user_roster_meta[pid] = {
                        name = p[2] or "",
                        ovr  = tonumber(p[3]) or 75,
                        pos  = tonumber(p[6]) or 14,
                        club = p[8] or ""
                    }
                end
            end
        end
    end
    f:close()
end

local function safe_tname_fast(tid)
    if type(GetTeamName) == "function" and tid and tid > 0 then
        local ok, nm = pcall(GetTeamName, tid)
        if ok and nm and nm ~= "" then return nm end
    end
    return "Your Club"
end

local function scan_user_match_reactions(cur_date, silent_seed)
    if not cur_date then return 0, 0 end
    local user_tid = 0
    if type(GetUserTeamID) == "function" then
        local ok, tid = pcall(GetUserTeamID)
        if ok and tonumber(tid) and tonumber(tid) > 0 then user_tid = tonumber(tid) end
    end
    if user_tid <= 0 then return 0, 0 end

    local ds   = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)
    local cnm  = safe_tname_fast(user_tid)
    if not STATE.user_roster_meta or next(STATE.user_roster_meta) == nil then STATE.user_pids_cache = nil; load_user_roster_meta() end
    STATE.match_snap = STATE.match_snap or {}

    -- Cached user squad PIDs (refreshes on save load, club switch, or 1st/15th)
    local user_pids = STATE.user_pids_cache
    if not user_pids or STATE.user_pids_tid ~= user_tid then
        user_pids = {}
        local ok_tp, tp = pcall(LE.db.GetTable, LE.db, "teamplayerlinks")
        if ok_tp and tp then
            local rec = tp:GetFirstRecord()
            local v = (rec and rec > 0) and get_valid_cols("teamplayerlinks", tp, rec, { "playerid", "teamid" }) or nil
            if v and v.teamid and v.playerid then
                while rec and rec > 0 do
                    local tid = tonumber(tp:GetRecordFieldValue(rec, "teamid")) or 0
                    if tid == user_tid then
                        local pid = tonumber(tp:GetRecordFieldValue(rec, "playerid")) or 0
                        if pid > 0 then user_pids[pid] = true end
                    end
                    rec = tp:GetNextValidRecord()
                end
            end
        end
        for pid in pairs(STATE.user_roster_meta) do user_pids[pid] = true end
        STATE.user_pids_cache = user_pids
        STATE.user_pids_tid   = user_tid
    end

    -- Targeted O(1) user-only stat reader (avoids parsing 6,300+ non-user players)
    local stats_map = {}
    if type(GetPlayersStats) == "function" then
        local ok_st, all_stats = pcall(GetPlayersStats)
        if ok_st and type(all_stats) == "table" then
            local hits = 0
            for pid in pairs(user_pids) do
                local v = all_stats[pid] or all_stats[tostring(pid)]
                if type(v) == "table" then
                    hits = hits + 1
                    if v.app ~= nil or v.goals ~= nil or v.assists ~= nil or v.avg ~= nil or v.clean_sheets ~= nil then
                        add_stat_entry(stats_map, pid, v)
                    else
                        for _, sub in pairs(v) do
                            if type(sub) == "table" then add_stat_entry(stats_map, pid, sub) end
                        end
                    end
                end
            end
            if hits == 0 then
                for k, v in pairs(all_stats) do
                    if type(v) == "table" then
                        local pid = tonumber(v.playerid or v.player_id or k) or 0
                        if user_pids[pid] then
                            if v.app ~= nil or v.goals ~= nil or v.assists ~= nil or v.avg ~= nil or v.clean_sheets ~= nil then
                                add_stat_entry(stats_map, pid, v)
                            else
                                for _, sub in pairs(v) do
                                    if type(sub) == "table" then add_stat_entry(stats_map, pid, sub) end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local checked, fired, dirty = 0, 0, false

    for pid in pairs(user_pids) do
        local st = stats_map[pid]
        if st then
            checked = checked + 1
            local g_now    = st.goals   or 0
            local a_now    = st.assists or 0
            local cs_now   = st.cs      or 0
            local apps_now = st.apps    or 0
            local prev     = STATE.match_snap[pid]

            if prev == nil then
                STATE.match_snap[pid] = { g = g_now, a = a_now, cs = cs_now, apps = apps_now }
                dirty = true
            elseif g_now < (prev.g or 0) or a_now < (prev.a or 0) or apps_now < (prev.apps or 0) then
                -- Season rollover detected: reset baseline quietly
                STATE.match_snap[pid] = { g = g_now, a = a_now, cs = cs_now, apps = apps_now }
                dirty = true
            else
                local dg    = g_now    - (prev.g or 0)
                local da    = a_now    - (prev.a or 0)
                local dcs   = cs_now   - (prev.cs or 0)
                local dapps = apps_now - (prev.apps or 0)
                if dg > 0 or da > 0 or dcs > 0 or dapps > 0 then
                    dirty = true
                    if not silent_seed then
                        local meta = STATE.user_roster_meta[pid]
                        local pnm  = (meta and meta.name ~= "") and meta.name or safe_player_name(pid)
                        local ovr  = (meta and meta.ovr) or 75
                        local pos  = (meta and meta.pos) or -1

                        if dg >= 5 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "TOUCHLINE BREAKING",
                                string.format("%s just dropped %d goals in a single match for %s", pnm, dg, cnm),
                                string.format("Unbelievable scenes as %s bags %d in one game to hit %d goals this season for %s.", pnm, dg, g_now, cnm))
                        elseif dg == 4 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "TOUCHLINE BREAKING",
                                string.format("%s hits 4 goals in a single game for %s", pnm, cnm),
                                string.format("A ruthless 4-goal clinic from %s lifts him to %d goals this campaign for %s.", pnm, g_now, cnm))
                        elseif dg == 3 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "TOUCHLINE BREAKING",
                                string.format("%s takes the match ball home with a hat-trick for %s", pnm, cnm),
                                string.format("Three clinical finishes from %s — up to %d goals on the season for %s.", pnm, g_now, cnm))
                        elseif dg >= 2 and da >= 1 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "MATCHNIGHT LIVE",
                                string.format("%s puts up %dG & %dA in a statement display for %s", pnm, dg, da, cnm),
                                string.format("Unplayable all game — %s moves onto %dG / %dA this season for %s.", pnm, g_now, a_now, cnm))
                        elseif dg == 2 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "MATCHDAY STUDIO",
                                string.format("%s bags a brace for %s", pnm, cnm),
                                string.format("Two sharp finishes from %s take him to %d goals this season.", pnm, g_now))
                        elseif da >= 3 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "MATCHNIGHT LIVE",
                                string.format("%s dishes out %d assists in one game for %s", pnm, da, cnm),
                                string.format("Seeing passes nobody else sees — %s is now up to %d assists for %s.", pnm, a_now, cnm))
                        elseif da == 2 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s drops 2 assists on matchday for %s", pnm, cnm),
                                string.format("Running the game on strings — %s moves to %d assists for %s.", pnm, a_now, cnm))
                        elseif dg == 1 and da >= 1 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s chips in with a goal and an assist for %s", pnm, cnm),
                                string.format("Proper baller shift from %s — now sitting on %dG / %dA this season.", pnm, g_now, a_now))
                        elseif pos == 0 and dcs >= 1 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s locks in another clean sheet for %s (%d CS)", pnm, cnm, cs_now),
                                string.format("Another shutout from %s — strikers aren't getting a sniff against %s.", pnm, cnm))
                        elseif dapps >= 1 and (prev.apps or 0) == 0 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s gets his first minutes of the season for %s", pnm, cnm),
                                string.format("First outing of the campaign for %s in %s colours.", pnm, cnm))
                        elseif dg == 1 and ovr >= 84 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s finds the net again for %s (%dG)", pnm, cnm, g_now),
                                string.format("Ice cold in front of goal — %s moves onto %d goals for %s.", pnm, g_now, cnm))
                        elseif da == 1 and ovr >= 86 then
                            fired = fired + 1
                            push_event(ds, "NEWS", "CLUB", "FAN PULSE",
                                string.format("%s threads another assist for %s (%dA)", pnm, cnm, a_now),
                                string.format("Pure filth on the ball — %s reaches %d assists this season for %s.", pnm, a_now, cnm))
                        end
                    end
                    STATE.match_snap[pid] = { g = g_now, a = a_now, cs = cs_now, apps = apps_now }
                end
            end
        end
    end

    if dirty then save_match_snap() end
    pcall(scan_live_cups, cur_date, ds, user_tid, safe_tname_fast)
    return checked, fired
end

_G.FC26_ScanUserMatchNow = function()
    if not IsInCM() then return 0, 0 end
    return scan_user_match_reactions(GetCurrentDate(), false)
end

local function get_mgr_games_sig()
    local ok_h, htbl = pcall(LE.db.GetTable, LE.db, "career_managerhistory")
    if not ok_h or not htbl then return "" end
    local first = htbl:GetFirstRecord()
    if not first or first <= 0 then return "" end
    local vh = get_valid_cols("career_managerhistory_sig", htbl, first, {
        "games_played", "wins", "draws", "losses", "goals_for", "goals_against",
        "leaguetrophies", "domesticcuptrophies", "continentalcuptrophies"
    })
    if not vh then return "" end
    local function hget(r, c)
        if not vh[c] then return 0 end
        return tonumber(htbl:GetRecordFieldValue(r, c)) or 0
    end
    local gp, w, d, l, gf, ga, lt, dct, cct = 0, 0, 0, 0, 0, 0, 0, 0, 0
    local r = htbl:GetFirstRecord()
    while r and r > 0 do
        gp  = gp  + hget(r, "games_played")
        w   = w   + hget(r, "wins")
        d   = d   + hget(r, "draws")
        l   = l   + hget(r, "losses")
        gf  = gf  + hget(r, "goals_for")
        ga  = ga  + hget(r, "goals_against")
        lt  = lt  + hget(r, "leaguetrophies")
        dct = dct + hget(r, "domesticcuptrophies")
        cct = cct + hget(r, "continentalcuptrophies")
        r = htbl:GetNextValidRecord()
    end
    return string.format("%d|%d|%d|%d|%d|%d|%d|%d|%d", gp, w, d, l, gf, ga, lt, dct, cct)
end

_G.FC26_WorldEvo_OnEvent = function(events_manager, event_id, event)
    if not IsInCM() then return end
    if event_id == ENUM_CM_EVENT_MSG_POST_LOAD_PREPARE then
        -- Sync active save profile from ROOT_DIR\active_save.txt
        local prof_changed, prof_name = refresh_profile_paths()
        local lf = io.open(CFG.DATA_DIR .. "career_ledger.txt", "r")
        if lf then lf:close() end
        if prof_changed or not lf then
            STATE.ledger = {}
            STATE.iq_floor = {}
            STATE.ovr_history = {}
            STATE.watchlist = {}
            STATE.prev_ranks = {}
            STATE.pending_ceremonies = {}
            STATE.world_xi_history = {}
            STATE.ceremony_history = {}
            STATE.known_ids = {}
            STATE.last_season_close_year = 0
            STATE.last_heirs_year = 0
            STATE.user_roster_meta = {}
            STATE.user_pids_cache = nil
            if lf then
                pcall(load_ledger)
                pcall(load_kv_tables)
                pcall(load_recent_events)
                pcall(load_active_injuries)
                pcall(load_match_snap)
                pcall(load_cup_snap)
                pcall(load_pending_ceremonies)
                pcall(load_world_xi_history)
                pcall(load_ceremony_history)
                log_evo("POST_LOAD_PREPARE: switched to profile '" .. prof_name .. "' -> reloaded STATE from disk")
            else
                log_evo("POST_LOAD_PREPARE: profile '" .. prof_name .. "' has no career_ledger.txt -> cleared in-memory STATE")
            end
        end
        local d = GetCurrentDate()
        local cur_tid = 0
        if type(GetUserTeamID) == "function" then
            local ok_t, tid_v = pcall(GetUserTeamID)
            if ok_t and tonumber(tid_v) and tonumber(tid_v) > 0 then cur_tid = tonumber(tid_v) end
        end
        local cur_club = safe_tname_fast(cur_tid)
        local cur_months = (d.year or 0) * 12 + (d.month or 0)

        -- Lightweight profile_meta.txt mismatch guard (prevents mixing Save B into Profile A)
        local meta_path = CFG.DATA_DIR .. "profile_meta.txt"
        local mf = io.open(meta_path, "r")
        local mismatch_msg = nil
        if mf and lf then
            local line = mf:read("*l") or ""
            mf:close()
            local mp = {}
            for tok in (line .. "|"):gmatch("([^|]*)|") do mp[#mp + 1] = tok end
            local saved_tid = tonumber(mp[1]) or 0
            local saved_y = tonumber(mp[2]) or 0
            local saved_m = tonumber(mp[3]) or 0
            local saved_club = mp[5] or "previous club"
            local saved_months = saved_y * 12 + saved_m
            if saved_months > 0 and cur_months > 0 then
                if (saved_tid > 0 and cur_tid > 0 and cur_tid ~= saved_tid and cur_months < saved_months - 1) then
                    mismatch_msg = string.format("Profile '%s' belongs to %s (%04d-%02d), but you loaded %s (%04d-%02d).\n\nSync PAUSED so Profile '%s' is not overwritten.\nSwitch Active Save in the dashboard and reload this save.", prof_name, saved_club, saved_y, saved_m, cur_club, d.year, d.month, prof_name)
                elseif cur_months < saved_months - 6 then
                    mismatch_msg = string.format("Profile '%s' is at %04d-%02d, but this save is at %04d-%02d (>6 months earlier).\n\nSync PAUSED to prevent accidental overwrite.\nSwitch Active Save in the dashboard and reload if this is a different save.", prof_name, saved_y, saved_m, d.year, d.month, prof_name)
                end
            end
        elseif mf then
            mf:close()
        end

        if mismatch_msg then
            STATE.profile_locked = true
            log_evo("PROFILE MISMATCH GUARD: " .. mismatch_msg:gsub("\n", " "))
            pcall(MessageBox, "FC26 Save Profile Mismatch", mismatch_msg)
            return
        end

        STATE.profile_locked = false
        pcall(atomic_write, meta_path, string.format("%d|%d|%d|%d|%s", cur_tid, d.year or 0, d.month or 0, d.day or 0, clean_str(cur_club)))

        STATE.last_date_int = d:ToInt()
        STATE.last_match_scan_day = STATE.last_date_int
        STATE.last_mgr_games_sig  = get_mgr_games_sig()
        export_world_wiki_and_power_ranking(d, true, false, false)
        STATE.user_pids_cache = nil; load_user_roster_meta()
        pcall(scan_user_match_reactions, d, true)
        pcall(check_international_cups, d, true)
        return
    end
    if STATE.profile_locked then return end
    if ENUM_CM_EVENT_MSG_USER_MATCH_COMPLETED and event_id == ENUM_CM_EVENT_MSG_USER_MATCH_COMPLETED then
        local d = GetCurrentDate()
        STATE.last_match_scan_day = d:ToInt()
        STATE.last_mgr_games_sig  = get_mgr_games_sig()
        local ch, fi = scan_user_match_reactions(d, false)
        log_evo(string.format("FAST MATCH HOOK (%04d-%02d-%02d): checked=%d fired=%d", d.year, d.month, d.day, ch or 0, fi or 0))
        return
    end
    if event_id ~= ENUM_CM_EVENT_MSG_DAY_PASSED then return end
    local d  = GetCurrentDate()
    local di = d:ToInt()
    if di == STATE.last_date_int then return end
    STATE.last_date_int = di

    -- Balanced daily check: run match reaction scan on 1st/15th, every 4 days, or immediately if a match was played
    local cur_mgr_sig = get_mgr_games_sig()
    local need_match_scan = (d.day == 1) or (d.day == 15)
        or (STATE.last_match_scan_day == nil)
        or (math.abs(di - STATE.last_match_scan_day) >= 4)
        or (cur_mgr_sig ~= "" and cur_mgr_sig ~= (STATE.last_mgr_games_sig or ""))
    if need_match_scan then
        STATE.last_match_scan_day = di
        STATE.last_mgr_games_sig  = cur_mgr_sig
        pcall(scan_user_match_reactions, d, false)
    end

    -- Legacy Heirs / Regens: run on the first daily tick of July/August (EA skips DAY_PASSED on July 1 rollover)
    if (d.month == 7 or d.month == 8) and #STATE.watchlist > 0 and STATE.last_heirs_year ~= d.year then
        STATE.last_heirs_year = d.year
        run_july_1_heirs(d)
    end

    -- Heavy 18k-player world wiki & World Player of the Year Power Ranking strictly on 1st & 15th!
    if d.day == 1 then
        run_veteran_iq(d, false)
        export_world_wiki_and_power_ranking(d, (d.month == 1 or d.month == 2 or d.month == 9), (d.month ~= 7), false)
        STATE.user_pids_cache = nil; load_user_roster_meta()
    elseif d.day == 15 then
        export_world_wiki_and_power_ranking(d, (d.month == 1 or d.month == 7 or d.month == 8), (d.month == 10 or d.month == 11 or d.month == 2 or d.month == 4 or d.month == 5), false)
        STATE.user_pids_cache = nil; load_user_roster_meta()
    end
    if (d.month == 7 and (d.day == 15 or d.day == 25)) or (d.month == 8 and (d.day == 1 or d.day == 15)) then
        pcall(check_international_cups, d, false)
    end
    if d.month == 6 and d.day >= 28 and STATE.last_season_close_year ~= d.year then
        STATE.last_season_close_year = d.year
        run_season_close(d)
    end
    pcall(process_pending_ceremonies, d)
end

-- ---- REAL-LIFE CEREMONY DISPATCHER (FROZEN JUNE 28 SNAPSHOTS) ----
function save_pending_ceremonies()
    local buf = {}
    for _, e in ipairs(STATE.pending_ceremonies or {}) do
        buf[#buf + 1] = string.format("%s|%d|%d|%d|%d|%s|%s|%d|%s|%s|%s|%s|%s",
            clean_str(e.kind), tonumber(e.year) or 0, tonumber(e.rel_m) or 0, tonumber(e.rel_d) or 0,
            tonumber(e.pid) or 0, clean_str(e.name), clean_str(e.club), e.is_u and 1 or 0,
            clean_str(tostring(e.m1 or "")), clean_str(tostring(e.m2 or "")),
            clean_str(tostring(e.m3 or "")), clean_str(tostring(e.m4 or "")),
            clean_str(tostring(e.m5 or "")))
    end
    atomic_write(CFG.DATA_DIR .. "pending_ceremonies.txt", table.concat(buf, "\n"))
end

function load_pending_ceremonies()
    STATE.pending_ceremonies = {}
    local f = io.open(CFG.DATA_DIR .. "pending_ceremonies.txt", "r")
    if not f then return end
    for line in f:lines() do
        local p = {}
        for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
        if #p >= 8 and p[1] ~= "" then
            STATE.pending_ceremonies[#STATE.pending_ceremonies + 1] = {
                kind  = p[1],
                year  = tonumber(p[2]) or 0,
                rel_m = tonumber(p[3]) or 0,
                rel_d = tonumber(p[4]) or 0,
                pid   = tonumber(p[5]) or 0,
                name  = p[6] or "",
                club  = p[7] or "",
                is_u  = (p[8] == "1"),
                m1    = p[9] or "",
                m2    = p[10] or "",
                m3    = p[11] or "",
                m4    = p[12] or "",
                m5    = p[13] or ""
            }
        end
    end
    f:close()
end

function process_pending_ceremonies(cur_date)
    local q = STATE.pending_ceremonies
    if not q or #q == 0 then return end
    local date_str = string.format("%04d-%02d-%02d", cur_date.year, cur_date.month, cur_date.day)
    local keep, fired_xi_by_year = {}, {}
    local dirty, xi_hist_dirty, cer_hist_dirty = false, false, false

    for _, e in ipairs(q) do
        local due = (cur_date.year > e.year)
            or (cur_date.year == e.year and (cur_date.month > e.rel_m or (cur_date.month == e.rel_m and cur_date.day >= e.rel_d)))
        if not due then
            keep[#keep + 1] = e
        else
            dirty = true
            local led = STATE.ledger and STATE.ledger[e.pid]
            if e.kind == "bdor" and led then
                local pos_s   = tostring(e.m1 or "")
                local goals   = tonumber(e.m2) or 0
                local assists = tonumber(e.m3) or 0
                local cs      = tonumber(e.m4) or 0
                local prev_rk = tonumber(e.m5) or 0
                led.bdor = (led.bdor or 0) + 1
                if e.is_u then
                    log_manager_award(e.year, e.club, "PLAYER_AWARD", "World Player of the Year", e.name, e.pid,
                        pos_s == "GK" and (cs .. " CS") or string.format("%dG / %dA", goals, assists))
                end
                local lead_txt = (prev_rk >= 2)
                    and string.format("Shockwaves in Paris as %s upsets the pre-ceremony Power Rankings (#%d) to lift football's ultimate individual prize!", e.name, prev_rk)
                    or string.format("Capping an unforgettable campaign with %s, %s claims the %d World Player of the Year.", e.club, e.name, e.year)
                local tally = ""
                if pos_s == "GK" and cs > 0 then
                    tally = string.format(" His towering display with %d clean sheets made history between the posts.", cs)
                elseif goals > 0 or assists > 0 then
                    tally = string.format(" His haul of %d goals and %d assists proved impossible for voters to ignore.", goals, assists)
                end
                push_event(date_str, "AWARDS", e.is_u and "CLUB" or "WORLD", "GLOBAL FOOTBALL REVIEW · TOUCHLINE SPORTS",
                    string.format("WORLD PLAYER OF THE YEAR %d: %s crowned the world's finest!", e.year, e.name), lead_txt .. tally)
                STATE.ceremony_history = STATE.ceremony_history or {}
                local has_bdor_r1 = false
                for _, ex in ipairs(STATE.ceremony_history) do
                    if ex.award == "bdor" and ex.year == e.year and ex.rank == 1 then has_bdor_r1 = true; break end
                end
                if not has_bdor_r1 then
                    STATE.ceremony_history[#STATE.ceremony_history + 1] = {
                        award="bdor", year=e.year, rank=1, pid=tonumber(e.pid) or 0, name=e.name or "", club=e.club or "",
                        pos=(pos_s ~= "" and pos_s or "FWD"), age=0, ovr=tonumber(led.peak) or 0,
                        goals=goals, assists=assists, cs=cs, apps=0, avg=0, growth=0, score=0, is_u=(e.is_u and true or false)
                    }
                    cer_hist_dirty = true
                end
                log_evo(string.format("Dispatched World Player of the Year %d gala (%s)", e.year, e.name))
            elseif e.kind == "gboy" and led then
                local age = tonumber(e.m1) or 0
                local goals = tonumber(e.m2) or 0
                local assists = tonumber(e.m3) or 0
                local cs = tonumber(e.m4) or 0
                local pos_s = tostring(e.m5 or "")
                led.gboy = (led.gboy or 0) + 1
                if e.is_u then log_manager_award(e.year, e.club, "PLAYER_AWARD", "Best U21 Player", e.name, e.pid, "Age " .. age) end
                local gb_tally = ""
                if pos_s == "GK" and cs > 0 then
                    gb_tally = string.format(" He posted %d clean sheets across the campaign.", cs)
                elseif goals > 0 or assists > 0 then
                    gb_tally = string.format(" He delivered %d goals and %d assists across the campaign.", goals, assists)
                end
                push_event(date_str, "AWARDS", e.is_u and "CLUB" or "WORLD", "CALCIO GIOVANI · TOUCHLINE SPORTS",
                    string.format("BEST U21 PLAYER %d: %s named world football's standout young talent", e.year, e.name),
                    string.format("At just %d, %s (%s) edges Europe's brightest prospects to win the %d Best U21 Player.%s", age, e.name, e.club, e.year, gb_tally))
                STATE.ceremony_history = STATE.ceremony_history or {}
                local has_gboy_r1 = false
                for _, ex in ipairs(STATE.ceremony_history) do
                    if ex.award == "gboy" and ex.year == e.year and ex.rank == 1 then has_gboy_r1 = true; break end
                end
                if not has_gboy_r1 then
                    STATE.ceremony_history[#STATE.ceremony_history + 1] = {
                        award="gboy", year=e.year, rank=1, pid=tonumber(e.pid) or 0, name=e.name or "", club=e.club or "",
                        pos=(pos_s ~= "" and pos_s or "U21"), age=age, ovr=tonumber(led.peak) or 0,
                        goals=goals, assists=assists, cs=cs, apps=0, avg=0, growth=0, score=0, is_u=(e.is_u and true or false)
                    }
                    cer_hist_dirty = true
                end
                log_evo(string.format("Dispatched Best U21 Player %d gala (%s)", e.year, e.name))
            elseif e.kind == "bdor_pod" or e.kind == "gboy_pod" then
                STATE.ceremony_history = STATE.ceremony_history or {}
                local aw = (e.kind == "bdor_pod") and "bdor" or "gboy"
                local yr = tonumber(e.year) or 0
                if yr > 0 then
                    local rk_s, pos_s, age_s = tostring(e.m1 or "1,,0"):match("^([^,]*),?([^,]*),?(.*)$")
                    local ovr_s, grw_s       = tostring(e.m2 or "0,0"):match("^([^,]*),?(.*)$")
                    local g_s, a_s           = tostring(e.m3 or "0,0"):match("^([^,]*),?(.*)$")
                    local cs_s, app_s        = tostring(e.m4 or "0,0"):match("^([^,]*),?(.*)$")
                    local avg_s, sc_s        = tostring(e.m5 or "0,0"):match("^([^,]*),?(.*)$")
                    local entry = {
                        award   = aw,
                        year    = yr,
                        rank    = tonumber(rk_s) or 1,
                        pid     = tonumber(e.pid) or 0,
                        name    = e.name or "",
                        club    = e.club or "",
                        pos     = (pos_s and pos_s ~= "") and pos_s or (aw == "gboy" and "U21" or "FWD"),
                        age     = tonumber(age_s) or 0,
                        ovr     = tonumber(ovr_s) or 0,
                        goals   = tonumber(g_s) or 0,
                        assists = tonumber(a_s) or 0,
                        cs      = tonumber(cs_s) or 0,
                        apps    = tonumber(app_s) or 0,
                        avg     = tonumber(avg_s) or 0,
                        growth  = tonumber(grw_s) or 0,
                        score   = tonumber(sc_s) or 0,
                        is_u    = e.is_u and true or false
                    }
                    local replaced = false
                    for idx, ex in ipairs(STATE.ceremony_history) do
                        if ex.award == entry.award and ex.year == entry.year and ex.rank == entry.rank then
                            STATE.ceremony_history[idx] = entry
                            replaced = true
                            break
                        end
                    end
                    if not replaced then
                        STATE.ceremony_history[#STATE.ceremony_history + 1] = entry
                    end
                    cer_hist_dirty = true
                end
            elseif e.kind == "worldxi_pos" and led then
                local grp = tostring(e.m1 or "")
                led.pos_best = (led.pos_best or 0) + 1
                if e.is_u then log_manager_award(e.year, e.club, "PLAYER_AWARD", "World's Best " .. grp, e.name, e.pid, "World XI") end
                fired_xi_by_year[e.year] = fired_xi_by_year[e.year] or {}
                fired_xi_by_year[e.year][#fired_xi_by_year[e.year] + 1] = string.format("%s: %s (%s)", grp, e.name, e.club)
            elseif e.kind == "worldxi_slot" then
                STATE.world_xi_history = STATE.world_xi_history or {}
                local yr = tonumber(e.year) or 0
                if yr > 0 then
                    STATE.world_xi_history[yr] = STATE.world_xi_history[yr] or {}
                    local row_grp, pos_grp = tostring(e.m1 or "MID"):match("^([^,]+),?(.*)$")
                    row_grp = row_grp or "MID"
                    if not pos_grp or pos_grp == "" then pos_grp = row_grp end
                    local avg_s, rk_s, slot_s = tostring(e.m5 or "0,0,0"):match("^([^,]*),?([^,]*),?(.*)$")
                    local goals_or_cs = tonumber(e.m3) or 0
                    local entry = {
                        year = yr,
                        slot = tonumber(slot_s) or (#STATE.world_xi_history[yr] + 1),
                        row  = row_grp,
                        grp  = pos_grp,
                        pid  = tonumber(e.pid) or 0,
                        name = e.name or "",
                        club = e.club or "",
                        ovr  = tonumber(e.m2) or 0,
                        goals   = (row_grp == "GK") and 0 or goals_or_cs,
                        assists = tonumber(e.m4) or 0,
                        cs      = (row_grp == "GK") and goals_or_cs or 0,
                        avg     = tonumber(avg_s) or 0,
                        bdo_rk  = tonumber(rk_s) or 0,
                        is_u    = e.is_u and true or false
                    }
                    local replaced = false
                    for idx, ex in ipairs(STATE.world_xi_history[yr]) do
                        if ex.pid == entry.pid or ex.slot == entry.slot then
                            STATE.world_xi_history[yr][idx] = entry
                            replaced = true
                            break
                        end
                    end
                    if not replaced then
                        STATE.world_xi_history[yr][#STATE.world_xi_history[yr] + 1] = entry
                    end
                    xi_hist_dirty = true
                end
            end
        end
    end

    for yr, xi_list in pairs(fired_xi_by_year) do
        if #xi_list > 0 then
            push_event(date_str, "AWARDS", "WORLD", "WORLD XI PANEL",
                string.format("%d World XI Positional Honours Confirmed", yr),
                "The international panel named the standout performer in every role this season: " .. table.concat(xi_list, " · ") .. ".")
            log_evo(string.format("Dispatched World XI %d gala (%d positions)", yr, #xi_list))
        end
    end

    if xi_hist_dirty then
        save_world_xi_history()
        log_evo("Saved official World XI year archive to world_xi_history.txt")
    end
    if cer_hist_dirty then
        save_ceremony_history()
        log_evo("Saved official ceremony podium archive to ceremony_history.txt")
    end

    if dirty then
        STATE.pending_ceremonies = keep
        save_pending_ceremonies()
        save_ledger()
        trim_events_file()
        pcall(export_world_wiki_and_power_ranking, cur_date, false, false, false)
    end
end

function save_world_xi_history()
    local buf = {}
    local years = {}
    for yr in pairs(STATE.world_xi_history or {}) do years[#years + 1] = tonumber(yr) or 0 end
    table.sort(years, function(a, b) return a > b end)
    for _, yr in ipairs(years) do
        local arr = STATE.world_xi_history[yr] or {}
        table.sort(arr, function(a, b) return (a.slot or 99) < (b.slot or 99) end)
        for _, x in ipairs(arr) do
            buf[#buf + 1] = string.format("%d|%d|%s|%s|%d|%s|%s|%d|%d|%d|%d|%.1f|%d|%d",
                yr, tonumber(x.slot) or 0, clean_str(x.row or "MID"), clean_str(x.grp or "MID"),
                tonumber(x.pid) or 0, clean_str(x.name or ""), clean_str(x.club or ""),
                tonumber(x.ovr) or 0, tonumber(x.goals) or 0, tonumber(x.assists) or 0,
                tonumber(x.cs) or 0, tonumber(x.avg) or 0, tonumber(x.bdo_rk) or 0, x.is_u and 1 or 0)
        end
    end
    atomic_write(CFG.DATA_DIR .. "world_xi_history.txt", table.concat(buf, "\n"))
end

function load_world_xi_history()
    STATE.world_xi_history = {}
    local f = io.open(CFG.DATA_DIR .. "world_xi_history.txt", "r")
    if not f then return end
    for line in f:lines() do
        local p = {}
        for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
        local yr = tonumber(p[1]) or 0
        if yr > 0 and #p >= 12 then
            STATE.world_xi_history[yr] = STATE.world_xi_history[yr] or {}
            STATE.world_xi_history[yr][#STATE.world_xi_history[yr] + 1] = {
                year    = yr,
                slot    = tonumber(p[2]) or 0,
                row     = p[3] or "MID",
                grp     = p[4] or "MID",
                pid     = tonumber(p[5]) or 0,
                name    = p[6] or "",
                club    = p[7] or "",
                ovr     = tonumber(p[8]) or 0,
                goals   = tonumber(p[9]) or 0,
                assists = tonumber(p[10]) or 0,
                cs      = tonumber(p[11]) or 0,
                avg     = tonumber(p[12]) or 0,
                bdo_rk  = tonumber(p[13]) or 0,
                is_u    = (p[14] == "1")
            }
        end
    end
    f:close()
end

function save_ceremony_history()
    local buf = {}
    local list = STATE.ceremony_history or {}
    table.sort(list, function(a, b)
        if (a.year or 0) ~= (b.year or 0) then return (a.year or 0) > (b.year or 0) end
        if (a.award or "") ~= (b.award or "") then return (a.award or "") < (b.award or "") end
        return (a.rank or 9) < (b.rank or 9)
    end)
    for _, x in ipairs(list) do
        buf[#buf + 1] = string.format("%s|%d|%d|%d|%s|%s|%s|%d|%d|%d|%d|%d|%d|%.2f|%d|%.1f|%d",
            clean_str(x.award or "bdor"), tonumber(x.year) or 0, tonumber(x.rank) or 1,
            tonumber(x.pid) or 0, clean_str(x.name or ""), clean_str(x.club or ""),
            clean_str(x.pos or ""), tonumber(x.age) or 0, tonumber(x.ovr) or 0,
            tonumber(x.goals) or 0, tonumber(x.assists) or 0, tonumber(x.cs) or 0,
            tonumber(x.apps) or 0, tonumber(x.avg) or 0, tonumber(x.growth) or 0,
            tonumber(x.score) or 0, x.is_u and 1 or 0)
    end
    atomic_write(CFG.DATA_DIR .. "ceremony_history.txt", table.concat(buf, "\n"))
end

function load_ceremony_history()
    STATE.ceremony_history = {}
    local f = io.open(CFG.DATA_DIR .. "ceremony_history.txt", "r")
    if not f then return end
    for line in f:lines() do
        local p = {}
        for tok in string.gmatch(line .. "|", "(.-)|") do p[#p + 1] = tok end
        if #p >= 16 and p[1] ~= "" and (tonumber(p[2]) or 0) > 0 then
            STATE.ceremony_history[#STATE.ceremony_history + 1] = {
                award   = p[1],
                year    = tonumber(p[2]) or 0,
                rank    = tonumber(p[3]) or 1,
                pid     = tonumber(p[4]) or 0,
                name    = p[5] or "",
                club    = p[6] or "",
                pos     = p[7] or "",
                age     = tonumber(p[8]) or 0,
                ovr     = tonumber(p[9]) or 0,
                goals   = tonumber(p[10]) or 0,
                assists = tonumber(p[11]) or 0,
                cs      = tonumber(p[12]) or 0,
                apps    = tonumber(p[13]) or 0,
                avg     = tonumber(p[14]) or 0,
                growth  = tonumber(p[15]) or 0,
                score   = tonumber(p[16]) or 0,
                is_u    = (p[17] == "1")
            }
        end
    end
    f:close()
end

load_legends(); load_ledger(); load_kv_tables(); load_recent_events(); load_active_injuries(); load_match_snap(); load_cup_snap(); load_pending_ceremonies(); load_world_xi_history(); load_ceremony_history(); STATE.user_pids_cache = nil; load_user_roster_meta()

if not _G.FC26_WorldEvo_Hooked then
    _G.FC26_WorldEvo_Hooked = true
    AddEventHandler("post__CareerModeEvent", function(em, eid, ev)
        if type(_G.FC26_WorldEvo_OnEvent) == "function" then
            local ok, err = pcall(_G.FC26_WorldEvo_OnEvent, em, eid, ev)
            if not ok then log_evo("Event error: " .. tostring(err)) end
        end
    end)
end
log_evo("Loaded cleanly (v5.2.0 Fast Daily Arch)")