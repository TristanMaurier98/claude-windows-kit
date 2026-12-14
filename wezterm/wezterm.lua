-- Configuration WezTerm du kit Claude pour Windows (l'équivalent Ghostty + tmux du kit Mac).
-- L'installateur la copie en entier dans %USERPROFILE%\.wezterm.lua (pas de dofile : le Lua de
-- WezTerm ouvre les fichiers par fopen, fragile sur un profil accentué comme C:\Users\Hélène).
-- Réécrite à chaque mise à jour du kit : tes réglages personnels vont dans
-- %USERPROFILE%\.claude-kit\state\wezterm-perso.lua (voir la fin du fichier).
--
-- Raccourcis (aussi listés dans le README) :
--   Ctrl+Maj+T        nouvel onglet Claude
--   Ctrl+Maj+M        menu : Claude, reprendre la dernière session, PowerShell, mise à jour, /ameliorer
--   Ctrl+Maj+D        couper l'écran : nouveau volet à droite
--   Ctrl+Maj+S        couper l'écran : nouveau volet en dessous
--   Ctrl+Maj+flèches  passer d'un volet à l'autre
--   Ctrl+Maj+Z        agrandir le volet courant / revenir
--   Ctrl+Maj+W        fermer le volet courant (avec confirmation)
--   Ctrl+Tab          onglet suivant (Ctrl+Maj+Tab : précédent)
--   Ctrl+C            copie s'il y a une sélection, sinon interrompt (comme d'habitude)
--   Ctrl+V, clic droit  coller
--
-- Sessions persistantes : les onglets vivent dans un serveur multiplexeur local (domaine « unix »
-- nommé claude). Fermer la fenêtre ne tue pas Claude : rouvrir WezTerm rattache les onglets.
-- Le serveur s'arrête au redémarrage du PC. Pour revenir au mode simple (fermer = arrêter), crée le
-- fichier vide %USERPROFILE%\.claude-kit\state\wezterm-sans-mux puis relance WezTerm.

local wezterm = require 'wezterm'
local act = wezterm.action

local config = {}
if wezterm.config_builder then
  config = wezterm.config_builder()
end

-- ─── Chemins ──────────────────────────────────────────────────────────────
local home = os.getenv('USERPROFILE') or wezterm.home_dir
local function join(...)
  return table.concat({ ... }, '\\')
end
local kit = join(home, '.claude-kit')
local state = join(kit, 'state')
local work = join(home, 'Claude')

-- Ne fait jamais échouer la configuration : un chemin illisible (accent mal décodé, droits)
-- compte comme absent.
local function file_exists(p)
  local ok, f = pcall(io.open, p, 'r')
  if ok and f then
    pcall(f.close, f)
    return true
  end
  return false
end

-- PowerShell 7 s'il est installé, sinon Windows PowerShell 5.1 (toujours présent).
local function find_shell()
  local candidates = {
    join(os.getenv('ProgramW6432') or 'C:\\Program Files', 'PowerShell', '7', 'pwsh.exe'),
    join(os.getenv('ProgramFiles') or 'C:\\Program Files', 'PowerShell', '7', 'pwsh.exe'),
    join(os.getenv('LOCALAPPDATA') or join(home, 'AppData', 'Local'), 'Programs', 'PowerShell', '7', 'pwsh.exe'),
  }
  for _, p in ipairs(candidates) do
    if file_exists(p) then
      return p
    end
  end
  return 'powershell.exe'
end
local shell = find_shell()

-- Claude Code natif : %USERPROFILE%\.local\bin\claude.exe. Le chemin complet évite de dépendre
-- du PATH du serveur multiplexeur, qui peut dater d'avant l'installation.
local claude_exe = join(home, '.local', 'bin', 'claude.exe')
if not file_exists(claude_exe) then
  claude_exe = 'claude'
end

local function ps_quote(s)
  return "'" .. s:gsub("'", "''") .. "'"
end

-- Lance une commande PowerShell et garde le shell ouvert ensuite (on retombe dans le dossier).
local function shell_with(command)
  return { shell, '-NoLogo', '-NoExit', '-Command', command }
end

local function claude_args(extra)
  local command = '& ' .. ps_quote(claude_exe)
  if extra then
    command = command .. ' ' .. extra
  end
  return shell_with(command)
end

