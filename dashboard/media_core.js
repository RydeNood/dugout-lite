// ============================================================================
// FC26 CAREER SUITE — MEDIA CORE UTILITIES (v7.0)
// Single source of truth for dates, text cleaning, seeding, kits & dossiers.
// ============================================================================
(function (global) {
  "use strict";

  const DATA = global.FC26_MEDIA_DATA;
  if (!DATA) { console.error("[FC26] media_data.js must load before media_core.js"); return; }

  // 1. CENTRALIZED TEXT CLEANER (ZERO EA LEAGUE JARGON OR OVR/POT/HUD LEAKS)
  const LEAGUE_RULES = [
    [/\b(?:Spain|Spanish)\s+Primera\s+Divisi[o\u00f3]n(?:\s*\([1-5]\))?/gi, "LaLiga"],
    [/\b(?:Spain|Spanish)\s+Segunda\s+Divisi[o\u00f3]n(?:\s*\([1-5]\))?/gi, "LaLiga 2"],
    [/\b(?:Argentina|Argentine)\s+(?:Liga\s+Profesional|Primera\s+Divisi[o\u00f3]n)(?:\s*\([1-5]\))?/gi, "Liga Profesional"],
    [/\b(?:England|English)\s+Premier\s+League(?:\s*\([1-5]\))?/gi, "Premier League"],
    [/\b(?:England|English)\s+(?:EFL\s+)?Championship(?:\s*\([1-5]\))?/gi, "Championship"],
    [/\b(?:England|English)\s+(?:EFL\s+)?League\s+One(?:\s*\([1-5]\))?/gi, "League One"],
    [/\b(?:England|English)\s+(?:EFL\s+)?League\s+Two(?:\s*\([1-5]\))?/gi, "League Two"],
    [/\b(?:Germany|German)\s+1\.\s*Bundesliga(?:\s*\([1-5]\))?/gi, "Bundesliga"],
    [/\b(?:Germany|German)\s+Bundesliga(?:\s*\([1-5]\))?/gi, "Bundesliga"],
    [/\b(?:Germany|German)\s+2\.\s*Bundesliga(?:\s*\([1-5]\))?/gi, "2. Bundesliga"],
    [/\b(?:Germany|German)\s+3\.\s*Liga(?:\s*\([1-5]\))?/gi, "3. Liga"],
    [/\b(?:Italy|Italian)\s+Serie\s+A(?:\s*\([1-5]\))?/gi, "Serie A"],
    [/\b(?:Italy|Italian)\s+Serie\s+B(?:\s*\([1-5]\))?/gi, "Serie B"],
    [/\b(?:France|French)\s+Ligue\s+1(?:\s*\([1-5]\))?/gi, "Ligue 1"],
    [/\b(?:France|French)\s+Ligue\s+2(?:\s*\([1-5]\))?/gi, "Ligue 2"],
    [/\b(?:Holland|Netherlands|Dutch)\s+Eredivisie(?:\s*\([1-5]\))?/gi, "Eredivisie"],
    [/\b(?:Portugal|Portuguese)\s+(?:Primeira\s+Liga|Liga\s+Portugal|Liga\s+NOS)(?:\s*\([1-5]\))?/gi, "Liga Portugal"],
    [/\b(?:Belgium|Belgian)\s+(?:Jupiler\s+)?Pro\s+League(?:\s*\([1-5]\))?/gi, "Belgian Pro League"],
    [/\b(?:Scotland|Scottish)\s+Premiership(?:\s*\([1-5]\))?/gi, "Scottish Premiership"],
    [/\b(?:Turkey|T\u00fcrkiye|Turkish)\s+S[u\u00fc]per\s+Lig(?:\s*\([1-5]\))?/gi, "S\u00fcper Lig"],
    [/\b(?:Austria|Austrian)\s+Bundesliga(?:\s*\([1-5]\))?/gi, "Austrian Bundesliga"],
    [/\b(?:Switzerland|Swiss)\s+Super\s+League(?:\s*\([1-5]\))?/gi, "Swiss Super League"],
    [/\b(?:Denmark|Danish)\s+Superliga(?:\s*\([1-5]\))?/gi, "Danish Superliga"],
    [/\b(?:Norway|Norwegian)\s+Eliteserien(?:\s*\([1-5]\))?/gi, "Eliteserien"],
    [/\b(?:Sweden|Swedish)\s+Allsvenskan(?:\s*\([1-5]\))?/gi, "Allsvenskan"],
    [/\b(?:Poland|Polish)\s+Ekstraklasa(?:\s*\([1-5]\))?/gi, "Ekstraklasa"],
    [/\b(?:USA|United\s+States)\s+Major\s+League\s+Soccer(?:\s*\([1-5]\))?/gi, "MLS"],
    [/\bSaudi\s+Arabia\s+(?:Roshn\s+Saudi\s+League|Pro\s+League)(?:\s*\([1-5]\))?/gi, "Saudi Pro League"],
    [/\b(?:Brazil|Brazilian)\s+S[e\u00e9]rie\s+A(?:\s*\([1-5]\))?/gi, "Brasileir\u00e3o"],
    [/\b(?:Mexico|Mexican)\s+Liga\s+(?:BBVA\s+)?MX(?:\s*\([1-5]\))?/gi, "Liga MX"]
  ];

  const COUNTRY_PREFIX_RE = /\b(?:England|Spain|Germany|Italy|France|Holland|Netherlands|Portugal|Belgium|Scotland|Turkey|T\u00fcrkiye|Austria|Switzerland|Denmark|Norway|Sweden|Poland|Romania|Ireland|USA|United\s+States|Saudi\s+Arabia|Argentina|Brazil|Mexico|Korea\s+Republic|Australia|China\s+PR|China|India|Greece|Croatia|Ukraine|Russia)\s+([A-Z][\w.\-\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u00ff ]{2,30}?)\s*\([1-5]\)/g;
  const GENERIC_COMP_TIER_RE = /\b([A-Za-z\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u00ff0-9.\- ]{0,26}(?:Liga|League|Ligue|Serie|Bundesliga|Division|Divisi[o\u00f3]n|Premiership|Championship|Superliga|Eredivisie|Allsvenskan|Eliteserien|Ekstraklasa|Cup|Copa|Coppa|Pokal|Trophy|Shield))\s*\([1-5]\)/gi;
  const NO_THE_PREP_RE = /\b(in|of|across|throughout|around|from|for|winning|won|lifting|lifted|chasing|topping|topped|dominating|dominated|conquering|conquered|leaving|left|joining|joined|ruling|ruled)\s+the\s+(LaLiga(?:\s+2)?|Serie\s+[AB]|Ligue\s+[12]|Liga\s+Portugal|Liga\s+MX|Liga\s+Profesional|MLS|S[u\u00fc]per\s+Lig|Brasileir[a\u00e3]o)(?!\s+(?:title|race|table|crown|trophy|standings|campaign|season|era|record|history|leaders?|pack|top|fixture|match|clash|derby|weekend|opener|finale|run-in|money|badge|patch|champions?|winners?|award|podium|spot|places?|slots?|promotion|relegation|play-?offs?|qualifiers?|giants?|rivals?|side|club|team|defender|striker|midfielder|keeper|manager|boss|coach|dream|push|charge|battle|hunt|bid|hopefuls?|contenders?)\b)/gi;
  const NO_THE_LEAD_RE = /(^|[.!?]\s+|\u2014\s*|-\s*)the\s+(LaLiga(?:\s+2)?|Serie\s+[AB]|Ligue\s+[12]|Liga\s+Portugal|Liga\s+MX|Liga\s+Profesional|MLS|S[u\u00fc]per\s+Lig|Brasileir[a\u00e3]o)(?=\s+(?:is|are|was|were|has|have|gets|got|looks|feels|remains|keeps|just|needs|might|can|will)\b|[.,!?;:]|$)/gi;

  function cleanLeagueName(raw) {
    if (typeof raw !== "string") return raw;
    let s = raw;
    for (const [re, rep] of LEAGUE_RULES) s = s.replace(re, rep);
    s = s.replace(COUNTRY_PREFIX_RE, "$1").replace(GENERIC_COMP_TIER_RE, "$1").replace(/\s*\([1-5]\)\s*$/, "");
    return s.replace(/[ \t]{2,}/g, " ").trim();
  }

  function cleanFootballText(raw) {
    if (typeof raw !== "string" || !raw) return raw;
    let s = raw;
    for (const [re, rep] of LEAGUE_RULES) s = s.replace(re, rep);
    s = s.replace(COUNTRY_PREFIX_RE, "$1").replace(GENERIC_COMP_TIER_RE, "$1");
    s = s.replace(NO_THE_PREP_RE, "$1 $2").replace(NO_THE_LEAD_RE, "$1$2");

    // Strip ALL video-game HUD numbers (/100 meters, OVR, POT, -rated) from written prose
    s = s.replace(/\s*\(\s*\d{1,3}\s*\/\s*100(?:\s+[a-zA-Z ]{1,18})?\s*\)/g, "");
    s = s.replace(/\s*\(\s*[+-]?\d{1,3}\s*(?:OVR|POT)(?:\s+(?:to|from)\s+\d{1,3})?\s*\)/gi, "");
    s = s.replace(/\s*\(\s*(?:OVR|POT)\s*:?\s*\d{1,3}\s*\)/gi, "");
    s = s.replace(/\s*\(\s*(?:morale|trust|heat|confidence|board|locker|media)\s*:?\s*\d{1,3}\s*(?:\/\s*100)?\s*\)/gi, "");
    s = s.replace(/\s*\[\s*\d{1,3}\s*(?:\/\s*100|OVR|POT)\s*\]/gi, "");
    s = s.replace(/\bwith\s+a\s+resurgence\s+to\s+\d{1,3}\s*(?:OVR|POT)\b/gi, "with a vintage resurgence");
    s = s.replace(/\bclimbs\s+back\s+to\s+\d{1,3}\s*(?:OVR|POT)\b/gi, "climbs back to peak form");
    s = s.replace(/\s+\b(?:to|at|from)\s+[+-]?\d{1,3}\s*(?:OVR|POT)\b/gi, "");
    s = s.replace(/\b[+-]?\d{1,3}\s*(?:OVR|POT)\b(?:\s*[\u00b7,|\/-]\s*)?/gi, "");
    s = s.replace(/\b(?:an?\s+)?\d{2,3}-rated\b/gi, "an elite");
    s = s.replace(/\(\s*[\u2013\u2014\u00b7,;|\/-]+\s*/g, "(");
    s = s.replace(/\s*[\u2013\u2014\u00b7,;|\/-]+\s*\)/g, ")");
    s = s.replace(/\s*\(\s*\)/g, "");
    s = s.replace(/[ \t]{2,}/g, " ").replace(/[ \t]+([.,!?;:])/g, "$1");
    s = s.replace(/\(\s+/g, "(").replace(/\s+\)/g, ")");
    return s.trim();
  }

  const DISPLAY_KEYS = new Set([
    "text", "topic", "stance", "question", "label", "sub", "subtitle",
    "badge", "headline", "hl", "body", "summary", "lead", "kicker",
    "verdict", "quote", "note", "title", "caption", "source", "excerpt",
    "take", "analysis", "blurb", "message", "msg", "comment",
    "description", "desc", "chant", "chantLine", "league", "leagueName",
    "comp", "competition", "bullets", "lines", "notes", "chants",
    "headlines", "paragraphs", "outlet", "author", "lifespan", "lifeLabel"
  ]);

  function cleanDeep(val, inDisplayKey, seen) {
    if (typeof val === "string") return inDisplayKey ? cleanFootballText(val) : val;
    if (!val || typeof val !== "object") return val;
    if (!seen) seen = new WeakSet();
    if (seen.has(val)) return val;
    seen.add(val);
    if (Array.isArray(val)) {
      for (let i = 0; i < val.length; i++) val[i] = cleanDeep(val[i], inDisplayKey, seen);
      return val;
    }
    for (const k of Object.keys(val)) {
      val[k] = cleanDeep(val[k], DISPLAY_KEYS.has(k), seen);
    }
    return val;
  }

  // 2. SINGLE DATE ENGINE (REPLACES 4 DUPLICATE DATE PARSERS)
  function parseDay(s) {
    const str = String(s || "").trim();
    if (!str) return null;
    const iso = str.match(/^(\d{4})-(\d{2})-(\d{2})/);
    if (iso) return Date.UTC(+iso[1], +iso[2] - 1, +iso[3]) / 86400000;
    const ms = Date.parse(str);
    if (Number.isNaN(ms)) return null;
    const dt = new Date(ms);
    return Date.UTC(dt.getUTCFullYear(), dt.getUTCMonth(), dt.getUTCDate()) / 86400000;
  }

  function daysAgo(dStr, todayNum) {
    const n = parseDay(dStr);
    if (todayNum === null || n === null) return null;
    return Math.max(0, Math.round(todayNum - n));
  }

  function isFresh(dStr, todayNum, maxDays) {
    const d = daysAgo(dStr, todayNum);
    return d === null || d <= maxDays;
  }

  function fmtAgeBadge(dStr, todayNum, fallback) {
    const d = daysAgo(dStr, todayNum);
    if (d === null) return fallback || "LIVE";
    if (d === 0) return "TODAY";
    if (d === 1) return "1D AGO";
    return d + "D AGO";
  }

  // 3. DETERMINISTIC STATE SEEDER & PICKER (INCLUDES NEWS + TROPHY HASHES)
  let _stateSeed = "init";
  let _pickStep = 0;

  function hashStr(str) {
    let h = 2166136261;
    const s = String(str || "");
    for (let i = 0; i < s.length; i++) {
      h ^= s.charCodeAt(i);
      h = Math.imul(h, 16777619);
    }
    return (h >>> 0);
  }

  function computeStateSeed(APP) {
    const live = (APP && APP.live) || {};
    const lg = live.league || {};
    const c = (APP && APP.campaign) || {};
    const meters = c.meters || {};
    const pulseArr = Array.isArray(c.pulse) ? c.pulse : [];
    const latestPulse = pulseArr[0] ? `${pulseArr[0].date || ""}|${pulseArr[0].kind || ""}|${pulseArr[0].hl || ""}` : "";
    const evArr = Array.isArray(APP && APP.autoEvents) ? APP.autoEvents : [];
    const pickEvSig = (pred) => {
      const ev = evArr.find(pred);
      return ev ? `${ev.date || ""}|${ev.scope || ""}|${ev.headline || ""}` : "";
    };
    const newsSig = pickEvSig(e => String(e.cat || "").toUpperCase() === "NEWS" && String(e.scope || "").toUpperCase() === "CLUB");
    const trSig   = pickEvSig(e => String(e.cat || "").toUpperCase().includes("TRANSFER"));
    const injSig  = pickEvSig(e => String(e.cat || "").toUpperCase() === "INJURY");
    const awSig   = pickEvSig(e => {
      const cat = String(e.cat || "").toUpperCase();
      return (cat === "AWARDS" || cat === "HEIR") && String(e.scope || "").toUpperCase() === "CLUB";
    });
    const squad = (Array.isArray(APP && APP.wiki) ? APP.wiki : []).filter(p => p.isU);
    const formSig = squad
      .slice()
      .sort((a, b) => ((b.goals || 0) + (b.assists || 0) + (b.cs || 0) + (b.ovr || 0) * 0.1) - ((a.goals || 0) + (a.assists || 0) + (a.cs || 0) + (a.ovr || 0) * 0.1))
      .slice(0, 8)
      .map(p => `${p.pid}:${p.ovr}:${p.goals || 0}:${p.assists || 0}:${p.cs || 0}:${p.avg || 0}`)
      .join(",");
    return [
      live.date || "", live.club || "",
      lg.rank || 0, lg.pts || 0, lg.w || lg.wins || 0, lg.d || lg.draws || 0, lg.l || lg.losses || 0,
      String(lg.form || live.form || c.recent_form || c.form || ""),
      meters.board || 0, meters.locker || 0, meters.media || 0,
      latestPulse, pulseArr.length, newsSig, trSig, injSig, awSig, formSig
    ].join("||");
  }

  function syncMediaSeed(APP) {
    _stateSeed = computeStateSeed(APP);
    _pickStep = 0;
  }

  function pickFresh(arr, keyPrefix) {
    if (!Array.isArray(arr) || arr.length === 0) return null;
    const idx = hashStr(_stateSeed + "::" + keyPrefix + "::" + (_pickStep++)) % arr.length;
    return arr[idx];
  }

  // 4. SHARED HELPERS: ORDINALS, CLUBS, DERBIES, KITS, ROLES & TIERS
  function ordNum(n) {
    const num = Number(n) || 0;
    if (!num) return "—";
    const s = ["th", "st", "nd", "rd"], v = num % 100;
    return num + (s[(v - 20) % 10] || s[v] || s[0]);
  }

  function normClub(name) {
    return String(name || "").toLowerCase().replace(/[^a-z0-9\s]/g, " ").replace(/\s+/g, " ").trim();
  }

  function findDerbyMatch(clubA, clubB) {
    const a = normClub(clubA), b = normClub(clubB);
    if (!a || !b || a === b) return null;
    for (const d of DATA.DERBY_DB) {
      const hitA = d.clubs.some(c => a.includes(c) || c.includes(a));
      const hitB = d.clubs.some(c => b.includes(c) || c.includes(b));
      if (hitA && hitB) return d.name;
    }
    return null;
  }

  function buildKitMap(APP) {
    const map = new Map();
    const sq = (APP && APP.live && Array.isArray(APP.live.squad)) ? APP.live.squad : [];
    for (let i = 0; i < sq.length; i++) {
      const item = sq[i];
      const id = Number(item && (item.id || item.pid || item.playerid));
      const kit = Number(item && (item.kit || item.jersey || item.kitNum || item.jerseynumber));
      if (Number.isFinite(id) && id > 0 && Number.isFinite(kit) && kit > 0) map.set(id, kit);
    }
    return map;
  }

  function inferShirt(p, kitMap) {
    const directKit = Number(p && (p.kit || p.jersey || p.kitNum || p.jerseynumber));
    if (Number.isFinite(directKit) && directKit > 0) return "#" + directKit;
    const pid = Number(p && (p.pid || p.id || p.playerid));
    if (kitMap && Number.isFinite(pid) && kitMap.has(pid)) return "#" + kitMap.get(pid);
    if (!p) return "#10";
    if (p.grp === "GK") return "#1";
    if (p.grp === "CB") return "#4";
    if (p.grp === "Fullback") return "#2";
    if (p.grp === "CAM") return "#10";
    if (p.grp === "Midfielder") return (p.ovr || 0) >= 85 ? "#8" : "#6";
    if (p.pos === 25 || p.pos === 24 || p.pos === 26) return "#9";
    return (p.ovr || 0) >= 86 ? "#7" : "#11";
  }

  function roleBucket(grp) {
    if (grp === "GK") return "GK";
    if (grp === "CB" || grp === "Fullback") return "Defender";
    if (grp === "Midfielder" || grp === "CAM") return "Midfielder";
    return "Forward";
  }

  function verbBucket(grp) {
    const rb = roleBucket(grp);
    if (rb === "Forward") return "attack";
    if (rb === "Midfielder") return "control";
    return "defend";
  }

  // Data-driven stat-to-prose ability phrasing (zero OVR/POT numbers in prose)
  function describeAbilityTier(p, mode) {
    if (!p) return "first-team regular";
    const db  = DATA.ABILITY_PROSE_DB;
    const ovr = Number(p.ovr) || 75;
    const pot = Number(p.pot) || ovr;
    const age = Number(p.age) || 24;
    const gap = pot - ovr;
    const pid = String(p.pid || p.name || "p");

    if (!db) {
      if (ovr >= 91) return "generational superstar";
      if (ovr >= 88) return "world-class difference-maker";
      if (ovr >= 84) return "top-flight difference-maker";
      if (age <= 21 && pot >= 85) return "academy gem";
      return "proven top-flight performer";
    }

    if (mode === "potential") {
      for (const pt of (db.potential || [])) {
        const ageOk = !pt.maxAge || age <= pt.maxAge;
        const potOk = !pt.minPot || pot >= pt.minPot;
        const gapOk = !pt.minGap || gap >= pt.minGap;
        if (ageOk && potOk && gapOk) return pickFresh(pt.labels, "pot_" + pid + "_" + pt.id);
      }
      return "";
    }

    if (mode === "role") {
      const rb = roleBucket(p.grp);
      const rPool = (db.roleNouns && db.roleNouns[rb]) || (db.roleNouns && db.roleNouns.Midfielder);
      const arr = ovr >= 86 ? (rPool && rPool.high) : (rPool && rPool.mid);
      if (arr && arr.length) return pickFresh(arr, "role_" + pid + "_" + rb);
    }

    // Youth wonderkid boost if high potential & young
    if (age <= 21 && pot >= 86 && mode !== "strictOvr") {
      const phenom = (db.potential || []).find(x => x.id === (pot >= 88 ? "academy_phenom" : "wonderkid"));
      if (phenom && ovr < 88) return pickFresh(phenom.labels, "yp_" + pid);
    }

    for (const t of (db.tiers || [])) {
      if (ovr >= t.minOvr) return pickFresh(t.labels, "tier_" + pid + "_" + t.id);
    }
    return "first-team regular";
  }

  function describeAgeFlavor(p) {
    if (!p || !DATA.ABILITY_PROSE_DB) return "";
    const age = Number(p.age) || 24;
    const ovr = Number(p.ovr) || 75;
    for (const af of (DATA.ABILITY_PROSE_DB.ageFlavors || [])) {
      if (age >= (af.minAge || 0) && (!af.maxAge || age <= af.maxAge) && ovr >= (af.minOvr || 0)) {
        return af.label;
      }
    }
    return "";
  }

  function fillTemplate(str, map) {
    return String(str || "").replace(/\{(\w+)\}/g, (_, k) => (map[k] !== undefined ? map[k] : ""));
  }

  function formatStatsNote(p) {
    if (!p) return "sharp form";
    const g = p.goals || 0, a = p.assists || 0, cs = p.cs || 0, apps = p.apps || 0;
    const inGames = apps ? (" in " + apps + " games") : "";
    if (p.grp === "GK") return cs + (cs === 1 ? " clean sheet" : " clean sheets") + inGames;
    if (p.grp === "CB" || p.grp === "Fullback") {
      if (cs >= 8) return cs + " clean sheets" + (a ? (" and " + a + (a === 1 ? " assist" : " assists")) : "") + inGames;
    }
    if (g > 0 && a > 0) return g + (g === 1 ? " goal" : " goals") + " and " + a + (a === 1 ? " assist" : " assists") + inGames;
    if (g > 0) return g + (g === 1 ? " goal" : " goals") + inGames;
    if (a > 0) return a + (a === 1 ? " assist" : " assists") + inGames;
    return apps ? (apps + " games played") : "sharp form";
  }

  function formatAccolades(p) {
    if (!p) return "rising expectations";
    const parts = [];
    if (p.bdor > 0) parts.push(p.bdor === 1 ? "a World Player of the Year" : p.bdor + " World Player of the Years");
    if (Array.isArray(p.majorCups) && p.majorCups.length > 0) {
      const topCup = p.majorCups[0];
      if (topCup && topCup.count > 0) parts.push(topCup.count === 1 ? ("a " + topCup.name) : (topCup.count + " " + topCup.name + " titles"));
    }
    if (p.gboot > 0) parts.push(p.gboot === 1 ? "a Golden Boot" : p.gboot + " Golden Boots");
    if (p.pmaker > 0) parts.push("Playmaker honours");
    if (p.gglove > 0) parts.push(p.gglove === 1 ? "a Golden Glove" : p.gglove + " Golden Gloves");
    if (p.gboy > 0) parts.push("a Best U21 Player trophy");
    if (Array.isArray(p.leaguePoty) && p.leaguePoty.length > 0) {
      const potyTotal = p.leaguePoty.reduce((s, x) => s + (x.count || 0), 0);
      if (potyTotal > 0) parts.push(potyTotal === 1 ? (p.leaguePoty[0].name + " Player of the Year") : (potyTotal + "x League Player of the Year"));
    }
    if (p.leagueTotal > 0) parts.push(p.leagueTotal === 1 ? "a league title" : p.leagueTotal + " league titles");
    return parts.length > 0 ? parts.slice(0, 2).join(" and ") : "a point to prove for major silverware";
  }

  function getPastClub(p) {
    if (!p || !Array.isArray(p.history)) return "";
    return p.history.filter(h => h && h !== "Free Agent" && normClub(h) !== normClub(p.club))[0] || "";
  }

  function fc26BdorRank(p, APP) {
    if (APP && APP.rankingMap && typeof APP.rankingMap.get === "function" && p) {
      const rk = APP.rankingMap.get(p.pid);
      if (rk && rk.rank > 0) return rk.rank;
    }
    return 99;
  }

  function fc26OverallImpact(p, APP) {
    if (!p) return 0;
    const rk = fc26BdorRank(p, APP);
    const rkBonus = rk <= 15 ? (18 - rk) * 1.15 : 0;
    const avgBonus = (p.avg && p.avg > 6.0) ? (p.avg - 6.0) * 6.5 : 0;
    const csBonus = (p.grp === "GK" || p.grp === "CB" || p.grp === "Fullback") ? (p.cs || 0) * 1.4 : 0;
    const gaBonus = (p.goals || 0) * 0.45 + (p.assists || 0) * 0.55;
    return (p.ovr || 70) + rkBonus + avgBonus + csBonus + gaBonus;
  }

  function pickSquadSpotlights(pool, APP) {
    const byImpact = [...pool].sort((a, b) => fc26OverallImpact(b, APP) - fc26OverallImpact(a, APP));
    const byBdor   = [...pool].sort((a, b) => fc26BdorRank(a, APP) - fc26BdorRank(b, APP) || (b.ovr || 0) - (a.ovr || 0));
    const byGoals  = [...pool].sort((a, b) => (b.goals || 0) - (a.goals || 0) || (b.ovr || 0) - (a.ovr || 0));
    const byAssist = [...pool].sort((a, b) => (b.assists || 0) - (a.assists || 0) || (b.ovr || 0) - (a.ovr || 0));
    const gks      = pool.filter(p => p.grp === "GK").sort((a, b) => (b.cs || 0) - (a.cs || 0) || (b.ovr || 0) - (a.ovr || 0));
    const defs     = pool.filter(p => p.grp === "CB" || p.grp === "Fullback").sort((a, b) => (b.cs || 0) - (a.cs || 0) || fc26OverallImpact(b, APP) - fc26OverallImpact(a, APP));
    const mids     = pool.filter(p => p.grp === "Midfielder" || p.grp === "CAM").sort((a, b) => fc26OverallImpact(b, APP) - fc26OverallImpact(a, APP));
    const bdorLead  = byBdor[0] || byImpact[0];
    const topScorer = byGoals[0] || byImpact[0];
    const playmaker = byAssist.find(p => p.pid !== topScorer.pid) || byAssist[0] || byImpact[0];
    const gkWall    = gks[0] || null;
    const defAnchor = defs[0] || null;
    const engine    = mids.find(p => p.pid !== bdorLead.pid && p.pid !== topScorer.pid) || mids[0] || defs[0] || byImpact[1] || byImpact[0];
    return { byImpact, bdorLead, topScorer, playmaker, gkWall, defAnchor, engine };
  }

  // Deduplicated Player Dossier (tracks usedKeys per render so zero copy-paste across cards!)
  function buildPlayerDossier(p, ctx, app, kitMap, usedKeys) {
    if (!p) return { shirt: "", title: "", pastClub: "", accolades: "", bdorRank: 0, lines: [] };
    const shirt = inferShirt(p, kitMap);
    const title = (p.titlesInfo && p.titlesInfo.primary && p.titlesInfo.primary.label) ? p.titlesInfo.primary.label : "";
    const pastClub = getPastClub(p);
    const rawAcc = formatAccolades(p);
    const accolades = (rawAcc && !/point to prove|rising expectations/i.test(rawAcc)) ? rawAcc : "";
    const bdorRank = fc26BdorRank(p, app);

    const candidates = [];
    if (bdorRank > 0 && bdorRank <= 15) {
      const raceTag = bdorRank <= 3 ? "frontrunner" : (bdorRank <= 8 ? "serious contender" : "dark horse");
      candidates.push({
        key: "bdor:" + p.pid,
        text: "Sitting #" + bdorRank + " in the World Player of the Year race, " + p.name + " (" + shirt + ") carries genuine " + raceTag + " momentum into every fixture."
      });
    }
    if (accolades) {
      candidates.push({
        key: "acc:" + p.pid,
        text: "With " + accolades + " already on his CV, pundits expect " + p.name + " to set the tone when the pressure spikes."
      });
    } else if (title && title !== "Key Figure" && title !== "First-Team Star") {
      candidates.push({
        key: "title:" + p.pid,
        text: "Carrying " + title + " status in the " + shirt + ", " + p.name + " anchors the standard for " + (p.club || (ctx && ctx.club) || "the club") + "."
      });
    }
    if (pastClub) {
      candidates.push({
        key: "past:" + p.pid,
        text: "Former " + pastClub + " ties add an extra edge to how supporters judge " + p.name + "'s rise."
      });
    }
    if (ctx && ctx.scenario === "DARK_HORSE") {
      candidates.push({ key: "sc:dark", text: "With " + ctx.club + " hunting as dark horses from " + ctx.rankOrd + ", nights like this turn outsiders into contenders." });
    } else if (ctx && ctx.scenario === "DERBY_CLASH" && ctx.derbyName) {
      candidates.push({ key: "sc:derby", text: ctx.derbyName + " stakes amplify every touch, goal, and duel against " + ctx.rival + "." });
    } else if (ctx && ctx.scenario === "CLINCHER") {
      candidates.push({ key: "sc:clinch", text: "With silverware within touching distance, every shift from " + p.name + " writes another title-clinching chapter." });
    } else if (ctx && ctx.scenario === "BOTTLING_ALARM") {
      candidates.push({ key: "sc:bottle", text: "Under real slip-up scrutiny with " + ctx.rival + " lurking, big-game composure is the only currency that counts." });
    }

    const lines = [];
    for (const c of candidates) {
      if (usedKeys && usedKeys.has(c.key)) continue;
      if (usedKeys) usedKeys.add(c.key);
      lines.push(c.text);
    }
    return { shirt, title, pastClub, accolades, bdorRank, lines };
  }

  // 5. TABLE, DERBY & MATCHUP CONTEXT EXTRACTOR
  function extractTableContext(APP) {
    const live = (APP && APP.live) || {};
    const lg = live.league || {};
    const c = (APP && APP.campaign) || {};
    const meters = c.meters || { board: 68, locker: 72, media: 32 };

    const club = live.club || "Your Club";
    const rank = Number(lg.rank) || 0;
    const total = Number(lg.total) || 20;
    const pts = Number(lg.pts) || 0;
    const played = Number(lg.played ?? lg.mp ?? lg.games ?? ((lg.w || lg.wins || 0) + (lg.d || lg.draws || 0) + (lg.l || lg.losses || 0))) || 0;
    const totalGames = total > 1 ? (total - 1) * 2 : 38;
    const dateStr = String(live.date || "");
    const isLateSeason = /Apr|May|-04-|-05-/i.test(dateStr);
    const isMay = /May|-05-/i.test(dateStr);
    const gamesLeft = played > 0 ? Math.max(0, totalGames - played) : (isMay ? 3 : (isLateSeason ? 7 : Math.max(10, totalGames - Math.round(pts / 1.75))));

    const rivalCandidates = [lg.above, lg.below, lg.leader].filter(x => x && normClub(x) !== normClub(club));
    let derbyName = null, derbyRival = null;
    for (const rc of rivalCandidates) {
      const dm = findDerbyMatch(club, rc);
      if (dm) { derbyName = dm; derbyRival = rc; break; }
    }
    const directRival = derbyRival || (rank === 1 ? (lg.below || "the chasing pack") : (lg.above || lg.leader || "the leaders"));

    let gap = null;
    if (typeof lg.gap === "number") gap = Math.abs(lg.gap);
    else if (typeof lg.gap_to_top === "number" && rank > 1) gap = Math.abs(lg.gap_to_top);
    else if (typeof lg.above_pts === "number" && rank > 1) gap = Math.abs(lg.above_pts - pts);
    else if (typeof lg.below_pts === "number" && rank === 1) gap = Math.abs(pts - lg.below_pts);
    else if (typeof lg.leader_pts === "number" && rank > 1) gap = Math.abs(lg.leader_pts - pts);

    const rawForm = lg.form || live.form || (c.career && c.career.recent_form) || c.recent_form || c.form || "";
    const formArr = Array.isArray(rawForm)
      ? rawForm.map(x => String(x).toUpperCase()[0])
      : String(rawForm).toUpperCase().replace(/[^WDL]/g, "").split("");
    const recent3 = formArr.slice(-3);
    const recentSlip = recent3.length >= 2 && recent3.filter(x => x !== "W").length >= 2;
    const hotStreak  = recent3.length >= 3 && recent3.every(x => x === "W");

    let scenario = "TRAP_GAME", badge = "CLIMB MODE", toneCls = "mid";
    let subtitle = rank ? (ordNum(rank) + " of " + total + " · " + pts + " pts") : "Awaiting League Standings";

    if (!rank) {
      scenario = "DARK_HORSE"; badge = "PRE-SEASON BUILD"; toneCls = "mid";
    } else if (rank === 1 && ((gap !== null && gap > gamesLeft * 3) || (isMay && gamesLeft <= 2 && (gap === null || gap >= 6)))) {
      scenario = "CLINCHER"; badge = "🏆 TITLE CLINCHER"; toneCls = "gold";
      subtitle = "1st (" + pts + " pts) · Hands on the silverware";
    } else if (derbyName && rank <= 6) {
      scenario = "DERBY_CLASH"; badge = "⚔️ " + derbyName.toUpperCase(); toneCls = "warn";
      subtitle = ordNum(rank) + " (" + pts + " pts) · Direct rivalry vs " + directRival;
    } else if (rank <= 2 && (recentSlip || meters.media >= 62 || meters.locker < 52)) {
      scenario = "BOTTLING_ALARM"; badge = "🚨 SLIP-UP ALARM"; toneCls = "warn";
      subtitle = ordNum(rank) + " (" + pts + " pts) · Pressure spiking with " + directRival + " lurking";
    } else if (rank <= 4 && (gamesLeft <= 8 || isLateSeason)) {
      scenario = "FINAL_RUN_IN"; badge = "⏳ FINAL RUN-IN"; toneCls = "gold";
      subtitle = ordNum(rank) + " (" + pts + " pts) · ~" + gamesLeft + " matches left vs " + directRival;
    } else if (rank <= 2 && (gap === null || gap <= 3)) {
      scenario = "SIX_POINTER"; badge = "🔥 SIX-POINTER RACE"; toneCls = "gold";
      subtitle = ordNum(rank) + " (" + pts + " pts) · Neck-and-neck with " + directRival + (gap !== null ? " (" + gap + " pt gap)" : "");
    } else if (rank === 1 && gap !== null && gap >= 4) {
      scenario = "FRONT_RUNNER"; badge = "👑 FRONT-RUNNER"; toneCls = "good";
      subtitle = "1st (" + pts + " pts) · +" + gap + " pts ahead of " + directRival;
    } else if (rank <= 5) {
      scenario = "DARK_HORSE"; badge = "🐴 DARK HORSE CHASE"; toneCls = "good";
      subtitle = ordNum(rank) + " (" + pts + " pts) · Hunting down " + directRival + (gap !== null ? " (" + gap + " pts back)" : "");
    } else {
      scenario = "TRAP_GAME"; badge = "⚡ CLIMB & TRAP WATCH"; toneCls = "mid";
      subtitle = ordNum(rank) + " (" + pts + " pts) · Chasing " + directRival;
    }

    return {
      club, rank, rankOrd: ordNum(rank), total, pts, played, gamesLeft, gap,
      rival: directRival, derbyName, scenario, badge, toneCls, subtitle,
      meters, formArr, recentSlip, hotStreak, isLateSeason
    };
  }

  function pickPersona(id, fallbackIdx) {
    const matches = DATA.FAN_PULSE_DB.personas.filter(x => x.id === id);
    if (matches.length > 1) return pickFresh(matches, "per_" + id);
    return matches[0]
      || DATA.FAN_PULSE_DB.personas[fallbackIdx || 0]
      || DATA.FAN_PULSE_DB.personas[0];
  }

  function pickEra(category, keyPrefix) {
    const eras = DATA.FOOTBALL_LEXICON.tacticalEra;
    const pool = (eras && Array.isArray(eras[category])) ? eras[category] : (eras.general || []);
    return pickFresh(pool, keyPrefix);
  }

  global.FC26_TEXT_CLEANER = { cleanLeagueName, cleanText: cleanFootballText, cleanDeep };
  global.FC26_MEDIA_CORE = {
    cleanLeagueName, cleanFootballText, cleanDeep,
    parseDay, daysAgo, isFresh, fmtAgeBadge,
    hashStr, computeStateSeed, syncMediaSeed, pickFresh,
    ordNum, normClub, findDerbyMatch, buildKitMap, inferShirt,
    roleBucket, verbBucket, describeAbilityTier, describeAgeFlavor, fillTemplate,
    formatStatsNote, formatAccolades, getPastClub,
    fc26BdorRank, fc26OverallImpact, pickSquadSpotlights,
    buildPlayerDossier, extractTableContext, pickPersona, pickEra
  };
})(window);