// ============================================================================
// FC26 CAREER SUITE — MEDIA DATA LAYER (v7.0)
// Pure data only: edit wordings, personas, derbies, slang & templates safely.
// ============================================================================
(function (global) {
  "use strict";

  const CONFIG = {
    version: "8.0",
    lifespans: { daily: 3, matchFeature: 7, linger: 14, trophy: 21 },
    caps: { mediaDesk: 6, clubBlogs: 3, fanPosts: 14 }
  };

  const FOOTBALL_LEXICON = {
    actionVerbs: {
      attack:  ["carving open", "tormenting", "shredding", "bullying", "dismantling", "unpicking", "tearing through", "punishing", "terrorising"],
      control: ["dictating", "orchestrating", "pulling the strings against", "conducting", "controlling the tempo against", "dissecting", "gliding past"],
      defend:  ["marshalling", "locking down", "snuffing out", "shutting the door on", "commanding the box against", "anchoring the spine against"]
    },
    roleAdj: {
      Forward:    ["ice-cold", "ruthless", "electric", "razor-sharp", "unplayable", "box-office", "lethal"],
      Midfielder: ["metronomic", "silky", "press-resistant", "visionary", "velvet-footed", "calm", "inventive"],
      Defender:   ["colossal", "imperious", "iron-clad", "composed", "commanding", "relentless", "no-nonsense"],
      GK:         ["heroic", "commanding", "cat-like", "ice-veined", "immovable", "clutch"]
    },
    idioms: {
      dominance:  ["unplayable on his day", "making top-flight football look effortless", "operating on another plane", "running the entire show", "setting the standard across Europe"],
      title_race: ["squeaky-bum territory", "a true six-pointer atmosphere", "thin margins at the summit", "a real test of bottle", "where champions separate from contenders"],
      defense:    ["had him in his pocket all afternoon", "shutting up shop", "throwing bodies on the line", "a brick wall at the back", "slamming the back door shut"],
      slump:      ["not at the races", "second to every ball", "looking leggy in transition", "searching for a spark", "guilty of horseshoe possession"],
      tactical:   ["unlocking a low block", "dictating the half-spaces", "finding pockets between the lines", "dominating the double pivot", "overloading the box midfield", "pressing triggers snapping shut"]
    },
    // Categorized so attacking cards NEVER pull defensive Mourinho tropes!
    tacticalEra: {
      attack:   ["vintage Wenger-ball one-touch triangles", "Klopp-era heavy-metal counter-pressing", "peak Guardiola positional overloads", "blistering Madrid transition football", "relentless Cruyffian attacking waves"],
      control:  ["peak Pep positional mastery", "classic tiki-taka midfield triangles", "Ancelotti big-night composure", "vintage Wenger-ball tempo control", "cold-blooded European game management"],
      defense:  ["prime Mourinho defensive steel", "classic Sacchi pressing-trap discipline", "old-school Italian catenaccio grit", "iron-curtain knockout defending"],
      general:  ["late-Ferguson stoppage-time urgency", "Ancelotti big-night composure", "2000s Champions League knockout drama", "peak Pep positional overloads", "Klopp-era heavy-metal intensity"]
    },
    atmosphere: [
      "under the floodlights", "inside an electric cauldron", "with the home terrace bouncing",
      "in a hostile away end", "with every tackle greeted like a goal", "in breathless cup-final tension",
      "with the whole stadium holding its breath"
    ],
    fanSlang: {
      hype: [
        "literally cooking every defender in sight",
        "moving with generational aura",
        "pure main-character energy",
        "we're so back it's actually illegal",
        "straight-up mogging the entire league",
        "absolute cinema every single matchday",
        "farming highlight reels on autopilot",
        "standing on business week after week",
        "zero glaze, just straight-up different gravy",
        "playing on beginner difficulty while everyone else sweats",
        "proper baller — different gravy every single week",
        "tears in my eyes, inject it straight into my veins",
        "running the gaff on strings while everyone else chases shadows",
        "absolute filth, hang it in the Louvre",
        "rival fans in the mud and completely rattled",
        "clear of everyone in the division and it's not even close",
        "streets won't forget this run",
        "smooth as silk, cold as ice",
        "we're actually massive — hold that",
        "unserious levels of dominance right now",
        "straight box-office from whistle to whistle",
        "playing on beginner difficulty while everyone else sweats"
      ],
      stress: [
        "peak high-cortisol football",
        "my heart rate is not surviving this run-in",
        "pure squeaky-bum stress",
        "one slip away from a full timeline crash-out",
        "cardiologist on speed dial right now",
        "aged seven years in the last twenty minutes",
        "pacing around the living room like a madman",
        "my smartwatch just asked if I'm okay",
        "nail-biting levels off the charts",
        "stoppage time is going to end me",
        "referee blow the whistle before I pass out",
        "pure psychological warfare every weekend",
        "staring at the TV through my fingers"
      ],
      banter: [
        "living rent-free in rival heads",
        "rival fans in absolute shambles right now",
        "zero glazing, just pure facts",
        "delulu rivals really thought we'd fall off",
        "rivals holding that L in silence",
        "pulling up the receipts on every doubter",
        "whole division on fraud watch",
        "group chat suspiciously quiet tonight",
        "delete the preseason predictions immediately",
        "apology form needs printing in bulk",
        "rival admin logged off early tonight",
        "they said it was a purple patch six months ago",
        "agenda thriving, haters starving",
        "receipts archived in 4K Ultra HD",
        "check the table before speaking, thanks",
        "we don't argue with teams looking up at us",
        "silent stadium energy from the away end",
        "cooked them so badly they changed formation twice"
      ],
      playmaker: [
        "seeing passes two seconds before the TV camera",
        "running the midfield on 0.5x speed while everyone else panics",
        "putting opponents in a spin cycle all night",
        "pure midfield witchcraft — frame every touch",
        "got GPS tracking inside his boots",
        "disguised pass merchant of the highest order",
        "treating a high press like a warm-up rondo",
        "playing chess while the league plays checkers",
        "every weight of pass is clinically illegal",
        "press-resistant like prime velvet",
        "turning half-spaces into a personal playground",
        "making the entire opposition chase shadows",
        "conducting a symphony in the centre circle",
        "passing lanes literally appear out of thin air"
      ],
      keeper: [
        "brick wall with a cape on",
        "shutting the back door and throwing away the key",
        "turning the penalty box into a no-fly zone",
        "making worldies look like routine training drills",
        "could catch a falling anvil right now",
        "giving strikers seasonal depression",
        "zero rebounds, pure ice in the gloves",
        "commanding the six-yard box like a landlord",
        "built like a vault door at full stretch",
        "saving shots before they even leave the boot",
        "calmest heart rate in the entire stadium"
      ],
      finisher: [
        "smelling blood inside the penalty box",
        "turning half-chances into pure murder",
        "cold-blooded execution in front of goal",
        "making every goalkeeper dive the wrong way",
        "goal-scoring algorithm set to cheat code",
        "ruthless first-time finish merchants",
        "net ripping every single weekend",
        "putting defenders on skates and tucking it bottom corner",
        "cannot stop scoring even if he tried",
        "walking into every match like it's a shooting drill",
        "ice in the veins, fire in the boots"
      ],
      defender: [
        "pocketed their star attacker for 90 straight minutes",
        "winning every aerial duel like gravity is optional",
        "recovery pace that breaks physics",
        "zero panic, zero nonsense at the back",
        "sliding tackles cleaner than a fresh haircut",
        "locked the wing down and billed him rent",
        "marshalling the high line with surgical timing",
        "reading the through ball before the midfielder blinked",
        "turning every counter-attack into a dead end",
        "pure iron-curtain energy back there"
      ],
      wonderkid: [
        "playing like a 10-year veteran straight out of school",
        "hand him the keys and a 10-year contract tonight",
        "fearless — treats European heavyweights like playground games",
        "streets are genuinely not ready for this arc",
        "generational ceiling and the floor is already world class",
        "rival scouts sweating bullets in the stands",
        "still has homework due and he's cooking grown men",
        "every single touch screams future World Player of the Year",
        "pure academy magic — protect him at all costs"
      ],
      manager: [
        "gaffer is genuinely playing 4D chess right now",
        "tactical masterclass from the very first whistle",
        "half-time adjustment flipped the entire script",
        "touchline aura unmatched in Europe right now",
        "substitutions hitting like pure cheat codes",
        "gaffer cooked up a system nobody can solve",
        "trust the boss, trust the motion, keep marching"
      ],
      rivalCope: [
        "\"Wait till fixture congestion hits\" — they've been saying that since October",
        "\"Just lucky bounces\" — sure, {pts} points worth of lucky bounces",
        "\"Easy schedule\" while we've beaten every heavyweight in sight",
        "\"Only individual moments\" as if the whole squad isn't humming",
        "\"Let's see them do it in Europe\" — check the trophy cabinet",
        "\"The bubble bursts next month\" — keep moving the goalposts"
      ],
      ultrasChant: [
        "scarves up, voices gone, banners waving till dawn",
        "flares glowing red against the night sky outside the gate",
        "90 minutes of nonstop bouncing in the standing end",
        "rain pouring down and nobody in the terrace stopped singing",
        "the whole stadium shook when the second goal hit the net",
        "away end louder than the entire home bowl all night"
      ],
      matchdayMood: [
        "matchday mornings hit completely different when this team is flying",
        "already wearing the shirt at breakfast — zero shame",
        "counting down the minutes until kickoff like a kid on Christmas",
        "post-match dopamine is going to carry me through the entire week",
        "skipping sleep to rewatch the extended highlights twice"
      ],
      reactionOpeners: [
        "Not even exaggerating:",
        "Real talk on the timeline:",
        "Frame this stat and hang it up:",
        "No glazing, pure eyes:",
        "Someone check the laws of physics:",
        "Quietly losing my mind over this:",
        "If you're still doubting this squad:",
        "Just clocked something outrageous:"
      ],
      signOffs: [
        "We move.",
        "Build the statue already.",
        "Pure cinema.",
        "Zero excuses.",
        "End of debate.",
        "Frame it.",
        "Sleep easy tonight.",
        "Say it louder for the back."
      ]
    }
  };

  const DERBY_DB = [
    { name: "El Clásico",            clubs: ["real madrid", "fc barcelona", "barcelona"] },
    { name: "Madrid Derby",          clubs: ["real madrid", "atlético de madrid", "atletico madrid", "atlético madrid"] },
    { name: "North London Derby",    clubs: ["arsenal", "tottenham hotspur", "tottenham", "spurs"] },
    { name: "London Rivalry",        clubs: ["arsenal", "chelsea", "tottenham hotspur", "west ham"] },
    { name: "Manchester Derby",      clubs: ["manchester united", "man utd", "manchester city", "man city"] },
    { name: "North West Derby",      clubs: ["liverpool", "manchester united", "man utd"] },
    { name: "Merseyside Derby",      clubs: ["liverpool", "everton"] },
    { name: "Derby della Madonnina", clubs: ["ac milan", "milan", "inter", "inter milan", "fc internazionale", "lombardia fc"] },
    { name: "Derby d'Italia",        clubs: ["juventus", "inter", "inter milan", "fc internazionale", "lombardia fc"] },
    { name: "Derby della Capitale",  clubs: ["as roma", "roma", "lazio", "ss lazio"] },
    { name: "Der Klassiker",         clubs: ["fc bayern münchen", "bayern munich", "bayern", "borussia dortmund", "dortmund"] },
    { name: "Revierderby",           clubs: ["borussia dortmund", "dortmund", "fc schalke 04", "schalke"] },
    { name: "Le Classique",          clubs: ["paris saint-germain", "psg", "olympique de marseille", "marseille"] },
    { name: "Old Firm",              clubs: ["celtic", "rangers"] },
    { name: "De Klassieker",         clubs: ["ajax", "feyenoord"] },
    { name: "O Clássico",            clubs: ["sl benfica", "benfica", "fc porto", "porto", "sporting cp", "sporting"] },
    { name: "Superclásico",          clubs: ["boca juniors", "river plate"] },
    { name: "Fla-Flu",               clubs: ["flamengo", "fluminense"] },
    { name: "Paulista Derby",        clubs: ["palmeiras", "corinthians"] },
    { name: "Intercontinental Derby",clubs: ["galatasaray", "fenerbahçe", "fenerbahce"] },
    { name: "Derby of Eternal Enemies", clubs: ["olympiacos", "panathinaikos"] },
    { name: "Tyne-Wear Derby",       clubs: ["newcastle united", "newcastle", "sunderland"] },
    { name: "Second City Derby",     clubs: ["aston villa", "birmingham city"] },
    { name: "Black Country Derby",   clubs: ["wolverhampton wanderers", "wolves", "west bromwich albion", "west brom"] },
    { name: "Basque Derby",          clubs: ["athletic club", "athletic bilbao", "real sociedad"] },
    { name: "Seville Derby",         clubs: ["sevilla", "real betis"] },
    { name: "Derby della Mole",      clubs: ["juventus", "torino"] },
    { name: "Derby del Sole",        clubs: ["napoli", "as roma", "roma"] },
    { name: "Rhone Derby",           clubs: ["olympique lyonnais", "lyon", "as saint-étienne", "saint-etienne"] },
    { name: "Nordderby",             clubs: ["werder bremen", "hamburger sv", "hsv"] },
    { name: "El Tráfico",            clubs: ["la galaxy", "lafc", "los angeles fc"] },
    { name: "Hudson River Derby",    clubs: ["new york red bulls", "new york city fc", "nycfc"] },
    { name: "Súper Clásico MX",      clubs: ["club américa", "club america", "chivas", "guadalajara"] }
  ];

  const LEGEND_COMBOS_DB = {
    legends: [
      { name: "Club Icon", roles: ["Forward", "Midfielder", "Defender", "GK"], posGroups: ["Striker", "Winger", "CM", "CB", "GK"], style: "allround", hook: "composed big-match quality" }
    ],
    combos: [
      { id: "two_headed", name: "Core Partnership", type: "duo", style: "allround", eraCat: "attack", desc: "balanced link-up play across the pitch" }
    ]
  };

  const MEDIA_QUOTES_DB = {
    personas: [
      { id: "hardman", name: "Roy Mercer",      role: "Old-School Hardman", initials: "RM", tone: "skeptical" },
      { id: "tactico", name: "Elena Vance",     role: "Tactical Analyst",   initials: "EV", tone: "measured" },
      { id: "hype",    name: "Marcus Sterling", role: "Hype Broadcaster",   initials: "MS", tone: "dramatic" },
      { id: "striker", name: "Diego Santoro",   role: "Ex-Striker",         initials: "DS", tone: "ruthless" }
    ],
    templates: {
      legend_bridge: [
        {
          persona: "tactico",
          hl: "Shades of {legend} in how {player} is {verb} opponents",
          body: "Watch {player}'s movement for {club} closely—there is genuine {legend} DNA in his {legendHook}. Wearing the {shirt} with {title} status, he is {idiom}."
        },
        {
          persona: "hype",
          hl: "Is {player} channeling peak {legend} right now?",
          body: "We don't throw {legend} comparisons around lightly, but {player} has been {adj} for {club}, {verb} backlines {atmo}. That {legendHook} is pure {era}."
        }
      ],
      combo_spotlight: [
        {
          persona: "hype",
          hl: "{club}'s {names} drawing early {combo} whispers",
          body: "Nobody is crowning them yet, but watching {names} link up brings flashes of {combo}—{comboDesc}. Driven by {era}, defenders across the division are in serious trouble."
        },
        {
          persona: "tactico",
          hl: "Why {names} are functioning like a modern {combo}",
          body: "The spacing between {names} at {club} is no accident. It mirrors {combo} principles: {comboDesc}. When {idiom}, that chemistry decides trophies."
        }
      ],
      table_matchup: {
        DERBY_CLASH:    [{ persona: "hardman", hl: "{derbyName} heat: {club} vs {rival} is all about nerve now", body: "Throw the form book out the window {atmo}. Sitting {rankOrd} on {pts} pts right alongside {rival} turns every single duel in this {derbyName} race into {idiom}." }],
        SIX_POINTER:    [{ persona: "hype",    hl: "Razor-thin margins: {club} and {rival} locked in a classic six-pointer race", body: "With {club} in {rankOrd} ({pts} pts) and {rival} breathing down their necks, one slip flips the entire table. Expect {era}—this is pure {idiom}." }],
        BOTTLING_ALARM: [{ persona: "hardman", hl: "Alarm bells ringing: can {club} hold their nerve at the summit?", body: "Sitting {rankOrd} means nothing if you wobble when the pressure spikes. With {rival} circling and {slumpIdiom}, {club} need leaders to stand up immediately." }],
        FINAL_RUN_IN:   [{ persona: "tactico", hl: "Final stretch: {club} enter the run-in with {rankOrd} spot on the line", body: "From here on out it's {era}—squad rotation, game management, and ice in the veins. Holding {pts} pts with {rival} in the mirror means {idiom}." }],
        FRONT_RUNNER:   [{ persona: "striker", hl: "{club} setting a ruthless pace—can {rival} even live with them?", body: "Top of the table on {pts} pts and {verb} everyone in their path {atmo}. When a side shows {era} like this, {rival} start playing with desperation." }],
        DARK_HORSE:     [{ persona: "hype",    hl: "Dark Horse surge: {club} hunting down {rival} in {rankOrd} place", body: "Sitting {rankOrd} on {pts} pts, {club} have quietly turned into the team nobody wants to face {atmo}. Keep stacking results and {rival} will start feeling {idiom}." }],
        CLINCHER:       [{ persona: "hype",    hl: "Hands on the silverware: {club} on the brink of crowning glory", body: "Sitting 1st on {pts} pts with the finish line in sight—this campaign has been {era} from start to finish." }],
        TRAP_GAME:      [{ persona: "tactico", hl: "Consistency check: {club} cannot afford trap-game slip-ups in {rankOrd}", body: "On {pts} pts in {rankOrd}, {club} need a ruthless run to close the gap on {rival}. Avoiding {slumpIdiom} in winnable fixtures is how seasons turn around." }]
      },
      storylines: {
        second_season: [
          { persona: "tactico", hl: "Second-season test: defenders are doubling up on {player} now", body: "Last year it was surprise; this year every scout has {player} (age {age}) circled in red. Wearing the {shirt} for {club} ({statsNote}), finding another gear {atmo} will prove he's no flash in the pan." },
          { persona: "hype",    hl: "Sophomore slump? {player} is tearing up the script at {club}", body: "Everyone waited for the second-season dip, and instead {player} looks {adj} and fearless—{verb} markers while carrying {title} hype at just {age}." }
        ],
        old_guard: [
          { persona: "hype",    hl: "The Last Dance: {player} chasing one more crowning moment at {club}", body: "At {age}, {player} may not cover every blade of grass like he used to, but his brain is still two passes ahead of everyone {atmo}. With {accoladeNote} already banked, this {era} run feels personal." },
          { persona: "hardman", hl: "Class is permanent: why {club} still lean on {player} when it matters", body: "You can't buy the know-how {player} brings at {age}. When {club} hit {idiom} against {rival}, a {adj} veteran in the {shirt} is worth his weight in gold." }
        ],
        big_game_merchant: [
          { persona: "hardman", hl: "Big-game merchant or flat-track bully? {player}'s defining stretch arrives", body: "Stacking {statsNote} is great, sure—but doing it {atmo} with {rival} breathing down {club}'s neck is what separates {title} hype from genuine legends." },
          { persona: "striker", hl: "Lights brightest, {player} sharpest: built for the six-pointer nights", body: "Some players shrink when the stadium tightens; {player} smells blood. {adj} in key moments and {verb} top defences, he is {club}'s ultimate big-match weapon." }
        ],
        one_man_band: [
          { persona: "striker", hl: "Heavyweight workload: {player} is carrying {sharePct}% of {club}'s firepower", body: "{player} ({statsNote}) has practically dragged {club} to {rankOrd} on his own back. Brilliant to watch, yes—but when legs get heavy against {rival}, who steps up beside him?" },
          { persona: "tactico", hl: "Heavy is the {shirt} crown: {club}'s reliance on {player} under the microscope", body: "So much of {club}'s edge flows through {player}. He's been {adj} and {idiom}, yet sustainable {era} runs always lean on the whole spine." }
        ],
        trophy_drought: [
          { persona: "hype",    hl: "Silverware hunger: is this finally {player}'s year to lift the big one?", body: "For a {tierLabel} with {accoladeNote}, the wait for a defining trophy has gone on long enough. Sitting {rankOrd} with {club}, {player} looks desperate to rewrite the narrative." },
          { persona: "hardman", hl: "No more nearly-man labels for {player} at {club}", body: "Highlight reels don't go in the trophy cabinet. {player} ({statsNote}) knows {club} are entering {idiom}, and this squad has to turn promise into metal." }
        ],
        contract_noise: [
          { persona: "hardman", hl: "Transfer noise swirling around {player}—is his head still at {club}?", body: "When Europe's giants start circling a {tierLabel} wearing the {shirt}, every quiet half gets dissected. {club} need {player} locked in, not distracted by rumours." },
          { persona: "hype",    hl: "Hands off: {player}'s form has {club} bracing for mega-bids", body: "Putting up {statsNote} while {verb} backlines week after week is the fastest way to spark a bidding war. {club} will have a fight on their hands to keep their {title} talisman." }
        ],
        past_club: [
          { persona: "hype",    hl: "Former side {pastClub} must be watching {player} through their fingers", body: "Since leaving {pastClub}, {player} has leveled up into a {adj} difference-maker for {club} ({statsNote}). Every time he pulls on the {shirt}, it feels like a statement." },
          { persona: "hardman", hl: "Unfinished business: {player}'s journey from {pastClub} to {club}", body: "You never forget how an exit from {pastClub} played out. Now carrying {title} expectations at {club}, {player} is answering every doubter on the pitch." }
        ]
      }
    }
  };

  // Expanded 22-account Football Twitter fan registry (multi-handle rotation per archetype!)
  const FAN_PULSE_DB = {
    personas: [
      { id: "ultra", handle: "@MatchdayTerrace", badge: "TERRACE", cls: "club" }
    ],
    chants: {
      star_hot: [
        "Matchday atmosphere building around {club} under the floodlights.",
        "Supporters in full voice for {club} - all eyes on {star} this week."
      ]
    },
    playerPosts: {},
    scenarioPosts: {},
    pubDebates: []
  };


  // ==========================================================================
  // EASTER EGGS REGISTRY (Expansion-First: add any trigger + pool safely!)
  // ==========================================================================
  const EASTER_EGGS = { milestones: [], rareTerrace: [] };

  // ==========================================================================
  // SMART STAT-TO-PROSE ABILITY REGISTRY (v7.2 · Zero Raw OVR/POT Numbers)
  // Add/edit tiers & phrases here anytime without touching logic files.
  // ==========================================================================
  const ABILITY_PROSE_DB = {
    tiers: [
      { id: "generational", minOvr: 91, labels: ["generational superstar", "once-in-a-generation talent", "best-in-the-world calibre player", "unquestionable World Player of the Year icon"] },
      { id: "world_class",  minOvr: 88, labels: ["world-class difference-maker", "true global superstar", "elite European headline act", "marquee game-changer"] },
      { id: "elite",        minOvr: 84, labels: ["top-flight difference-maker", "championship-calibre starter", "upper-echelon standout", "high-level match-winner"] },
      { id: "top_flight",   minOvr: 79, labels: ["proven top-flight performer", "dependable first-team pillar", "established division regular", "sharp top-tier operator"] },
      { id: "solid_pro",    minOvr: 73, labels: ["reliable squad regular", "hard-working first-team pro", "steady rotation option", "disciplined senior contributor"] },
      { id: "squad_depth",  minOvr: 67, labels: ["useful squad depth piece", "developing senior option", "hungry rotational player"] },
      { id: "raw_talent",   minOvr: 0,  labels: ["raw prospect still finding his feet", "early-career squad project", "unpolished youngster"] }
    ],
    potential: [
      { id: "academy_phenom", maxAge: 21, minPot: 88, labels: ["generational academy phenom", "future World Player of the Year blueprint", "priceless crown-jewel prodigy"] },
      { id: "wonderkid",      maxAge: 21, minPot: 84, labels: ["blue-chip wonderkid", "academy gem with an outrageous ceiling", "fast-rising European prodigy"] },
      { id: "rising_gem",     maxAge: 22, minPot: 80, labels: ["promising young talent", "sharp academy graduate on the rise", "high-upside youngster"] },
      { id: "late_bloomer",   maxAge: 25, minGap: 3,  labels: ["late-blooming breakout candidate", "player with another gear still to unlock"] }
    ],
    roleNouns: {
      Forward:    { high: ["attacking phenom", "ruthless forward", "final-third terminator"], mid: ["dangerous attacker", "clinical outlet", "livewire forward"] },
      Midfielder: { high: ["midfield conductor", "generational engine", "tempo-setting maestro"], mid: ["assured midfielder", "box-to-box workhorse", "creative hub"] },
      Defender:   { high: ["defensive colossus", "iron-clad stopper", "world-class backline leader"], mid: ["composed defender", "reliable stopper", "disciplined backline anchor"] },
      GK:         { high: ["world-class shot-stopper", "generational No. 1", "brick-wall goalkeeper"], mid: ["commanding goalkeeper", "safe pair of hands", "composed shot-stopper"] }
    },
    ageFlavors: [
      { id: "ageless_icon",  minAge: 31, minOvr: 84, label: "ageless veteran" },
      { id: "seasoned_vet",  minAge: 31, minOvr: 0,  label: "seasoned veteran" },
      { id: "peak_maestro",  minAge: 27, maxAge: 30, minOvr: 86, label: "in his absolute prime" },
      { id: "entering_prime",minAge: 24, maxAge: 26, minOvr: 0,  label: "entering his prime years" },
      { id: "fearless_youth",minAge: 15, maxAge: 21, minOvr: 0,  label: "fearless youngster" }
    ]
  };

  // ==========================================================================
  // DOMESTIC CUP LOOKUP REGISTRY (v7.4 · One-line expansion for any league)
  // ==========================================================================
  const DOMESTIC_CUP_MAP = [
    { match: ["laliga", "primera division", "primera división"], cup: "Copa del Rey Winners" },
    { match: ["premier", "championship", "league one", "league two"], cup: "FA Cup Winners" },
    { match: ["bundesliga"], cup: "DFB-Pokal Winners" },
    { match: ["serie a", "serie b"], cup: "Coppa Italia Winners" },
    { match: ["ligue 1", "ligue 2"], cup: "Coupe de France Winners" },
    { match: ["eredivisie"], cup: "KNVB Cup Winners" },
    { match: ["portugal", "primeira"], cup: "Taça de Portugal Winners" },
    { match: ["scottish"], cup: "Scottish Cup Winners" },
    { match: ["süper lig", "super lig"], cup: "Turkish Cup Winners" },
    { match: ["mls"], cup: "U.S. Open Cup Winners" },
    { match: ["brasileir"], cup: "Copa do Brasil Winners" },
    { match: ["saudi"], cup: "King's Cup Winners" },
    { match: ["liga profesional"], cup: "Copa Argentina Winners" }
  ];

  // ==========================================================================
  // HISTORIC RUNS REGISTRY (All-Competitions Single-Season Benchmarks)
  // ==========================================================================
  const HISTORIC_RUNS_DB = { goals: { marks: [], chase: [], countdown: [], shattered: [] }, assists: { marks: [], chase: [], countdown: [], shattered: [] }, cs: { marks: [], chase: [], countdown: [], shattered: [] } };

  global.FC26_MEDIA_DATA = {
    CONFIG,
    FOOTBALL_LEXICON,
    DERBY_DB,
    LEGEND_COMBOS_DB,
    MEDIA_QUOTES_DB,
    FAN_PULSE_DB,
    EASTER_EGGS,
    HISTORIC_RUNS_DB,
    ABILITY_PROSE_DB,
    DOMESTIC_CUP_MAP
  };
})(window);