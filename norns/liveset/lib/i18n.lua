-- norns screen strings. English is the reference; language comes from the
-- web editor settings (dust/data/liveset/settings.json).

local json = include("liveset/lib/json")

local STRINGS = {
  en = {
    projects = "PROJECTS", songs = "SONGS", sections = "SECTIONS",
    no_projects = "no project yet", open_editor = "edit at norns.local:8080",
    no_songs = "no song in project", no_sections = "no section",
    armed = "waiting", stopped = "stopped", load = "K3 load", launch = "K3 launch",
    mix = "MIX", learn = "learning", learn_hint = "press a button for", cut = "cut",
    transition = "TRANSITION", no_targets = "no other song", tonal = "tonal", rhythmic = "rhythmic",
    next_step = "K3 next step", abort = "K2 abort", move = "K3 next move", choose = "K3 choose", anchor = "beat",
    p_strip_kick = "soft: kick out", p_strip_rhythm = "soft: no beat",
    s_strip_kick = "kick out", s_strip_rhythm = "beat out", s_beat_kick = "kick back in", s_beat_rhythm = "beat back in",
    p_blend = "keys match: blend", p_a_yields = "our melody yields", p_b_waits = "their melody waits",
    t_groove = "their groove, our melody", t_all = "all in",
    r_strip = "drop our melody", r_groove = "their groove only", r_all = "all in",
    mix_kick = "kick", mix_bass = "bass", mix_drums = "drums", mix_instrument = "instr",
    p_quantize = "mutes land", q0 = "at once", q1 = "next beat", q4 = "next bar", q8 = "every 2 bars", q16 = "every 4 bars",
  },
  fr = {
    projects = "PROJETS", songs = "MORCEAUX", sections = "SECTIONS",
    no_projects = "aucun projet", open_editor = "editer: norns.local:8080",
    no_songs = "aucun morceau", no_sections = "aucune section",
    armed = "en attente", stopped = "arret", load = "K3 charger", launch = "K3 lancer",
    mix = "MIX", learn = "apprentissage", learn_hint = "appuie un bouton :", cut = "coupe",
    transition = "TRANSITION", no_targets = "aucun autre morceau", tonal = "tonale", rhythmic = "rythmique",
    next_step = "K3 etape suivante", abort = "K2 annuler", move = "K3 bascule suivante", choose = "K3 choisir", anchor = "beat",
    p_strip_kick = "doux : sans kick", p_strip_rhythm = "doux : sans beat",
    s_strip_kick = "on retire le kick", s_strip_rhythm = "on retire le beat", s_beat_kick = "le kick revient", s_beat_rhythm = "le beat revient",
    p_blend = "compatibles : on mixe", p_a_yields = "notre melodie cede", p_b_waits = "leur melodie attend",
    t_groove = "leur groove, notre melodie", t_all = "tout le morceau",
    r_strip = "on coupe notre melodie", r_groove = "leur groove seul", r_all = "tout le morceau",
    mix_kick = "kick", mix_bass = "basse", mix_drums = "drums", mix_instrument = "instru",
    p_quantize = "mutes", q0 = "tout de suite", q1 = "temps suivant", q4 = "mesure suiv.", q8 = "toutes 2 mes.", q16 = "toutes 4 mes.",
  },
}

local lang = "en"
local s = json.read(_path.data .. "liveset/settings.json")
if s and STRINGS[s.language] then lang = s.language end

return function(key)
  return STRINGS[lang][key] or STRINGS.en[key] or key
end
