// ============================================================================
// FC26 CAREER SUITE — TWO-SPEED MEDIA ENGINE (v7.0)
// Builders: CommandMirror, MediaDesk, ClubBlogs (7-21d) & FanPulse (0-3d/14d)
// ============================================================================
(function (global) {
  "use strict";

  const DATA = global.FC26_MEDIA_DATA;
  const CORE = global.FC26_MEDIA_CORE;
  if (!DATA || !CORE) { console.error("[FC26] media_data.js & media_core.js must load before media_engine.js"); return; }

  const { CONFIG, FOOTBALL_LEXICON, DERBY_DB, LEGEND_COMBOS_DB, MEDIA_QUOTES_DB, FAN_PULSE_DB, HISTORIC_RUNS_DB } = DATA;
  const {
    cleanDeep, parseDay, daysAgo, isFresh, fmtAgeBadge,
    syncMediaSeed, pickFresh, ordNum, normClub, buildKitMap, inferShirt,
    roleBucket, verbBucket, describeAbilityTier, describeAgeFlavor, fillTemplate,
    formatStatsNote, formatAccolades, getPastClub,
    fc26BdorRank, fc26OverallImpact, pickSquadSpotlights,
    buildPlayerDossier, extractTableContext, pickPersona, pickEra
  } = CORE;

  function getSquadPool(APP) {
    const allPlayers = Array.isArray(APP && APP.wiki) ? APP.wiki : [];
    const squad = allPlayers.filter(p => p.isU).sort((a, b) => fc26OverallImpact(b, APP) - fc26OverallImpact(a, APP));
    const pool = squad.length >= 3 ? squad : (squad.length > 0 ? squad : allPlayers.slice(0, 25));
    return { allPlayers, squad, pool };
  }

  function findFreshTrophy(APP, todayNum, maxDays) {
    const evs = Array.isArray(APP && APP.autoEvents) ? APP.autoEvents : [];
    const pulse = Array.isArray(APP && APP.campaign && APP.campaign.pulse) ? APP.campaign.pulse : [];
    return evs.find(e =>
      String(e.scope || "").toUpperCase() === "CLUB" &&
      String(e.cat || "").toUpperCase() === "AWARDS" &&
      /CHAMPIONS|WINNERS|LIFT|CROWN|TROPHY/i.test(e.headline || "") &&
      isFresh(e.date, todayNum, maxDays)
    ) || pulse.find(p =>
      String(p.kind || "").toUpperCase() === "TROPHY" &&
      isFresh(p.date, todayNum, maxDays)
    ) || null;
  }

  function resolveEasterEggs(ctx, spots, kitMap) {
    const eggs = DATA.EASTER_EGGS;
    if (!eggs) return [];
    const uScorer = spots.topScorer || {};
    const uMaker  = spots.playmaker || spots.bdorLead || {};
    const uWall   = (spots.gkWall && (spots.gkWall.cs || 0) > 0) ? spots.gkWall : (spots.defAnchor || {});
    const eggMap = {
      club: ctx.club, rival: ctx.rival, pts: ctx.pts, rankOrd: ctx.rankOrd,
      derbyName: ctx.derbyName || "Derby",
      scorer: uScorer.name || ctx.club, scorerGoals: uScorer.goals || 0,
      maker: uMaker.name || ctx.club, makerAssists: uMaker.assists || 0,
      wall: uWall.name || ctx.club, wallCS: uWall.cs || 0, wallShirt: inferShirt(uWall, kitMap)
    };
    const out = [];
    for (const m of (eggs.milestones || [])) {
      const hitPts    = m.minPts    ? (ctx.pts >= m.minPts && (!m.rankMax || ctx.rank <= m.rankMax)) : true;
      const hitMinRk  = m.minRank   ? (ctx.rank > 0 && ctx.rank >= m.minRank) : true;
      const hitMaxRk  = m.maxRank   ? (ctx.rank > 0 && ctx.rank <= m.maxRank) : true;
      const hitPlayed = m.minPlayed ? ((ctx.played || 0) >= m.minPlayed) : true;
      const hitG      = m.minGoals   ? ((uScorer.goals || 0) >= m.minGoals) : true;
      const hitA      = m.minAssists ? ((uMaker.assists || 0) >= m.minAssists) : true;
      const hitCS     = m.minCS      ? ((uWall.cs || 0) >= m.minCS) : true;
      const hitDerby  = m.anyDerby   ? Boolean(ctx.derbyName) : (m.derby ? (ctx.derbyName === m.derby) : true);
      const hitSc     = m.scenario   ? (ctx.scenario === m.scenario) : true;
      if (hitPts && hitMinRk && hitMaxRk && hitPlayed && hitG && hitA && hitCS && hitDerby && hitSc) {
        const line = pickFresh(m.texts, "egg_m_" + m.id);
        if (line) out.push({ persona: pickPersona(m.who, 0), lifeLabel: m.badge || "🔥 MILESTONE", lifeCls: "egg", text: fillTemplate(line, eggMap) });
      }
    }
    const rarePick = pickFresh(eggs.rareTerrace || [], "egg_rare");
    if (rarePick && rarePick.text) {
      out.push({ persona: pickPersona(rarePick.who, 0), lifeLabel: "🥚 RARE DROP", lifeCls: "egg", text: fillTemplate(rarePick.text, eggMap) });
    }
    return out;
  }

  // --------------------------------------------------------------------------
  // 1. LIGHTWEIGHT COMMAND MIRROR (ZERO SQUAD SORTING, ZERO LOCALSTORAGE)
  // --------------------------------------------------------------------------
  function buildCommandMirror(APP) {
    syncMediaSeed(APP);
    const ctx = extractTableContext(APP);
    const allPlayers = Array.isArray(APP && APP.wiki) ? APP.wiki : [];
    const squad = allPlayers.filter(p => p.isU);
    const top = squad.length ? squad.reduce((best, p) => (fc26OverallImpact(p, APP) > fc26OverallImpact(best, APP) ? p : best), squad[0]) : null;
    const kitMap = buildKitMap(APP);
    const chantPool = FAN_PULSE_DB.chants[ctx.scenario] || FAN_PULSE_DB.chants.star_hot;
    const rawChant = pickFresh(chantPool, "cmd_chant_" + ctx.scenario);
    const chant = fillTemplate(rawChant, {
      club: ctx.club, rival: ctx.rival,
      star: top ? top.name.split(" ").slice(-1)[0] : ctx.club,
      shirt: top ? inferShirt(top, kitMap) : "#10"
    });
    return { ctx, chant };
  }

  // --------------------------------------------------------------------------
  // 2. BROADCAST STUDIO (DEDUPLICATED DOSSIERS + BREAKING REACTIONS)
  // --------------------------------------------------------------------------
  function buildMediaDesk(APP) {
    syncMediaSeed(APP);
    const ctx = extractTableContext(APP);
    const club = ctx.club;
    const { pool } = getSquadPool(APP);
    if (pool.length === 0) return [];

    const kitMap = buildKitMap(APP);
    const todayNum = parseDay((APP && APP.live && APP.live.date) || "");
    const spots = pickSquadSpotlights(pool, APP);
    const star = spots.bdorLead || pool[0];
    const usedDossier = new Set();
    const cards = [];

    // Helper: deterministic hash & exact sub-role from EA FC 26 pos IDs + grp
    const stableHash = (str) => {
      let h = 2166136261;
      const s = String(str || "");
      for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619); }
      return (h >>> 0);
    };
    const exactSubRole = (p) => {
      if (!p) return "Striker";
      const code = Number(p.pos);
      if (Number.isFinite(code)) {
        if (code === 0) return "GK";
        if ([2, 3, 7, 8].includes(code)) return "Fullback";
        if ([1, 4, 5, 6].includes(code)) return "CB";
        if ([9, 10, 11].includes(code)) return "CDM";
        if ([13, 14, 15].includes(code)) return "CM";
        if ([17, 18, 19].includes(code)) return "CAM";
        if ([12, 16, 20, 22, 23, 27].includes(code)) return "Winger";
        if ([21, 24, 25, 26].includes(code)) return "Striker";
      }
      if (p.grp === "GK" || p.grp === "CB" || p.grp === "Fullback" || p.grp === "CAM") return p.grp;
      if (p.grp === "Midfielder") return "CM";
      return "Winger";
    };
    const inferPlayerStyle = (p, subRole) => {
      const g = Number(p && p.goals) || 0;
      const a = Number(p && p.assists) || 0;
      const cs = Number(p && p.cs) || 0;
      if (subRole === "GK") return "gk";
      if (subRole === "CB") return "stopper";
      if (subRole === "Fullback") return (a >= 4 ? "pace" : "stopper");
      if (subRole === "CDM") return "anchor";
      if (g >= 8 && a >= 6 && g < a * 2.2) return "allround";
      if (a >= 5 && a >= g * 0.9) return (subRole === "Winger" || subRole === "CAM" ? "flair" : "creator");
      if (g >= 6 && g >= a * 1.6) return "scorer";
      if (subRole === "Winger") return "flair";
      if (subRole === "Striker") return "scorer";
      if (subRole === "CAM") return "allround";
      return cs >= 6 ? "anchor" : "creator";
    };
    const pickConsistentLegend = (p) => {
      const subRole = exactSubRole(p);
      const broadRole = roleBucket(p.grp);
      const style = inferPlayerStyle(p, subRole);
      const pNameLow = String(p.name || "").toLowerCase();
      const pidSeed = stableHash("leg|" + (p.pid || p.name));
      const candidates = LEGEND_COMBOS_DB.legends.filter(l => {
        const lLow = l.name.toLowerCase();
        return !pNameLow.includes(lLow) && !lLow.includes(pNameLow);
      });
      let best = candidates[0] || LEGEND_COMBOS_DB.legends[0], bestScore = -999;
      for (const leg of candidates) {
        let sc = 0;
        if (Array.isArray(leg.posGroups) && leg.posGroups.includes(subRole)) sc += 45;
        else if (Array.isArray(leg.roles) && (leg.roles.includes(broadRole) || leg.roles.includes(p.grp))) sc += 15;
        else sc -= 40;
        if (leg.style === style) sc += 22;
        else if ((style === "allround" && (leg.style === "flair" || leg.style === "scorer")) || (style === "flair" && leg.style === "allround")) sc += 10;
        else if (style === "scorer" && leg.style === "pace" && subRole === "Winger") sc += 8;
        // Stable tie-breaker locked to player ID (never rotates by date!)
        sc += (stableHash(pidSeed + "|" + leg.name) % 7);
        if (sc > bestScore) { bestScore = sc; best = leg; }
      }
      return best;
    };

    const byImp = [...pool].sort((a, b) => fc26OverallImpact(b, APP) - fc26OverallImpact(a, APP));
    const attackers = byImp.filter(p => roleBucket(p.grp) === "Forward");
    const wingers   = byImp.filter(p => exactSubRole(p) === "Winger");
    const strikers  = byImp.filter(p => exactSubRole(p) === "Striker");
    const mids      = byImp.filter(p => roleBucket(p.grp) === "Midfielder");

    // Card 1: Table & Matchup Headline
    const scList = MEDIA_QUOTES_DB.templates.table_matchup[ctx.scenario] || MEDIA_QUOTES_DB.templates.table_matchup.DARK_HORSE;
    const tplTable = pickFresh(scList, "tbl_" + ctx.scenario);
    const perTable = MEDIA_QUOTES_DB.personas.find(x => x.id === tplTable.persona) || MEDIA_QUOTES_DB.personas[2];
    const card1Body = fillTemplate(tplTable.body, {
      club, rival: ctx.rival, derbyName: ctx.derbyName || "Rivalry",
      rankOrd: ctx.rankOrd, pts: ctx.pts,
      idiom: pickFresh(FOOTBALL_LEXICON.idioms.title_race, "idmT"),
      slumpIdiom: pickFresh(FOOTBALL_LEXICON.idioms.slump, "slpT"),
      era: pickEra("general", "eraT"),
      atmo: pickFresh(FOOTBALL_LEXICON.atmosphere, "atmT"),
      verb: pickFresh(FOOTBALL_LEXICON.actionVerbs.attack, "vrbT")
    });
    const starDos1 = buildPlayerDossier(star, ctx, APP, kitMap, usedDossier);
    cards.push({
      persona: perTable,
      hookBadge: ctx.badge,
      hl: fillTemplate(tplTable.hl, { club, rival: ctx.rival, derbyName: ctx.derbyName || "Rivalry", rankOrd: ctx.rankOrd, pts: ctx.pts }),
      body: card1Body + (starDos1.lines[0] && !card1Body.includes(star.name) ? (" " + starDos1.lines[0]) : "")
    });

    // Card 2: Legend Style Bridge (locked consistently by exact position + playstyle + player ID)
    const leg = pickConsistentLegend(star);
    const tpl1 = pickFresh(MEDIA_QUOTES_DB.templates.legend_bridge, "tpl1");
    const per1 = MEDIA_QUOTES_DB.personas.find(x => x.id === tpl1.persona) || MEDIA_QUOTES_DB.personas[1];
    const legBody = fillTemplate(tpl1.body, {
      legend: leg.name, legendHook: leg.hook, player: star.name, club: star.club || club,
      shirt: inferShirt(star, kitMap),
      title: (star.titlesInfo && star.titlesInfo.primary) ? star.titlesInfo.primary.label : "First-Team Star",
      adj: pickFresh(FOOTBALL_LEXICON.roleAdj[roleBucket(star.grp)], "adj1"),
      verb: pickFresh(FOOTBALL_LEXICON.actionVerbs[verbBucket(star.grp)], "vrb1b"),
      idiom: pickFresh(FOOTBALL_LEXICON.idioms.dominance, "idm1"),
      era: pickEra(verbBucket(star.grp) === "attack" ? "attack" : "control", "era1"),
      atmo: pickFresh(FOOTBALL_LEXICON.atmosphere, "atm1")
    });
    cards.push({
      persona: per1,
      hookBadge: "LEGEND COMPARISON · " + leg.name.toUpperCase(),
      hl: fillTemplate(tpl1.hl, { legend: leg.name, player: star.name, club: star.club || club, verb: pickFresh(FOOTBALL_LEXICON.actionVerbs[verbBucket(star.grp)], "vrb1") }),
      body: legBody + (starDos1.lines[1] ? (" " + starDos1.lines[1]) : "")
    });

    // Card 3: Famous Combo Blueprint (impact-sorted units, stat-matched & stably locked per trio/duo/spine)
    const unitCandidates = [];
    const lastName = (p) => String(p.name || "").split(" ").slice(-1)[0];
    const lockCombo = (list, unitKey, prefStyle) => {
      if (!list.length) return LEGEND_COMBOS_DB.combos[0];
      let best = list[0], bestSc = -999;
      for (const c of list) {
        let sc = (c.style === prefStyle ? 25 : 0) + (stableHash(unitKey + "|" + c.id) % 9);
        if (sc > bestSc) { bestSc = sc; best = c; }
      }
      return best;
    };

    if (attackers.length >= 3) {
      const f3 = attackers.slice(0, 3);
      const f3Key = f3.map(x => x.pid || x.name).sort().join("-");
      const sumG = f3.reduce((s, x) => s + (x.goals || 0), 0);
      const sumA = f3.reduce((s, x) => s + (x.assists || 0), 0);
      const prefStyle = sumA >= sumG * 0.65 ? "creator" : (sumG >= sumA * 1.9 ? "scorer" : "allround");
      const combo = lockCombo(LEGEND_COMBOS_DB.combos.filter(c => c.type === "front3"), f3Key, prefStyle);
      const score = f3.reduce((s, x) => s + fc26OverallImpact(x, APP), 0) / 3 + (sumG + sumA) * 0.12;
      unitCandidates.push({ combo, names: f3.map(lastName).join("–"), lead: f3[0], score });
    }
    if (mids.length >= 3) {
      const m3 = mids.slice(0, 3);
      const m3Key = m3.map(x => x.pid || x.name).sort().join("-");
      const hasCdm = m3.some(x => exactSubRole(x) === "CDM");
      const sumA = m3.reduce((s, x) => s + (x.assists || 0), 0);
      const prefStyle = hasCdm ? "anchor" : (sumA >= 12 ? "creator" : "allround");
      const combo = lockCombo(LEGEND_COMBOS_DB.combos.filter(c => c.type === "midfield"), m3Key, prefStyle);
      const score = m3.reduce((s, x) => s + fc26OverallImpact(x, APP), 0) / 3 + sumA * 0.15;
      unitCandidates.push({ combo, names: m3.map(lastName).join("–"), lead: m3[0], score });
    }
    if (wingers.length >= 2) {
      const w2 = wingers.slice(0, 2);
      const combo = LEGEND_COMBOS_DB.combos.find(c => c.id === "robbery");
      const sumGA = w2.reduce((s, x) => s + (x.goals || 0) + (x.assists || 0), 0);
      const score = w2.reduce((s, x) => s + fc26OverallImpact(x, APP), 0) / 2 + sumGA * 0.14 - 1.5;
      if (combo) unitCandidates.push({ combo, names: w2.map(lastName).join(" & "), lead: w2[0], score });
    }
    if (strikers.length >= 2) {
      const s2 = strikers.slice(0, 2);
      const combo = LEGEND_COMBOS_DB.combos.find(c => c.id === "two_headed");
      const sumG = s2.reduce((s, x) => s + (x.goals || 0), 0);
      const score = s2.reduce((s, x) => s + fc26OverallImpact(x, APP), 0) / 2 + sumG * 0.16 - 1.5;
      if (combo) unitCandidates.push({ combo, names: s2.map(lastName).join(" & "), lead: s2[0], score });
    }
    if (spots.gkWall && spots.defAnchor && mids.length >= 1 && (spots.gkWall.cs || 0) >= 6) {
      const sp3 = [spots.gkWall, spots.defAnchor, mids[0]];
      const combo = LEGEND_COMBOS_DB.combos.find(c => c.id === "spine");
      const score = sp3.reduce((s, x) => s + fc26OverallImpact(x, APP), 0) / 3 + (spots.gkWall.cs || 0) * 0.25;
      if (combo) unitCandidates.push({ combo, names: sp3.map(lastName).join("–"), lead: spots.defAnchor, score });
    }

    unitCandidates.sort((a, b) => b.score - a.score);
    const pickedUnit = unitCandidates[0] || {
      combo: LEGEND_COMBOS_DB.combos.find(c => c.id === "two_headed") || LEGEND_COMBOS_DB.combos[0],
      names: byImp.slice(0, 2).map(lastName).join(" & "),
      lead: byImp[0]
    };
    const comboPick = pickedUnit.combo;
    const comboNames = pickedUnit.names;
    const comboLead = pickedUnit.lead;
    const tpl2 = pickFresh(MEDIA_QUOTES_DB.templates.combo_spotlight, "tpl2");
    const per2 = MEDIA_QUOTES_DB.personas.find(x => x.id === tpl2.persona) || MEDIA_QUOTES_DB.personas[2];
    const leadDos = buildPlayerDossier(comboLead, ctx, APP, kitMap, usedDossier);
    const comboBody = fillTemplate(tpl2.body, {
      club, names: comboNames, combo: comboPick.name, comboDesc: comboPick.desc,
      idiom: pickFresh(FOOTBALL_LEXICON.idioms.tactical, "idm2"),
      era: pickEra(comboPick.eraCat || "attack", "era2")
    });
    cards.push({
      persona: per2,
      hookBadge: "COMBO BLUEPRINT · " + comboPick.name.split("(")[0].trim().toUpperCase(),
      hl: fillTemplate(tpl2.hl, { club, names: comboNames, combo: comboPick.name.split("(")[0].trim() }),
      body: comboBody + (leadDos.lines[0] ? (" " + leadDos.lines[0]) : "")
    });

    // Card 4: Deep Context Storyline Spotlight
    const totalSquadGoals = pool.reduce((s, x) => s + (x.goals || 0), 0);
    const scorer = spots.topScorer || star;
    const scorerShare = totalSquadGoals > 0 ? Math.round(((scorer.goals || 0) / totalSquadGoals) * 100) : 34;

    const oldGuard     = pool.find(p => (p.age || 0) >= 31 && (p.ovr || 0) >= 78);
    const secondSeason = pool.find(p => p.pid !== star.pid && (p.age || 0) <= 23 && ((p.gboy || 0) > 0 || (p.pot || 0) >= 83 || (p.ovr || 0) >= 78));
    const droughtStar  = pool.find(p => (p.age || 0) >= 24 && (p.ovr || 0) >= 82 && (p.leagueTotal || 0) === 0 && (p.bdor || 0) === 0);
    const exClubStar   = pool.find(p => getPastClub(p) !== "");
    const contractStar = pool.find(p => p.pid !== star.pid && (p.ovr || 0) >= 84) || scorer;

    const storyCandidates = [{ key: "big_game_merchant", badge: "BIG-GAME VERDICT", player: scorer }];
    if (secondSeason) storyCandidates.push({ key: "second_season", badge: "SECOND-SEASON WATCH", player: secondSeason });
    if (oldGuard)     storyCandidates.push({ key: "old_guard",     badge: "OLD GUARD · LAST DANCE", player: oldGuard });
    if (scorerShare >= 28 || (scorer.goals || 0) >= 20) storyCandidates.push({ key: "one_man_band", badge: "FIREPOWER WATCH", player: scorer });
    if (droughtStar)  storyCandidates.push({ key: "trophy_drought", badge: "TROPHY DROUGHT", player: droughtStar });
    if (exClubStar)   storyCandidates.push({ key: "past_club",      badge: "EX-CLUB NARRATIVE", player: exClubStar });
    if (contractStar) storyCandidates.push({ key: "contract_noise", badge: "TRANSFER & CONTRACT NOISE", player: contractStar });

    const pickedStory = pickFresh(storyCandidates, "storyType") || storyCandidates[0];
    const sPool = MEDIA_QUOTES_DB.templates.storylines[pickedStory.key] || MEDIA_QUOTES_DB.templates.storylines.big_game_merchant;
    const tpl4 = pickFresh(sPool, "tpl4_" + pickedStory.key);
    const per4 = MEDIA_QUOTES_DB.personas.find(x => x.id === tpl4.persona) || MEDIA_QUOTES_DB.personas[0];
    const sp = pickedStory.player || scorer;
    const pastClubName = getPastClub(sp) || "his former club";

    const storyMap = {
      player: sp.name, club: sp.club || club, rival: ctx.rival,
      shirt: inferShirt(sp, kitMap), age: sp.age || 23,
      tierLabel: describeAbilityTier(sp),
      rankOrd: ctx.rankOrd, sharePct: Math.max(scorerShare, 28),
      title: (sp.titlesInfo && sp.titlesInfo.primary) ? sp.titlesInfo.primary.label : "Key Figure",
      statsNote: formatStatsNote(sp), accoladeNote: formatAccolades(sp), pastClub: pastClubName,
      adj: pickFresh(FOOTBALL_LEXICON.roleAdj[roleBucket(sp.grp)], "adj4"),
      verb: pickFresh(FOOTBALL_LEXICON.actionVerbs[verbBucket(sp.grp)], "vrb4"),
      idiom: pickFresh(FOOTBALL_LEXICON.idioms.title_race, "idm4"),
      slumpIdiom: pickFresh(FOOTBALL_LEXICON.idioms.slump, "slp4"),
      era: pickEra("general", "era4"),
      atmo: pickFresh(FOOTBALL_LEXICON.atmosphere, "atm4")
    };
    cards.push({
      persona: per4,
      hookBadge: pickedStory.key === "past_club" ? ("EX-CLUB · " + pastClubName.toUpperCase()) : pickedStory.badge,
      hl: fillTemplate(tpl4.hl, storyMap),
      body: fillTemplate(tpl4.body, storyMap)
    });

    // Card 5: World Player of the Year #1 Spotlight (fresh angle — zero copy-pasted dossier lines!)
    const bLead = spots.bdorLead;
    const bRank = fc26BdorRank(bLead, APP);
    if (bLead && bRank <= 10) {
      const bShirt = inferShirt(bLead, kitMap);
      const bOut = bLead.grp === "GK"
        ? ((bLead.cs || 0) + " clean sheets in " + (bLead.apps || 0) + " appearances")
        : ((bLead.goals || 0) + " goals and " + (bLead.assists || 0) + " assists in " + (bLead.apps || 0) + " appearances");
      const pBdor = MEDIA_QUOTES_DB.personas[1] || MEDIA_QUOTES_DB.personas[0];
      cards.push({
        persona: pBdor,
        hookBadge: "WORLD PLAYER OF THE YEAR #" + bRank + " SPOTLIGHT",
        hl: bLead.name + " (" + bShirt + ") is running the whole show — not just the hype",
        body: "While raw goal charts always steal the loudest headlines, " + bLead.name + " (" + bOut + ") sits #" + bRank + " in the World Player of the Year race for a reason. The " + describeAbilityTier(bLead, "role") + " dictates every tempo swing, transition, and decisive spell at " + club + "."
      });
    }

    // Card 6: Unsung Backbone (GK / Defender / Engine)
    const wallPick = (spots.gkWall && (spots.gkWall.cs || 0) > 0) ? spots.gkWall : (spots.defAnchor || spots.engine);
    if (wallPick && wallPick.pid !== bLead.pid && wallPick.pid !== scorer.pid) {
      const wShirt = inferShirt(wallPick, kitMap);
      const wStat = (wallPick.cs || 0) > 0
        ? ((wallPick.cs || 0) + " clean sheets in " + (wallPick.apps || 0) + " apps")
        : ((wallPick.apps || 0) + " appearances");
      const pWall = MEDIA_QUOTES_DB.personas[2] || MEDIA_QUOTES_DB.personas[0];
      cards.push({
        persona: pWall,
        hookBadge: "UNSUNG HERO · " + (wallPick.grp || "SQUAD").toUpperCase(),
        hl: "Give " + wallPick.name + " (" + wShirt + ") his flowers — " + club + "'s quiet backbone",
        body: "Attackers always dominate the timeline, but this " + describeAbilityTier(wallPick, "role") + " (" + wStat + ") has been just as vital to " + club + "'s season. Supporters inside the stadium know exactly how much weight " + wallPick.name + " carries alongside " + scorer.name + " and " + bLead.name + "."
      });
    }

    // Prepend Day-to-Day Breaking Reaction (0-3d matchday) or Trophy Special (0-14d)
    const evsDesk = Array.isArray(APP && APP.autoEvents) ? APP.autoEvents : [];
    const freshTrophy = findFreshTrophy(APP, todayNum, CONFIG.lifespans.linger);
    const freshMatchEv = evsDesk.find(e =>
      String(e.scope || "").toUpperCase() === "CLUB" &&
      String(e.cat || "").toUpperCase() === "NEWS" &&
      isFresh(e.date, todayNum, CONFIG.lifespans.daily)
    );

    if (freshTrophy) {
      cards.unshift({
        persona: MEDIA_QUOTES_DB.personas[2] || MEDIA_QUOTES_DB.personas[0],
        hookBadge: "🏆 TROPHY SPECIAL · " + fmtAgeBadge(freshTrophy.date, todayNum, "LIVE"),
        hl: freshTrophy.headline || freshTrophy.hl || (club + " lift major silverware!"),
        body: (freshTrophy.body || ("Unforgettable scenes for " + club + " after adding another crown to the cabinet.")) + " With " + bLead.name + " and " + scorer.name + " (" + (scorer.goals || 0) + "G) setting the standard, this squad is building an era."
      });
    } else if (freshMatchEv) {
      const cleanDeskHl = String(freshMatchEv.headline || "")
        .replace(/^(?:HISTORIC!|FOUR-GOAL (?:HAUL!|MASTERCLASS:)|HAT-TRICK HERO[!:]|UNSTOPPABLE[!:]|BRACE SPOTLIGHT:|AT THE DOUBLE:|PLAYMAKING CLINIC[!:]|CREATIVE MASTERCLASS:|TWO ASSISTS:|VISION ON DISPLAY:|COMPLETE DISPLAY:|ALL-ROUND CLASS:|UNLIKELY HERO!|OFF THE MARK:|SHUTOUT:|BRICK WALL:|ON TARGET:|CREATIVE SPARK:|SEASON DEBUT:)\s*/i, "")
        .trim();
      cards.unshift({
        persona: MEDIA_QUOTES_DB.personas[3] || MEDIA_QUOTES_DB.personas[0],
        hookBadge: "⚡ MATCHDAY REACTION · " + fmtAgeBadge(freshMatchEv.date, todayNum, "TODAY"),
        hl: cleanDeskHl,
        body: (freshMatchEv.body || "") + " Nights like that are why " + club + " are setting the pace across every competition right now."
      });
    }

    return cards.slice(0, CONFIG.caps.mediaDesk);
  }

  // --------------------------------------------------------------------------
  // 3. LINGERING CLUB BLOGS & LONG-FORM COLUMNS (7–21 DAY LIFESPAN)
  // --------------------------------------------------------------------------
  function buildClubBlogs(APP) {
    syncMediaSeed(APP);
    const ctx = extractTableContext(APP);
    const club = ctx.club;
    const { pool } = getSquadPool(APP);
    if (pool.length === 0) return [];

    const kitMap = buildKitMap(APP);
    const todayNum = parseDay((APP && APP.live && APP.live.date) || "");
    const spots = pickSquadSpotlights(pool, APP);
    const bdorLead = spots.bdorLead || pool[0];
    const topScorer = spots.topScorer || pool[0];
    const playmaker = spots.playmaker || bdorLead;
    const wall = (spots.gkWall && (spots.gkWall.cs || 0) > 0) ? spots.gkWall : (spots.defAnchor || spots.engine || pool[0]);
    const bdorRk = fc26BdorRank(bdorLead, APP);
    const scorerRk = fc26BdorRank(topScorer, APP);

    const evList = Array.isArray(APP && APP.autoEvents) ? APP.autoEvents : [];
    const trophies = Array.isArray(APP && APP.campaign && APP.campaign.career && APP.campaign.career.trophies) ? APP.campaign.career.trophies : [];
    const curYear = Number((APP && APP.live && APP.live.year) || 0);
    const blogs = [];

    // Blog 1 (21D): Trophy / Silverware Deep Dive
    const trophyEv = findFreshTrophy(APP, todayNum, CONFIG.lifespans.trophy);
    const yearTrophy = trophies.find(t => Number(t.year) === curYear && normClub(t.club) === normClub(club));
    if (trophyEv || yearTrophy) {
      const tName = yearTrophy ? yearTrophy.name : (trophyEv.headline || trophyEv.hl || "Major Silverware");
      blogs.push({
        outlet: "THE PITCHSIDE · LONG READ",
        author: "Elena Vance & Club Desk",
        lifespan: "🏆 TROPHY ARCHIVE · 21D",
        lifeCls: "trophy",
        hl: `Inside the Era: How ${club} turned dominance into ${tName}`,
        body: `Winning trophies is hard; winning them while playing with this level of control is rarer still. Sitting ${ctx.rankOrd} on ${ctx.pts} points, ${club} didn't stumble into silverware—they suffocated opponents through ${bdorLead.name} (${inferShirt(bdorLead, kitMap)}), overwhelmed backlines through ${topScorer.name}'s ${topScorer.goals || 0} goals, and locked the door shut behind ${wall.name} (${(wall.cs || 0) > 0 ? ((wall.cs || 0) + " clean sheets") : ((wall.apps || 0) + " appearances")}).`,
        quote: `"You don't just beat this ${club} squad—you have to survive 90 minutes of ${bdorLead.name} controlling the clock and ${topScorer.name} punishing every blink."`
      });
    }

    // Blog 2 (7D): Monster Matchday Breakdown
    const bigMatchEv = evList.find(e =>
      String(e.scope || "").toUpperCase() === "CLUB" &&
      String(e.cat || "").toUpperCase() === "NEWS" &&
      /HISTORIC|FOUR-GOAL|HAT-TRICK|UNSTOPPABLE|PLAYMAKING|MASTERCLASS|BRACE/i.test(e.headline || "") &&
      isFresh(e.date, todayNum, CONFIG.lifespans.matchFeature)
    );
    if (bigMatchEv) {
      blogs.push({
        outlet: "TACTICAL NOTEBOOK · MATCHDAY FEATURE",
        author: "Diego Santoro",
        lifespan: "⚡ MATCHDAY FEATURE · " + fmtAgeBadge(bigMatchEv.date, todayNum, "7D ARC"),
        lifeCls: "daily",
        hl: `Tape Breakdown: ${bigMatchEv.headline}`,
        body: `${bigMatchEv.body || ""} Performances like that don't fade by the next training session—opposing managers across the division are already ripping up their defensive scouting reports ahead of facing ${club}.`,
        quote: `"Some matchdays live in the highlight reels all season long. That display just shifted the entire narrative around ${club}."`
      });
    }

    // Blog 3 (14D): Club Fanzine Whole-Squad Column
    const coStar = (topScorer && bdorLead && topScorer.pid !== bdorLead.pid)
      ? topScorer
      : [playmaker, spots.wonderkid, spots.engine, spots.defAnchor, ...pool]
          .find(p => p && bdorLead && p.pid !== bdorLead.pid);
    if (bdorLead && coStar) {
      const bdorAcc = formatAccolades(bdorLead);
      const pastC = getPastClub(coStar);
      const coRk = fc26BdorRank(coStar, APP);
      const sameLead = !!(topScorer && bdorLead.pid === topScorer.pid);
      const coStat = ((coStar.goals || 0) > 0 || (coStar.assists || 0) > 0)
        ? `${coStar.goals || 0}G / ${coStar.assists || 0}A`
        : ((coStar.cs || 0) > 0 ? `${coStar.cs} clean sheets` : `${coStar.apps || 0} appearances`);
      blogs.push({
        outlet: club.toUpperCase() + " FANZINE · WEEKLY COLUMN",
        author: "North Stand Editorial",
        lifespan: "📌 LINGERING COLUMN · 14D",
        lifeCls: "linger",
        hl: sameLead
          ? `${bdorLead.name} (${inferShirt(bdorLead, kitMap)}) leads the charge, ${coStar.name} (${inferShirt(coStar, kitMap)}) keeps the rhythm`
          : `${bdorLead.name} (${inferShirt(bdorLead, kitMap)}) is the heartbeat, ${coStar.name} (${inferShirt(coStar, kitMap)}) is the dagger`,
        body: sameLead
          ? `Spend five minutes on the timeline and everyone argues over how far ${describeAbilityTier(bdorLead)} ${bdorLead.name} (${bdorRk <= 15 ? ("#" + bdorRk + " in the World Player of the Year race, ") : ""}${bdorLead.goals || 0}G / ${bdorLead.assists || 0}A, ${bdorAcc}) can carry this side. Truth is, this ${club} campaign only works because the whole spine is humming at once: ${coStar.name}${pastC ? ("—a world away from his " + pastC + " days—") : ""} supplies the craft (${coStat}${coRk <= 15 ? (", #" + coRk + " World Player of the Year") : ""}), while ${wall.name} keeps the back door bolted.`
          : `Spend five minutes on the timeline and everyone argues over which ${describeAbilityTier(bdorLead)} deserves the biggest statue. Truth is, this ${club} campaign only works because the whole spine is humming at once: ${bdorLead.name} (${bdorRk <= 15 ? ("#" + bdorRk + " in the World Player of the Year race, ") : ""}${bdorLead.assists || 0} assists, ${bdorAcc}) bends every match to his tempo, while ${coStar.name}${pastC ? ("—a world away from his " + pastC + " days—") : ""} sits on ${coStar.goals || 0}G / ${coStar.assists || 0}A${coRk <= 15 ? (" (#" + coRk + " World Player of the Year)") : ""}.`,
        quote: `"Goals grab the front pages, ${sameLead ? coStar.name : bdorLead.name} writes the rhythm, and ${wall.name} keeps the fortress locked."`
      });
    }

    // Blog 4 (14D Fallback): Centurion / Spine Notebook
    if (blogs.length < CONFIG.caps.clubBlogs) {
      const defStar = (spots.defAnchor && spots.defAnchor.pid !== wall.pid) ? spots.defAnchor : wall;
      blogs.push({
        outlet: "THE PITCHSIDE · CAMPAIGN NOTEBOOK",
        author: "Marcus Sterling",
        lifespan: "📌 SEASON ARC · 14D",
        lifeCls: "linger",
        hl: ctx.pts >= 100 ? `Centurion Mentality: How ${club} broke the division on ${ctx.pts} points` : (ctx.pts >= 90 ? `Record-Pace Machine: ${club} storming ahead on ${ctx.pts} points` : (ctx.rank >= 15 ? `Battle for Survival: Where ${club} find a spark from ${ctx.rankOrd}` : `The Spine Behind ${club}'s ${ctx.rankOrd}-Place Push (${ctx.pts} pts)`)),
        body: `Rivals like ${ctx.rival} keep waiting for fatigue or complacency to creep in, yet ${club} keep finding extra gears. Between ${playmaker.name} (${playmaker.assists || 0}A) opening passing lanes and ${defStar.name} (${(defStar.cs || 0) > 0 ? ((defStar.cs || 0) + " clean sheets") : ((defStar.apps || 0) + " apps")}) anchoring the back, this squad looks built for sustained dominance—not just a purple patch.`,
        quote: `"Tables never lie after this many matchdays. ${club} aren't riding luck—they've set a standard the rest of the league can't live with."`
      });
    }

    return blogs.slice(0, CONFIG.caps.clubBlogs);
  }

  // --------------------------------------------------------------------------
  // 4. SUPPORTER PULSE (10 LIFESPAN-TAGGED POSTS + LIVE DEBATE + POLL)
  // --------------------------------------------------------------------------
  function buildFanPulse(APP) { const c = (APP && APP.live && APP.live.club) || "Your Club"; return { club: c, mood: [{ label: "Matchday Wire", status: "Active", cls: "gold" }], chant: "Matchday atmosphere building around " + c + " under the floodlights.", posts: [], debate: null };
    syncMediaSeed(APP);
    const ctx = extractTableContext(APP);
    const club = ctx.club;
    const { squad, pool } = getSquadPool(APP);
    if (pool.length === 0) return null;

    const kitMap = buildKitMap(APP);
    const liveObj = (APP && APP.live) || {};
    const lgObj = liveObj.league || {};
    const campaignObj = (APP && APP.campaign) || {};
    const pulseHist = Array.isArray(campaignObj.pulse) ? campaignObj.pulse : [];
    const evList = Array.isArray(APP && APP.autoEvents) ? APP.autoEvents : [];
    const todayNum = parseDay(liveObj.date);

    const spots = pickSquadSpotlights(pool, APP);
    const star = spots.byImpact[0] || pool[0];
    const uBdor = spots.bdorLead || star;
    const uScorer = spots.topScorer || star;
    const uMaker = spots.playmaker || uBdor;
    const uWall = (spots.gkWall && (spots.gkWall.cs || 0) > 0) ? spots.gkWall : (spots.defAnchor || spots.engine || star);
    const uDef = (spots.defAnchor && spots.defAnchor.pid !== uWall.pid) ? spots.defAnchor : null;
    const uEngine = (spots.engine && spots.engine.pid !== uScorer.pid && spots.engine.pid !== uBdor.pid) ? spots.engine : (spots.defAnchor || star);
    const wonderkid = pool.find(p => (p.age || 30) <= 21 && ((p.pot || 0) >= 83 || (p.ovr || 0) >= 76)) || null;
    const watchPlayer = pool.find(p => p.pid !== star.pid && (p.ovr || 0) >= 80 && (p.goals || 0) + (p.assists || 0) <= 2 && p.grp !== "GK" && p.grp !== "CB") || pool[Math.min(1, pool.length - 1)];
    const exPlayer = pool.find(p => getPastClub(p) !== "") || null;
    const uRk = fc26BdorRank(uBdor, APP);
    const uRkScorer = fc26BdorRank(uScorer, APP);

    const m = ctx.meters;
    const mgrStatus = m.board >= 72 && m.locker >= 70 ? "Backed to the Hilt" : (m.board >= 52 ? "Steady Belief" : "Under Terrace Pressure");
    const mgrCls    = m.board >= 72 && m.locker >= 70 ? "good" : (m.board >= 52 ? "mid" : "warn");
    const titleMap = {
      CLINCHER:       { text: "Euphoria · Trophy Bound", cls: "gold" },
      DERBY_CLASH:    { text: "Siege Mentality (" + (ctx.derbyName || "Derby") + ")", cls: "warn" },
      BOTTLING_ALARM: { text: "Nervous · Don't Slip", cls: "warn" },
      FINAL_RUN_IN:   { text: "Squeaky-Bum Territory", cls: "gold" },
      SIX_POINTER:    { text: "On Edge · Every Pt Counts", cls: "gold" },
      FRONT_RUNNER:   { text: "Believing · Stay Ruthless", cls: "good" },
      DARK_HORSE:     { text: "Dare to Dream", cls: "good" },
      TRAP_GAME:      { text: "Demanding a Run", cls: "mid" }
    };
    const tInfo = titleMap[ctx.scenario] || titleMap.DARK_HORSE;
    const atmoStatus = ctx.scenario === "CLINCHER" ? "Limbs & Fortress" : (ctx.scenario === "DERBY_CLASH" ? "Cauldron Atmosphere" : (ctx.scenario === "BOTTLING_ALARM" ? "Restless & Tense" : (ctx.rank && ctx.rank <= 3 ? "Electric Fortress" : "Hungry & Loud")));
    const atmoCls = ctx.scenario === "BOTTLING_ALARM" ? "warn" : (ctx.rank && ctx.rank <= 3 ? "good" : "mid");

    const meters = [
      { label: "Manager & Tactics Trust", status: mgrStatus, cls: mgrCls },
      { label: "Terrace Darling",         status: uScorer.name + " (" + inferShirt(uScorer, kitMap) + ")", cls: "gold" },
      { label: "Title & Cup Belief",      status: tInfo.text, cls: tInfo.cls },
      { label: "Terrace Atmosphere",      status: atmoStatus, cls: atmoCls }
    ];

    const mapData = {
      club, rival: ctx.rival, derbyName: ctx.derbyName || "Derby",
      rankOrd: ctx.rankOrd, pts: ctx.pts,
      star: uScorer.name, shirt: inferShirt(uScorer, kitMap), statsNote: formatStatsNote(uScorer),
      kid: wonderkid ? wonderkid.name : star.name, age: wonderkid ? wonderkid.age : star.age,
      watchPlayer: watchPlayer ? watchPlayer.name : star.name,
      exPlayer: exPlayer ? exPlayer.name : star.name,
      pastClub: exPlayer ? (getPastClub(exPlayer) || "their old club") : "their old club",
      atmo: pickFresh(FOOTBALL_LEXICON.atmosphere, "atmF"),
      tacIdiom: pickFresh(FOOTBALL_LEXICON.idioms.tactical, "tacF"),
      slangHype: pickFresh(FOOTBALL_LEXICON.fanSlang.hype, "slH"),
      slangStress: pickFresh(FOOTBALL_LEXICON.fanSlang.stress, "slS"),
      slangBanter: pickFresh(FOOTBALL_LEXICON.fanSlang.banter, "slB")
    };

    const chantPool = FAN_PULSE_DB.chants[ctx.scenario] || FAN_PULSE_DB.chants.star_hot;
    const chant = fillTemplate(pickFresh(chantPool, "chant_" + ctx.scenario), { ...mapData, star: uScorer.name.split(" ").slice(-1)[0] });

    // A. Day-to-Day & Lingering Event Candidates
    const liveCandidates = [];
    const pushLive = (bucket, priority, whoId, text, lifeLabel, lifeCls) => {
      if (!text) return;
      liveCandidates.push({ bucket, priority, persona: pickPersona(whoId, 0), text, lifeLabel: lifeLabel || "SQUAD PULSE", lifeCls: lifeCls || "squad" });
    };

    // 1. Fresh Club Matchday Explosions (0-3d) — unhinged authentic Football Twitter voice
    const stripWirePrefix = (s) => String(s || "")
      .replace(/^(?:HISTORIC!|FOUR-GOAL (?:HAUL!|MASTERCLASS:)|HAT-TRICK HERO[!:]|UNSTOPPABLE[!:]|BRACE SPOTLIGHT:|AT THE DOUBLE:|PLAYMAKING CLINIC[!:]|CREATIVE MASTERCLASS:|TWO ASSISTS:|VISION ON DISPLAY:|COMPLETE DISPLAY:|ALL-ROUND CLASS:|UNLIKELY HERO!|OFF THE MARK:|SHUTOUT:|BRICK WALL:|ON TARGET:|CREATIVE SPARK:|SEASON DEBUT:)\s*/i, "")
      .replace(/!\s*$/, "")
      .trim();

    const humanizeForFT = (hl, seedKey) => {
      let s = stripWirePrefix(hl);
      // Turn stiff press-wire phrasing into natural FT hype
      s = s.replace(/\bsupplies another assist for\b/i, "just dropped ANOTHER assist for")
           .replace(/\bdelivers a goal and assist for\b/i, "dropped a GOAL AND ASSIST for")
           .replace(/\bfires a brace for\b/i, "just bagged a BRACE for")
           .replace(/\btakes the match ball home for\b/i, "WALKED OFF WITH THE MATCH BALL for")
           .replace(/\bkeeps a clean sheet for\b/i, "locked down ANOTHER CLEAN SHEET for")
           .replace(/\bfinds the back of the net for\b/i, "just buried another one for")
           .replace(/\bopens (?:his|their) account for\b/i, "FINALLY got off the mark for");
      // Replace EVERY robotic bracketed stat like (5A), (12G), (4G / 8A), (7 CS), (33 pts) with natural FT outbursts
      s = s.replace(/\s*\((\d+)\s*G\s*[/,&]\s*(\d+)\s*A(?:\s+in\s+(\d+)\s*apps?)?\)/gi, (_, g, a, ap) => {
        const gWord = Number(g) === 1 ? "GOAL" : "GOALS";
        const aWord = Number(a) === 1 ? "ASSIST" : "ASSISTS";
        const apBit = ap ? ` IN ${ap} GAMES` : "";
        return " — " + pickFresh([
          `${g} ${gWord} AND ${a} ${aWord}${apBit} ALREADY WTFFFF?! SOMEONE STOP HIM`,
          `THAT'S ${g} ${gWord} AND ${a} ${aWord}${apBit} ALREADY!! BRO IS NOT HUMAN`,
          `${g} ${gWord} AND ${a} ${aWord}${apBit}?! ACTUALLY ILLEGAL NUMBERS`,
          `UP TO ${g} ${gWord} AND ${a} ${aWord}${apBit} ALREADY, GIVE HIM EVERYTHING`,
          `${g} ${gWord} AND ${a} ${aWord}${apBit} AND BARELY BREAKING A SWEAT`
        ], "ft_ga_" + (seedKey || "0"));
      });
      s = s.replace(/\s*\((\d+)\s*A(?:\s+in\s+(\d+)\s*apps?)?\)/gi, (_, a, ap) => {
        const aWord = Number(a) === 1 ? "ASSIST" : "ASSISTS";
        const apBit = ap ? ` IN ${ap} GAMES` : "";
        return " — " + pickFresh([
          `${a} ${aWord}${apBit} ALREADY WTFFFF?! SOMEONE STOP HIM`,
          `THAT'S ${a} ${aWord}${apBit} ALREADY!! PURE MIDFIELD WITCHCRAFT`,
          `${a} ${aWord}${apBit} THIS SEASON?! BRO HAS EYES IN THE BACK OF HIS HEAD`,
          `UP TO ${a} ${aWord}${apBit} ALREADY!! GIVE HIM THE KEYS TO THE STADIUM`,
          `${a} ${aWord}${apBit} AND COUNTING!! SOMEONE CHECK HIS BOOTS`,
          `${a} ${aWord}${apBit} ALREADY?! DEFENCES ARE LITERALLY PRAYING FOR MERCY`
        ], "ft_a_" + (seedKey || "0"));
      });
      s = s.replace(/\s*\((\d+)\s*G(?:\s+in\s+(\d+)\s*apps?)?\)/gi, (_, g, ap) => {
        const gWord = Number(g) === 1 ? "GOAL" : "GOALS";
        const apBit = ap ? ` IN ${ap} GAMES` : "";
        return " — " + pickFresh([
          `${g} ${gWord}${apBit} ALREADY WTFFFF?! SOMEONE STOP HIM`,
          `THAT'S ${g} ${gWord}${apBit} ALREADY!! BRO IS PLAYING ON BEGINNER DIFFICULTY`,
          `${g} ${gWord}${apBit} THIS SEASON?! CHECK HIS PASSPORT IMMEDIATELY`,
          `UP TO ${g} ${gWord}${apBit} ALREADY!! UNREAL FINISHING`,
          `${g} ${gWord}${apBit} AND NOT EVEN SLOWING DOWN!! ACTUAL CHEAT CODE`,
          `STRAIGHT TO ${g} ${gWord}${apBit}!! KEEPERS ARE HAVING NIGHTMARES`
        ], "ft_g_" + (seedKey || "0"));
      });
      s = s.replace(/\s*\((\d+)\s*CS(?:\s+in\s+(\d+)\s*apps?)?\)/gi, (_, cs, ap) => {
        const cWord = Number(cs) === 1 ? "CLEAN SHEET" : "CLEAN SHEETS";
        const apBit = ap ? ` IN ${ap} GAMES` : "";
        return " — " + pickFresh([
          `${cs} ${cWord}${apBit} ALREADY!! LITERAL BRICK WALL`,
          `THAT'S ${cs} ${cWord}${apBit} ALREADY?! SOMEONE CHECK HIS GLOVES`,
          `${cs} ${cWord}${apBit} THIS SEASON!! STRIKERS ARE IN TEARS`,
          `UP TO ${cs} ${cWord}${apBit} ALREADY!! NO-FLY ZONE AT THE BACK`
        ], "ft_cs_" + (seedKey || "0"));
      });
      s = s.replace(/\s*\((\d+)\s*pts?\)/gi, (_, pts) => ` — ${pts} POINTS ON THE BOARD ALREADY`);
      return s;
    };

    const freshClubNews = evList.filter(e =>
      String(e.scope || "").toUpperCase() === "CLUB" &&
      String(e.cat || "").toUpperCase() === "NEWS" &&
      isFresh(e.date, todayNum, CONFIG.lifespans.daily)
    ).slice(0, 2);
    freshClubNews.forEach((ev, idx) => {
      const cleanHl = humanizeForFT(ev.headline, idx);
      pushLive(
        "match_ev_" + idx, 99 - idx, idx === 0 ? "curva" : "tactico",
        pickFresh([
          `NAHHHHH ${cleanHl}?!?! 😭😭😭 tears in my eyes man, GIVE HIM THE KEYS TO THE STADIUM ALREADY 🔥🔥`,
          `NOT EVEN TRYING TO GLAZE BUT ${cleanHl}!! bro is NOT human 😭💀 somebody check his passport`,
          `INJECT IT STRAIGHT INTO MY VEINS 💉🔥 ${cleanHl}!!! rival fans in the absolute MUD all week 🤣🤣`,
          `WAIT A MINUTE... ${cleanHl}?!?! 😤🔥 I AM ON MY KNEES, PROPER BALLER!!`,
          `SOMEONE CHECK THE WATER SUPPLY AT ${club.toUpperCase()} 😭😭😭 ${cleanHl}!! absolute FILTH 🤮🔥`,
          `HEADLOSS INCOMING FOR THE REST OF THE LEAGUE 💀💀 ${cleanHl}!!! WE ARE ACTUALLY MASSIVE 🚀🔥`,
          `bro is running the gaff on AUTOPILOT 😭 ${cleanHl} and barely broke a sweat... UNREAL 🫡🔥`,
          `STOP EVERYTHING!! ${cleanHl}?!?! 😱🔥 hang that performance in the LOUVRE immediately 🖼️😭`,
          `nah I'm actually shaking 😭😭 ${cleanHl}!! streets will NEVER forget this season 🔥🔥🔥`,
          `RIVAL FANS REALLY SAID IT WAS A PURPLE PATCH 😂😂😂 ${cleanHl}!!! HOLD THAT!! 💀`,
          `my head is GONE 🤯🤯 ${cleanHl}!! playing on beginner difficulty while everyone else is sweating buckets 😭🔥`,
          `ADMIN POST 14 SLOW-MO ANGLES OF THIS RIGHT NOW 😭😭 ${cleanHl}!!! pure CINEMA 🎬🔥`,
          `give him a LIFETIME contract before I lose my mind 😤😤 ${cleanHl}!! different gravy man 😮‍💨🔥`,
          `ARE YOU NOT ENTERTAINED?!?! 🗣️🔥 ${cleanHl}!! rival group chats on DO NOT DISTURB tonight 💀😭`
        ], "lv_mev_" + idx),
        "⚡ " + fmtAgeBadge(ev.date, todayNum, "MATCHDAY"), "daily"
      );
    });

    // 2. Trophy Hangover (0-21d)
    const trophyHangover = findFreshTrophy(APP, todayNum, CONFIG.lifespans.trophy);
    if (trophyHangover) {
      const thHl = humanizeForFT(trophyHangover.headline || trophyHangover.hl || (club + " lift silverware"), "th");
      pushLive(
        "trophy_hangover", 102, "curva",
        pickFresh([
          `STILL NOT OVER THIS 😭😭😭 ${thHl}!! ribbons on the trophy, rival fans MUTED, hang this whole season in the LOUVRE 🏆🔥`,
          `Woke up, remembered ${thHl}, smiled like an idiot 😭🏆 WE ACTUALLY DID IT MAN!! GENERATIONAL!! 🔥🔥🔥`,
          `NAHHH ${thHl} STILL HITS LIKE CRACK 💀🏆 rival fans haven't tweeted since full time 😂😂😂`
        ], "lv_th"),
        "🏆 TROPHY HANGOVER · 21D", "trophy"
      );
    }

    // 3. Latest Campaign Pulse Match Result & Streak
    const latestMatch = pulseHist[0] || null;
    const matchSeq = pulseHist.slice(0, 6).map(x => String(x.kind || "").toUpperCase()).filter(k => k === "WIN" || k === "LOSS" || k === "DRAW");
    let winStreak = 0, lossStreak = 0;
    for (const k of matchSeq) { if (k === "WIN" && lossStreak === 0) winStreak++; else if (k === "LOSS" && winStreak === 0) lossStreak++; else break; }
    if (latestMatch && latestMatch.hl) {
      const mk = String(latestMatch.kind || "").toUpperCase();
      const cleanM = humanizeForFT(latestMatch.hl, "lm");
      const streakNote = winStreak >= 3
        ? ` THAT'S ${winStreak} WINS ON THE BOUNCE NOW!! 😭🔥 WE'RE MOVING DIFFERENT!!`
        : (lossStreak >= 2 ? ` ${lossStreak} LOSSES IN A ROW 💀💔 full headloss incoming if we don't wake up IMMEDIATELY!!` : "");
      const mAge = "⚡ " + fmtAgeBadge(latestMatch.date, todayNum, "MATCHDAY");
      if (mk === "TROPHY") {
        pushLive("match", 100, "ultra", `GENERATIONAL!!! 😭🏆 ${cleanM} — cleared the ENTIRE bracket and brought it home!! TEARS IN MY EYES 🔥🔥🔥`, "🏆 " + fmtAgeBadge(latestMatch.date, todayNum, "TROPHY"), "trophy");
      } else if (mk === "WIN") {
        pushLive("match", 90, "ultra", pickFresh([
          `LIMBS EVERYWHERE AFTER THAT 😭🔥 ${cleanM}!!${streakNote || " HOLD THAT, WE MOVE!! 🚀"}`,
          `THREE POINTS IN THE BAGGG!! 😤🔥 ${cleanM}!!${streakNote || " rival fans rattled and MUTED 😂😂😂"}`,
          `PROPER BALLER SHIFT TODAY 🫡🔥 ${cleanM}!!${streakNote || " INJECT IT STRAIGHT INTO MY VEINS 💉😭"}`,
          `nahhh we are ACTUALLY UNSTOPPABLE right now 😭😭 ${cleanM}!!${streakNote || " who is stopping this squad?!?! 🔥"}`,
          `COOKED THEM!! 🍳🔥 ${cleanM}!!${streakNote || " tell the haters to log off early tonight 💀😂"}`
        ], "lv_win"), mAge, "daily");
      } else if (mk === "LOSS") {
        pushLive("match", 92, "critic", pickFresh([
          `ACTUAL HEADLOSS AFTER THAT 💀💔 ${cleanM}...${streakNote || " vibes and inshallah is NOT a gameplan, LOCK IN!! 😤"}`,
          `dropped an all-timer DISASTERCLASS 😭💀 ${cleanM}...${streakNote || " half the XI just went out for a cardio session 🏃‍♂️💔"}`,
          `I'm turning my phone OFF for 48 hours 😭😭 ${cleanM}!!${streakNote || " HOW DO WE DROP THAT?! wake UP!! 🤬"}`,
          `my weekend is RUINED 💔💀 ${cleanM}...${streakNote || " somebody explain what I just watched with my own two eyes 😭"}`
        ], "lv_loss"), mAge, "daily");
      } else {
        pushLive("match", 80, "season", pickFresh([
          `so annoying to drop points there man 😩 ${cleanM}... take the point, dust it off, WE MOVE 😤`,
          `how did we not bury that game?!?! 😭 ${cleanM}... 2 points left on the table, lock in for the next one 🔥`
        ], "lv_draw"), mAge, "daily");
      }
    }

    // 4. Fresh Transfers & Club Awards (0-21d)
    const clubTransfer = evList.find(e => String(e.cat || "").toUpperCase().includes("TRANSFER") && String(e.scope || "").toUpperCase() === "CLUB" && isFresh(e.date, todayNum, CONFIG.lifespans.trophy));
    if (clubTransfer && clubTransfer.headline) {
      pushLive("transfer", 88, "scout", pickFresh([
        `🚨 TRANSFER NEWS!! ${humanizeForFT(clubTransfer.headline, "tr")}!! 👀🔥 board actually COOKING or what?!`,
        `HOLD ONNN 🚨 ${humanizeForFT(clubTransfer.headline, "tr")}?!?! 😭🔥 let's see how fast this upgrades the XI!!`
      ], "lv_tr"), "📌 TRANSFER ARC", "linger");
    }
    const clubAward = evList.find(e => {
      const cat = String(e.cat || "").toUpperCase();
      return (cat === "AWARDS" || cat === "HEIR") && String(e.scope || "").toUpperCase() === "CLUB" && isFresh(e.date, todayNum, CONFIG.lifespans.trophy);
    });
    if (clubAward && clubAward.headline && (!trophyHangover || clubAward.headline !== trophyHangover.headline)) {
      pushLive("award", 86, "season", `PROUD DAY FOR ${club.toUpperCase()} 😭👏 ${humanizeForFT(clubAward.headline, "aw")}!! zero glaze — the whole project is getting its FLOWERS now 💐🔥`, "📌 AWARD ARC", "linger");
    }

    // 5. Dressing Room & Morale Pulse
    if (m.locker <= 52) {
      pushLive("morale", 84, "critic", pickFresh([
        `dressing room aura is TANKING right now 💀💔 senior leaders need to LOCK IN and fix the vibes IMMEDIATELY!!`,
        `vibes at the training ground look cooked rn 😭 someone call a team meeting before this season unravels!! 😤`
      ], "lv_mlo"), "CLUB MOOD", "squad");
    } else if (m.locker >= 80) {
      pushLive("morale", 68, "season", pickFresh([
        `camp vibes are IMMACULATE rn 😭🔥 zero egos, pure motion — EVERYBODY locked in for the badge 🫡`,
        `dressing room unity is UNREAL!! 🔥🔥 you can literally see it in the pressing from minute 1 to 90 😤💪`,
        `this squad would run through a BRICK WALL for the badge right now 😭🔥 tears in my eyes, proper team!!`
      ], "lv_mhi"), "CLUB MOOD", "squad");
    }

    // B. Whole-Squad Voices — ZERO robotic bracketed numbers, pure explosive FT speech!
    const uLine = (arr, key) => pickFresh(arr, "ult_" + key);
    const bShirt = inferShirt(uBdor, kitMap);
    const sShirt = inferShirt(uScorer, kitMap);
    const wShirt = inferShirt(uWall, kitMap);
    const bAss = uBdor.assists || 0, bApps = uBdor.apps || 0;
    const sGoals = uScorer.goals || 0, sAss = uScorer.assists || 0, sApps = uScorer.apps || 0;
    const wCS = uWall.cs || 0, wApps = uWall.apps || 0;
    const squadPosts = [
      {
        persona: pickPersona("tactico"),
        lifeLabel: "📣 WORLD PLAYER OF THE YEAR WATCH", lifeCls: "squad",
        text: uLine([
          `people ONLY stare at the goals column, meanwhile ${uBdor.name} is ${pickFresh(FOOTBALL_LEXICON.fanSlang.playmaker, "slP")} 😭🔥${uRk <= 10 ? (" SITTING #" + uRk + " IN THE WORLD PLAYER OF THE YEAR RACE FOR A REASON!! 🗣️") : ""}`,
          `QUICK REMINDER!! ${uBdor.name} has ${bAss} ASSISTS ALREADY in ${bApps} games and makes this ENTIRE ${club} machine tick!! 😤🔥 give our ${bShirt} his FLOWERS right now 💐`,
          `no glaze, ${uBdor.name} is running midfield on a STRING 🧵🔥 half of ${club}'s best goals start two passes before the assist even happens... PURE BALL KNOWLEDGE 🧠`,
          `if you don't rate ${uBdor.name} just delete your account rn 😭💀 bro is playing a DIFFERENT SPORT wearing that ${bShirt}!! 🔥`,
          `WAIT A SECOND — ${bAss} ASSISTS IN ${bApps} GAMES FOR ${uBdor.name.toUpperCase()}?!?! 🤯🔥 SOMEONE STOP HIM BEFORE HE BREAKS THE LEAGUE!!`,
          `every time ${uBdor.name} touches the ball time literally slows down 😭🪄 ${uRk <= 10 ? ("#" + uRk + " in the World Player of the Year race and climbing FAST!! 🚀") : "generational midfielder!! 🔥"}`
        ], "bdor")
      },
      {
        persona: pickPersona("away"),
        lifeLabel: "📣 TERRACE WIRE", lifeCls: "squad",
        text: uLine([
          `the away end LOSES ITS MIND every time ${uScorer.name} cuts inside 😭🔥 ${sGoals} GOALS ALREADY WTFFFF?! straight-up BOX OFFICE!! 🎬`,
          `${uScorer.name} has ${sGoals} GOALS AND ${sAss} ASSISTS in ${sApps} games!! 💀🔥 LITERALLY MOGGING every defender in sight — keep feeding ${sShirt}!!`,
          `chanting ${uScorer.name}'s name ALL THE WAY to the train station 🗣️🔥 when the game gets cagey, our ${sShirt} JUST FINDS A WAY!! 😭`,
          `NAHHH ${sGoals} GOALS ALREADY FOR ${uScorer.name.toUpperCase()}?! 😭🚨 SOMEONE STOP HIM!! check his boots because that finishing is ILLEGAL 🔥🔥`,
          `${sGoals} GOALS IN ${sApps} GAMES IS ACTUALLY DISGUSTING 🤮🔥 ${uScorer.name} waking up every weekend and choosing VIOLENCE against keepers 💀`,
          `I AM ON MY KNEES 😭😭😭 ${uScorer.name} on ${sGoals} goals and ${sAss} assists already?! GIVE HIM THE GOLDEN BOOT RIGHT NOW!! 🔥🔥`
        ], "scorer")
      },
      {
        persona: pickPersona("season"),
        lifeLabel: "📣 BACKLINE FLOWERS", lifeCls: "squad",
        text: uLine([
          `real fans know what ${uWall.name} is doing at the back 😤🧱 ${wCS} CLEAN SHEETS ALREADY in ${wApps} games — ${pickFresh(FOOTBALL_LEXICON.fanSlang.keeper, "slK")}!! 🔥`,
          `attack sells tickets, ${uWall.name} with ${wCS} CLEAN SHEETS ALREADY WINS TROPHIES!! 🫡🧱 Stand C claps every single claim and clearance from our ${wShirt} 👏🔥`,
          `we used to concede 90+4 heartbreakers every other week 😭💔 NOT with ${uWall.name} anchoring the spine of this side!! BRICK WALL 🧱🔥`,
          `${wCS} CLEAN SHEETS ALREADY FOR ${uWall.name.toUpperCase()}?!?! 💀🧤 waking up every matchday and choosing ZERO MERCY for strikers!! MY KEEPER!!`,
          `SOMEONE CHECK ${uWall.name.toUpperCase()}'S GLOVES!! 🚨🧤 ${wCS} shutouts in ${wApps} games is genuinely ILLEGAL!! strikers are calling in sick 😭🔥`
        ], "wall")
      },
      {
        persona: pickPersona("stats"),
        lifeLabel: "📣 SQUAD DEPTH", lifeCls: "squad",
        text: uDef
          ? `${uDef.name} quietly stacking ${uDef.cs || 0} CLEAN SHEETS in ${uDef.apps || 0} games while ${uMaker.name} is ALREADY on ${uMaker.assists || 0} ASSISTS!! 👀🔥 ZERO weak links in this ${club} XI!!`
          : `this dressing room is NOT a one-man show!! 🗣️ ${uBdor.name} pulling strings with ${bAss} assists, ${uScorer.name} burying ${sGoals} goals, and ${uEngine.name} doing ALL the dirty work 💪🔥`
      },
      {
        persona: pickPersona("curva"),
        lifeLabel: "📣 CURVA BANNER", lifeCls: "squad",
        text: uLine([
          `BANNER OUT TONIGHT!! 🗣️🔥 "${club.toUpperCase()} RUNS THIS LEAGUE!!" sitting ${ctx.rankOrd} with ${ctx.pts} points on the board and the Curva is singing for 90 MINUTES STRAIGHT!! 🎶😤`,
          `FLARED UP outside the ground before kickoff 🔥🔥 whether it's ${ctx.rival} or ANYONE else, nobody takes points off this badge cheaply!! 🫡`,
          `ZERO silence from the terrace all night!! 🗣️💪 this squad fights for the shirt and the Curva backs them to the FINAL WHISTLE!! 🔥`
        ], "curva")
      },
      {
        persona: pickPersona("rival"),
        lifeLabel: "📣 RIVAL SALT", lifeCls: "squad",
        text: uLine([
          `hating as a neutral is getting EXHAUSTING man 😩💀 ${club} sitting ${ctx.rankOrd} with ${ctx.pts} points already and everyone from ${uBdor.name} to ${uWall.name} is locked in... sigh`,
          `${ctx.rival} fans pretending they aren't SWEATING looking at ${club}'s squad depth rn 😂😂😂 bro we can ALL see the table 💀`,
          `fair play, I hate to admit it but ${club} actually look like a proper DYNASTY right now 💀😭 not just vibes and lucky bounces`
        ], "rival")
      }
    ];

    // Add Wonderkid or Revenge tweet + Scenario tweet
    const scPool = FAN_PULSE_DB.scenarioPosts[ctx.scenario] || FAN_PULSE_DB.scenarioPosts.DARK_HORSE;
    const scPick = pickFresh(scPool, "sc1_" + ctx.scenario);
    if (scPick) squadPosts.push({ persona: pickPersona(scPick.who), lifeLabel: "TERRACE WIRE", lifeCls: "squad", text: fillTemplate(scPick.text, mapData) });
    const pCat = wonderkid ? "wonderkid" : (exPlayer ? "revenge" : "star_streak");
    const pTpl = pickFresh(FAN_PULSE_DB.playerPosts[pCat], "fpp_" + pCat);
    if (pTpl) squadPosts.push({ persona: pickPersona(pTpl.who), lifeLabel: "SQUAD PULSE", lifeCls: "squad", text: fillTemplate(pTpl.text, mapData) });

    // C. Lingering Fan Memory Engine (14D auto-expiring localStorage arcs)
    const memoryPosts = [];
    const posGroups = [
      { key: "GK", label: "Goalkeeper", minTarget: 2 },
      { key: "CB", label: "Centre-Back", minTarget: 4 },
      { key: "Fullback", label: "Full-Back", minTarget: 3 },
      { key: "Midfielder", label: "Midfielder", minTarget: 5 },
      { key: "Forward", label: "Forward / No.9", minTarget: 4 }
    ];
    let thinPos = posGroups[1], worstScore = 9999;
    for (const pg of posGroups) {
      const members = pool.filter(x => x.grp === pg.key || (pg.key === "Forward" && roleBucket(x.grp) === "Forward") || (pg.key === "Midfielder" && roleBucket(x.grp) === "Midfielder"));
      const avgOvr = members.length ? (members.reduce((s, x) => s + (x.ovr || 70), 0) / members.length) : 60;
      const depthScore = avgOvr + Math.min(members.length, pg.minTarget) * 3;
      if (depthScore < worstScore) { worstScore = depthScore; thinPos = pg; }
    }

    try {
      const memKey = "fc26_fan_memory_v1_" + normClub(club).replace(/\s+/g, "_");
      const rawMem = global.localStorage ? global.localStorage.getItem(memKey) : null;
      const mem = rawMem ? JSON.parse(rawMem) : null;
      const curDateStr = String(liveObj.date || "");
      let active = (mem && Array.isArray(mem.active)) ? mem.active : [];
      if (todayNum !== null) {
        active = active.filter(r => {
          const rDay = parseDay(r.date);
          return rDay === null || Math.abs(todayNum - rDay) <= CONFIG.lifespans.linger;
        });
      }
      const pushMem = (id, whoId, text) => {
        if (!active.some(r => r.id === id)) active.unshift({ id, whoId, text, date: curDateStr });
      };
      if (mem) {
        const prevPids = new Set(Array.isArray(mem.squadPids) ? mem.squadPids : []);
        const matchesPos = (pl, key) => pl.grp === key || (key === "Forward" && roleBucket(pl.grp) === "Forward") || (key === "Midfielder" && roleBucket(pl.grp) === "Midfielder");
        if (mem.wantedPosKey && prevPids.size > 0) {
          const wishSign = pool.find(p => !prevPids.has(p.pid) && matchesPos(p, mem.wantedPosKey));
          if (wishSign) pushMem("wish_" + wishSign.pid, "ultra", `WE BEGGED THE BOARD FOR A ${(mem.wantedPosLabel || mem.wantedPosKey).toUpperCase()} AND THEY ACTUALLY DELIVERED!! 😭🚨 WELCOME ${wishSign.name.toUpperCase()}!! 🔥🔥 finally listening to the fans!!`);
        }
        if (mem.watchPid) {
          const wp = pool.find(p => p.pid === mem.watchPid);
          if (wp) {
            const nowGA = (wp.goals || 0) + (wp.assists || 0);
            if (nowGA - (mem.watchGA || 0) >= 2 && nowGA >= 3) {
              pushMem("redeem_" + wp.pid + "_" + nowGA, "critic", `HOLD MY HANDS UP 🙋‍♂️😭 I had ${wp.name} on FRAUD WATCH a few weeks ago and bro completely SHUT ME UP with ${wp.goals || 0} goals and ${wp.assists || 0} assists ALREADY!! printing my apology form rn 📝🔥`);
            }
          }
        }
        if (mem.rank && ctx.rank) {
          if (ctx.rank === 1 && mem.rank > 1) pushMem("top_" + curDateStr.slice(0, 7), "season", `TOP OF THE LEAGUEEEEE!! 🗣️🏆🔥 FROM ${ordNum(mem.rank).toUpperCase()} TO 1ST!! this ${club} squad GENUINELY BELIEVES NOW!! 😭🚀`);
          else if (mem.rank - ctx.rank >= 3) pushMem("surge_" + mem.rank + "_" + ctx.rank, "season", `SERIOUS MOTION RIGHT NOW!! 🚀🔥 climbing from ${ordNum(mem.rank)} ALL THE WAY up to ${ctx.rankOrd}!! NOBODY wants to see ${club} next!! 😤`);
        }
      }
      active = active.slice(0, 3);
      for (const r of active.slice(0, 2)) {
        memoryPosts.push({ persona: pickPersona(r.whoId, 0), text: r.text, lifeLabel: "📌 LINGERING · 14D", lifeCls: "linger" });
      }
      if (global.localStorage) {
        const nextYouthOvr = {};
        for (const p of pool) { if ((p.age || 30) <= 21) nextYouthOvr[p.pid] = p.ovr || 0; }
        global.localStorage.setItem(memKey, JSON.stringify({
          squadPids: pool.map(p => p.pid),
          wantedPosKey: thinPos.key, wantedPosLabel: thinPos.label,
          watchPid: watchPlayer ? watchPlayer.pid : null,
          watchGA: watchPlayer ? ((watchPlayer.goals || 0) + (watchPlayer.assists || 0)) : 0,
          youthOvr: nextYouthOvr, rank: ctx.rank || null, active
        }));
      }
    } catch (e) {}

    // D. Merge & Deduplicate -> Up to 14 Crisp Posts (Daily -> Lingering -> Whole-Squad)
    liveCandidates.sort((a, b) => b.priority - a.priority);
    const pickedLive = [];
    const seenBuckets = new Set();
    for (const item of liveCandidates) {
      if (seenBuckets.has(item.bucket)) continue;
      seenBuckets.add(item.bucket);
      pickedLive.push({ persona: item.persona, text: item.text, lifeLabel: item.lifeLabel, lifeCls: item.lifeCls });
      if (pickedLive.length >= 5) break;
    }

    // C2. Historic Single-Season Runs (All-Comps Benchmarks, capped strictly at 1-2 posts)
    const buildHistoricRuns = () => {
      if (!HISTORIC_RUNS_DB) return { posts: [], headlineRun: null };
      const evalTrack = (player, val, apps, cfg, kind, whoId) => {
        if (!player || apps < cfg.minApps || val <= 0) return null;
        const rate = val / apps;
        const bms = cfg.benchmarks || [];
        const topBm = bms[bms.length - 1];
        if (!topBm) return null;
        let tier = null, target = bms[0];
        if (val > topBm.mark) {
          tier = "shattered";
          target = topBm;
        } else {
          target = bms.find(b => val <= b.mark) || topBm;
          const rem = target.mark - val;
          if (rem <= 5 && rem >= 0) tier = "countdown";
          else if (val >= cfg.minPaceCount && rate >= cfg.minPaceRate) tier = "pace";
        }
        if (!tier) return null;
        const rem = Math.max(0, target.mark - val);
        const rateStr = rate.toFixed(2);
        const tMap = {
          player: player.name, club, rival: ctx.rival,
          val, apps, rate: rateStr, rem,
          targetMark: target.mark, targetHolder: target.holder, targetEra: target.era
        };
        const tplPool = cfg[tier] || cfg.pace;
        const txt = fillTemplate(pickFresh(tplPool, "hrun_" + kind + "_" + tier + "_" + Math.floor(val / 5)), tMap);
        const lifeLabel = tier === "shattered" ? "HISTORY MADE" : (tier === "countdown" ? "RECORD COUNTDOWN" : "RECORD WATCH");
        const priority = (tier === "shattered" ? 300 : (tier === "countdown" ? 200 : 100)) + (kind === "goals" ? 40 : (kind === "assists" ? 20 : 10)) + rate * 10;
        const unitWord = kind === "goals" ? "goals" : (kind === "assists" ? "assists" : "clean sheets");
        const trendTitle = tier === "shattered"
          ? `${player.name} breaks ${target.holder}'s ${target.mark}-${kind === "cs" ? "shutout" : unitWord.slice(0, -1)} season (${val} in ${apps})`
          : `${player.name} — ${val} ${unitWord} in ${apps} games · chasing ${target.holder}'s ${target.mark}`;
        return {
          kind, tier, priority, player: player.name,
          post: { persona: pickPersona(whoId, 0), text: txt, lifeLabel, lifeCls: "gold" },
          rivalPost: (kind === "goals" && cfg.rivalCope && (val >= 20 || tier !== "pace"))
            ? { persona: pickPersona("banter", 2), text: fillTemplate(pickFresh(cfg.rivalCope, "hrun_cope_" + Math.floor(val / 5)), tMap), lifeLabel: "TIMELINE MELTDOWN", lifeCls: "squad" }
            : null,
          headlineRun: {
            player: player.name,
            kicker: tier === "shattered" ? "History made · All comps" : "Record watch · All comps",
            title: trendTitle,
            meta: `${rateStr}/game`
          }
        };
      };
      const hits = [
        evalTrack(uScorer, sGoals, sApps, HISTORIC_RUNS_DB.goals, "goals", "stats"),
        evalTrack(uMaker, Number(uMaker && uMaker.assists) || 0, Number(uMaker && uMaker.apps) || 0, HISTORIC_RUNS_DB.assists, "assists", "tactico"),
        evalTrack(uWall, wCS, wApps, HISTORIC_RUNS_DB.cs, "cs", "season")
      ].filter(Boolean).sort((a, b) => b.priority - a.priority);
      if (!hits.length) return { posts: [], headlineRun: null };
      const outPosts = [hits[0].post];
      if (hits.length > 1) outPosts.push(hits[1].post);
      else if (hits[0].rivalPost) outPosts.push(hits[0].rivalPost);
      return { posts: outPosts.slice(0, 2), headlineRun: hits[0].headlineRun };
    };
    const historicRuns = buildHistoricRuns();

    const mergedPosts = [];
    const seenTexts = new Set();
    const eggPosts = resolveEasterEggs(ctx, spots, kitMap);
    for (const item of [...pickedLive, ...historicRuns.posts, ...eggPosts.slice(0, 2), ...memoryPosts, ...squadPosts]) {
      if (!item || !item.text) continue;
      const k = item.text.slice(0, 64).toLowerCase();
      if (seenTexts.has(k)) continue;
      seenTexts.add(k);
      mergedPosts.push(item);
      if (mergedPosts.length >= CONFIG.caps.fanPosts) break;
    }

    // E. Live, Stat-Aware Pub Debate (Twitter Spaces / Quote-Tweet Civil War energy!)
    const liveDebates = [];
    const isDominating = (ctx.rank === 1 && (ctx.pts >= 75 || (uScorer.goals || 0) >= 25 || ctx.scenario === "CLINCHER" || ctx.scenario === "FRONT_RUNNER"));
    if (uBdor && uScorer && uBdor.pid !== uScorer.pid) {
      liveDebates.push({
        topic: `World Player of the Year Civil War: ${uBdor.name} vs. ${uScorer.name}`,
        left:  { who: "tactico", stance: "BACK " + uBdor.name.toUpperCase(),  text: `WATCH THE ACTUAL GAMES 😭🔥 ${uBdor.name} already has ${bAss} ASSISTS in ${bApps} games${uRk <= 10 ? (" and sits #" + uRk + " in the World Player of the Year race") : ""} — runs EVERY single tempo swing for ${club}!!` },
        right: { who: "ultra",   stance: "BACK " + uScorer.name.toUpperCase(), text: `END PRODUCT WINS BALLOTS BRO!! 🗣️🔥 ${uScorer.name} has ${sGoals} GOALS AND ${sAss} ASSISTS ALREADY${uRkScorer <= 10 ? (" — #" + uRkScorer + " in the race") : ""} — GIVE THE FINISHER HIS CROWN!! 👑` }
      });
    }
    if (isDominating) {
      liveDebates.push({
        topic: `Are ${club} Building an All-Time Dynasty?`,
        left:  { who: "curva",  stance: "HISTORIC ERA",   text: `SITTING ${ctx.rankOrd.toUpperCase()} ON ${ctx.pts} POINTS!! 😭🔥 ${uScorer.name} already on ${sGoals} goals and ${uWall.name} stacking ${wCS} clean sheets... NOBODY IN EUROPE WANTS TO SEE US!! 🚀` },
        right: { who: "season", stance: "FINISH THE JOB", text: `enjoy the cooking, sure — but dynasties are measured in TROPHIES, not timeline edits!! 😤 stay ruthless against ${ctx.rival} until every ribbon is tied!!` }
      });
    }
    if (uWall && wCS >= 8) {
      liveDebates.push({
        topic: `Attacking Fireworks vs. ${uWall.name}'s Fortress`,
        left:  { who: "ultra",  stance: "GOALS WIN GAMES", text: `with ${uScorer.name} already on ${sGoals} goals and ${uBdor.name} dropping ${bAss} assists, ${club} can OUTSCORE ANYONE ON EARTH!! 🔥🚀` },
        right: { who: "season", stance: "DEFENCE WINS",    text: `DO NOT SLEEP ON THE SPINE!! 🧱😤 ${uWall.name} sitting on ${wCS} CLEAN SHEETS in ${wApps} games is what wins knockout nights!!` }
      });
    }
    if (ctx.rank >= 15) {
      liveDebates.push({
        topic: `Can ${club} Escape the Drop From ${ctx.rankOrd}?`,
        left:  { who: "ultra",  stance: "FIGHT FOR IT",  text: `ONE WIN FLIPS EVERYTHING!! 🗣️🔥 back the lads from ${ctx.rankOrd} on ${ctx.pts} points and make home ground UNBEARABLE for ${ctx.rival}!!` },
        right: { who: "critic", stance: "WAKE UP CALL",  text: `passion doesn't score goals bro 💀💔 sitting on ${ctx.pts} points, ${club} need grit and clean sheets IMMEDIATELY before we're cooked!!` }
      });
    } else if (ctx.rank >= 5 && ctx.rank <= 14) {
      liveDebates.push({
        topic: `European Push or Rebuild Season for ${club}?`,
        left:  { who: "tactico", stance: "PUSH HIGHER",   text: `with ${ctx.pts} points in ${ctx.rankOrd}, ONE sharp run puts ${club} straight into the hunt behind ${ctx.rival}!! 👀🔥 WHY STOP NOW?!` },
        right: { who: "season",  stance: "BUILD SMART",   text: `consistency first man 🙏 lock down the core, give the wonderkids real minutes, and cook a PROPER charge next season!!` }
      });
    }
    if (liveDebates.length === 0) liveDebates.push(...FAN_PULSE_DB.pubDebates);

    const rawDebate = pickFresh(liveDebates, "pubDebateLive") || liveDebates[0];
    const debate = {
      topic: fillTemplate(rawDebate.topic, mapData),
      left:  { persona: pickPersona(rawDebate.left.who, 0),  stance: rawDebate.left.stance,  text: fillTemplate(rawDebate.left.text, mapData) },
      right: { persona: pickPersona(rawDebate.right.who, 1), stance: rawDebate.right.stance, text: fillTemplate(rawDebate.right.text, mapData) }
    };

    // F. Squad-Aware Wishlist Poll
    const poll = {
      pollId: "poll_" + normClub(club).replace(/\s+/g, "_") + "_" + (ctx.rank || 0),
      question: "Next Window & Boardroom Priority for " + club + ":",
      options: [
        {
          id: "opt_star",
          label: wonderkid ? ("Lock down " + wonderkid.name + " on a 5-year deal") : ("Hand " + uBdor.name + " a marquee new contract"),
          sub: wonderkid ? ("Protect our " + wonderkid.age + "yo wonderkid before rivals bid") : ("Reward " + formatStatsNote(uBdor) + " with captain-tier terms"),
          baseVotes: 46
        },
        {
          id: "opt_sign",
          label: "Sign a marquee " + thinPos.label + " reinforcement",
          sub: "Fix the thinnest unit in the squad for the " + (ctx.isLateSeason ? "title push" : "second half"),
          baseVotes: 34
        },
        {
          id: "opt_tactics",
          label: ctx.rank && ctx.rank <= 3 ? ("Go all-in to beat " + ctx.rival + " to the title") : "Rotate youth & build for next season",
          sub: ctx.rank && ctx.rank <= 3 ? "Prioritise silverware over squad rotation" : "Give academy talent heavy minutes now",
          baseVotes: 20
        }
      ]
    };

    return { ctx, meters, chant, posts: mergedPosts, debate, poll, historicRun: historicRuns.headlineRun };
  }

  // Export wrapped with centralized TextCleaner so ZERO OVR/EA jargon can ever escape
  const wrapClean = (fn) => function () {
    const res = fn.apply(this, arguments);
    if (typeof res === "string") return CORE.cleanFootballText(res);
    return cleanDeep(res, false, new WeakSet());
  };

  global.FC26_MEDIA_ENGINE = {
    VERSION: CONFIG.version,
    FOOTBALL_LEXICON,
    DERBY_DB,
    LEGEND_COMBOS_DB,
    MEDIA_QUOTES_DB,
    FAN_PULSE_DB,
    extractTableContext: wrapClean(extractTableContext),
    buildCommandMirror:  wrapClean(buildCommandMirror),
    buildMediaDesk:      wrapClean(buildMediaDesk),
    buildClubBlogs:      wrapClean(buildClubBlogs),
    buildFanPulse:       wrapClean(buildFanPulse)
  };
})(window);