-- ─── Shell et dossier de départ ───────────────────────────────────────────
config.default_prog = { shell, '-NoLogo' }
config.default_cwd = work

-- ─── Apparence : Catppuccin Mocha, comme le kit Mac ──────────────────────
config.color_scheme = 'Catppuccin Mocha'
config.font = wezterm.font_with_fallback { 'JetBrains Mono' } -- fournie avec WezTerm
config.font_size = 12.0
config.line_height = 1.1
config.window_padding = { left = 8, right = 8, top = 6, bottom = 4 }
config.initial_cols = 140
config.initial_rows = 40
config.scrollback_lines = 50000
config.inactive_pane_hsb = { saturation = 0.8, brightness = 0.7 }

-- Barre d'onglets lisible : toujours visible, en bas comme la barre tmux du Mac.
local mocha = {
  base = '#1e1e2e',
  mantle = '#181825',
  surface0 = '#313244',
  overlay0 = '#6c7086',
  text = '#cdd6f4',
  green = '#a6e3a1',
  red = '#f38ba8',
  yellow = '#f9e2af',
}
config.use_fancy_tab_bar = false
config.tab_bar_at_bottom = true
config.hide_tab_bar_if_only_one_tab = false
config.show_new_tab_button_in_tab_bar = false
config.tab_max_width = 40
config.colors = {
  tab_bar = {
    background = mocha.mantle,
  },
}

-- ─── Alerte quand Claude attend ──────────────────────────────────────────
-- Claude Code n'envoie rien à WezTerm par défaut ; avec preferredNotifChannel = "terminal_bell"
-- (settings.json du kit), il envoie le caractère « bell » quand il attend. WezTerm fait alors
-- clignoter le curseur, marque l'onglet d'un point rouge et, si la fenêtre n'est pas au premier
-- plan ou si l'alerte vient d'un autre volet, affiche une notification Windows.
config.audible_bell = 'Disabled'
config.visual_bell = {
  fade_in_function = 'EaseIn',
  fade_in_duration_ms = 75,
  fade_out_function = 'EaseOut',
  fade_out_duration_ms = 150,
  target = 'CursorColor',
}
config.notification_handling = 'SuppressFromFocusedPane'

local waiting = {} -- pane_id -> true tant que l'onglet n'a pas été regardé

wezterm.on('bell', function(window, pane)
  waiting[pane:pane_id()] = true
  local active = window:active_pane()
  if not window:is_focused() or (active and active:pane_id() ~= pane:pane_id()) then
    window:toast_notification('Claude', 'Claude attend ta réponse : ' .. pane:get_title(), nil, 4000)
  end
end)

local function tab_label(tab)
  local title = tab.tab_title
  if not title or #title == 0 then
    title = tab.active_pane.title
  end
  return (title:gsub('%.exe$', ''))
end

wezterm.on('format-tab-title', function(tab, _tabs, _panes, _cfg, _hover, max_width)
  local pane_id = tab.active_pane.pane_id
  if tab.is_active then
    waiting[pane_id] = nil
  end
  local mark = ''
  if waiting[pane_id] then
    mark = '● '
  end
  local text = ' ' .. (tab.tab_index + 1) .. ' ' .. mark .. tab_label(tab) .. ' '
  text = wezterm.truncate_right(text, max_width - 1)
  if tab.is_active then
    return {
      { Background = { Color = mocha.green } },
      { Foreground = { Color = mocha.base } },
      { Attribute = { Intensity = 'Bold' } },
      { Text = text },
    }
  end
  local fg = mocha.text
  if waiting[pane_id] then
    fg = mocha.red
  end
  return {
    { Background = { Color = mocha.surface0 } },
    { Foreground = { Color = fg } },
    { Text = text },
  }
end)

-- À droite de la barre : un rappel du menu et l'heure.
wezterm.on('update-right-status', function(window, _pane)
  window:set_right_status(wezterm.format {
    { Foreground = { Color = mocha.overlay0 } },
    { Text = 'Ctrl+Maj+M : menu  ' },
    { Foreground = { Color = mocha.yellow } },
    { Attribute = { Intensity = 'Bold' } },
    { Text = wezterm.strftime('%H:%M') .. ' ' },
  })
end)

