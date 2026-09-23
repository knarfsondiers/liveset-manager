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
    mix_kick = "kick", mix_bass = "bass", mix_drums = "drums", mix_instrument = "instr",
    p_quantize = "mutes land", q0 = "at once", q1 = "next beat", q4 = "next bar", q8 = "every 2 bars", q16 = "every 4 bars",
  },
  fr = {
    projects = "PROJETS", songs = "MORCEAUX", sections = "SECTIONS",
    no_projects = "aucun projet", open_editor = "editer: norns.local:8080",
    no_songs = "aucun morceau", no_sections = "aucune section",
    armed = "en attente", stopped = "arret", load = "K3 charger", launch = "K3 lancer",
    mix = "MIX", learn = "apprentissage", learn_hint = "appuie un bouton :", cut = "coupe",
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
