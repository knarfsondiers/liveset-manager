-- norns screen strings. English is the reference; language comes from the
-- web editor settings (dust/data/liveset/settings.json).

local json = include("liveset_manager/lib/json")

local STRINGS = {
  en = {
    projects = "PROJECTS", songs = "SONGS", sections = "SECTIONS",
    no_projects = "no project yet", open_editor = "edit at norns.local:8080",
    no_songs = "no song in project", no_sections = "no section",
    armed = "waiting", stopped = "stopped", load = "K3 load", launch = "K3 launch",
    mix = "MIX", learn = "learning", learn_hint = "press a button for", cut = "cut",
    transition = "TRANSITION", no_targets = "no other song", tonal = "tonal", rhythmic = "rhythmic",
    next_step = "K3 next step", abort = "K2 abort", choose = "K3 choose",
    harmonic = "harmonic", p_harmonic = "harmonic transition", p_rhythmic = "rhythmic transition",
    s_cut = "mute tonal:", l_rhythm = "beat", l_bass = "bass", l_instrument = "instr",
    s_extras = "the rest of", s_end = "stop",
    controls = "CONTROLS", c_prev = "previous section", c_next = "next section / step", c_cut = "cut",
    learn_k3 = "K3 learn  E3 send", learn_press = "press a button  K2 cancel",
    mix_kick = "kick", mix_bass = "bass", mix_drums = "drums", mix_instrument = "instr",
    macros = "MACROS", c_macro = "macro", temp_on = "K3 TEMP on", temp_off = "K3 TEMP off: back",
    b_ramp = "build", b_stop = "stop", k3_force = "K3 force",
    p_web = "web editor", web_script = "with the script", web_always = "always",
    p_quantize = "mutes land", q0 = "at once", q1 = "next beat", q4 = "next bar", q8 = "every 2 bars", q16 = "every 4 bars",
  },
  fr = {
    projects = "PROJETS", songs = "MORCEAUX", sections = "SECTIONS",
    no_projects = "aucun projet", open_editor = "editer: norns.local:8080",
    no_songs = "aucun morceau", no_sections = "aucune section",
    armed = "en attente", stopped = "arret", load = "K3 charger", launch = "K3 lancer",
    mix = "MIX", learn = "apprentissage", learn_hint = "appuie un bouton :", cut = "coupe",
    transition = "TRANSITION", no_targets = "aucun autre morceau", tonal = "tonale", rhythmic = "rythmique",
    next_step = "K3 etape suivante", abort = "K2 annuler", choose = "K3 choisir",
    harmonic = "harmonique", p_harmonic = "transition harmonique", p_rhythmic = "transition rythmique",
    s_cut = "tonales off :", l_rhythm = "beat", l_bass = "basse", l_instrument = "instrus",
    s_extras = "le reste de", s_end = "arret de",
    controls = "CONTROLES", c_prev = "section precedente", c_next = "section suiv. / etape", c_cut = "coupe",
    learn_k3 = "K3 apprendre  E3 envoyer", learn_press = "appuie un bouton  K2 annuler",
    mix_kick = "kick", mix_bass = "basse", mix_drums = "drums", mix_instrument = "instru",
    macros = "MACROS", c_macro = "macro", temp_on = "K3 TEMP on", temp_off = "K3 TEMP off : retour",
    b_ramp = "montee", b_stop = "stop", k3_force = "K3 forcer",
    p_web = "editeur web", web_script = "avec le script", web_always = "toujours",
    p_quantize = "mutes", q0 = "tout de suite", q1 = "temps suivant", q4 = "mesure suiv.", q8 = "toutes 2 mes.", q16 = "toutes 4 mes.",
  },
}

local lang = "en"
local s = json.read(_path.data .. "liveset/settings.json")
if s and STRINGS[s.language] then lang = s.language end

return function(key)
  return STRINGS[lang][key] or STRINGS.en[key] or key
end