-- ─── Sessions persistantes (équivalent tmux) ─────────────────────────────
local use_mux = not file_exists(join(state, 'wezterm-sans-mux'))
if use_mux then
  config.unix_domains = { { name = 'claude' } }
  -- `wezterm-gui` sans argument (raccourci Bureau) se rattache au serveur « claude », le démarre
  -- au besoin, et retrouve les onglets laissés ouverts.
  config.default_gui_startup_args = { 'connect', 'claude' }
  -- Fermer la fenêtre ne ferme que l'affichage : rien à confirmer.
  config.window_close_confirmation = 'NeverPrompt'
else
  config.window_close_confirmation = 'AlwaysPrompt'
end

-- ─── Menu de lancement (Ctrl+Maj+M) ──────────────────────────────────────
config.launch_menu = {
  { label = 'Claude', args = claude_args(nil) },
  { label = 'Claude : reprendre la dernière session', args = claude_args('--continue') },
  { label = 'PowerShell', args = { shell, '-NoLogo' } },
  {
    label = 'Mettre à jour le kit',
    args = { shell, '-NoLogo', '-NoExit', '-ExecutionPolicy', 'Bypass', '-File', join(kit, 'update.ps1') },
    cwd = home,
  },
  { label = 'Améliorer mon setup', args = claude_args("'/ameliorer'"), cwd = work },
}

-- ─── Raccourcis ──────────────────────────────────────────────────────────
-- Ctrl+C : copie si du texte est sélectionné, sinon envoie Ctrl+C (interrompre Claude).
local copy_or_interrupt = wezterm.action_callback(function(window, pane)
  local selection = window:get_selection_text_for_pane(pane)
  if selection and #selection > 0 then
    window:perform_action(act.CopyTo 'Clipboard', pane)
    window:perform_action(act.ClearSelection, pane)
  else
    window:perform_action(act.SendKey { key = 'c', mods = 'CTRL' }, pane)
  end
end)

config.keys = {
  { key = 't', mods = 'CTRL|SHIFT', action = act.SpawnCommandInNewTab { args = claude_args(nil) } },
  {
    key = 'm',
    mods = 'CTRL|SHIFT',
    action = act.ShowLauncherArgs { flags = 'FUZZY|LAUNCH_MENU_ITEMS', title = 'Lancer' },
  },
  { key = 'd', mods = 'CTRL|SHIFT', action = act.SplitHorizontal { domain = 'CurrentPaneDomain' } },
  { key = 's', mods = 'CTRL|SHIFT', action = act.SplitVertical { domain = 'CurrentPaneDomain' } },
  { key = 'LeftArrow', mods = 'CTRL|SHIFT', action = act.ActivatePaneDirection 'Left' },
  { key = 'RightArrow', mods = 'CTRL|SHIFT', action = act.ActivatePaneDirection 'Right' },
  { key = 'UpArrow', mods = 'CTRL|SHIFT', action = act.ActivatePaneDirection 'Up' },
  { key = 'DownArrow', mods = 'CTRL|SHIFT', action = act.ActivatePaneDirection 'Down' },
  { key = 'z', mods = 'CTRL|SHIFT', action = act.TogglePaneZoomState },
  { key = 'w', mods = 'CTRL|SHIFT', action = act.CloseCurrentPane { confirm = true } },
  { key = 'c', mods = 'CTRL', action = copy_or_interrupt },
  { key = 'v', mods = 'CTRL', action = act.PasteFrom 'Clipboard' },
}

config.mouse_bindings = {
  {
    event = { Down = { streak = 1, button = 'Right' } },
    mods = 'NONE',
    action = act.PasteFrom 'Clipboard',
  },
}

-- ─── Réglages personnels (conservés par les mises à jour) ────────────────
-- state\wezterm-perso.lua renvoie une fonction qui reçoit `config` et la modifie, par exemple :
--   return function(config) config.font_size = 14 end
local perso = join(state, 'wezterm-perso.lua')
if file_exists(perso) then
  pcall(wezterm.add_to_config_reload_watch_list, perso)
  local ok, apply = pcall(dofile, perso)
  if ok and type(apply) == 'function' then
    local applied, err = pcall(apply, config)
    if not applied then
      wezterm.log_error('wezterm-perso.lua : ' .. tostring(err))
    end
  elseif not ok then
    wezterm.log_error('wezterm-perso.lua : ' .. tostring(apply))
  end
end

return config
