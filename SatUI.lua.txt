--[[
╔══════════════════════════════════════════════════════════════════════╗
                              SatUI
                          by s4tr1x
╚══════════════════════════════════════════════════════════════════════╝

SatUI is a Roblox UI library built around one clear philosophy:
prioritize compatibility, performance and simplicity before
visual effects.

PRIORITY ORDER:  Compatibility > Performance > Simplicity > Design
Every improvement or new feature must respect this order.

NOTE FOR DEVELOPERS AND AI: if optimizations or new functions are
added, do not break the public API, do not reduce compatibility,
do not sacrifice performance for visual effects, and keep the code
clean and consistent with the rest of the library.

CHANGELOG: any fix, repair, or bug found in this library is
documented in README.md / README_es.md (section "Changelog" of the
corresponding version), NEVER as a comment like "this used to fail"
or "FIX:" stuck at the exact spot in the code where it was fixed.
The code should describe what it DOES today, not its history of bugs.

    Loading (single file):
        local SatUI = loadstring(game:HttpGet("https://raw.githubusercontent.com/s4tr1x/SatUI/refs/heads/main/SatUI.lua"))()

    -- ── BASIC USAGE ───────────────────────────────────────────
    local Window = SatUI:CreateWindow({
        Title        = "My Script",
        Subtitle     = "by ME",
        SizeX        = 560,
        SizeY        = 340,
        ToggleKey    = Enum.KeyCode.RightControl,
        Search       = true,   -- optional, true by default
        AutoSave     = true,   -- optional, true by default (native persistence)
        ConfigName   = "mysettings",
    })
    local Tab     = Window:CreateTab("Main", "🏠")
    local Section = Tab:CreateSection("General")

    -- ── CONTROLS ────────────────────────────────────────────
    -- All return { Set(value), Get() } except Button and Paragraph.
    -- The Flag field is the unique ID for SaveManager and SatUI.Flags.
    -- The Callback(value) field is called every time the user changes
    -- the control; the parameter is the new value.

    Section:Button   ({ Text="Hi",          Callback=function() print("hi") end })
    Section:Toggle  ({ Text="Mode X", Flag="modeX", Default=false, Callback=function(v) print(v) end })
    Section:Slider  ({ Text="Speed",  Flag="speed", Min=0, Max=100, Increment=1, Suffix="%", Default=50, Callback=function(v) print(v) end })
    Section:Input   ({ Text="Name",   Flag="name", Default="", Placeholder="...", Callback=function(v) print(v) end })
    Section:Dropdown({ Text="Weapon", Flag="weapon", Options={"Sword","Axe"}, Default="Sword", Callback=function(v) print(v) end })
    Section:ColorPicker({ Text="Color", Flag="col", Default=Color3.fromRGB(255,0,0), Callback=function(c) print(c) end })
    Section:Keybind ({ Text="Activate", Flag="kb", Default=Enum.KeyCode.F, Callback=function(k) print(k) end })
    Section:Checkbox ({ Text="Check", Flag="checkbox1", Default=false, Callback=function(v) print(v) end })
    Section:Paragraph ({ Title="Note", Content="Long description here.", RichText=false })

    -- ── PUBLIC API (for external developers) ────────────────
    SatUI.Flags["speed"]              -- current value of any control
    SatUI:GetFlag("speed")           -- nil-safe shortcut
    SatUI:GetElement("speed")        -- {Set, Get} of the control
    SatUI:Notify({ Title="OK", Text="done", Duration=4 })
    SatUI.ThemeManager:ApplyTheme("Purple")
    SatUI.SaveManager:Save("config")
    SatUI.SaveManager:Load("config")
    SatUI:RegisterConnection(connection) -- auto-cleanup (see below)
    SatUI:RegisterThread(thread)
    SatUI:RegisterDrawing(drawingObject)
    SatUI.Capabilities.Drawing   -- true/false, whether the executor supports Drawing.new()
    SatUI.Capabilities.Files     -- true/false, writefile/readfile support

    Window:SaveConfiguration()
    Window:LoadConfiguration()
    Window:Search("text")
    Window:AddThemeSelector()
    Window:Destroy()    -- fully closes and cleans up the GUI

    -- ── INTERNAL STRUCTURE ────────────────────────────────────
    1) Utils    -> base functions (Frame, Text, Tween, Corner...)
    2) Themes   -> color palettes (Black/White/Green/Purple/Red)
    3) SatUI    -> core: Window, Tab, Section, controls,
                   EventManager, AnimationManager, SaveManager,
                   ThemeManager, global auto-cleanup system
]]

-- ===================================================================
--  SECTION 1: UTILS
-- ===================================================================
-- ══════════════════════════════════════════════════════════════
--  POLYFILL OF task.* (compatibility with executors limitados)
-- ══════════════════════════════════════════════════════════════
-- Almost all the library depends of task.spawn/task.delay/task.wait/
-- task.defer/task.cancel. In the great majority of the executors this
-- already comes native, but by if some more old o with sandboxing strange
-- not it has,  fills in here with the functions globals classic
-- (delay, wait, spawn, coroutine) for that the library not  fall
-- in the first line that use task.*. If 'task' already exists (case
-- normal), not  touches nothing of it that the ejecutor already provides.
if type(task) ~= "table" then
    task = {}
end
if type(task.wait) ~= "function" then
    task.wait = function(t)
        if type(wait) == "function" then return wait(t) end
        return t or 0
    end
end
if type(task.spawn) ~= "function" then
    task.spawn = function(f, ...)
        if type(spawn) == "function" then
            local args = table.pack(...)
            return spawn(function() f(table.unpack(args, 1, args.n)) end)
        end
        local co = coroutine.create(f)
        local ok, err = coroutine.resume(co, ...)
        if not ok then warn("[SatUI] Polyfill task.spawn error:", err) end
        return co
    end
end
if type(task.delay) ~= "function" then
    task.delay = function(t, f, ...)
        local args = {...}
        if type(delay) == "function" then
            delay(t, function() f(table.unpack(args)) end)
        else
            coroutine.wrap(function()
                if type(wait) == "function" then wait(t) end
                f(table.unpack(args))
            end)()
        end
    end
end
if type(task.defer) ~= "function" then
    task.defer = task.spawn
end
if type(task.cancel) ~= "function" then
    task.cancel = function(hilo)
        if type(hilo) == "thread" then
            pcall(function()
                if coroutine.status(hilo) ~= "dead" and coroutine.close then
                    coroutine.close(hilo)
                end
            end)
        end
    end
end

-- ══════════════════════════════════════════════════════════════
--  CLONADO DEFENSIVO OF TABLAS (avoids aliasing between Flags and the
--  state internal of controls that use tablas, e.g.. Dropdown Multi)
-- ══════════════════════════════════════════════════════════════
-- Lua works tablas by reference. Without this, 'SatUI.Flags.MiDropdown'
-- (in a Dropdown Multi) pointed to the SAME table that the control uses
-- internally for paint its options -- if a script external toward
-- 'SatUI.Flags.MiDropdown["Espada"] = true' to by hand, corrupted the
-- state visual of the control without pass by its logic (the buttons not
--  repainted, Get() could devolver something out of sync of the drawing).
-- 'table.clone' is native of Luau, but by if some ejecutor old not
-- it exposes, there is fallback manual (same spirit that the polyfill of
-- task.* of above).
local function clonarTabla(t)
    if type(t) ~= "table" then return {} end
    if type(table.clone) == "function" then return table.clone(t) end
    local copia = {}
    for clave, valor in pairs(t) do copia[clave] = valor end
    return copia
end

local function copiarDefecto(v)
    if type(v) == "table" then return clonarTabla(v) end
    return v
end

local function nuevaTablaElementos()
    return setmetatable({}, {
        __newindex = function(t, flag, elem)
            rawset(t, flag, elem)
            -- GetElement(flag) returns THIS table: that acepte tanto
            -- elem.Set(v, ...) as elem:Set(v, ...), same as that the object that
            -- returns each control. A value never is the own table of the
            -- elemento, thus that if the first argumento it is, was a call
            -- with two colon.
            if type(elem) == "table" and type(elem.Set) == "function" then
                local setOriginal = elem.Set
                elem.Set = function(primero, ...)
                    if primero == elem then return setOriginal(...) end
                    return setOriginal(primero, ...)
                end
            end
            if type(elem) == "table" and type(elem.Get) == "function" then
                local ok, valor = pcall(elem.Get)
                if ok and valor ~= nil then elem._defecto = copiarDefecto(valor) end
            end
        end,
    })
end

local TweenService     = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService       = game:GetService("RunService")
local TextService      = game:GetService("TextService")

local SatUI = {}
SatUI.Elements = nuevaTablaElementos()
SatUI.Version   = "2.29.1"
-- It that distingue to each style visual. The logic is the same in the tres.
SatUI.Styles = {
    clasico = { Sections = 14, Controls = 8,  TabTint = 0.7,  TabBar = false },
    moderno = { Sections = 24, Controls = 14, TabTint = 0.82, TabBar = true, RadiusBy = 1.7, RadiusPlus = 6 },
    premium = { Sections = 28, Controls = 14, TabTint = 0.82, TabBar = true, RadiusBy = 2,   RadiusPlus = 9 },
}
-- Support aislado that  active if the interface fails (vacio = not usarlo).
SatUI.RescueUrl = "https://raw.githubusercontent.com/s4tr1x/SatUI/refs/heads/main/SatUI_Rescue.lua"
-- URL of the Worker that receives the reportes (vacio = envio desactivado).
SatUI.ReportsUrl = "https://satui-reports.s4tr1x.workers.dev/"
SatUI.Build     = "soporte-reportes-2026-12-22"

-- ══════════════════════════════════════════════════════════════
--  OPTIONS GLOBALS
-- ══════════════════════════════════════════════════════════════
-- A point unique for that a script prenda o apague comportamientos
-- globals without pass the same config to each control. All tienen a
-- value by default that conserva the behavior of always.
SatUI.Options = {
    -- ── Appearance ─────────────────────────────────────────────────
    -- Style by default of the Colorpicker when not  happens 'Style':
    -- "RGB" (3 sliders + hex + muestras, as always) o "2D" (cuadrado
    -- saturacion/value + bar of matiz).
    ColorPickerEstiloPredeterminado = "RGB",

    -- Size initial of the interface and of the text, in % (the mismos values that
    -- muestran the sliders of the Builtin). Is it that  applies to the open the
    -- window when not there is settings saved. Interface: 70 to 130. Text: 80 to 150.
    DefaultUIScale = 125,
    DefaultTextScale = 150,

    -- Edge that llevan the windows that not pasan 'Edge' own (same format
    -- that CreateWindow({ Edge = ... })). nil = the edge of always:
    --  SatUI.Options.DefaultWindowEdge = "theme"
    DefaultWindowEdge = nil,

    -- In true, TM:ApplyTheme ajusta the transparencia of the edges of the theme
    -- according to the luminancia of the background: more opacos in temas claros, more sutiles
    -- in oscuros. Not changes color nor thickness.  applies in the proximo change of theme.
    BordeAdaptativo = false,

    -- Aspecto of the interface: "clasico" (the of always) o "modern". The
    -- modern changes only it visual, nothing of behavior: button of
    -- ayuda "?" discreto, "X" of close gris (roja to the pass the cursor),
    -- tab active more marcada, search box with lupa vectorial in time of
    -- emoji, estados with a point of color in time of emojis, and a little
    -- more of aire between sections.  can elegir by window with
    -- CreateWindow({ VisualStyle = "modern" }). "premium" suma corners
    -- more suaves, gradient of background and edge type cristal.
    VisualStyle = "clasico",

    -- In true, the tab Builtin and the Dialog() by type use the
    -- icons own of SatUI.Icons in place of emojis.
    CustomIcons = false,

    -- In true, the textos with 'Truncate' (nombres of tab, values of the
    -- rows) mantienen its size and  cortan with "…" if not caben, in time of
    -- encogerse for caber. The controls the leen to the be created:  asigna before
    -- of CreateWindow.
    FixedText = false,

    -- In true, some controls (Dropdown, Colorpicker) animan its elemento
    -- visible together with the hover of the row.
    MicroInteractions = false,

    -- ── Window e interaccion ──────────────────────────────────────
    -- Recordar the position of the window between ejecuciones.  can
    -- sobreescribir by window with CreateWindow({ SavePosition = ... }).
    SaveWindowPosition = true,

    -- Show the modal "Delete interface?" to the press the X.
    -- In false the X destroys the window direct.
    ConfirmClose = true,

    -- In true, a click with the mouse over a bar (Slider, RangeSlider)
    -- coloca the handle in that point and empieza to arrastrar of inmediato.
    -- In false there is that mover the cursor some pixeles before of that responda.
    -- The tap (touch) always wait the gesture for not pelear with the scroll.
    DirectClickOnBars = true,

    -- In true, Ctrl+Z deshace and Ctrl+And (o Ctrl+Shift+Z) rehace the last
    -- change of a control, with a notification breve. Not actua while 
    -- writes in a field of text.
    HistoryShortcuts = true,

    -- Combinaciones of keys of the window, only with keyboard (PC). Format
    -- "Modificador+Key": Ctrl, Shift, Alt (cualquiera of the two) o LeftShift,
    -- RightShift, etc. The key of minimize still being CreateWindow({ ToggleKey })
    -- (RightControl by default).  can change by window with
    -- CreateWindow({ Shortcuts = { Close = "RightShift+X" } }), apagar a with
    -- Close = false, o apagarlas all with Shortcuts = false.
    --  Hide  hides / shows all the interface
    --  Reset  returns the controls of the script to its value initial (asks confirmation)
    --  ReRun calls to CreateWindow({ OnReRun = function(Window) ... end })
    --  Close  closes the interface (asks confirmation)
    Shortcuts = { Hide = "RightShift+H", Reset = "RightShift+R", ReRun = "RightShift+L", Cerrar = "RightShift+Q" },

    -- ── Desarrollo ─────────────────────────────────────────────────
    -- In true, to the create each control  warns by console (warn) if its
    -- table of config brings a key that the library not conoce -- by
    -- example 'Defaut' in time of 'Default' -- with a sugerencia, and it same
    -- to the asignar a option of this table that not exists (e.g.. 'EstiloVisul').
    -- Designed for desarrollar a script; in false (by default) not  revisa
    -- nothing. SatUI.DebugMode = true also it active.
    DevMode = false,

    -- ── Notifications ─────────────────────────────────────────────
    -- Tope of the queue of notifications that esperan place (the visibles
    -- the limita MAX_NOTIF_SIMULTANEAS). Avoids that a script that notifica
    -- in loop llene the memory. With the queue llena  descarta the of menor
    -- priority (see SatUI:Notify). 0 = without tope.
    MaxNotificationQueue = 50,

    -- ── Fade ──────────────────────────────────────────────
    -- false (by default): the transparencia of the window only afecta to the background,
    -- the bar of title and the bar side. true: also  extiende, more
    -- suave, to the rows of the controls and to the barras of the sliders.
    ControlsTransparency = false,

    -- ── Icons ─────────────────────────────────────────────────────
    -- true (by default): the icons  piden to the engine in second flat just
    -- after of be created, for that not aparezcan tarde to the bajar fast by a
    -- list. false: the engine the descarga when  dibujan by first time.
    PreloadIcons = true,

    -- ── Animations ────────────────────────────────────────────────
    -- Cuanto  animates the interface. Every animation that changes the size of a
    -- container with many controls obliga to the engine to recalcular the layout of
    -- all ellos in each fotograma; with miles of objetos that baja the FPS,
    -- over everything in celulares.
    --  "fantasma" (by default): the window  minimiza and  shows animando a
    --  frame liviano (the window real appears o desaparece of golpe), and the
    --  changes of size of contenedores pesados with its content to the vista
    --  (more of 80 descendientes: the window to the change its height o its width,
    --  sections grandes)  aplican to the instant. Everything it demas (colors, deslizamientos,
    --  notifications, controls chicos)  animates same as that always.
    --  "size":  animates everything, incluido the size of the window real (the
    --  interface such as era until the 2.12.7).
    --  "none": nothing  animates (tampoco the edges and degradados that giran);
    --  everything changes to the instant. It more barato for dispositivos viejos.
    Animations = "fantasma",
    -- Mode of animation only for minimize/show the window: "auto" still to
    -- Animations; "fantasma", "size" o "none" it fuerzan.
    WindowAnimation = "auto",

    -- ── Themes ──────────────────────────────────────────────────────
    -- true: to the aplicar a theme, if the text not arrives to a contrast of 4.5:1
    -- (WCAG AA) with the fondos of the theme,  changes by white o black.
    AutoContrast = false,

    -- ── Bar of title ────────────────────────────────────────────
    -- true: a puntito in the bar of title shows the state of the autosave
    -- (gris without changes, amber with changes pendientes, green just saved).
    SaveIndicator = false,
}

-- Icons own.  use with the prefijo "@" (e.g.. "@exito") in CreateTab and in
-- the Icon of Confirm/Dialog. Every input accepts a number, a text
-- "rbxassetid://..." o a table { Id = ..., Backup = "emoji" }; the Backup 
-- shows if the asset not load. Color (optional) is the color own of the icon:
-- without Color, the icon toma the color of the text of the theme.  can agregar
-- icons own here (e.g.. check = { Id = 123, Backup = "✔️" }).
SatUI.Icons = {
    exito         = { Id = 74386604273220, Backup = "✅", Color = Color3.fromRGB(46, 204, 113) },
    error         = { Id = 125377695854591, Backup = "❌", Color = Color3.fromRGB(231, 76, 60) },
    advertencia   = { Id = 92430919532872, Backup = "⚠️", Color = Color3.fromRGB(243, 156, 18) },
    info          = { Id = 111068281334583, Backup = "ℹ️", Color = Color3.fromRGB(52, 152, 219) },
    pregunta      = { Id = 134926985743828, Backup = "❓", Color = Color3.fromRGB(155, 89, 182) },
    buscar        = { Id = 107649245054023, Backup = "🔍", Color = Color3.fromRGB(52, 190, 230) },
    bloqueado     = { Id = 116887789819648, Backup = "🔒", Color = Color3.fromRGB(230, 126, 34) },
    cerrar        = { Id = 117328735625565, Backup = "✖️", Color = Color3.fromRGB(231, 76, 60) },
    minimizar     = { Id = 107249705033213, Backup = "➖" },
    pestana       = { Id = 115242574447317, Backup = "▪" },
    preinstalada  = { Id = 118414211808255, Backup = "🛠️", Color = Color3.fromRGB(243, 156, 18) },
    diagnostico   = { Id = 99171425474719, Backup = "🖥️", Color = Color3.fromRGB(26, 188, 156) },
    apariencia    = { Id = 73935634433022, Backup = "🎨", Color = Color3.fromRGB(236, 64, 122) },
    configuracion = { Id = 140425669730118, Backup = "⚙️", Color = Color3.fromRGB(149, 117, 205) },
    perfiles      = { Id = 121433369998374, Backup = "📁", Color = Color3.fromRGB(241, 170, 40) },
    historial     = { Id = 75490527819138, Backup = "🕘", Color = Color3.fromRGB(121, 134, 203) },
    atajos        = { Id = 127217466724265, Backup = "⌨️", Color = Color3.fromRGB(38, 198, 218) },
    salud         = { Id = 100235751172807, Backup = "💚", Color = Color3.fromRGB(46, 204, 113) },
    guardar       = { Id = 73640668762269, Backup = "💾", Color = Color3.fromRGB(46, 204, 113) },
    cargar        = { Id = 132728568603942, Backup = "📂", Color = Color3.fromRGB(243, 156, 18) },
    eliminar      = { Id = 129214542162156, Backup = "🗑️", Color = Color3.fromRGB(231, 76, 60) },
    duplicar      = { Id = 132043454730311, Backup = "📄", Color = Color3.fromRGB(52, 152, 219) },
    renombrar     = { Id = 136795005445564, Backup = "✏️", Color = Color3.fromRGB(155, 89, 182) },
    exportar      = { Id = 73825573779168, Backup = "📤", Color = Color3.fromRGB(26, 188, 156) },
    importar      = { Id = 115827567273811, Backup = "📥", Color = Color3.fromRGB(52, 190, 230) },
    check         = { Id = 104366846162731, Backup = "✔️" },
    expandir      = { Id = 115622437090540, Backup = "⤢" },
    contraer      = { Id = 90181654664107, Backup = "⤡" },
    refrescar     = { Id = 88015000388218, Backup = "🔄", Color = Color3.fromRGB(46, 204, 113) },
}

-- Mode debug: in false (behavior of always) the errors internos
--  tragan with pcall and only remain in SatUI:GetErrors(). In true,
-- besides  does warn() inmediato barely ocurren -- designed for when
-- the own developer of SatUI (o of a script that the uses) this
-- probando cosas and not wants have that llamar GetErrors() to by hand
-- after of each prueba. Not changes nothing of the behavior toward the
-- user end of the script (the pcall keep protegiendo same as).
SatUI.DebugMode = false
SatUI.ShowErrorsInUI = true

-- ══════════════════════════════════════════════════════════════
--  AUTOSAVE NATIVE E INTELIGENTE
-- ══════════════════════════════════════════════════════════════
-- Any change of flag (mover a slider, activar a toggle,
-- marcar a casilla, etc.) marks "there is changes without save". A loop
-- of background revisa that marks each 10 seconds: if hubo to the menos a
-- change from the ultima revision, saves a time (silencioso) and
-- cleans the marks; if not hubo nothing, not touches the disco. This replaces
-- to the debounce reactivo previous (that escribia ~0.4s after of each
-- change): a slider arrastrado 200 times in 3 seconds already not can
-- disparar a escritura by if only, without import that tan fast 
-- mueva -- as mucho  saves a time each 10s while there is
-- actividad. The window of riesgo of perder the last change (if the
-- game crashea o the script  re-ejecuta) sube of ~0.4s to ~10s; the
-- button manual of "Save" (see more below) still disponible for
-- quien quiera forzar a saved inmediato without esperar the ciclo.
local ventanaActivaGuardado = nil
local hayCambiosSinGuardar  = false
-- It fixed CreateWindow when SatUI.Options.SaveIndicator this active:
-- receives "pendiente" o "saved" for paint the puntito of the bar of title.
local alCambiarEstadoGuardado = nil
local loopAutoguardadoActivo = false

-- Guard internal (not expuesto in the API public, for that no
-- script external can dejarlo trabado in 'true' by error): while
-- SM:Load/LoadSilent/LoadUI estan restaurando flags from
-- a file, each 'SatUI.Flags[flag] = value' happens by the same
-- proxy that uses the user to the touch a control -- without this guard,
-- restore 30 flags saved marcaba "there is changes without save" 30
-- times, and the loop of autosave of 10s terminaba reescribiendo
-- the same file that  acababa of leer, without that the user
-- hubiera tocado nothing.
local _cargandoDesdeArchivo = false

local function marcarCambioPendiente()
    if _cargandoDesdeArchivo then return end
    hayCambiosSinGuardar = true
    if alCambiarEstadoGuardado then alCambiarEstadoGuardado("pendiente") end
end

-- Starts the loop of autosave A alone time by window active
-- (CreateWindow it calls).  detiene only when the window 
-- destroys, via the same mecanismo of cleanup that uses the rest of
-- threads of background of the library (RegisterThread).
local function iniciarLoopAutoguardado()
    if loopAutoguardadoActivo then return end
    loopAutoguardadoActivo = true
    SatUI:RegisterThread(task.spawn(function()
        local fallos, saltar = 0, 0
        while loopAutoguardadoActivo do
            task.wait(10)
            if saltar > 0 then
                saltar = saltar - 1
            elseif hayCambiosSinGuardar and ventanaActivaGuardado and ventanaActivaGuardado.ConfigName and SatUI.SaveManager then
                hayCambiosSinGuardar = false
                local sinError, guardado = pcall(function()
                    return SatUI.SaveManager:SaveSilent(ventanaActivaGuardado.ConfigName)
                end)
                if sinError and guardado == true then
                    fallos = 0
                    if alCambiarEstadoGuardado then alCambiarEstadoGuardado("guardado") end
                else
                    -- The changes keep pendientes. Reintentos to the 10, 20, 40 and 60 s.
                    hayCambiosSinGuardar = true
                    fallos = fallos + 1
                    saltar = math.min(2 ^ math.min(fallos - 1, 3) - 1, 5)
                    if alCambiarEstadoGuardado then alCambiarEstadoGuardado("error") end
                    if fallos == 1 and SatUI.Capabilities.Files then
                        SatUI:Notify({ Title = "No se pudo guardar", Text = "Your changes are still pending. It will try again.", Kind = "Warning", Duration = 6 })
                    end
                end
            end
        end
    end))
end

-- SatUI.Flags is a table "proxy": leerla  comporta as a
-- table normal, but ANY escritura (incluida the actualizacion
-- of a flag that already existia, not only its creacion) fires the
-- saved automatico. This covers all the controls without have that
-- touch each one by separate.
-- Windows that tienen a selector of temas in the bar side, for that
-- TM:ApplyTheme can sincronizarlas without import from where  aplico
-- the theme (the own selector, the Dropdown of the tab Builtin,
-- o a call manual of the developer).
local _ventanasConSelectorTemas = setmetatable({}, {__mode = "k"})

local _flagsReales = {}

-- Flags that NEVER deben finish in the .json of configuration, although
-- vivan inside of _flagsReales for to be able leerse with GetFlag().
-- Today only it uses Label (see more below) -- a Label is a value of
-- ONLY LECTURA/visualizacion (FPS, memory, vida of the objetivo,
-- distancia, combo...), not a setting that the user configura, thus
-- that not has sense guardarlo nor restaurarlo between ejecuciones.
local _flagsNoPersistir = {}

-- Flags that pertenecen to the tab "Builtin" (theme, search box,
-- name for save profile, etc.) -- settings OF THE INTERFACE, not of the
-- script/game.  guardan in a file own (see
-- SM:SaveUI/LoadUI more below) for that the system of PROFILES
-- (SM:Save/Load/List/Delete) never the incluya nor the
-- sobreescriba. A flag  marks thus:
--  _flagsUI[flag] = true
local _flagsUI = {}

-- ══════════════════════════════════════════════════════════════
--  LOG GLOBAL OF KEYBINDS (deteccion of conflictos)
-- ══════════════════════════════════════════════════════════════
-- Every Section:Keybind  anota here to the be created. This NOT  uses for
-- disparar nothing -- each Keybind still escuchando its own Inputbegan
-- of shape independiente -- is only for to be able avisarle to the user if
-- two Keybinds terminan compartiendo the same combinacion of key.
-- To purpose NOT  changes nor  desactiva automatically ninguno of
-- the two: both remain asignados and both Callbacks  van to seguir
-- disparando; the aviso is for that the user decida which reasignar.
local _keybindsRegistrados = {}

-- Descompone a value of Keybind (Enum.Keycode released in mode simple,
-- o table {Keycode=,Ctrl=,Shift=,Alt=} in mode Withmodifiers) in
-- its 4 partes, always with the modificadores normalizados to boolean.
local function _descomponerTecla(v)
    if typeof(v) == "table" then
        return v.KeyCode, v.Ctrl or false, v.Shift or false, v.Alt or false
    end
    return v, false, false, false
end

local function _formatoTecla(keyCode, ctrl, shift, alt)
    if not keyCode or keyCode == Enum.KeyCode.Unknown then return "Ninguna" end
    local partes = {}
    if ctrl then table.insert(partes, "Ctrl") end
    if shift then table.insert(partes, "Shift") end
    if alt then table.insert(partes, "Alt") end
    table.insert(partes, keyCode.Name)
    return table.concat(partes, "+")
end

-- Two Keybinds "conflictan" if press it same fires to the two:
-- same Keycode And mismos modificadores (tratar "without modificador" as
-- false parejo, without import if the Keybind uses Withmodifiers o not,
-- for that a Keybind simple in "F" IF conflictue with a
-- Withmodifiers asignado as "F" without no modificador).
local function _teclasEnConflicto(a, b)
    local kA, cA, sA, aA = _descomponerTecla(a)
    local kB, cB, sB, aB = _descomponerTecla(b)
    if not kA or not kB then return false end
    if kA == Enum.KeyCode.Unknown or kB == Enum.KeyCode.Unknown then return false end
    return kA == kB and cA == cB and sA == sB and aA == aB
end

-- Revisa the log global and warns (WITHOUT modificar nothing) if
-- 'nuevoValor', just elegido for 'entryPropio', choca with the key
-- already assigned of other Keybind existente.  calls only in the
-- colon where the user efectivamente ACABA of capturar/elegir a
-- key new -- never for Sets programaticos nor for the "disparo" of
-- accion directa in mode touch (there not  this reasignando nothing).
local function _revisarConflictoKeybind(entryPropio, nuevoValor)
    local conflictos = {}
    for _, entrada in ipairs(_keybindsRegistrados) do
        if entrada ~= entryPropio then
            local okValor, valorAjeno = pcall(entrada.GetValor)
            if okValor and _teclasEnConflicto(nuevoValor, valorAjeno) then
                table.insert(conflictos, entrada.texto or "Keybind")
            end
        end
    end
    if #conflictos > 0 then
        local k, c, s, a = _descomponerTecla(nuevoValor)
        pcall(function()
            SatUI:Notify({
                Title   = "⚠️ Key en uso",
                Text    = "'" .. _formatoTecla(k, c, s, a) .. "' ya esta asignada a: " .. table.concat(conflictos, ", "),
                Duration = 4,
            })
        end)
    end
end

--  calls A TIME after of load a profile saved (profile of
-- script o settings of UI). Recorre all the Keybinds registrados
-- in the window active and agrupa aquellos that comparten the same
-- combination of key, disparando A alone notification by grupo
-- conflictivo (in time of a by Keybind involucrado, that would be
-- ruidoso and repetitivo).
--
-- Difference with '_revisarConflictoKeybind': that function reporta the
-- conflicto of A Keybind to the time, in the moment in that the user
-- acaba of reasignar a key. This is for the case "loaded a
-- file that already had conflictos saved of a session previous":
-- reporta all the grupos of a alone pasada, without that no
-- Keybind has that estar "being reasignado" in that moment.
local function _revisarConflictosAlCargar()
    if #_keybindsRegistrados < 2 then return end

    -- Agrupa by firma only of key (Keycode + modificadores).
    -- The key is string for to be able usar the table as diccionario
    -- without depend of the hash internal of EnumItems.
    local porFirma = {}
    for _, entrada in ipairs(_keybindsRegistrados) do
        local ok, valor = pcall(entrada.GetValor)
        if ok then
            local k, c, s, a = _descomponerTecla(valor)
            if k and k ~= Enum.KeyCode.Unknown then
                local firma = k.Name
                    .. "|" .. tostring(c)
                    .. "|" .. tostring(s)
                    .. "|" .. tostring(a)
                porFirma[firma] = porFirma[firma] or {
                    k = k, c = c, s = s, a = a, textos = {},
                }
                table.insert(porFirma[firma].textos, entrada.texto or "Keybind")
            end
        end
    end

    for _, grupo in pairs(porFirma) do
        if #grupo.textos >= 2 then
            pcall(function()
                SatUI:Notify({
                    Title   = "⚠️ Teclas en conflicto",
                    Text    = "'" .. _formatoTecla(grupo.k, grupo.c, grupo.s, grupo.a)
                               .. "' is assigned to: " .. table.concat(grupo.textos, ", "),
                    Duration = 8,
                })
            end)
        end
    end
end

SatUI.Flags = setmetatable({}, {
    __index = _flagsReales,
    __newindex = function(_, clave, valor)
        -- If the value is EXACTLY the same that already was saved
        -- (same number, string, bool, Color3 o EnumItem), not has
        -- sense programar a escritura to disco -- this evitaba that
        -- by example a Slider that fires Set() in loop with the
        -- same number (restaurado by Savemanager, o a script
        -- external llamando :Set() repetidamente) generara escrituras
        -- and threads of saved of shape innecesaria.
        --
        -- Excepcion: tablas (e.g.. the selection of a Dropdown Multi).
        --  comparan always as "cambiaron" without mirar the content:
        -- each escritura of a table arrives here as a copy NEW
        -- (clonarTabla, see more above), with a reference distinta to the
        -- previous, thus that a == always daria "different" of any
        -- shape. This 'if' avoids the costo of comparar tablas field by
        -- field for llegar to that same conclusion.
        if type(valor) ~= "table" and _flagsReales[clave] == valor then
            return
        end
        _flagsReales[clave] = valor
        marcarCambioPendiente()
        if SatUI.Events then
            SatUI.Events.FlagCambiada:Fire(clave, valor)
        end
    end,
})

local Utils = {}

-- ══════════════════════════════════════════════════════════════
--  SCALE OF TEXT (independiente of the Uiscale general)
-- ══════════════════════════════════════════════════════════════
-- The Uiscale general scale EVERYTHING (sizes, espaciados, icons),
-- it which to times  ve strange if only  wants text more grande/chico.
-- This system saves the size BASE of each text creado with
-- Utils.Text and allows reescalarlo by categoria (tabs o text
-- general) without touch the rest of the layout.
local registroEscalaTexto = {}

-- ── Cleanup of registros to the destruirse a instance ───────────
-- SatUI:Register and registrarEscalaTexto guardan each instance in a
-- array global. The that  destruyen in plena execution (tarjetas of
-- notification, chips that  redibujan, dialogos...) quedaban there for
-- always, referenciadas and without liberar. Now each input  marks as
-- muerta in O(1) to the destruirse the instance, and the array  compacta of
-- a alone pasada when there is suficientes muertas -- without table.find by
-- each destruccion (that seria O(n^2) to the destroy a window entera).
local function compactarRegistroMarcado(registro)
    local j = 0
    for i = 1, #registro do
        local entrada = registro[i]
        if not entrada.muerta then
            j = j + 1
            registro[j] = entrada
        end
    end
    for i = #registro, j + 1, -1 do registro[i] = nil end
end

-- The connections of a instance destruida remain desconectadas but its
-- input still in _G.Satui_InstanciaActiva.Connections:  podan same as.
local function podarConexionesMuertas()
    local activa = _G.SatUI_ActiveInstance
    if not activa then return end
    local lista = activa.Connections
    local j = 0
    for i = 1, #lista do
        local conexion = lista[i]
        if conexion.Connected ~= false then
            j = j + 1
            lista[j] = conexion
        end
    end
    for i = #lista, j + 1, -1 do lista[i] = nil end
end
local muertosEscalaTexto = 0
local escalasTexto = { tabs = 1, general = 1, titulo = 1 }

-- Calcula the size of font that to it corresponde to a input of the
-- log: 'base * factor of scale', with the piso of always (9px in
-- touch without keyboard, 6px in the rest). If the input is 'truncable'
-- (comes of a Utils.Text with Truncate = true -- text of a alone
-- line in a width fixed, the type that  cortaria with "..."),
-- besides  reduce PUNTUALMENTE by below of that size "ideal" until
-- that the text enters in the width real disponible. Never baja of the piso
-- -- a text verdaderamente imposible of make entrar (a oracion
-- larga in a space very chico) ends truncado same as, as last
-- recurso, not roto nor ilegible of the everything.
-- If 'inst' o some ancestro GuiObject has Visible = false, not there is
-- layout posible: Absolutesize goes to be 0 until that  vuelva visible.
-- Reintentar in that case is a loop infinito (task.defer that never
-- converge) -- when the ancestro  muestre, Absolutesize changes
-- only and the listener already conectado in registrarEscalaTexto fires the
-- recalculo, without necesidad of seguir reintentando to ciegas.
local function hayAncestroOculto(inst)
    local actual = inst
    while actual do
        if actual:IsA("GuiObject") and not actual.Visible then return true end
        actual = actual.Parent
    end
    return false
end

local function calcularYAplicarTamano(entrada)
    local inst = entrada.instancia
    if not (inst and inst.Parent) then return end
    local factor = escalasTexto[entrada.categoria] or 1
    local piso = (SatUI.Capabilities and not SatUI.Capabilities.Keyboard) and 9 or 6
    local objetivo = math.max(piso, math.floor(entrada.base * factor + 0.5))

    if not entrada.truncable then
        pcall(function() inst.TextSize = objetivo end)
        return
    end

    if SatUI.Options.FixedText then
        pcall(function() inst.TextSize = objetivo end)
        return
    end

    local anchoDisponible = inst.AbsoluteSize.X
    if anchoDisponible <= 0 then
        -- Case To: ancestro oculto (section colapsada, tab inactivo).
        -- Not reintentar: when  muestre, Absolutesize changes only and
        -- the listener already conectado recalcula (see hayAncestroOculto).
        if hayAncestroOculto(inst) then return end
        -- Case B: layout still not calculado (first frame after
        -- be created). Reintentar the proximo frame, with techo of
        -- security by if the case To not it agarra (e.g.. orden of
        -- Parent/Visible atipico) for never repetir indefinido.
        entrada.reintentos = (entrada.reintentos or 0) + 1
        if entrada.reintentos > 10 then return end
        task.defer(calcularYAplicarTamano, entrada)
        return
    end
    entrada.reintentos = 0

    local altoDisponible = inst.AbsoluteSize.Y > 0 and inst.AbsoluteSize.Y or 100
    local limite = Vector2.new(10000, altoDisponible)
    local function medirAncho(tam)
        local textoMedido = inst.Text
        if entrada.medirSinEtiquetas then textoMedido = (textoMedido:gsub("<[^>]+>", "")) end
        local okMedida, medida = pcall(TextService.GetTextSize, TextService, textoMedido, tam, inst.Font, limite)
        return okMedida and medida.X or nil
    end
    local tamano = objetivo
    local anchoObjetivo = medirAncho(tamano)
    if anchoObjetivo and anchoObjetivo > anchoDisponible and tamano > piso then
        tamano = math.clamp(math.floor(tamano * anchoDisponible / anchoObjetivo), piso, tamano - 1)
        while tamano > piso do
            local ancho = medirAncho(tamano)
            if ancho == nil or ancho <= anchoDisponible then break end
            tamano = tamano - 1
        end
        while tamano + 1 < objetivo do
            local ancho = medirAncho(tamano + 1)
            if ancho == nil or ancho > anchoDisponible then break end
            tamano = tamano + 1
        end
    end
    pcall(function() inst.TextSize = tamano end)
end

-- 'truncable' (new, optional): true when the instance comes of a
-- Utils.Text with Truncate = true. Active the setting automatico of
-- width descripto above, besides of the factor of scale manual normal.
local function registrarEscalaTexto(instancia, tamanoBase, categoria, truncable)
    categoria = categoria or "general"
    local entrada = {
        instancia = instancia, base = tamanoBase, categoria = categoria,
        truncable = truncable or false,
        reintentos = 0,
    }
    table.insert(registroEscalaTexto, entrada)
    instancia.Destroying:Connect(function()
        entrada.muerta = true
        muertosEscalaTexto = muertosEscalaTexto + 1
        if muertosEscalaTexto >= 64 and muertosEscalaTexto * 4 >= #registroEscalaTexto then
            muertosEscalaTexto = 0
            compactarRegistroMarcado(registroEscalaTexto)
            podarConexionesMuertas()
        end
    end)

    if truncable and SatUI.Options.FixedText then
        calcularYAplicarTamano(entrada)
    elseif truncable then
        -- Reajustar each time that the width REAL disponible changes (the
        -- window  redimensiona, the user moves the slider of
        -- width/scale, changes of orientacion, etc.) -- thus the setting
        --  recalcula only, without depend of that some other system
        -- avise explicitamente that the layout change.
        local esperando, repetir = false, false
        local function alCambiarTamano()
            if esperando then repetir = true return end
            esperando = true
            calcularYAplicarTamano(entrada)
            task.delay(0.03, function()
                esperando = false
                if repetir then
                    repetir = false
                    calcularYAplicarTamano(entrada)
                end
            end)
        end
        SatUI:RegisterConnection(
            instancia:GetPropertyChangedSignal("AbsoluteSize"):Connect(alCambiarTamano)
        )
        -- And also if the TEXT changes after (e.g.. Label:Set() with a
        -- value more largo o more short that the original).
        SatUI:RegisterConnection(
            instancia:GetPropertyChangedSignal("Text"):Connect(function()
                calcularYAplicarTamano(entrada)
            end)
        )
        -- First setting in mode defer: Absolutesize still not is the
        -- real in the same frame in that  creates the instance.
        task.defer(calcularYAplicarTamano, entrada)
    elseif escalasTexto[categoria] ~= 1 then
        calcularYAplicarTamano(entrada)
    end
end

local function aplicarEscalaTexto(categoria, factor)
    escalasTexto[categoria] = factor
    for _, entrada in ipairs(registroEscalaTexto) do
        if entrada.categoria == categoria then
            calcularYAplicarTamano(entrada)
        end
    end
end

-- ══════════════════════════════════════════════════════════════
--  COUNTER OF INSTANCES (for the indicador of "Salud")
-- ══════════════════════════════════════════════════════════════
-- Lleva the counts of instances of UI vivas without recorrer the arbol of
-- the GUI: sube to the create (Utils.Frame/Text/BaseButton, the 3 colon
-- that concentran the inmensa majority of nodos of UI reales that creates
-- the core) and baja only, via .Destroying of each instance.
local _contadorInstanciasUI = 0

local function contarInstanciaCreada(inst)
    _contadorInstanciasUI = _contadorInstanciasUI + 1
    inst.Destroying:Connect(function()
        _contadorInstanciasUI = _contadorInstanciasUI - 1
    end)
    return inst
end

-- ── Corners and edges ───────────────────────────────────────────
function Utils.Corner(padre, radio)
    local c = Instance.new("UICorner")
    radio = radio or 6
    -- Every style redondea different (Roblox not has squircle real).
    local estilo = SatUI._estilo
    if estilo and estilo.RadiusBy and radio < 100 then
        radio = math.floor(math.min(radio * estilo.RadiusBy, radio + estilo.RadiusPlus))
    end
    c.CornerRadius = UDim.new(0, radio)
    c.Parent = padre
    return c
end

function Utils.Stroke(padre, color, grosor, transparencia)
    local s = Instance.new("UIStroke")
    s.Color = color or Color3.fromRGB(7, 27, 1)
    s.Thickness = grosor or 1
    s.Transparency = transparencia or 0
    s.Parent = padre
    return s
end

-- Acabado "cristal" of the style premium: volumen with a gradient neutro and
-- a filo of luz above. Not changes colors of the theme nor the size.
function Utils.Glass(marco, conFilo, base)
    if not marco or not marco.Parent then return end
    if not marco:FindFirstChildOfClass("UIGradient") then
        local volumen = Instance.new("UIGradient")
        volumen.Rotation = 90
        volumen.Color = ColorSequence.new(Color3.new(1, 1, 1),
            Color3.fromRGB(base or 215, base or 215, (base or 215) + 7))
        volumen.Parent = marco
    end
    if conFilo and not marco:FindFirstChildOfClass("UIStroke") then
        local filo = Utils.Stroke(marco, Color3.new(1, 1, 1), 1, 0.82)
        filo.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        local caida = Instance.new("UIGradient")
        caida.Rotation = 90
        caida.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(0.45, 0.75),
            NumberSequenceKeypoint.new(1, 0.45),
        })
        caida.Parent = filo
    end
end

-- Signature of SatUI premium: the accent vira toward violeta.  multiplica over
-- the color of the theme, thus that accompanies any theme without registrarse apart.
function Utils.Signature(marco)
    if not marco or not marco.Parent or marco:FindFirstChildOfClass("UIGradient") then return end
    local firma = Instance.new("UIGradient")
    local tam = marco.Size
    firma.Rotation = (tam.Y.Scale > 0 and tam.X.Offset <= 4) and 90 or 0
    firma.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(215, 165, 255))
    firma.Parent = marco
end

-- Circulo detras of a icon of the bar of title (close, minimize).
-- Goes in the bar and not inside of the button: the button  agranda for the tacto and
-- arrastraria consigo the size of the circulo.
function Utils.Chip(boton, imagen, barras, lado)
    local ficha = Utils.Frame({
        ParentRef = boton.Parent, Size = UDim2.new(0, 26, 0, 26),
        Pos = boton.Position, Anchor = boton.AnchorPoint,
        Color = Color3.new(1, 1, 1), Fade = 0.91, Radius = 999,
    })
    ficha.ZIndex = boton.ZIndex - 1
    boton:GetPropertyChangedSignal("Position"):Connect(function() ficha.Position = boton.Position end)
    boton:GetPropertyChangedSignal("Visible"):Connect(function() ficha.Visible = boton.Visible end)
    if imagen then imagen.Size = UDim2.new(0, lado, 0, lado) end
    for _, barra in ipairs(barras) do
        barra.Size = UDim2.new(0, lado - 4, 0, 2)
    end
end

-- ── Hover ────────────────────────────────────────────────────────
-- Gives feedback visual to the pass the cursor: aclara ligeramente the
-- BackgroundColor3 of 'objetoColor' during 0.15s, and it returns to its
-- color original to the salir. 'objetoEventos' is quien escucha
-- Mouseenter/MouseLeave (can be the same objetoColor, o a button
-- transparente that this ON TOP of the row that yes has color, as
-- happens in Dropdown/Colorpicker).
--
-- The color "original"  relee in each Mouseenter (not  saves a
-- alone time) for that funcione well incluso if the user changes of
-- theme while the cursor not this on top of the control.
-- 'obtenerColorBase' (optional): function that returns which SHOULD
-- be the color of background "in reposo" in this instant. Without ella, to the
-- salir the cursor/finger  returns to the color that habia TO THE ENTRAR
-- ('colorOriginal', capturado a alone time) -- for almost all the
-- controls this well, because its color of reposo not changes while
-- the cursor this on top. But in controls cuyo color of background
-- representa a STATE that can change during the hover same (e.g..
-- the button of a option of RadioGroup, that happens of 'Input' to
-- 'Accent' barely  it touches), restore the value old capturado in
-- Mouseenter pisa the color of state new: in touch, Mouseenter (button
-- still not seleccionado, saves 'Input') and MouseLeave (almost
-- inmediato to the release the finger, ALREADY seleccionado) can ocurrir
-- alrededor of the same click that changes the state, and without this parametro
-- the MouseLeave revierte visualmente the selection just hecha although
-- the flag internal IF there is cambiado (by example, the luz of the option
-- elegida of a RadioGroup in mobile not  actualizaria).
-- With 'obtenerColorBase', tanto Enter as Leave preguntan which is the
-- color correct IN THAT INSTANT in time of confiar in a snapshot.
function Utils.Hover(objetoEventos, objetoColor, intensidad, duracion, obtenerColorBase, alCambiarHover)
    if not objetoEventos or not objetoColor then return end
    objetoColor = objetoColor or objetoEventos
    -- SatUI.Motion.HoverIntensity (0.20) and SatUI.Motion.Hover (0.12,
    -- duracion) are the defaults reales --  leen here in time of
    -- hardcodear the numeros, for that cambiarlos in a only place
    -- (SatUI.Motion) alcance for all the Hover of the library that
    -- not pasen its own values explicitos.
    intensidad = intensidad or SatUI.Motion.HoverIntensity
    duracion = duracion or SatUI.Motion.Hover

    -- 'enHover' + resetear 'colorOriginal' to nil in each Leave: in
    -- touch, Mouseenter can disparar SEVERAL times seguidas without a
    -- MouseLeave real between medio (keep the finger presionado, o
    -- touch fast several times) -- behavior different to the mouse
    -- in PC, where Enter and Leave alternan clean. Without this guard, each
    -- Mouseenter releia 'objetoColor.BackgroundColor3' (that already was
    -- aclarado by the hover previous) and volvia to aclarar ON TOP of that,
    -- acumulando until white pure and without to be able restore the color
    -- original real (the control would remain "quemado in white" in
    -- mobile). With the guard, a Mouseenter while already
    -- estamos in hover simply not does nothing -- the color only 
    -- captures a time, to the entrar of true.
    local enHover = false
    local colorOriginal = nil
    local colorReposo = nil
    local reposoVigenteHasta = 0

    SatUI:RegisterConnection(objetoEventos.MouseEnter:Connect(function()
        if enHover then return end
        enHover = true
        pcall(function()
            local base = obtenerColorBase and obtenerColorBase()
            if not base then
                if colorReposo and os.clock() < reposoVigenteHasta then
                    base = colorReposo
                else
                    base = objetoColor.BackgroundColor3
                end
            end
            colorReposo = base
            colorOriginal = base
            Utils.Tween(objetoColor, {
                BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), intensidad)
            }, duracion, SatUI.Motion.EaseSmooth, Enum.EasingDirection.Out)
        end)
        if alCambiarHover then pcall(alCambiarHover, true) end
    end))
    SatUI:RegisterConnection(objetoEventos.MouseLeave:Connect(function()
        if not enHover then return end
        enHover = false
        pcall(function()
            local destino = obtenerColorBase and obtenerColorBase() or colorOriginal or colorReposo
            if not destino then return end
            colorReposo = destino
            reposoVigenteHasta = os.clock() + duracion + 0.08
            Utils.Tween(objetoColor, {BackgroundColor3 = destino}, duracion, SatUI.Motion.EaseSmooth, Enum.EasingDirection.Out)
        end)
        colorOriginal = nil
        if alCambiarHover then pcall(alCambiarHover, false) end
    end))
end

-- ── Feedback visual of click (micro-interaction) ─────────────────
-- Applies a "press" visual to the object that the user VE (not to the hitbox
-- invisible): the object  achica to 97% during 0.06s and returns to 100%
-- with a rebote Back Out in 0.14s. Is it that does that the controls 
-- sientan "touch" in time of only change color to the tocarlos.
--
-- Uses a Uiscale dedicado (not animates Size directly) by two motivos:
--  1. Animate Size pelearia with AnchorPoint and with the tweens of layout
--  that already use several controls (Dropdown, Colorpicker).
--  2. A Uiscale aditivo not interfiere with the Uiscale of compensacion
--  of size that already use btnCerrar/btnMin -- Roblox the multiplica
--  ALWAYS THAT sean instances different: if the object ALREADY has a
--  Uiscale child of OTHER system (e.g.. crearCompensadorTamano), NOT 
--  creates one second --  reutiliza that same, for evitar two
--  Uiscale simultaneos in the same object (behavior not
--  garantizado in Roblox: can that only  aplique one of the
--  two). Today (btnCerrar/btnMin not pasan by Utils.ReliableClick)
--  this case not  gives, but the chequeo is defensivo by if some
--  control futuro combina both sistemas.
--
-- The Uiscale  creates lazy in the first click and remains alive in the object.
-- The tween of vuelta is idempotente: if the user does doble click, the
-- second Tween cancels the previous (Utils.Tween it maneja) and starts
-- other time from 0.97 -- without acumulacion of deriva.
function Utils.ClickFeedback(objetoVisual)
    if not objetoVisual or not objetoVisual.Parent then return end
    local escala = objetoVisual:FindFirstChild("__SatUI_ClickScale")
    if not escala then
        -- Reusa a Uiscale ajeno if exists, salvo the of input of the
        -- pastilla (__Satui_EntradaScale): that it maneja its own animation.
        for _, hijo in ipairs(objetoVisual:GetChildren()) do
            if hijo:IsA("UIScale") and hijo.Name ~= "__SatUI_InputScale" then
                escala = hijo
                break
            end
        end
    end
    if not escala then
        escala = Instance.new("UIScale")
        escala.Name = "__SatUI_ClickScale"
        escala.Scale = 1
        escala.Parent = objetoVisual
    end
    -- A Uiscale ajeno (the compensador touch of the buttons of the bar)
    -- can have a scale base distinta of 1 and the public in the atributo
    -- __Satui_EscalaBase: the rebote  does alrededor of THAT scale and returns
    -- to ella. Without this the button quedaba in 1 and  achicaba after the first tap.
    local base = escala:GetAttribute("__SatUI_BaseScale") or 1
    escala.Scale = base * 0.97
    Utils.Tween(escala, {Scale = base}, SatUI.Motion.Press, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
end

-- ── Click confiable inside of scroll ─────────────────────────────
-- Sustituto of 'object.MouseButton1Click:Connect(callback)' designed
-- for controls that viven inside of a ScrollingFrame (all the
-- paginas of tabs it are): with MouseButton1Click pure, Roblox to times
-- "come" the first tap pensando that can be the inicio of a scroll,
-- and the user has that touch two times for that registre. This uses
-- Down+Up own:  saves the position of the Down, and the Up only
-- fires the callback if the finger/cursor not  movio more of the threshold
-- (same logic that already uses the tooltip for distinguir "tap" of "estoy
-- scrolleando").  registers with RegisterConnection, same as that
-- any other connection of the library.
-- 'objetoVisual' (optional): the elemento that the user VE, for aplicar
-- the feedback of click (Utils.ClickFeedback). If not  happens,  asume
-- that 'object' is the visual.  needs explicit in the call-sites
-- that escuchan over a hitbox expanded invisible (see Utils.ExpandedHitbox):
-- in those casos 'object' is the hitbox and 'objetoVisual' is the control real
-- that this below -- without this parameter, the Uiscale of the feedback 
-- would apply over the hitbox invisible and the user not would see nothing.
function Utils.ReliableClick(objeto, callback, objetoVisual)
    -- Threshold more permisivo in touch (18px) that in mouse (10px): a tap
    -- in celular  desvia facil 15-20px between the Down and the Up without that
    -- the user it perciba as scroll, and with the threshold fixed of 10px
    -- that movimiento normal  descartaba as "was a scroll" -- a
    -- factor real detras of RadioGroup and otros controls sintiendose
    -- little responsivos in mobile. 18px still being chico as for
    -- confundir a scroll real with a tap, but not is a garantia
    -- absoluta (riesgo under, not nulo).
    local UMBRAL_MOVIMIENTO_CLICK = SatUI.Capabilities.IsTouch and 18 or 10
    local posDown = nil
    SatUI:RegisterConnection(objeto.MouseButton1Down:Connect(function(x, y)
        posDown = Vector2.new(x, y)
        Utils.ClickFeedback(objetoVisual or objeto)
    end))
    SatUI:RegisterConnection(objeto.MouseButton1Up:Connect(function(x, y)
        if not posDown then return end
        local movio = (Vector2.new(x, y) - posDown).Magnitude > UMBRAL_MOVIMIENTO_CLICK
        posDown = nil
        if movio then return end -- was a scroll, not a click
        callback()
    end))
end

-- ── Hitbox expanded (area of tap more grande that the visual) ─────
-- Creates a TextButton CHILD of 'button' (not hermano), invisible,
-- extendido 'padding' px more there of each edge of 'button' -- thus is
-- the that efectivamente receives the click/tap, while 'button'  leaves
-- without touch (same size, same aspecto visual, cero change for
-- quien mira the interface).
--
-- Has that be CHILD, not hermano: the majority of these buttons viven
-- inside of a Uilistlayout/UIGridLayout (options of RadioGroup,
-- list of Dropdown, bar of tabs) that organiza ALL its children
-- directos as celdas of the layout. A hermano extra there inside
-- seria tratado as a celda more -- rompiendo the espaciado visual
-- of all the row/list. As child of 'button', is a NIETO of the
-- container with layout: invisible for that layout, that only mira
-- its children directos. Roblox not recorta children more grandes that its
-- padre salvo that the padre has ClipsDescendants = true (ninguno of
-- the buttons of the library it active), thus that the hitbox can
-- extenderse simetricamente more there of 'button' without problem.
--
-- Has that be a TextButton (not a Frame simple, although sea
-- invisible): Utils.ReliableClick and Utils.Hover dependen of signals
-- that ONLY existen in buttons (MouseButton1Down/Up, Mouseenter/Leave)
-- -- a Frame common not the has. Same reason by the that the hitbox
-- of the Slider (precedente more old, see crearBarraArrastrable) uses
-- Inputbegan in time of these signals: that case escucha a Frame to
-- purpose because needs drag continuo, not a click puntual,
-- and not lives inside of no Uilistlayout.
--
-- Returns 'button' without touch if padding <= 0 o if not there is 'button'.
--
-- Usage tipico:
--  local hitbox = Utils.ExpandedHitbox(button, 5)
--  Utils.ReliableClick(hitbox, callback)  -- the click escucha in 'hitbox'
--  Utils.Hover(hitbox, button, ...)  -- the hover also escucha in 'hitbox', but PINTA 'button'
function Utils.ExpandedHitbox(boton, padding)
    padding = padding or 0
    if padding <= 0 or not boton then return boton end

    local hitbox = Utils.BaseButton({
        ParentRef = boton,
        Size = UDim2.new(1, padding * 2, 1, padding * 2),
        Pos = UDim2.new(0, -padding, 0, -padding),
        Fade = 1, Radius = false,
    })
    hitbox.ZIndex = boton.ZIndex + 1
    return hitbox
end

-- ── Gradient of accent ──────────────────────────────────────────
-- (definicion movida more below, just after of where  declara
-- the variable local 'Theme' -- see more adelante in the file)

-- ── SatUI Motion ────────────────────────────────────────────────
-- Duraciones of animation with name, for that all the Tweens of
-- the library (and the that arme the developer that the uses) sigan the
-- same personalidad of movimiento in time of numeros sueltos.
SatUI.Motion = {
    -- DURACIONES. Everything tween of the library exits of here (not there is numeros sueltos).
    Direct  = 0,    -- feedback direct: the control responds to the finger/cursor. Without tween.
    Press    = 0.14, -- pop of vuelta after a click (Utils.ClickFeedback)
    Hover    = 0.12, -- changes of color/edge to the pass the cursor, casillas, flashes of state
    HoverIntensity = 0.20, -- cuanto  aclara a control in hover (0-1); default of Utils.Hover
    FlashIn  = 0.08, -- that tan fast "pega" the destello of validacion (Utils.FlashFeedback)
    FlashOut = 0.35, -- that tan fast  apaga of vuelta to the color normal
    Expand   = 0.18, -- open/close Dropdown, Colorpicker, section, flecha, tooltip, pop of tags/chips
    Modal    = 0.25, -- input of modales, notifications, apertura/restauracion of window, splash
    Page     = 0.22, -- change of tab / slide of content / counter of value
    Spin     = 0.6,  -- a vuelta of spinner of load

    -- CURVAS. Enter = Quart Out (nitido). Exit = Quad In (acelera toward outside).
    -- Pop = Back Out (rebote sutil). Smooth = Sine (changes continuos).
    EaseIn2 = Enum.EasingStyle.Quart, -- usar with EasingDirection.Out
    EaseOut2  = Enum.EasingStyle.Quad,  -- usar with EasingDirection.In
    EasePop    = Enum.EasingStyle.Back,  -- pops and rebotes
    EaseSmooth  = Enum.EasingStyle.Sine,  -- hovers, changes continuos
    EaseLinear = Enum.EasingStyle.Linear, -- spinners, progreso circular
}

-- Colors fijos for Utils.FlashFeedback, declarados HERE (well above
-- of the file, together to the rest of constantes of motion/timing) and not
-- reusando COLORS_TYPE_NOTIF (that lives more below, near of the system
-- of notifications) to purpose: several of the lugares that llaman to
-- FlashFeedback (crearBarraArrastrable, Slider, Input, Colorpicker)
-- estan definidos BEFORE that COLORS_TYPE_NOTIF in the file, and
-- referenciar a 'local' declarado more below from code more above
-- it resuelve as variable GLOBAL (nil) in Lua -- the same type of
-- error that causaria declarar VERSION_FORMAT_SAVED more below. Declarar
-- constantes propias here, before of everything it that the uses, avoids the
-- problem of raiz in time of have that acordarse of the orden each time.
local COLOR_FLASH_EXITO = Color3.fromRGB(46, 204, 113)
local COLOR_FLASH_ERROR = Color3.fromRGB(231, 76, 60)

-- ── Destello of validacion (feedback semantico) ──────────────────
-- Breve flash of color over the background of a Textbox: green if the
-- value that  acaba of write was aceptado, red if not. Designed
-- for the pattern "the user writes something, presiona Enter, and the
-- control revierte in silencio if not era valido" -- without this destello
-- not there is none signal of that the Enter  log, nor of if the value
--  acepto o  rechazo (it necesitan Slider, Input with
-- Kind=number/pattern and the field Hex of Colorpicker).
--
-- 'colorNormal' is the color of reposo real to the that return after of the
-- destello (normally Theme.Input) --  happens explicito in time of
-- leerse of 'instance.BackgroundColor3' in the moment of the llamado,
-- for not capturar a color to mitad of other animation in curso (same
-- reason by the that Utils.Hover has its own 'colorOriginal').
function Utils.FlashFeedback(instancia, exito, colorNormal)
    if not instancia or not instancia.Parent then return end
    local colorFlash = exito and COLOR_FLASH_EXITO or COLOR_FLASH_ERROR
    pcall(function()
        Utils.Tween(instancia, {BackgroundColor3 = colorFlash}, SatUI.Motion.FlashIn)
        task.delay(SatUI.Motion.FlashIn, function()
            pcall(function()
                Utils.Tween(instancia, {BackgroundColor3 = colorNormal}, SatUI.Motion.FlashOut)
            end)
        end)
    end)
end

-- ── Tween short ─────────────────────────────────────────────────
-- Utils.Tween(object, {Property=value,...}, time, style, direccion)
--
-- Log of the last Tween active BY OBJECT+PROPIEDADES (table
-- debil by key externa: if the object  destroys,  libera only
-- with the GC). If two Tweens  disparan over the same
-- object almost to the same time And THE SAME PROPIEDAD (e.g.. Hover that
-- enters and exits fast, o a click fast in a Button), correrian
-- in paralelo peleando by that propiedad: parpadeos o the object
-- "vibrando" between two values.
-- If already there is a Tween running over EXACTLY the same conjunto
-- of propiedades in that object,  cancels before of arrancar the
-- new (Cancel() it leaves in its position current, point of partida
-- logico for the animation siguiente). The key of cache incluye
-- tanto the object as the nombres of the propiedades animadas, thus
-- that animate 'Size' and animate 'BackgroundColor3' of the same object
-- (by example, Utils.Hover over the color and hacerExpandible over
-- the size of the same Frame) not  cancelan between if -- only 
-- cancels when of true is the SAME propiedad.
local tweensActivos = setmetatable({}, {__mode = "k"})

local function clavePropiedades(props)
    local nombres = {}
    for nombre in pairs(props) do table.insert(nombres, nombre) end
    table.sort(nombres)
    return table.concat(nombres, ",")
end

-- "Tween" that not animates: it that returns Utils.Tween when  applies to the
-- instant (SatUI.Options.Animations), for that quien wait
-- tween.Completed siga funcionando.
Utils._tweenInstantaneo = {
    PlaybackState = Enum.PlaybackState.Completed,
    Play = function() end, Pause = function() end, Cancel = function() end, Destroy = function() end,
    Completed = {
        Connect = function(_, funcion)
            task.defer(funcion, Enum.PlaybackState.Completed)
            return { Disconnect = function() end, Connected = false }
        end,
        Once = function(_, funcion)
            task.defer(funcion, Enum.PlaybackState.Completed)
            return { Disconnect = function() end, Connected = false }
        end,
        Wait = function() return Enum.PlaybackState.Completed end,
    },
}

function Utils.Tween(obj, props, tiempo, estilo, direccion)
    if not obj or not obj.Parent then return nil end
    local clave = clavePropiedades(props)
    local porObjeto = tweensActivos[obj]
    local anterior = porObjeto and porObjeto[clave]
    if anterior then
        pcall(function() anterior:Cancel() end)
    end
    -- SatUI.Options.Animations: "none" applies everything to the instant;
    -- "fantasma" (by default) applies to the instant only the changes of Size of
    -- contenedores pesados (more of 80 descendientes), that are the that obligan
    -- to the engine to recalcular the layout in each fotograma; "size" animates everything.
    -- Utils._forzarAnimacion it jumps (the animation of window in mode "size");
    -- Utils._contenidoOculto jumps only the regla of "container pesado" (the
    -- change of mode animates the size with the content oculto: is barato).
    if tiempo ~= 0 and not Utils._forzarAnimacion then
        local modoAnimaciones = SatUI.Options.Animations
        local instantaneo = modoAnimaciones == "ninguna"
        if not instantaneo and modoAnimaciones ~= "tamano" and props.Size ~= nil and not Utils._contenidoOculto then
            local okDesc, descendientes = pcall(obj.GetDescendants, obj)
            instantaneo = okDesc and #descendientes > 80
        end
        if instantaneo then
            pcall(function()
                for propiedad, valor in pairs(props) do obj[propiedad] = valor end
            end)
            return Utils._tweenInstantaneo
        end
    end
    -- Duration 0 (SatUI.Motion.Direct): feedback direct,  applies without
    -- tween.  uses for it that responds to the finger while  arrastra.
    if tiempo == 0 then
        pcall(function()
            for propiedad, valor in pairs(props) do obj[propiedad] = valor end
        end)
        return nil
    end
    local info = TweenInfo.new(tiempo or SatUI.Motion.Expand, estilo or Enum.EasingStyle.Quad, direccion or Enum.EasingDirection.Out)
    local ok, t = pcall(function()
        local tw = TweenService:Create(obj, info, props)
        tw:Play()
        return tw
    end)
    if ok then
        tweensActivos[obj] = tweensActivos[obj] or {}
        tweensActivos[obj][clave] = t
    end
    return ok and t or nil
end

-- ── Number animado ──────────────────────────────────────────────
-- Animates a number of 'from' to 'until' during 'duracion' seconds
-- and calls 'callback(value)' in each actualizacion. Usado by Slider,
-- Progress and Label for show transiciones suaves in time of saltos
-- instantaneos of "50" to "80" in the text.
--
-- Implementado with a NumberValue + TweenService (not a loop manual)
-- because thus the tween still the same fisica that the rest of the
-- library and not consume a thread by counter. The NumberValue is
-- "virtual" -- not  parentea to nothing,  destroys to the completar the
-- tween, not leaves residuos in the GUI.
--
-- Cancelacion: if  calls two times seguidas over the same
-- 'callback' (e.g.. user arrastrando a slider fast), the tween
-- previous of the NumberValue  cancels before of create the siguiente.
-- The cache 'numeroTweensActivos' uses the callback as key
-- (reference unica by control). Key debil not is necessary here
-- because the NumberValue  destroys only to the completar.
local numeroTweensActivos = setmetatable({}, {__mode = "k"})

function Utils.TweenNumber(desde, hasta, duracion, callback, estilo, direccion, clave)
    if type(callback) ~= "function" then return end
    if SatUI.Options.Animations == "ninguna" then
        callback(hasta)
        return
    end
    if desde == hasta then
        callback(hasta)
        return
    end

    local llave = clave or callback
    local anterior = numeroTweensActivos[llave]
    if anterior then
        pcall(function() anterior.tween:Cancel() end)
        pcall(function() anterior.valor:Destroy() end)
    end

    local valor = Instance.new("NumberValue")
    valor.Value = desde
    local conexion = valor:GetPropertyChangedSignal("Value"):Connect(function()
        pcall(callback, valor.Value)
    end)

    local info = TweenInfo.new(
        duracion or 0.22,
        estilo or SatUI.Motion.EaseIn2,
        direccion or Enum.EasingDirection.Out
    )
    local ok, tw = pcall(function()
        return TweenService:Create(valor, info, {Value = hasta})
    end)
    if not ok then
        -- If the TweenService fails by some reason, to the menos llamamos
        -- the callback with the value end for not leave the UI in a
        -- state intermedio inconsistente.
        conexion:Disconnect()
        valor:Destroy()
        callback(hasta)
        return
    end

    local registro = {tween = tw, valor = valor}
    numeroTweensActivos[llave] = registro
    tw:Play()
    tw.Completed:Connect(function()
        conexion:Disconnect()
        valor:Destroy()
        if numeroTweensActivos[llave] == registro then numeroTweensActivos[llave] = nil end
    end)
end

-- ── Frame generic ──────────────────────────────────────────────
-- Utils.Frame({ParentRef=, Size=, Pos=, Color=, Fade=, Radius=,
--  Edge=true, ColorBorde=, EdgeThickness=, Order=, Truncate=, Height=})
function Utils.Frame(cfg)
    cfg = cfg or {}
    local f = Instance.new("Frame")
    contarInstanciaCreada(f)
    f.Size = cfg.Size or UDim2.new(1, 0, 0, cfg.Height or 26)
    f.Position = cfg.Pos or UDim2.new(0, 0, 0, 0)
    if cfg.Anchor then f.AnchorPoint = cfg.Anchor end
    f.BackgroundColor3 = cfg.Color or Color3.fromRGB(28, 39, 21)
    f.BackgroundTransparency = cfg.Fade or 0
    f.BorderSizePixel = 0
    f.ClipsDescendants = cfg.Truncate or false
    f.LayoutOrder = cfg.Order or 0
    if cfg.Visible ~= nil then f.Visible = cfg.Visible end
    f.Parent = cfg.ParentRef
    if cfg.Radius ~= false then Utils.Corner(f, cfg.Radius) end
    if cfg.Edge then
        local strokeBorde = Utils.Stroke(f, cfg.ColorBorde, cfg.EdgeThickness, cfg.EdgeFade)
        -- ThemeEdgeKey (optional): before this function creaba the
        -- stroke but never devolvia its reference, thus that era
        -- imposible registrarlo from outside for that actualice color
        -- to the change of theme (by that the edge of 'main', by example,
        --  quedaba stuck to the color of the theme initial). Passing this
        -- key, the log remains hecho automatically here same.
        if cfg.ThemeEdgeKey then
            SatUI:Register(strokeBorde, "Color", cfg.ThemeEdgeKey)
        end
    end
    return f
end

-- Row standard of 1 line (the use Button, Toggle, Slider, Input, Dropdown, Colorpicker)
function Utils.Row(padre, alto, orden, color)
    return Utils.Frame({ParentRef = padre, Size = UDim2.new(1, 0, 0, alto), Order = orden, Color = color, Radius = 8})
end

-- ── Text ───────────────────────────────────────────────────────
-- Utils.Text({ParentRef=, Text=, Size=, Pos=, Color=, Size=, Source=,
--  Alignment=, Truncate=, Adjust=, Order=, TextFade=})
function Utils.Text(cfg)
    cfg = cfg or {}
    -- A text centrado without medidas propias uses margenes iguales to the lados.
    local centrado = cfg.Alignment == Enum.TextXAlignment.Center and not cfg.Size and not cfg.Pos
    local l = Instance.new("TextLabel")
    contarInstanciaCreada(l)
    l.BackgroundTransparency = 1
    l.Size = cfg.Size or UDim2.new(1, -8, 1, 0)
    l.Position = cfg.Pos or UDim2.new(0, centrado and 4 or 8, 0, 0)
    l.Font = cfg.Source or Enum.Font.Gotham
    local tamanoBase = cfg.Size or 12
    l.TextSize = tamanoBase
    l.TextColor3 = cfg.Color or Color3.fromRGB(255, 255, 255)
    l.TextXAlignment = cfg.Alignment or Enum.TextXAlignment.Left
    l.TextTruncate = cfg.Truncate and Enum.TextTruncate.AtEnd or Enum.TextTruncate.None
    l.TextWrapped = cfg.Adjust or false
    l.TextTransparency = cfg.TextFade or 0
    l.RichText = cfg.RichText or false
    l.Text = cfg.Text or ""
    l.LayoutOrder = cfg.Order or 0
    l.Parent = cfg.ParentRef
    if cfg.ThemeColor then
        SatUI:Register(l, "TextColor3", cfg.ThemeColor)
    elseif not cfg.Color then
        SatUI:Register(l, "TextColor3", "Text")
    end
    -- Register for the system of scale of text (tabs/general).
    -- 'cfg.Truncate' active the setting automatico of width (see
    -- calcularYAplicarTamano) besides of the factor of scale manual --
    -- thus a text largo in a space fixed  achica it necessary
    -- for entrar complete, in time of cortarse with "...".
    registrarEscalaTexto(l, tamanoBase, cfg.Category, cfg.Truncate)
    return l
end

-- ── Layout dynamic ─────────────────────────────────────────────
function Utils.Defer(fn)
    local pendiente = false
    return function()
        if pendiente then return end
        pendiente = true
        task.delay(0.03, function()
            pendiente = false
            fn()
        end)
    end
end

function Utils.UIScaleFactor(inst)
    local f = 1
    local actual = inst
    while actual do
        local ok, sc = pcall(function() return actual:FindFirstChildOfClass("UIScale") end)
        if ok and sc then f = f * sc.Scale end
        actual = actual.Parent
    end
    return (f > 0) and f or 1
end

function Utils.MakeDynamicRow(fila, lbl, altoMin, padY, extras)
    padY = padY or 7
    lbl.TextWrapped   = true
    lbl.TextTruncate  = Enum.TextTruncate.None
    lbl.AutomaticSize = Enum.AutomaticSize.Y
    lbl.AnchorPoint   = Vector2.new(0, 0.5)
    lbl.Position = UDim2.new(lbl.Position.X.Scale, lbl.Position.X.Offset, 0.5, 0)
    lbl.Size     = UDim2.new(lbl.Size.X.Scale, lbl.Size.X.Offset, 0, 0)
    local function recalcular()
        if not (fila.Parent and lbl.Parent) then return end
        local h = lbl.AbsoluteSize.Y
        if extras then
            for _, extra in ipairs(extras) do
                if extra.Parent then h = math.max(h, extra.AbsoluteSize.Y) end
            end
        end
        if h <= 0 then return end
        local alto = math.max(altoMin, math.ceil(h / Utils.UIScaleFactor(lbl)) + padY * 2)
        if fila.Size.Y.Offset ~= alto then
            fila.Size = UDim2.new(fila.Size.X.Scale, fila.Size.X.Offset, 0, alto)
        end
    end
    local recalcularDiferido = Utils.Defer(recalcular)
    SatUI:RegisterConnection(lbl:GetPropertyChangedSignal("AbsoluteSize"):Connect(recalcularDiferido))
    if extras then
        for _, extra in ipairs(extras) do
            SatUI:RegisterConnection(extra:GetPropertyChangedSignal("AbsoluteSize"):Connect(recalcularDiferido))
        end
    end
    task.defer(recalcular)
end

-- ── Button base (without text own,  to it adds Utils.Text on top if does missing) ──
function Utils.BaseButton(cfg)
    cfg = cfg or {}
    local b = Instance.new("TextButton")
    contarInstanciaCreada(b)
    b.Size = cfg.Size or UDim2.new(1, 0, 0, cfg.Height or 26)
    b.Position = cfg.Pos or UDim2.new(0, 0, 0, 0)
    if cfg.Anchor then b.AnchorPoint = cfg.Anchor end
    b.BackgroundTransparency = cfg.Fade == nil and 1 or cfg.Fade
    b.BackgroundColor3 = cfg.Color or Color3.fromRGB(28, 39, 21)
    b.AutoButtonColor = false
    b.Text = ""
    b.BorderSizePixel = 0
    b.LayoutOrder = cfg.Order or 0
    b.Parent = cfg.ParentRef
    if cfg.Radius then Utils.Corner(b, cfg.Radius) end
    return b
end

-- ── Drag a frame ──────────────────────────────────────────
-- Not creates a new connection global to InputChanged by
-- each window. Now uses EventManager (a alone connection global),
-- same as that hacen Slider and Colorpicker, evitando the memory leak
-- when the user creates the window more of a time.
function Utils.Draggable(disparador, objetivo, eventMgr)
    local arrastrando = false
    local inicioArrastre, inicioObjetivo

    disparador.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            arrastrando     = true
            inicioArrastre  = Vector2.new(input.Position.X, input.Position.Y)
            inicioObjetivo  = objetivo.Position

            local conexionInputChanged
            conexionInputChanged = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    arrastrando = false
                    if eventMgr then eventMgr:StopDrag() end
                    if conexionInputChanged then
                        conexionInputChanged:Disconnect()
                        conexionInputChanged = nil
                    end
                end
            end)
            SatUI:RegisterConnection(conexionInputChanged)

            if eventMgr then
                eventMgr:Drag(function(inp)
                    if not arrastrando then return end
                    local delta = Vector2.new(inp.Position.X, inp.Position.Y) - inicioArrastre
                    objetivo.Position = UDim2.new(
                        inicioObjetivo.X.Scale,  inicioObjetivo.X.Offset + delta.X,
                        inicioObjetivo.Y.Scale,  inicioObjetivo.Y.Offset + delta.Y
                    )
                end)
            end
        end
    end)
end


-- ===================================================================
--  SECTION 2: THEMES
-- ===================================================================
local Themes = {}

Themes.Default = "Black"

Themes.List = {

    -- Theme neutro oscuro (predeterminado) — the style of always of SatUI
    Black = {
        Background      = Color3.fromRGB(45, 48, 53),
        BackgroundDark  = Color3.fromRGB(32, 34, 38),
        BackgroundLight = Color3.fromRGB(55, 58, 64),
        Accent          = Color3.fromRGB(90, 140, 210),
        AccentLight     = Color3.fromRGB(130, 175, 230),
        Highlight       = Color3.fromRGB(180, 200, 230),
        Text            = Color3.fromRGB(240, 240, 240),
        TextDark        = Color3.fromRGB(230, 230, 230),
        Border          = Color3.fromRGB(12, 13, 15),
        Panel           = Color3.fromRGB(18, 19, 22),
        LightPanel      = Color3.fromRGB(26, 28, 32),
        Row            = Color3.fromRGB(32, 34, 38),
        Input         = Color3.fromRGB(15, 16, 19),
        Off         = Color3.fromRGB(60, 60, 60),
        Achieved           = Color3.fromRGB(82, 210, 115),
        Notice           = Color3.fromRGB(242, 201, 76),
        Danger         = Color3.fromRGB(235, 87, 87),
        Info            = Color3.fromRGB(90, 160, 230),
    },

    -- Theme "Neon": almost black with accent red neon and text of height contrast.
    -- Only changes colors (the shape of the corners not is part of a theme).
    Neon = {
        Background      = Color3.fromRGB(10, 10, 10),
        BackgroundDark  = Color3.fromRGB(6, 6, 6),
        BackgroundLight = Color3.fromRGB(22, 22, 22),
        Accent          = Color3.fromRGB(255, 35, 60),
        AccentLight     = Color3.fromRGB(255, 95, 115),
        Highlight       = Color3.fromRGB(255, 160, 170),
        Text            = Color3.fromRGB(250, 250, 250),
        TextDark        = Color3.fromRGB(235, 235, 235),
        Border          = Color3.fromRGB(34, 34, 34),
        Panel           = Color3.fromRGB(12, 12, 12),
        LightPanel      = Color3.fromRGB(20, 20, 20),
        Row            = Color3.fromRGB(22, 22, 24),
        Input         = Color3.fromRGB(8, 8, 8),
        Off         = Color3.fromRGB(50, 50, 52),
        Achieved           = Color3.fromRGB(82, 210, 115),
        Notice           = Color3.fromRGB(242, 201, 76),
        Danger         = Color3.fromRGB(255, 60, 80),
        Info            = Color3.fromRGB(90, 160, 230),
    },

    -- Theme claro — background white with text oscuro for that resalte
    White = {
        Background      = Color3.fromRGB(218, 218, 224),
        BackgroundDark  = Color3.fromRGB(198, 198, 205),
        BackgroundLight = Color3.fromRGB(240, 240, 245),
        Accent          = Color3.fromRGB(60, 120, 210),
        AccentLight     = Color3.fromRGB(100, 155, 230),
        Highlight       = Color3.fromRGB(40, 70, 130),
        Text            = Color3.fromRGB(25, 25, 30),
        TextDark        = Color3.fromRGB(20, 20, 20),
        Border          = Color3.fromRGB(195, 195, 200),
        Panel           = Color3.fromRGB(252, 252, 254),
        LightPanel      = Color3.fromRGB(240, 240, 244),
        Row            = Color3.fromRGB(232, 232, 237),
        Input         = Color3.fromRGB(220, 220, 226),
        Off         = Color3.fromRGB(180, 180, 180),
        Achieved           = Color3.fromRGB(30, 150, 80),
        Notice           = Color3.fromRGB(190, 130, 10),
        Danger         = Color3.fromRGB(200, 50, 50),
        Info            = Color3.fromRGB(40, 110, 200),
    },

    Green = {
        Background      = Color3.fromRGB(58, 122, 68),
        BackgroundDark  = Color3.fromRGB(42, 92, 50),
        BackgroundLight = Color3.fromRGB(72, 145, 82),
        Accent          = Color3.fromRGB(90, 190, 120),
        AccentLight     = Color3.fromRGB(130, 215, 155),
        Highlight       = Color3.fromRGB(170, 230, 185),
        Text            = Color3.fromRGB(240, 240, 240),
        TextDark        = Color3.fromRGB(230, 230, 230),
        Border          = Color3.fromRGB(15, 30, 18),
        Panel           = Color3.fromRGB(24, 40, 27),
        LightPanel      = Color3.fromRGB(32, 52, 36),
        Row            = Color3.fromRGB(28, 46, 31),
        Input         = Color3.fromRGB(20, 34, 22),
        Off         = Color3.fromRGB(60, 60, 60),
        Achieved           = Color3.fromRGB(82, 210, 115),
        Notice           = Color3.fromRGB(242, 201, 76),
        Danger         = Color3.fromRGB(235, 87, 87),
        Info            = Color3.fromRGB(90, 160, 230),
    },

    Purple = {
        Background      = Color3.fromRGB(78, 55, 120),
        BackgroundDark  = Color3.fromRGB(58, 40, 92),
        BackgroundLight = Color3.fromRGB(98, 72, 145),
        Accent          = Color3.fromRGB(140, 105, 210),
        AccentLight     = Color3.fromRGB(175, 145, 230),
        Highlight       = Color3.fromRGB(205, 185, 240),
        Text            = Color3.fromRGB(240, 240, 240),
        TextDark        = Color3.fromRGB(230, 230, 230),
        Border          = Color3.fromRGB(18, 12, 28),
        Panel           = Color3.fromRGB(26, 20, 36),
        LightPanel      = Color3.fromRGB(34, 27, 46),
        Row            = Color3.fromRGB(30, 24, 42),
        Input         = Color3.fromRGB(22, 17, 32),
        Off         = Color3.fromRGB(60, 60, 60),
        Achieved           = Color3.fromRGB(82, 210, 115),
        Notice           = Color3.fromRGB(242, 201, 76),
        Danger         = Color3.fromRGB(235, 87, 87),
        Info            = Color3.fromRGB(90, 160, 230),
    },

    Red = {
        Background      = Color3.fromRGB(214, 70, 60),
        BackgroundDark  = Color3.fromRGB(164, 45, 40),
        BackgroundLight = Color3.fromRGB(230, 110, 100),
        Accent          = Color3.fromRGB(163, 45, 60),
        AccentLight     = Color3.fromRGB(204, 94, 100),
        Highlight       = Color3.fromRGB(234, 160, 160),
        Text            = Color3.fromRGB(255, 255, 255),
        TextDark        = Color3.fromRGB(25, 20, 20),
        Border          = Color3.fromRGB(35, 8, 8),
        Panel           = Color3.fromRGB(34, 20, 20),
        LightPanel      = Color3.fromRGB(44, 27, 27),
        Row            = Color3.fromRGB(38, 24, 24),
        Input         = Color3.fromRGB(28, 17, 17),
        Off         = Color3.fromRGB(60, 60, 60),
        Achieved           = Color3.fromRGB(82, 210, 115),
        Notice           = Color3.fromRGB(242, 201, 76),
        Danger         = Color3.fromRGB(235, 87, 87),
        Info            = Color3.fromRGB(90, 160, 230),
    },

    Ocean = {
        Background      = Color3.fromRGB(22, 40, 52),
        BackgroundDark  = Color3.fromRGB(15, 29, 39),
        BackgroundLight = Color3.fromRGB(30, 52, 67),
        Accent          = Color3.fromRGB(38, 166, 196),
        AccentLight     = Color3.fromRGB(90, 200, 225),
        Highlight       = Color3.fromRGB(160, 225, 240),
        Text            = Color3.fromRGB(238, 245, 248),
        TextDark        = Color3.fromRGB(225, 235, 240),
        Border          = Color3.fromRGB(8, 16, 22),
        Panel           = Color3.fromRGB(13, 24, 32),
        LightPanel      = Color3.fromRGB(19, 34, 44),
        Row            = Color3.fromRGB(17, 30, 40),
        Input         = Color3.fromRGB(10, 19, 26),
        Off         = Color3.fromRGB(55, 66, 74),
        Achieved           = Color3.fromRGB(82, 210, 115),
        Notice           = Color3.fromRGB(242, 201, 76),
        Danger         = Color3.fromRGB(235, 87, 87),
        Info            = Color3.fromRGB(90, 160, 230),
    },

    Amber = {
        Background      = Color3.fromRGB(46, 40, 32),
        BackgroundDark  = Color3.fromRGB(34, 29, 23),
        BackgroundLight = Color3.fromRGB(60, 52, 42),
        Accent          = Color3.fromRGB(230, 160, 40),
        AccentLight     = Color3.fromRGB(245, 190, 90),
        Highlight       = Color3.fromRGB(250, 215, 150),
        Text            = Color3.fromRGB(245, 240, 230),
        TextDark        = Color3.fromRGB(235, 228, 215),
        Border          = Color3.fromRGB(14, 11, 7),
        Panel           = Color3.fromRGB(22, 19, 15),
        LightPanel      = Color3.fromRGB(30, 26, 20),
        Row            = Color3.fromRGB(27, 23, 18),
        Input         = Color3.fromRGB(17, 14, 10),
        Off         = Color3.fromRGB(66, 62, 56),
        Achieved           = Color3.fromRGB(82, 210, 115),
        Notice           = Color3.fromRGB(242, 201, 76),
        Danger         = Color3.fromRGB(235, 87, 87),
        Info            = Color3.fromRGB(90, 160, 230),
    },

    Midnight = {
        Background      = Color3.fromRGB(28, 30, 46),
        BackgroundDark  = Color3.fromRGB(19, 20, 32),
        BackgroundLight = Color3.fromRGB(38, 41, 62),
        Accent          = Color3.fromRGB(118, 128, 240),
        AccentLight     = Color3.fromRGB(160, 168, 250),
        Highlight       = Color3.fromRGB(200, 205, 252),
        Text            = Color3.fromRGB(240, 242, 250),
        TextDark        = Color3.fromRGB(228, 230, 242),
        Border          = Color3.fromRGB(8, 9, 16),
        Panel           = Color3.fromRGB(14, 15, 25),
        LightPanel      = Color3.fromRGB(21, 23, 37),
        Row            = Color3.fromRGB(18, 19, 31),
        Input         = Color3.fromRGB(11, 12, 20),
        Off         = Color3.fromRGB(58, 60, 76),
        Achieved           = Color3.fromRGB(82, 210, 115),
        Notice           = Color3.fromRGB(242, 201, 76),
        Danger         = Color3.fromRGB(235, 87, 87),
        Info            = Color3.fromRGB(90, 160, 230),
    },
}

Themes.SemanticDark = {
    Achieved = Color3.fromRGB(82, 210, 115), Notice = Color3.fromRGB(242, 201, 76),
    Danger = Color3.fromRGB(235, 87, 87), Info = Color3.fromRGB(90, 160, 230),
}
Themes.SemanticLight = {
    Achieved = Color3.fromRGB(30, 150, 80), Notice = Color3.fromRGB(190, 130, 10),
    Danger = Color3.fromRGB(200, 50, 50), Info = Color3.fromRGB(40, 110, 200),
}



-- ===================================================================
--  SECTION 3: SATUI (nucleo)
-- ===================================================================
-- (SatUI already was declarado to the inicio of the file, together with Utils,
-- for that Utils.Text pudiera usar SatUI:Register)

-- ── Servicios ──────────────────────────────────────────────────
local Players           = game:GetService("Players")
local HttpService       = game:GetService("HttpService")
local Workspace         = game:GetService("Workspace")
local LocalPlayer       = Players.LocalPlayer

-- ══════════════════════════════════════════════════════════════
--  LOG INTERNAL OF ERRORS
-- ══════════════════════════════════════════════════════════════
-- History acotado (ultimos 50 errors) consultable with
-- SatUI:GetErrors(), with the contexto complete, the mensaje
-- complete (without truncar) and the moment in that ocurrio.
local MAX_LOGS_ERRORES = 50
SatUI._Logs = {}
SatUI._Avisos = {}

function SatUI:_LogError(contexto, mensaje)
    table.insert(self._Logs, {
        Moment  = os.time(),
        Context = tostring(contexto or "?"),
        Message  = tostring(mensaje or ""),
    })
    if #self._Logs > MAX_LOGS_ERRORES then
        table.remove(self._Logs, 1)
    end
    -- ALWAYS  imprime in the console of Roblox, besides of guardarse in the
    -- history internal (GetErrors()). This covers also the errors of
    -- Savemanager (saved/load fallidos).
    warn("[SatUI] Error en '" .. tostring(contexto or "?") .. "': " .. tostring(mensaje or ""))
end

-- API public: returns the history of errors capturados
-- internally (the more reciente to the end). Useful for debugging without
-- depend of haber visto the console in the moment exact of the fallo.
function SatUI:GetErrors(nivel)
    local origen = nivel == "aviso" and self._Avisos or self._Logs
    local copia = {}
    for i, entrada in ipairs(origen) do copia[i] = clonarTabla(entrada) end
    return copia
end

-- ── MODE DEBUG (SatUI.DebugMode) ───────────────────────────────
-- _LogError (above) and ejecutarConFallback (more below) ALREADY
-- avisan always with warn(), although DebugMode this in false -- that
-- not changes with this.
--
-- It that IF there is in the library are pcall() puntuales that to purpose
-- tragan the error without avisar nothing: are casos where fallar is
-- ESPERABLE and normal (e.g.. sincronizar the color of a elemento of theme
-- that already was destruido, o write a file of theme optional) and
-- avisar of each one by default seria ruido for the user end.
-- 'intentarSilencioso' envuelve those casos puntuales: with DebugMode
-- in false  comporta exactly same as that before (silencio total);
-- in true, besides does warn() for that the developer can see those
-- fallos "esperables" while this probando its script.
local function intentarSilencioso(descripcion, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and SatUI.DebugMode then
        warn("[SatUI] (DebugMode) '" .. descripcion .. "' fallo silenciosamente: " .. tostring(err))
    end
    return ok, err
end

-- ══════════════════════════════════════════════════════════════
--  EVENTOS GLOBALS (SatUI.Events)
-- ══════════════════════════════════════════════════════════════
-- Signals minimas propias (not BindableEvent of Roblox, for not
-- depend of Instance.new here and to be able dispararse from any
-- part of the library without preocuparse by the padre of the GUI).
-- Permiten to a script external reaccionar to changes without have that
-- envolver manualmente each control:
--  SatUI.Events.FlagCambiada:Connect(function(flag, value) ... end)
-- Cobertura: FlagCambiada (any escritura in SatUI.Flags),
-- TabChanged (to the seleccionar a tab), ThemeChanged (to the aplicar
-- a theme) and RegisteredControl (to the finish of be created a control;
-- receives a table { Kind, Flag, Text }, Flag is nil if the control
-- not has).
local function crearSenal()
    local conectados = {}
    local desconectadas = 0
    local senal = {}
    function senal:Connect(callback)
        if type(callback) ~= "function" then
            return {Disconnect = function() end}
        end
        local entrada = {activo = true, callback = callback}
        table.insert(conectados, entrada)
        return {
            Disconnect = function()
                if entrada.activo then
                    entrada.activo = false
                    desconectadas = desconectadas + 1
                end
            end,
        }
    end
    function senal:Fire(...)
        if desconectadas > 0 then
            local vivas = {}
            for _, entrada in ipairs(conectados) do
                if entrada.activo then vivas[#vivas + 1] = entrada end
            end
            conectados = vivas
            desconectadas = 0
        end
        --  copy the list before of iterar by if some callback
        -- conecta o disconnects something of the same event while runs.
        -- table.move copy the rango complete of a only saque, without the
        -- overhead of a call to function by each input.
        local instantanea = table.move(conectados, 1, #conectados, 1, {})
        for _, entrada in ipairs(instantanea) do
            if entrada.activo then
                local ok, err = pcall(entrada.callback, ...)
                if not ok then SatUI:_LogError("Events", err) end
            end
        end
    end
    return senal
end

SatUI.Events = {
    FlagCambiada      = crearSenal(),
    TabChanged       = crearSenal(),
    ThemeChanged      = crearSenal(),
    RegisteredControl = crearSenal(),
    KindChanged      = crearSenal(), --  fires to the reclassify the environment (ForceType, rotation of screen)
    HistoryChanged = crearSenal(),
}

-- ── Manejo of errors with notification visual ──────────────────
-- Envuelve in pcall all the callbacks.
-- If the callback fails, shows a notification roja in time of
-- only warn() invisible for the user end, and besides remains
-- registrado in SatUI._Logs (see above) for revisar after.
local function ejecutarConFallback(callback, contexto, ...)
    if not callback then return end
    local args = {...}
    local ok, err = pcall(function() return callback(table.unpack(args)) end)
    if not ok then
        SatUI:_LogError(contexto, err)
        local mensajeCompleto = tostring(err)
        local mensajeMostrado = mensajeCompleto:sub(1, 120)
        if #mensajeCompleto > 120 then
            mensajeMostrado = mensajeMostrado .. "… (ver SatUI:GetErrors())"
        end
        -- Intenta notificar; if the GUI still not exists, only warn
        if SatUI.ShowErrorsInUI ~= false then
            pcall(function()
                SatUI:Notify({
                    Title = "⚠️ Error en " .. (contexto or "control"),
                    Text  = mensajeMostrado,
                    Duration = 6,
                })
            end)
        end
        warn("[SatUI] Callback error (" .. (contexto or "?") .. "):", err)
    end
    return ok
end

-- ── Validador of usage (advertencias for the DEVELOPER) ───────────
-- Different to ejecutarConFallback/_LogError (that atrapan errors
-- THAT ALREADY OCURRIERON inside of the Callback in time of execution): this
-- revisa the CONFIGURATION of the control BEFORE of crearlo, for avisar
-- of descuidos common in the console of Roblox (F9). Never uses
-- error() -- only warn() + auto-correccion silenciosa, for not
-- break the script of the developer never.
--
-- OJO: to purpose NOT  advierte by a Callback ausente (nil) --
-- in SatUI that is a pattern valido e intencional (developer that only
-- wants save the flag and leerlo after with SatUI:Try/GetFlag).
-- Only  advierte when Callback IF  paso but with the type
-- incorrect (typo real, e.g.. Callback = miVariable).
local function advertirDev(tipo, nombre, mensaje)
    table.insert(SatUI._Avisos, {
        Moment  = os.time(),
        Context = tostring(tipo) .. " \"" .. tostring(nombre or "?") .. "\"",
        Message  = tostring(mensaje),
    })
    if #SatUI._Avisos > 50 then table.remove(SatUI._Avisos, 1) end
    warn(("[SatUI] Notice %s \"%s\": %s"):format(tipo, tostring(nombre or "?"), mensaje))
end

-- 'Desactivar': when this control  prende, apaga the otros
-- controls that liste (Toggle o Checkbox). Compartido between Toggle and
-- Checkbox for not duplicar the logic.
local function aplicarDesactivarSiCorresponde(cfg, v)
    if v == true and cfg.Desactivar then
        for _, otraFlag in ipairs(cfg.Desactivar) do
            local controlObjetivo = SatUI.Elements[otraFlag]
            if controlObjetivo and controlObjetivo.Get() == true then
                controlObjetivo.Set(false, true)
            end
        end
    end
end

local function validarCallback(tipo, cfg)
    if cfg.Callback ~= nil and type(cfg.Callback) ~= "function" then
        advertirDev(tipo, cfg.Text, "'Callback' was passed but is not a function (it is " .. typeof(cfg.Callback) .. "). Ignored to avoid breaking the script.")
        cfg.Callback = nil
    end
end

-- ══════════════════════════════════════════════════════════════
--  NORMALIZACION OF Set(v) vs :Set(v)
-- ══════════════════════════════════════════════════════════════
-- The object publico that returns each control (Tab:CreateSection(...):
-- Slider({...})) exposes a Set(v) of A only parametro, designed for
-- llamarse with point: control.Set(50). If the developer it calls
-- with two colon by error -- control:Set(50), a error of sintaxis
-- very common in Lua -- that desazucara to control.Set(control, 50): the
-- own object of the control  cuela as first argumento and the 50
-- real remains as second, silenciosamente descartado by any
-- Set of a only parametro. The value real (the own table of the
-- control) ends in operaciones that esperaban a number/string/etc,
-- and the resultado is a crash dificil of entender (e.g.. "invalid
-- argument #1 to 'clamp'").
--
-- This function normaliza ambas formas of call.  distingue by
-- CANTIDAD of argumentos, not by type -- distinguir by
-- 'type(to) == "table"' parece natural but gives falsos positivos in the
-- controls where the value real ALSO is a table (Dropdown with
-- Multi = true receives a list of options; Keybind with
-- Withmodifiers = true receives {Keycode=, Ctrl=, Shift=, Alt=}): in
-- those casos, a Set(tablaLegitima) via point  confundiria with a
-- Set(self, nil) via two colon, and the value real  perderia. Contar
-- argumentos avoids the problem by complete: control:Set(v) ALWAYS
-- happens 2 argumentos (self, v); control.Set(v) ALWAYS happens 1.
local function normalizarArgSet(...)
    if select('#', ...) >= 2 then
        return (select(2, ...))
    end
    return (select(1, ...))
end


-- Useful for developers externos that not saben if the flag exists.
-- Example: local vel = SatUI:Try("velocidad", 0)
function SatUI:Try(flag, fallback)
    local elem = self.Elements[flag]
    if not elem then return fallback end
    local ok, val = pcall(elem.Get)
    if not ok or val == nil then return fallback end
    return val
end

-- ── Detectar ejecutor (usado by tab System) ───────────────
local function detectarEjecutor()
    -- getexecutorname() is the shape more confiable (Synapse, Fluxus, etc.)
    if type(getexecutorname) == "function" then
        local ok, nombre = pcall(getexecutorname)
        if ok and nombre and nombre ~= "" then return nombre end
    end
    if type(identifyexecutor) == "function" then
        local ok, nombre = pcall(identifyexecutor)
        if ok and nombre and nombre ~= "" then return tostring(nombre) end
    end
    -- Fallbacks by globals conocidas
    local lista = {
        {function() return syn ~= nil end,          "Synapse X"},
        {function() return krnl ~= nil end,         "Krnl"},
        {function() return fluxus ~= nil end,       "Fluxus"},
        {function() return sirhurt ~= nil end,      "SirHurt"},
        {function() return PROTOSMASHER_LOADED ~= nil end, "ProtoSmasher"},
        {function() return is_sirhurt_closure ~= nil end,  "SirHurt (alt)"},
    }
    for _, entrada in ipairs(lista) do
        local ok2, esEse = pcall(entrada[1])
        if ok2 and esEse then return entrada[2] end
    end
    return "Unknown"
end

-- ── Compatibility multi-ejecutor ──────────────────────────────
local function obtenerPadreGui()
    -- gethui and its alias (get_hidden_gui, gethiddengui): the container oculto
    -- where remains the GUI outside of the alcance of the scripts of the game.
    local ok, hui = pcall(function()
        local obtener = (type(gethui) == "function" and gethui)
            or (type(get_hidden_gui) == "function" and get_hidden_gui)
            or gethiddengui
        return obtener()
    end)
    if ok and hui then return hui end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local function protegerGui(gui)
    pcall(function()
        if syn and syn.protect_gui then syn.protect_gui(gui)
        elseif protectgui then protectgui(gui) end
    end)
end

local function fsDisponible()
    return type(writefile) == "function" and type(readfile) == "function"
end

-- HttpService:JSONEncode not sabe serializar a Color3 (not is a type
-- JSON valido) — it convierte silenciosamente in 'null' in time of dar
-- a error, thus that a Colorpicker saved  perdia without no aviso.
--  empaqueta to a table plana {R,G,B} before of save, and 
-- reconstruye to Color3 to the load.
local function esColor3(v)
    return typeof and typeof(v) == "Color3"
end

local function esEnum(v)
    return typeof and typeof(v) == "EnumItem"
end

-- 'soloUI' = true restringe the resultado ONLY to the flags
-- marcados with MarkAsUI (usado by SM:SaveUI). The saved of
-- PROFILES normal not needs excluir nothing here: as each one lives in
-- a carpeta separada (see SM.UIFolder more below), a flag of UI
-- simply never  touches from that side.

-- VERSION_FORMAT_SAVED has that estar declarada HERE, before of
-- empaquetarFlagsParaGuardar, and not more below together to
-- migrarDatosGuardados/prepararDatosCargados (where was before).
-- Reason: in Lua a 'local' only is upvalue for the code that appears
-- AFTER of its declaracion in the file, without import the orden of
-- execution in runtime. If this constante  declara more below,
-- 'empaquetarFlagsParaGuardar' (definida above) the resuelve as
-- variable GLOBAL (nil) in time of as upvalue -- { __version = nil }
-- not adds the key to the JSON, and the versionado remains inerte without that 
-- note.
-- The logic of version IF can quedarse more below (migrarDatosGuardados,
-- prepararDatosCargados): corren after, in time of load, and for
-- then this constante already is upvalue valida for ellas also.
local VERSION_FORMATO_GUARDADO = 2

local function empaquetarFlagsParaGuardar(flags, soloUI)
    local resultado = { __version = VERSION_FORMATO_GUARDADO }
    for clave, valor in pairs(flags) do
        local omitir = _flagsNoPersistir[clave]
            or (soloUI and not _flagsUI[clave])
            or (not soloUI and _flagsUI[clave])
        if omitir then
            --  omite to purpose: see comment together to
            -- '_flagsNoPersistir'/'_flagsUI' where  declaran.
        elseif esColor3(valor) then
            resultado[clave] = {
                __color3 = true,
                R = math.floor(valor.R * 255 + 0.5),
                G = math.floor(valor.G * 255 + 0.5),
                B = math.floor(valor.B * 255 + 0.5),
            }
        elseif esEnum(valor) then
            -- Enum.Keycode.F, etc. HttpService:JSONEncode not sabe
            -- serializar a EnumItem --  saves its name and 
            -- reconstruye with Enum.Keycode[name] to the load.
            resultado[clave] = {
                __enum = true,
                EnumType = tostring(valor.EnumType),
                Name = valor.Name,
            }
        elseif type(valor) == "table" and esEnum(valor.KeyCode) then
            -- Keybind with Withmodifiers = true: {Keycode=, Ctrl=,
            -- Shift=, Alt=}. Same problem that the Enum released -- the
            -- Keycode internal also needs empaquetarse.
            resultado[clave] = {
                __keybindMods = true,
                KeyCode = valor.KeyCode.Name,
                Ctrl = valor.Ctrl or false,
                Shift = valor.Shift or false,
                Alt = valor.Alt or false,
            }
        else
            resultado[clave] = valor
        end
    end
    return resultado
end

local function desempaquetarValorCargado(valor)
    if type(valor) == "table" and valor.__color3 then
        return Color3.fromRGB(valor.R or 0, valor.G or 0, valor.B or 0)
    end
    if type(valor) == "table" and valor.__enum then
        -- Enum[type][name] with a name that not exists NOT tira
        -- error -- returns nil silenciosamente. Without this chequeo
        -- extra, a .json with a Keycode obsoleto/invalido dejaba
        -- pass 'nil' in time of caer to the fallback of below.
        local ok, enumItem = pcall(function() return Enum[valor.EnumType][valor.Name] end)
        if ok and enumItem then return enumItem end
        return Enum.KeyCode.Unknown
    end
    if type(valor) == "table" and valor.__keybindMods then
        local ok, keyCode = pcall(function() return Enum.KeyCode[valor.KeyCode] end)
        return {
            KeyCode = ok and keyCode or Enum.KeyCode.Unknown,
            Ctrl = valor.Ctrl or false,
            Shift = valor.Shift or false,
            Alt = valor.Alt or false,
        }
    end
    return valor
end

-- ══════════════════════════════════════════════════════════════
--  VERSIONADO OF THE FORMAT OF SAVED
-- ══════════════════════════════════════════════════════════════
-- The .json saved lleva a field __version for to be able migrar
-- files of esquemas viejos if the format changes in the futuro.
-- Not confundir with SatUI.Version (the version of the library in if):
-- this is the version of the ESQUEMA of the file, not of the code.
--
-- When subirlo:
--  * Change ESTRUCTURAL of the documento (metadata to nivel file,
--  change of the layout of the flags, agrupacion by categoria, etc).
--  * NOT does missing subirlo by agregar a field optional to a value
--  puntual -- that already is retrocompatible by the empaquetado by type
--  (__color3/__enum/__keybindMods), that to it allows to the side of the
--  lectura make 'value.NuevoCampo or default'.
--
-- To the LEER:
--  * Without __version (files pre-versioning):  asume 1.
--  * With __version == current:  reads direct, without migrar.
--  * With __version < current:  runs the cadena of migraciones.
--  * With __version > current:  warns by notification and  intenta
--  leer same as (mejor lectura parcial that rechazo total -- the user
--  can haber downgradeado the script).
--
-- IMPORTANTE: the name '__version' remains RESERVADO to nivel file.
-- A flag of user llamado '__version' (improbable, but posible)
-- seria sobreescrito by the metadata to the save. If some dia does
-- missing, migrar to a layout with metadata anidada.
--
-- (The constante VERSION_FORMAT_SAVED this declarada more above,
-- just before of empaquetarFlagsParaGuardar -- see the comment there
-- for the reason exact of the because has that estar BEFORE of that
-- function and not here, where estuvo by error in a version previous.)

-- Migra 'data' from 'versionOrigen' until VERSION_FORMAT_SAVED.
-- Every bloque 'if versionOrigen < N then' is a migracion incremental:
-- to the agregar a version new,  adds a bloque here and nothing more --
-- the files viejos van passing by all the bloques in orden.
local function migrarDatosGuardados(datos, versionOrigen)
    -- v1 -> v2: the change is only agregar __version to the file (that already
    --  adds to the save). No flag changes of shape nor of name,
    -- thus that the migracion is a not-op. When in the futuro there is
    -- changes reales,  adds here a bloque that transforme 'data':
    --  if versionOrigen < 3 then data = transformarV2aV3(data) end
    return datos
end

-- Extrae the version of a documento just decodificado, the saca of the
-- documento for that the loop of restauracion not the confunda with a
-- flag, and runs the migraciones that hagan missing.
local function prepararDatosCargados(datos)
    if type(datos) ~= "table" then return {} end

    local versionOrigen = tonumber(datos.__version) or 1
    datos.__version = nil

    if versionOrigen > VERSION_FORMATO_GUARDADO then
        pcall(function()
            SatUI:Notify({
                Title   = "⚠️ Config mas nueva",
                Text    = "El archivo guardado es de un formato mas reciente (v"
                           .. versionOrigen .. "). Se intentara leer igual.",
                Duration = 6,
            })
        end)
    end

    return migrarDatosGuardados(datos, versionOrigen)
end

-- ══════════════════════════════════════════════════════════════
--  CAPACIDADES OF THE EJECUTOR (test a alone time to the load)
-- ══════════════════════════════════════════════════════════════
-- Not all the executors soportan it same (files, Drawing,
-- protection of GUI, gethui...). In time of that each feature falle in
-- silencio with a pcall released,  detecta everything A time to the load the
-- library and  exposes in SatUI.Capabilities for that:
--  1) the own library avise A alone time if missing something (not in
--  each intento), in time of warnings repetidos, and
--  2) the developer external can consultarlo before of usar a
--  caracteristica optional (e.g.. Drawing for a ESP).
-- ══════════════════════════════════════════════════════════════
--  CAPACIDADES OF THE EJECUTOR And OF THE ENVIRONMENT
-- ══════════════════════════════════════════════════════════════
-- Two grupos well diferenciados:
--  * HECHOS CRUDOS  -> it that the environment realmente reporta
--  (read-only, never  sobreescriben from the script).
--  * DERIVADOS  -> clasificacion calculada to partir of the
--  hechos. This is it unique that ForceType() can touch --
--  thus never  miente over it that the environment CAN make,
--  only over as  CLASIFICA.
local TIPOS_ENTORNO_VALIDOS = {
    PC = true, Mobile = true, Tablet = true,
    Console = true, Studio = true, Unknown = true,
}

-- Function of portapapeles of the ejecutor (setclipboard o its alias); nil if not there is.
SatUI._copiarPortapapeles = (type(setclipboard) == "function" and setclipboard)
    or (type(toclipboard) == "function" and toclipboard)
    or (type(set_clipboard) == "function" and set_clipboard)
    or nil

SatUI.Capabilities = {
    -- ── Hechos crudos (mediciones reales) ──
    Files   = fsDisponible(),
    Drawing    = type(Drawing) == "table" and type(Drawing.new) == "function",
    -- GUI protegida: protect_gui (Synapse and its alias protectgui) o the
    -- container oculto of gethui (and its alias), that is the method vigente in
    -- the executors actuales (Delta, Arceus X, Wave, Hydrogen...).
    ProtectGUI = (type(syn) == "table" and type(syn.protect_gui) == "function")
                 or type(protectgui) == "function"
                 or type(gethui) == "function"
                 or type(get_hidden_gui) == "function"
                 or type(gethiddengui) == "function",
    GetHUI     = type(gethui) == "function"
                 or type(get_hidden_gui) == "function"
                 or type(gethiddengui) == "function",
    -- API of files complete: the that uses the Savemanager for create the
    -- carpeta of profiles, comprobar that a file exists, listar and borrar.
    FullFileSupport = fsDisponible()
                 and type(isfile) == "function" and type(isfolder) == "function"
                 and type(makefolder) == "function" and type(delfile) == "function"
                 and type(listfiles) == "function",
    -- setclipboard o some of its alias (toclipboard, set_clipboard).
    Clipboard = type(setclipboard) == "function"
                 or type(toclipboard) == "function"
                 or type(set_clipboard) == "function",
    -- Dispositivos tactiles without keyboard fisico/bluetooth not can
    -- capturar a key for a Keybind (never goes to llegar the event
    -- of keyboard that  wait).  detecta a alone time for that
    -- Section:Keybind can ofrecer a behavior useful in time of
    -- quedarse esperando for always a input that never goes to pass.
    Keyboard    = UserInputService.KeyboardEnabled,
    -- If there is a gamepad conectado (e.g.. control Bluetooth in movil), a
    -- Keybind without keyboard can capturar a button of the control in time
    -- of forzar directly the mode "button of action" — more fiel to it
    -- that the developer pidio (a KEY/button that dispare something).
    Gamepad    = UserInputService.GamepadEnabled,
    -- If the engine has activada the navegacion of the GUI with the D-pad o the
    -- stick (GuiService.GuiNavigationEnabled). The buttons of SatUI are
    -- TextButton, that the engine already returns seleccionables by default.
    GamepadNavigation = (function()
        local okNav, valorNav = pcall(function() return game:GetService("GuiService").GuiNavigationEnabled end)
        return okNav and valorNav == true
    end)(),

    -- Nuevos hechos crudos of the environment
    IsStudio     = RunService:IsStudio(),
    HasTouch   = UserInputService.TouchEnabled,
    HasMouse   = UserInputService.MouseEnabled,
    -- GetPlatform() is a METHOD of UserInputService, not a propiedad
    -- suelta -- Enum.Platform not exists as table indexable directa.
    -- Besides GetPlatform() this marcado by Roblox with capability
    -- RobloxScript: a LocalScript running in Studio (o a ejecutor
    -- with sandbox restrictivo) NOT can llamarlo, and without pcall that
    -- excepcion corta the construccion of ALL this table -- it which
    -- corta the load complete of the module. Same pattern defensivo that
    -- already  uses for Drawing/gethui/writefile more above.
    --
    -- Fallback to nil, manejado downstream (NOT to a Enum.Platform.Unknown
    -- inventado -- that miembro not exists in Enum.Platform and tirar a
    -- indexado invalido rompe exactly the case that this pcall trata
    -- of blindar). The code that reads Capabilities.Platform already maneja
    -- nil without problem: NombrePlataforma() has 'if not p then return
    -- "Desconocida" end', and RecalculateEnvironmentDerived/descripcionEntorno
    -- use 'C.Platform and ...', thus that nil cae clean by those
    -- guards existentes without necesitar a EnumItem placeholder.
    Platform   = (function()
        local ok, p = pcall(function() return UserInputService:GetPlatform() end)
        if ok and p then return p end
        return nil
    end)(),
    -- ViewportSize needs guard: CurrentCamera can be nil in the
    -- instant exact in that  load the module (before of that the
    -- personaje/camara esten listos). Without this, leer .ViewportSize
    -- direct rompe ALL the load of the library. The listener of
    -- more below it updates barely the camara this disponible.
    ViewportSize = (function()
        local c = Workspace.CurrentCamera
        return c and c.ViewportSize or Vector2.new(0, 0)
    end)(),

    -- ── Derivados (recalculables by ForceType) ──
    Kind         = "Unknown",
    IsTouch     = false,
    IsDesktop = false,
    IsTouchOnly  = false,
}

-- DisplayName legible of the plataforma, for show in the UI without have
-- that make tostring(Enum.Platform.XboxOne) in each place.
function SatUI.Capabilities:NombrePlataforma()
    local p = self.Platform
    if not p then return "Desconocida" end
    -- tostring() over a EnumItem returns "Enum.Platform.Windows";
    -- .Name returns "Windows" -- more clean for UI.
    return p.Name or tostring(p)
end

-- Recalcula Kind and the booleanos derivados to partir of the hechos
-- crudos + the posible override in _G.Satui_TipoForzado.  calls:
--  1) a time to the load the module,
--  2) each time that ForceType/ReleaseForced cambian the override,
--  3) each time that the ViewportSize changes (for re-clasificar
--  tablet vs movil if the user rota the screen).
function SatUI:RecalculateEnvironmentDerived()
    local C = self.Capabilities

    -- Order of priority:
    --  1. Override manual (manda over everything).
    --  2. Studio (is a case very especifico, goes before that PC).
    --  3. Console (Xbox/PS  reportan as plataformas propias).
    --  4. PC with mouse And keyboard (incluso if ALSO has touch,
    --  as a notebook with screen touch -- still being PC).
    --  5. Only touch -> Tablet o Mobile according to width of viewport.
    --  6. Fallback: keyboard without mouse nor touch -> PC strange, but PC.
    -- Comparar by .Name in time of indexar Enum.Platform.X direct:
    -- some miembros of this Enum (as XboxOne) not are validos in
    -- all the versiones/ramas of the engine of Roblox -- indexarlos
    -- direct (Enum.Platform.XboxOne) tira error "not is a member
    -- valido" and rompe the load complete of the library. Comparando
    -- by name against a list, a name that not exista more
    -- simply not matchea never, without break nothing.
    local PLATAFORMAS_CONSOLA = {
        XboxOne = true, XboxSeriesX = true, XboxSeriesS = true,
        PS4 = true, PS5 = true, UWP = true,
    }
    local nombrePlataforma = C.Platform and C.Platform.Name

    local tipo
    if _G.SatUI_ForcedKind and TIPOS_ENTORNO_VALIDOS[_G.SatUI_ForcedKind] then
        tipo = _G.SatUI_ForcedKind
    elseif C.IsStudio then
        tipo = "Studio"
    elseif nombrePlataforma and PLATAFORMAS_CONSOLA[nombrePlataforma] then
        tipo = "Console"
    elseif C.HasMouse and C.Keyboard then
        tipo = "PC"
    elseif C.HasTouch then
        -- Heuristica tablet vs movil: the tablets reales reportan
        -- viewport of 600px+ of width in Roblox; the telefonos, menos.
        -- Not is exact (a celular modern in alta densidad can
        -- acercarse to 600), by that exists ForceType() as override.
        --
        -- The width only not alcanza: a celular in landscape (e.g..
        -- 714x360) supera the 600px of width without be a tablet -- the
        -- experiencia real there is of telefono apretado, not of tablet.
        -- If the HEIGHT is under (<500px), is that case -- landscape of
        -- celular -- without import cuanto width has. Not  uses the
        -- relacion of aspecto as criterio because is more fragil: there is
        -- tablets 4:3 and celulares 16:9 in horizontal with proporciones
        -- parecidas between if.
        if C.ViewportSize.Y < 500 or C.ViewportSize.X < 600 then
            tipo = "Mobile"
        else
            tipo = "Tablet"
        end
    elseif C.Keyboard then
        tipo = "PC"
    else
        tipo = "Unknown"
    end

    C.Kind         = tipo
    C.IsTouch     = (tipo == "Mobile" or tipo == "Tablet")
    C.IsDesktop = (tipo == "PC" or tipo == "Console")
    C.IsTouchOnly  = C.HasTouch and not C.HasMouse and not C.Keyboard

    if self.Events and self.Events.KindChanged then
        self.Events.KindChanged:Fire(tipo)
    end
    return tipo
end

-- First clasificacion to the load the module.
SatUI:RecalculateEnvironmentDerived()

-- Listener in alive of ViewportSize. Reusa the pattern of persistencia
-- between re-ejecuciones of EventManager (_G.<name>) -- necessary
-- because this connection  creates to nivel of MODULE, before of that
-- exista _G.Satui_InstanciaActiva (that only appears to the llamar
-- CreateWindow). Without this, each re-execution sumaba a connection
-- new that never  desconectaba.
-- Connections of module (viewport, drag, auto-actualizacion of Labels):
-- each load of the file anota ONLY the that ella same creo. Thus, when a
-- window vieja  closes during a re-execution (the handler of close is
-- the of the load previous), not can release the connections of the load new
-- that comparten the same slot in _G.
local conexionesModuloPropias = {}

local function registrarConexionModulo(slot, conexion)
    if type(_G[slot]) ~= "table" then _G[slot] = {} end
    table.insert(_G[slot], conexion)
    table.insert(conexionesModuloPropias, { slot = slot, conexion = conexion })
    return conexion
end

-- To the LOAD the file: disconnects it that dejo the execution previous in that slot.
local function limpiarSlotModulo(slot)
    if type(_G[slot]) == "table" then
        for _, c in ipairs(_G[slot]) do
            pcall(function() if c and c.Connected then c:Disconnect() end end)
        end
    end
    _G[slot] = {}
end

local function iniciarConexionesCapacidades(refrescar)
    -- First load: cleans it of the execution previous. Re-enganche after a
    -- close (refrescar): not touches the slot, only suma it own.
    if not refrescar then limpiarSlotModulo("SatUI_CapabilitiesConnections") end

    local function engancharViewportCapacidades(camara)
        if not camara then return end
        registrarConexionModulo("SatUI_CapabilitiesConnections",
            camara:GetPropertyChangedSignal("ViewportSize"):Connect(function()
                SatUI.Capabilities.ViewportSize = camara.ViewportSize
                SatUI:RecalculateEnvironmentDerived()
            end))
    end

    engancharViewportCapacidades(Workspace.CurrentCamera)
    -- If CurrentCamera is nil to the load,  engancha barely aparezca.
    registrarConexionModulo("SatUI_CapabilitiesConnections",
        Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
            local c = Workspace.CurrentCamera
            if not c then return end
            SatUI.Capabilities.ViewportSize = c.ViewportSize
            SatUI:RecalculateEnvironmentDerived()
            engancharViewportCapacidades(c)
        end))

    -- After a close the size pudo change without listener:  relee a time.
    if refrescar and Workspace.CurrentCamera then
        SatUI.Capabilities.ViewportSize = Workspace.CurrentCamera.ViewportSize
        SatUI:RecalculateEnvironmentDerived()
    end
end
iniciarConexionesCapacidades(false)

-- ══════════════════════════════════════════════════════════════
--  FEATURES VERIFICABLES
-- ══════════════════════════════════════════════════════════════
-- Descriptores of "that can make SatUI in this environment".
-- The majority REFERENCE a key of SatUI.Capabilities -- not
-- re-testean nothing by its counts. Thus there is a alone font of true:
-- if tomorrow changes as  calcula ProtectGUI,  changes in
-- Capabilities and Features it refleja only.
--
-- Only the features that NOT are capacidades of environment (globals of the
-- ejecutor as setclipboard, loadstring) llevan 'test' inline.
SatUI.Features = {
    { nombre = "GUI",          claveCapacidad = nil,          test = function() return true end,                          nivel = "requerido"  },
    { nombre = "Files",     claveCapacidad = "Files",   nivel = "recomendado", mensaje = "Configurations cannot be saved." },
    { nombre = "FullFileSupport", claveCapacidad = "FullFileSupport", nivel = "opcional", mensaje = "Folders cannot be created, nor profiles listed or deleted." },
    { nombre = "Drawing",      claveCapacidad = "Drawing",    nivel = "recomendado", mensaje = "Visual ESPs will not work." },
    { nombre = "ProtectGUI",   claveCapacidad = "ProtectGUI", nivel = "recomendado", mensaje = "La GUI puede ser detectada por anti-cheats." },
    { nombre = "GetHUI",       claveCapacidad = "GetHUI",     nivel = "recomendado", mensaje = "The GUI may end up behind the CoreGui." },
    { nombre = "Keyboard",      claveCapacidad = "Keyboard",    nivel = "opcional",    mensaje = "Keybinds will be activated in touch mode." },
    { nombre = "Gamepad",      claveCapacidad = "Gamepad",    nivel = "opcional",    mensaje = "Control cannot be used for shortcuts." },
    { nombre = "Loadstring",   test = function() return type(loadstring)   == "function" end, nivel = "opcional", mensaje = "External scripts cannot be loaded." },
    { nombre = "SetClipboard", claveCapacidad = "Clipboard", nivel = "opcional", mensaje = "Text cannot be copied to the clipboard." },
}

local _indiceFeatures = {}
for _, f in ipairs(SatUI.Features) do _indiceFeatures[f.nombre] = f end

-- Verificacion unificada. Returns a table (not only a bool) for
-- that the caller can show the reason without have that buscar the
-- feature of new.
function SatUI:VerifySupport(nombre)
    local f = _indiceFeatures[nombre]
    if not f then
        return { ok = false, nivel = "desconocido", nombre = nombre,
                 mensaje = "Function not recognized by SatUI." }
    end
    local ok = false
    if f.claveCapacidad then
        ok = self.Capabilities[f.claveCapacidad] == true
    elseif f.test then
        local okTest, r = pcall(f.test)
        ok = okTest and r == true
    end
    return {
        ok      = ok,
        nivel   = f.nivel,
        nombre  = f.nombre,
        mensaje = ok and nil or f.mensaje,
    }
end

-- Override manual. Persiste between re-ejecuciones via _G (same pattern
-- that _G.Satui_InstanciaActiva). Designed for the case edge of
-- tablets mal clasificadas o PCs in window very chica.
function SatUI:ForceType(tipo)
    if tipo and not TIPOS_ENTORNO_VALIDOS[tipo] then
        return false, "Invalid kind. Valid: PC, Mobile, Tablet, Console, Studio, Unknown."
    end
    _G.SatUI_ForcedKind = tipo
    self:RecalculateEnvironmentDerived()
    return true
end

function SatUI:ReleaseForced()
    return self:ForceType(nil)
end

-- Diagnostico complete -- designed for that a user it pegue in a
-- reporte of bug, not for usage cotidiano.
-- Formatea a value of SatUI.Options for the reporte of text without
-- explotar with nil, Enum, Color3 nor tablas anidadas.
local function formatearValorReporte(v, profundidad)
    profundidad = profundidad or 0
    local tipo = typeof(v)
    if v == nil then return "nil" end
    if tipo == "string" then return ("%q"):format(v) end
    if tipo == "number" or tipo == "boolean" or tipo == "EnumItem" then return tostring(v) end
    if tipo == "Color3" then
        return ("Color3(%d,%d,%d)"):format(math.floor(v.R * 255 + 0.5), math.floor(v.G * 255 + 0.5), math.floor(v.B * 255 + 0.5))
    end
    if tipo == "function" then return "function" end
    if tipo == "table" then
        if profundidad >= 2 then return "{...}" end
        local claves = {}
        for k in pairs(v) do table.insert(claves, k) end
        table.sort(claves, function(a, b) return tostring(a) < tostring(b) end)
        local partes = {}
        for i, k in ipairs(claves) do
            if i > 12 then table.insert(partes, "...") break end
            table.insert(partes, tostring(k) .. "=" .. formatearValorReporte(v[k], profundidad + 1))
        end
        return "{" .. table.concat(partes, ", ") .. "}"
    end
    return "<" .. tipo .. ">"
end

function SatUI:FullDiagnostic(reporte)
    local C = self.Capabilities
    local soportadas, total, advertencias = 0, 0, {}
    for _, f in ipairs(self.Features) do
        total = total + 1
        local r = self:VerifySupport(f.nombre)
        if r.ok then
            soportadas = soportadas + 1
        elseif f.nivel ~= "requerido" then
            table.insert(advertencias, {
                nombre  = f.nombre,
                nivel   = f.nivel,
                mensaje = r.mensaje,
            })
        end
    end
    local resultado = {
        Kind            = C.Kind,
        Platform      = C:NombrePlataforma(),
        IsStudio        = C.IsStudio,
        Executor        = detectarEjecutor(),
        Viewport        = C.ViewportSize,
        Forced         = _G.SatUI_ForcedKind,
        FeaturesOk      = soportadas,
        FeaturesTotal   = total,
        Warnings    = advertencias,
        Capabilities     = C,
        LastAutoSave = self._ultimoAutoguardado,
        Historial       = self:GetHistory(),
        LoggedErrors = #self._Logs,
        LoggedNotices = #self._Avisos,
    }

    -- FullDiagnostic(true): arma a reporte of text for soporte
    -- (diagnostico + Profiler + version + ultimos 5 errors), it copy
    -- to the portapapeles if the ejecutor can and it leaves in 'Report'. Without
    -- the true returns the table of always, without touch nothing more.
    if reporte == true then
        local lineas = {
            "=== Report SatUI ===",
            ("Version: %s (build %s)"):format(tostring(self.Version), tostring(self.Build)),
            ("Modo: %s"):format(self._modoMini and "Mini" or "Completo"),
            ("Executor: %s"):format(tostring(resultado.Executor)),
            ("Environment: %s - %s%s"):format(tostring(resultado.Kind), tostring(resultado.Platform),
                resultado.IsStudio and " (Studio)" or ""),
            ("Viewport: %s"):format(tostring(resultado.Viewport)),
            ("Features: %d/%d soportadas"):format(soportadas, total),
            ("Historial: %d deshacer / %d rehacer · Errores registrados: %d · Ultimo autoguardado: %s"):format(
                resultado.Historial.Undo, resultado.Historial.Redo, resultado.LoggedErrors,
                resultado.LastAutoSave and os.date("%H:%M:%S", resultado.LastAutoSave) or "ninguno"),
        }
        for _, adv in ipairs(advertencias) do
            table.insert(lineas, ("  [%s] %s: %s"):format(tostring(adv.nivel), tostring(adv.nombre), tostring(adv.mensaje)))
        end

        -- Options globals activas: with this  can reproducir the
        -- environment of quien reporta a bug.
        do
            local nombres = {}
            for k in pairs(self.Options) do table.insert(nombres, k) end
            table.sort(nombres)
            table.insert(lineas, "Options:")
            for _, k in ipairs(nombres) do
                local okFmt, texto = pcall(formatearValorReporte, self.Options[k])
                table.insert(lineas, ("  %s = %s"):format(tostring(k), okFmt and texto or "<no se pudo formatear>"))
            end
        end

        local okProf, prof = pcall(function() return self:Profiler() end)
        if okProf and type(prof) == "table" then
            table.insert(lineas, ("Profiler: Flags %d, Elements %d, Connections %d, Threads %d, Drawings %d, Insts %d, ObjetosGUI %d, Memoria %s, Lua %s, UIInstances %d")
                :format(prof.Flags, prof.Elements, prof.Connections, prof.Threads, prof.Drawings,
                        prof.Insts, prof.GuiObjects, prof.MemoryMb and ("~" .. prof.MemoryMb .. "MB") or "N/D",
                        prof.LuaMemoryMb and (prof.LuaMemoryMb .. "MB") or "N/D", prof.UIInstances))
        end

        local errores = self:GetErrors()
        table.insert(lineas, "Ultimos errores: " .. (#errores == 0 and "ninguno" or ""))
        for i = math.max(1, #errores - 4), #errores do
            local e = errores[i]
            table.insert(lineas, ("  [%s] %s: %s"):format(os.date("%H:%M:%S", e.Moment), e.Context, e.Message))
        end

        local avisos = self:GetErrors("aviso")
        table.insert(lineas, "Ultimos avisos: " .. (#avisos == 0 and "ninguno" or ""))
        for i = math.max(1, #avisos - 4), #avisos do
            local a = avisos[i]
            table.insert(lineas, ("  [%s] %s: %s"):format(os.date("%H:%M:%S", a.Moment), a.Context, a.Message))
        end

        resultado.Report = table.concat(lineas, "\n")
        resultado.Copied = false
        if SatUI._copiarPortapapeles then
            resultado.Copied = (pcall(SatUI._copiarPortapapeles, resultado.Report))
        end
        if not resultado.Copied then print(resultado.Report) end
        pcall(function()
            self:Notify({
                Title   = resultado.Copied and "Report copiado" or "Report en consola",
                Text    = resultado.Copied and "Paste it wherever you need to report the problem." or "Tu ejecutor no permite copiar: el reporte esta en la consola.",
                Duration = 4,
            })
        end)
    end

    return resultado
end

-- Notifica A alone time (not each time that  calls the function) when
-- missing a capacidad. Usado internally by Savemanager, etc.
local _avisosCapacidad = {}
local function avisarCapacidadFaltante(clave, titulo, texto)
    if _avisosCapacidad[clave] then return end
    _avisosCapacidad[clave] = true
    pcall(function()
        SatUI:Notify({ Title = titulo, Text = texto, Duration = 8 })
    end)
end

-- ══════════════════════════════════════════════════════════════
--  SYSTEM OF AUTO-CLEANUP (avoids duplicados to the re-ejecutar)
-- ══════════════════════════════════════════════════════════════
-- Every time that the user to it gives of new to "Execute" in its ejecutor
-- without close the game, Lua creates a instance NEW and separada of this
-- library: the tablas locales of the execution previous  pierden,
-- but the connections to servicios persistentes of Roblox (RunService,
-- UserInputService, the camara), the threads (task.spawn) and the objetos
-- Drawing/GUI that creo the execution previous keep vivos and running
-- in second flat —  van duplicando in each execution and that is it
-- that causa the caida of FPS with the time.
--
-- For evitarlo,  saves a log in _G (that IF persiste between
-- ejecuciones inside of the same sesion of the ejecutor, to difference of
-- the variables locales of the script) and  cleans automatically each
-- time that  creates a window new with SatUI:CreateWindow.
-- Cleans EVERYTHING it that a log of instance has anotado.  uses to the
-- re-ejecutar the script (limpiarInstanciaPrevia) and to the close the window
-- of shape definitiva (sg.Destroying in CreateWindow). Is idempotente:
-- vacia the listas to the finish, thus that llamarla two times not does nothing.
-- 'excepto' is the ScreenGui that already  this destruyendo (not  returns to
-- destroy from its own event Destroying).
local function limpiarRegistroInstancia(previa, excepto)
    if type(previa) ~= "table" then return end
    local hiloActual = coroutine.running()

    -- 1) Desconectar connections (RenderStepped, Heartbeat, Inputbegan,
    --  changes of propiedad, clics, etc.)
    for _, conexion in ipairs(previa.Connections or {}) do
        pcall(function()
            if conexion and conexion.Connected then conexion:Disconnect() end
        end)
    end

    -- 2) Cancelar threads (task.spawn / task.delay) that sigan running.
    --  The thread that this ejecutando this cleanup (e.g.. a callback that
    --  calls to Destroy) not  cancels to if same: terminaria to mitad.
    for _, hilo in ipairs(previa.Threads or {}) do
        pcall(function()
            if hilo and hilo ~= hiloActual and coroutine.status(hilo) ~= "dead" then task.cancel(hilo) end
        end)
    end

    -- 3) Delete objetos Drawing (cajas, tracers, any Drawing.new)
    for _, objeto in ipairs(previa.Drawings or {}) do
        pcall(function() if objeto then objeto:Remove() end end)
    end

    -- 4) Destroy instances sueltas registradas manualmente
    --  (BillboardGuis, Highlights, etc. that not cuelguen of a GUI
    --  that already  destruya by its counts)
    for _, inst in ipairs(previa.Insts or {}) do
        pcall(function() if inst and inst.Parent then inst:Destroy() end end)
    end

    -- 5) Backup: destroy by name the GUIs own of SatUI that
    --  hayan quedado of the execution previous, by if something not 
    --  log manualmente
    pcall(function()
        local padre = obtenerPadreGui()
        for _, nombreGui in ipairs({"SatUI_ScreenGui", "SatUI_TooltipOverlay"}) do
            local viejo = padre:FindFirstChild(nombreGui)
            if viejo and viejo ~= excepto then viejo:Destroy() end
        end
    end)

    previa.Connections, previa.Threads, previa.Drawings, previa.Insts = {}, {}, {}, {}
end

local function limpiarInstanciaPrevia()
    limpiarRegistroInstancia(_G.SatUI_ActiveInstance)
end

local function crearRegistroInstancia(titulo)
    return { Connections = {}, Threads = {}, Drawings = {}, Insts = {}, Window = nil, Title = titulo }
end

-- ── API PUBLIC of auto-cleanup ────────────────────────────────
-- The script that use the library (e.g.. a ESP) can registrar its
-- own recursos here for beneficiarse of the cleanup automatica
-- the proxima time that  ejecute the script:
--  SatUI:RegisterConnection(connection)  -- of a :Connect(...)
--  SatUI:RegisterThread(thread)  -- of a task.spawn(...)
--  SatUI:RegisterDrawing(objetoDrawing)  -- of a Drawing.new(...)
--  SatUI:RegisterInstance(instance)  -- any Instance released
-- The cuatro functions devuelven the same value that reciben, for
-- to be able envolver the creacion without a line extra, by example:
--  local connection = SatUI:RegisterConnection(RunService.RenderStepped:Connect(miFuncion))
--  local thread = SatUI:RegisterThread(task.spawn(miLoop))
--  local box = SatUI:RegisterDrawing(Drawing.new("Square"))
-- Every COMPACT_EVERY altas  descartan of the log the entradas that already
-- terminaron (connections desconectadas to by hand, threads finalizados). Without this,
-- something that  uses many times -- a button Async, a captures of Keybind --
-- does crecer the list during all the sesion although each input already this
-- muerta. Is O(n) a time each 64 altas.
local COMPACT_EVERY = 64
local function compactarRegistro(lista, estaMuerta)
    local vivos = {}
    for _, entrada in ipairs(lista) do
        if not estaMuerta(entrada) then vivos[#vivos + 1] = entrada end
    end
    return vivos
end
local function hiloMuerto(h)
    local ok, estado = pcall(coroutine.status, h)
    return ok and estado == "dead"
end

function SatUI:RegisterConnection(conexion)
    local inst = _G.SatUI_ActiveInstance
    if inst and conexion then
        local lista = inst.Connections
        table.insert(lista, conexion)
        if #lista % COMPACT_EVERY == 0 then
            inst.Connections = compactarRegistro(lista, function(c) return c.Connected == false end)
        end
    end
    return conexion
end

-- Disconnects a connection And the saca of the log global of
-- _G.Satui_InstanciaActiva.Connections in the same paso. Pensada for
-- connections that  registraron with RegisterConnection (by if the
-- window  destroys before) but that BESIDES  desconectan manualmente
-- in some moment previous to that (e.g.. a tooltip that  closes, a
-- dropdown that  closes to the touch outside). Without this, a Disconnect()
-- manual leaves the input muerta acumulandose in the log: not is a
-- leak funcional (the connection already this desconectada, not still
-- reaccionando to nothing), but the table grows without necesidad during
-- sesiones largas with mucho usage of tooltips/dropdowns.
--
--  local c = SatUI:RegisterConnection(UserInputService.Inputbegan:Connect(fn))
--  ...
--  SatUI:DisconnectAndCleanup(c)  -- in time of c:Disconnect() to by hand
function SatUI:DisconnectAndCleanup(conexion)
    if not conexion then return end
    pcall(function() conexion:Disconnect() end)
    if _G.SatUI_ActiveInstance then
        local lista = _G.SatUI_ActiveInstance.Connections
        local idx = table.find(lista, conexion)
        if idx then table.remove(lista, idx) end
    end
end

function SatUI:RegisterThread(hilo)
    local inst = _G.SatUI_ActiveInstance
    if inst and hilo then
        local lista = inst.Threads
        table.insert(lista, hilo)
        if #lista % COMPACT_EVERY == 0 then
            inst.Threads = compactarRegistro(lista, hiloMuerto)
        end
    end
    return hilo
end

function SatUI:RegisterDrawing(objetoDrawing)
    if _G.SatUI_ActiveInstance and objetoDrawing then
        table.insert(_G.SatUI_ActiveInstance.Drawings, objetoDrawing)
    end
    return objetoDrawing
end

function SatUI:RegisterInstance(instancia)
    if _G.SatUI_ActiveInstance and instancia then
        table.insert(_G.SatUI_ActiveInstance.Insts, instancia)
    end
    return instancia
end

-- ── Theme active ────────────────────────────────────────────────
local Theme = {}
for clave, valor in pairs(Themes.List[Themes.Default]) do Theme[clave] = valor end
SatUI.Theme = Theme

-- ── Gradient of accent ──────────────────────────────────────────
-- Blend sutil (izq -> der) from Theme.Accent until a version
-- ~12% more clara of the same color. Native (UIGradient), without costo real
-- of performance.  registers in the same system of temas that already
-- uses the rest of the library (SatUI:Register), passing a FUNCTION
-- as 'claveTema' -- exactly as already hacen the tabs for its
-- BackgroundColor3 dinamico -- thus the gradiente  recalcula only
-- each time that changes the theme, without touch nothing more.
--
-- IMPORTANTE: this function has that estar definida AFTER of
-- "local Theme = {}" of above. If  define before (more above in
-- the file), Lua not can verla as upvalue -- 'Theme' resolveria
-- to a variable GLOBAL inexistente (nil), and any control that
-- llame to this function tira "attempt to index nil with 'Accent'".
function Utils.AccentGradient(instancia, intensidad)
    intensidad = intensidad or 0.12
    local function calcularSecuencia()
        local base = Theme.Accent
        local claro = base:Lerp(Color3.new(1, 1, 1), intensidad)
        return ColorSequence.new(base, claro)
    end

    local gradiente = Instance.new("UIGradient")
    gradiente.Color = calcularSecuencia()
    gradiente.Rotation = 0
    gradiente.Parent = instancia

    SatUI:Register(gradiente, "Color", calcularSecuencia)
    return gradiente
end

-- Log for ThemeManager
local registroTema = {}
local muertosTema = 0
-- Fade of the window extendida to the rows and to the barras of the
-- sliders (Options.ControlsTransparency). Only  tocan the instances
-- registradas with "Row" o "Input" that estan opacas and viven inside of the
-- window (not the modales); the demas conservan its own transparencia.
SatUI._transp = { valor = 0, filas = setmetatable({}, {__mode = "k"}), raiz = setmetatable({}, {__mode = "v"}) }

function SatUI._transp.aplicar(inst)
    local estado = SatUI._transp
    local raiz = estado.raiz[1]
    if not raiz or estado.valor <= 0 then return end
    if typeof(inst) ~= "Instance" or not inst:IsA("GuiObject") then return end
    if inst.BackgroundTransparency == 0 and inst:IsDescendantOf(raiz) then
        inst.BackgroundTransparency = estado.valor
        estado.filas[inst] = true
    end
end

function SatUI._transp.actualizar(raiz, valor)
    local estado = SatUI._transp
    estado.raiz[1] = raiz
    estado.valor = valor
    for _, e in ipairs(registroTema) do
        local inst = e.instancia
        if not e.muerta and e.propiedad == "BackgroundColor3" and (e.claveTema == "Row" or e.claveTema == "Input")
            and typeof(inst) == "Instance" and inst:IsA("GuiObject") and inst:IsDescendantOf(raiz) then
            if estado.filas[inst] then
                inst.BackgroundTransparency = valor
                if valor <= 0 then estado.filas[inst] = nil end
            elseif valor > 0 and inst.BackgroundTransparency == 0 then
                inst.BackgroundTransparency = valor
                estado.filas[inst] = true
            end
        end
    end
end

function SatUI:Register(instancia, propiedad, claveTema)
    local entrada = {instancia = instancia, propiedad = propiedad, claveTema = claveTema}
    table.insert(registroTema, entrada)
    if propiedad == "BackgroundColor3" and (claveTema == "Row" or claveTema == "Input") then
        SatUI._transp.aplicar(instancia)
    end
    -- Modern: gradient vertical barely visible in the rows.
    if SatUI._estiloPlano and propiedad == "BackgroundColor3" and claveTema == "Row"
        and typeof(instancia) == "Instance" and instancia:IsA("Frame") then
        task.defer(Utils.Glass, instancia, false, 238)
    end
    -- Premium: rows with cristal and piezas of accent with volumen.  difiere
    -- for respetar edges o degradados that the control agregue after.
    if SatUI._estiloPremium and propiedad == "BackgroundColor3"
        and (claveTema == "Row" or claveTema == "Accent")
        and typeof(instancia) == "Instance"
        and (instancia:IsA("Frame") or (instancia:IsA("TextButton") and instancia.Text == "")) then
        if claveTema == "Row" then
            task.defer(Utils.Glass, instancia, true)
        else
            task.defer(Utils.Signature, instancia)
        end
    end
    -- See compactarRegistro:  marks muerta to the destruirse and  compacta
    -- in lote, for not acumular instances muertas in sesiones largas.
    if typeof(instancia) == "Instance" then
        instancia.Destroying:Connect(function()
            entrada.muerta = true
            muertosTema = muertosTema + 1
            if muertosTema >= 64 and muertosTema * 4 >= #registroTema then
                muertosTema = 0
                compactarRegistroMarcado(registroTema)
            end
        end)
    end
end

-- ── API PUBLIC: acceso fast to flags and elementos ──────────────
-- For developers externos that quieran leer/write controls by flag.
function SatUI:GetFlag(flag)
    return SatUI.Flags[flag]
end

-- Marks one o more Flags as exclusivos of the tab "Builtin":
-- the system of PROFILES (SM:Save/Load/List/Delete) never the
-- incluira nor the sobreescribira -- tienen its own saved with
-- SM:SaveUI()/LoadUI().  calls after of create the control:
--  Section:Dropdown({ Flag = "temaSeleccionado", ... })
--  SatUI:MarkAsUI("temaSeleccionado")
-- Accepts a flag released o a table of flags.
function SatUI:MarkAsUI(flagOTabla, categoria)
    if categoria ~= nil and categoria ~= "ui" and categoria ~= "temporal"
        and (SatUI.Options.DevMode == true or SatUI.DebugMode == true) then
        advertirDev("MarkAsUI", tostring(categoria), "unknown category: use \"ui\" o \"temporal\". Se trata como \"ui\".")
    end
    local destino = categoria == "temporal" and _flagsNoPersistir or _flagsUI
    if type(flagOTabla) == "table" then
        for _, f in ipairs(flagOTabla) do destino[f] = true end
    else
        destino[flagOTabla] = true
    end
end

function SatUI:GetElement(flag)
    return SatUI.Elements[flag]
end

-- Atajo of conveniencia for developers: update a Label (o
-- any control with Set that acepte string/number) without have
-- that make SatUI:GetElement(flag).Set(v) to by hand.
-- Returns true if found the control, false if not exists.
function SatUI:ActualizarLabel(flag, texto)
    local elem = self.Elements[flag]
    if not elem then return false end
    local ok = pcall(elem.Set, texto)
    return ok
end

-- ══════════════════════════════════════════════════════════════
--  PROFILER (Propuesta 11) — foto instantanea under demanda
-- ══════════════════════════════════════════════════════════════
-- Complementa to the panel of "Salud" already existente in the tab
-- builtin (that runs in alive while that tab this open):
-- this is a snapshot that  can pedir in any moment from
-- the own script of the developer o from the console, without depend of
-- have that tab visible. Returns a table And besides the imprime
-- in console in a alone line, for to be able usarse of the two formas:
--  local data = SatUI:Profiler()
--  print(data.Connections)
--
-- Profiler(true) besides COMPARA against the lectura previous and reporta
-- cuanto crecio each counter (see 'Comparison' in the resultado). The
-- first time that  calls with true only saves the line base. A
-- crecimiento not always is a fuga (the script can haber creado
-- controls to purpose): is a senal for mirar, not a veredicto.
local _fotoProfilerPrevia = nil
local CAMPOS_COMPARABLES = { "Connections", "Threads", "Drawings", "Insts", "GuiObjects" }

-- Cantidad of connections vivas in the senales globals that uses the
-- library. Only if the ejecutor exposes getconnections; if not, nil.
local function contarConexionesGlobales()
    if type(getconnections) ~= "function" then return nil end
    local ok, total = pcall(function()
        local resultado = {}
        local senales = {
            InputBegan    = UserInputService.InputBegan,
            InputChanged  = UserInputService.InputChanged,
            InputEnded    = UserInputService.InputEnded,
            Heartbeat     = RunService.Heartbeat,
            RenderStepped = RunService.RenderStepped,
        }
        for nombre, senal in pairs(senales) do resultado[nombre] = #getconnections(senal) end
        return resultado
    end)
    return ok and total or nil
end

local function compararFotoProfiler(datos)
    local muertas = { Connections = 0, Threads = 0 }
    local instancia = _G.SatUI_ActiveInstance
    if instancia then
        for _, c in ipairs(instancia.Connections or {}) do
            if c.Connected == false then muertas.Connections = muertas.Connections + 1 end
        end
        for _, h in ipairs(instancia.Threads or {}) do
            local okEstado, estado = pcall(coroutine.status, h)
            if okEstado and estado == "dead" then muertas.Threads = muertas.Threads + 1 end
        end
    end

    local globales = contarConexionesGlobales()
    local previa = _fotoProfilerPrevia
    local foto = { Globals = globales, MemoryMb = datos.MemoryMb }
    for _, campo in ipairs(CAMPOS_COMPARABLES) do foto[campo] = datos[campo] end
    _fotoProfilerPrevia = foto

    local res = {
        FirstRead = previa == nil,
        HasGrowth = false,
        -- false if the ejecutor not exposes getconnections: in that case
        -- GlobalDeltas not exists and "without crecimiento" only habla of the
        -- log internal, not of the connections globals of the engine.
        AvailableGlobals = globales ~= nil,
        Deltas         = {},
        Dead        = muertas,
    }
    local crecimiento = {}
    if previa then
        for _, campo in ipairs(CAMPOS_COMPARABLES) do
            local d = (datos[campo] or 0) - (previa[campo] or 0)
            res.Deltas[campo] = d
            if d > 0 then
                res.HasGrowth = true
                table.insert(crecimiento, campo .. " +" .. d)
            end
        end
        if globales and previa.Globals then
            res.GlobalDeltas = {}
            for nombre, n in pairs(globales) do
                local d = n - (previa.Globals[nombre] or 0)
                res.GlobalDeltas[nombre] = d
                if d > 0 then
                    res.HasGrowth = true
                    table.insert(crecimiento, nombre .. " +" .. d)
                end
            end
        end
        if datos.MemoryMb and previa.MemoryMb then
            res.MemoryDeltaMb = datos.MemoryMb - previa.MemoryMb
        end
    end

    if res.FirstRead then
        res.Detail = "Linea base guardada. Volve a llamar Profiler(true) para comparar."
    elseif res.HasGrowth then
        res.Detail = "Crecimiento desde la lectura anterior: " .. table.concat(crecimiento, ", ")
    else
        res.Detail = "Sin crecimiento desde la lectura anterior."
    end
    if muertas.Connections > 0 or muertas.Threads > 0 then
        res.Detail = res.Detail .. (" (entradas muertas en el registro: %d conexiones, %d hilos)")
            :format(muertas.Connections, muertas.Threads)
    end
    if globales == nil then
        res.Detail = res.Detail .. " [getconnections no disponible: solo se compara el registro interno]"
    end
    return res
end

local snapshotsProfiler, ordenSnapshotsProfiler = {}, {}
local MAX_SNAPSHOTS_PROFILER = 20

function SatUI:Profiler(comparar)
    local datos = {
        Flags       = 0,
        Elements   = 0,
        Connections  = 0,
        Threads       = 0,
        Drawings     = 0,
        Insts  = 0,
        GuiObjects  = 0,
        MemoryMb   = nil,
        LuaMemoryMb = nil,
        UIInstances = _contadorInstanciasUI,
    }

    -- 'SatUI.Flags' is a proxy (setmetatable with __index = _flagsReales,
    -- see more above) -- pairs() NOT fires __index, only itera claves
    -- FISICAMENTE presentes in the table base, that always this vacia by
    -- design. Iterar over _flagsReales directly (the table real
    -- where viven the values) is it that there is that contar here.
    for _ in pairs(_flagsReales) do datos.Flags = datos.Flags + 1 end
    for _ in pairs(SatUI.Elements) do datos.Elements = datos.Elements + 1 end

    local instancia = _G.SatUI_ActiveInstance
    if instancia then
        datos.Connections = #(instancia.Connections or {})
        datos.Threads      = #(instancia.Threads or {})
        datos.Drawings    = #(instancia.Drawings or {})
        datos.Insts = #(instancia.Insts or {})
    end

    local okGui, padreGui = pcall(obtenerPadreGui)
    if okGui and padreGui then
        local sg = padreGui:FindFirstChild("SatUI_ScreenGui")
        if sg then
            local okDesc, descendientes = pcall(function() return sg:GetDescendants() end)
            if okDesc then
                datos.GuiObjects = #descendientes
                if type(comparar) == "table" and comparar.ByClass == true then
                    datos.ByClass = {}
                    for _, inst in ipairs(descendientes) do
                        datos.ByClass[inst.ClassName] = (datos.ByClass[inst.ClassName] or 0) + 1
                    end
                end
            end
        end
    end

    -- The memory total of the cliente is a aproximacion (not memory
    -- exclusiva of SatUI): not all the executors exponen Stats, thus
    -- that  protege with pcall and  leaves in nil if not this disponible.
    local okStats, statsService = pcall(function() return game:GetService("Stats") end)
    if okStats and statsService then
        local okMem, mem = pcall(function() return statsService:GetTotalMemoryUsageMb() end)
        if okMem and type(mem) == "number" and mem > 0 then
            datos.MemoryMb = math.floor(mem + 0.5)
        end
    end

    -- Memory that uses Lua (the heap of the scripts), separada of the total of the
    -- cliente: if grows without parar between lecturas there is something that  acumula.
    local okLua, kbLua = pcall(collectgarbage, "count")
    if okLua and type(kbLua) == "number" and kbLua > 0 then
        datos.LuaMemoryMb = math.floor(kbLua / 1024 * 10 + 0.5) / 10
    end

    print(("[SatUI] Profiler -> Flags:%d  Elements:%d  Connections:%d  Threads:%d  Drawings:%d  Insts:%d  ObjetosGUI:%d  Memoria:%s  Lua:%s  UIInstances:%d")
        :format(datos.Flags, datos.Elements, datos.Connections, datos.Threads,
                datos.Drawings, datos.Insts, datos.GuiObjects,
                datos.MemoryMb and ("~" .. datos.MemoryMb .. "MB") or "N/D",
                datos.LuaMemoryMb and (datos.LuaMemoryMb .. "MB") or "N/D", datos.UIInstances))

    if comparar == true then
        datos.Comparison = compararFotoProfiler(datos)
        print("[SatUI] Profiler(comparar) -> " .. datos.Comparison.Detail)
    elseif type(comparar) == "table" then
        local foto = { MemoryMb = datos.MemoryMb }
        for _, campo in ipairs(CAMPOS_COMPARABLES) do foto[campo] = datos[campo] end
        if comparar.CompararCon ~= nil then
            local nombreBase = tostring(comparar.CompararCon)
            local base = snapshotsProfiler[nombreBase]
            local comp = { Base = nombreBase, Deltas = {} }
            if base then
                local partes = {}
                for _, campo in ipairs(CAMPOS_COMPARABLES) do
                    local d = (foto[campo] or 0) - (base[campo] or 0)
                    comp.Deltas[campo] = d
                    if d ~= 0 then table.insert(partes, campo .. (d > 0 and " +" or " ") .. d) end
                end
                comp.Detail = #partes > 0
                    and ("Cambios desde '" .. nombreBase .. "': " .. table.concat(partes, ", "))
                    or ("Sin cambios desde '" .. nombreBase .. "'.")
            else
                comp.Detail = "No existe la marca '" .. nombreBase .. "'."
            end
            datos.Comparison = comp
            print("[SatUI] Profiler(marca) -> " .. comp.Detail)
        end
        if comparar.Marca ~= nil then
            local marca = tostring(comparar.Marca)
            if snapshotsProfiler[marca] == nil then table.insert(ordenSnapshotsProfiler, marca) end
            snapshotsProfiler[marca] = foto
            while #ordenSnapshotsProfiler > MAX_SNAPSHOTS_PROFILER do
                snapshotsProfiler[table.remove(ordenSnapshotsProfiler, 1)] = nil
            end
        end
    end

    return datos
end

-- ══════════════════════════════════════════════════════════════
--  EVENT MANAGER — centraliza the InputChanged of drag.
--  A alone connection global; each control only registers quien
--  is the active in that moment. Usado by Slider, Colorpicker
--  And now also by Utils.Draggable (window draggable).
-- ══════════════════════════════════════════════════════════════
local EventManager = {}
EventManager._activo = nil
EventManager._alFinalizar = nil -- callback optional that runs A TIME to the release the drag

function EventManager:Drag(callback, alFinalizar)
    self._activo = callback
    self._alFinalizar = alFinalizar
end

function EventManager:StopDrag()
    self._activo = nil
    if self._alFinalizar then
        local cb = self._alFinalizar
        self._alFinalizar = nil
        pcall(cb)
    end
end

-- API PUBLIC: allows to any control preguntar "¿ is
-- arrastrando something now same?" before of reaccionar to a click/tap.
--  uses for evitar that, while the finger moves a slider (o the
-- window, o a canal of color), the same gesture dispare by accidente
-- OTHER control that there is quedado below of the finger (e.g.. because the layout
--  movio to the redimensionar the window with the slider of Width/Height).
function EventManager:HasActiveDrag()
    return self._activo ~= nil
end

-- These two connections are to nivel of MODULE ( crean a alone time
-- when the file  load), not of window -- by that NOT pasan by
-- SatUI:RegisterConnection (that log just exists a time that 
-- calls CreateWindow, and these corren before). Without protection, each
-- re-execution of the script sumaba a connection more to InputChanged/
-- InputEnded that never  desconectaba -- crecian for always,
-- each a reaccionando to EACH movimiento of mouse/touch of by vida.
--  les gives its own slot in _G for to be able limpiar the of the
-- execution previous before of create the new.
local function iniciarConexionesEventManager(reenganche)
    if not reenganche then limpiarSlotModulo("SatUI_EventManagerConnections") end

    registrarConexionModulo("SatUI_EventManagerConnections",
        UserInputService.InputChanged:Connect(function(input)
            if EventManager._activo and (
                input.UserInputType == Enum.UserInputType.MouseMovement or
                input.UserInputType == Enum.UserInputType.Touch
            ) then
                pcall(EventManager._activo, input)
            end
        end))

    registrarConexionModulo("SatUI_EventManagerConnections",
        UserInputService.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or
               input.UserInputType == Enum.UserInputType.Touch then
                EventManager:StopDrag()
            end
        end))
end
iniciarConexionesEventManager(false)

SatUI.EventManager = EventManager

-- ══════════════════════════════════════════════════════════════
--  ANIMATION MANAGER
-- ══════════════════════════════════════════════════════════════
local Animations = {}

function Animations.Fade(obj, transparenciaObjetivo, tiempo)
    return Utils.Tween(obj, {BackgroundTransparency = transparenciaObjetivo}, tiempo)
end

function Animations.Slide(obj, posicionObjetivo, tiempo)
    return Utils.Tween(obj, {Position = posicionObjetivo}, tiempo)
end

function Animations.Scale(obj, tamanoObjetivo, tiempo)
    return Utils.Tween(obj, {Size = tamanoObjetivo}, tiempo)
end

function Animations.Bounce(obj, tamanoNormal, tiempo)
    tiempo = tiempo or SatUI.Motion.Modal
    local agrandado = UDim2.new(
        tamanoNormal.X.Scale, tamanoNormal.X.Offset + 4,
        tamanoNormal.Y.Scale, tamanoNormal.Y.Offset + 2
    )
    Utils.Tween(obj, {Size = agrandado}, tiempo / 2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    task.delay(tiempo / 2, function()
        if obj and obj.Parent then
            Utils.Tween(obj, {Size = tamanoNormal}, tiempo / 2, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        end
    end)
end

SatUI.Animations = Animations

-- ── Bar deslizante generica (Slider and Colorpicker) ───────────
-- cfg.HitboxHeight (optional): height of the area of tap INVISIBLE, more
-- grande that the bar visual. In PC the cursor is preciso and the bar
-- fina (6-10px) alcanza; in mobile with a finger grueso is facil errar.
-- The hitbox remains centrado over the bar visual.
local function crearBarraArrastrable(cfg)
    if cfg.Handle ~= false and cfg.Size and cfg.Pos then
        local alto = cfg.Size.Y.Offset > 0 and cfg.Size.Y.Offset or 8
        local medio = math.ceil((cfg.HandleDiameter or (alto + 6)) / 2)
        cfg.Size = UDim2.new(cfg.Size.X.Scale, cfg.Size.X.Offset - medio * 2, cfg.Size.Y.Scale, cfg.Size.Y.Offset)
        cfg.Pos = UDim2.new(cfg.Pos.X.Scale, cfg.Pos.X.Offset + medio, cfg.Pos.Y.Scale, cfg.Pos.Y.Offset)
    end
    local fondo = Utils.Frame({
        ParentRef = cfg.ParentRef, Size = cfg.Size, Pos = cfg.Pos,
        Color = Theme.Input, Radius = 4,
    })
    SatUI:Register(fondo, "BackgroundColor3", "Input")

    local aroArrastre = Utils.Stroke(fondo, Theme.AccentLight, 2, 1)
    SatUI:Register(aroArrastre, "Color", "AccentLight")

    local function marcarArrastre(activo)
        Utils.Tween(aroArrastre, {Transparency = activo and 0 or 1}, SatUI.Motion.Hover)
    end

    local relleno = Utils.Frame({
        ParentRef = fondo,
        Size = UDim2.new((cfg.Val - cfg.Min) / (cfg.Max - cfg.Min), 0, 1, 0),
        Color = Theme.Accent, Radius = 4,
    })
    SatUI:Register(relleno, "BackgroundColor3", "Accent")
    -- Intensidad more alta (0.35) that the default of the function (0.12,
    -- the that use the splash of load and Progress): in a bar fina of
    -- slider, a gradiente sutil almost not  nota -- this control is
    -- justamente the that  pidio that  vea "with brillo".
    Utils.AccentGradient(relleno, 0.35)

    -- Handle (thumb) to the end of the fill: a circulo that still to the fill only
    -- (is its child, thus that not needs tweens own) and leaves see WHERE this the
    -- value. Its diametro depends of the height of the bar (+6px). 'Handle = false'
    -- the omite.
    if cfg.Handle ~= false then
        local alturaBarra = (cfg.Size and cfg.Size.Y.Offset > 0) and cfg.Size.Y.Offset or 8
        local diametro = cfg.HandleDiameter or (alturaBarra + 6)
        local manija = Utils.Frame({
            ParentRef = relleno, Size = UDim2.new(0, diametro, 0, diametro),
            Pos = UDim2.new(1, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5),
            Color = Theme.Highlight, Radius = 999,
        })
        manija.ZIndex = 3
        SatUI:Register(manija, "BackgroundColor3", "Highlight")
        local trazoManija = Utils.Stroke(manija, Theme.Accent, 2, 0)
        SatUI:Register(trazoManija, "Color", "Accent")
    end

    -- OPTIONAL (cfg.Pasos = true): marcas divisorias by each escalon
    -- of 'Increment', for sliders of values discretos (e.g.. FOV in
    -- pasos of 5). Only cosmetico -- not changes the drag nor the
    -- redondeo, that already does Section:Slider.  limita to a maximo of
    -- 40 marcas for not create objetos of more if alguien it active with
    -- a rango very fino (e.g.. Increment = 0.1 in a rango of 0-100).
    if cfg.Pasos and cfg.Increment and cfg.Increment > 0 then
        local totalPasos = math.floor((cfg.Max - cfg.Min) / cfg.Increment + 0.5)
        if totalPasos >= 2 and totalPasos <= 40 then
            for i = 1, totalPasos - 1 do
                local rel = i / totalPasos
                local marca = Utils.Frame({
                    ParentRef = fondo, Size = UDim2.new(0, 2, 1, 0),
                    Pos = UDim2.new(rel, -1, 0, 0),
                    Color = Theme.Border, Fade = 0.35, Radius = false,
                })
                marca.ZIndex = 2
                SatUI:Register(marca, "BackgroundColor3", "Border")
            end
        end
    end

    -- Feedback direct: the fill still to the finger/cursor WITHOUT tween (cero
    -- latencia). A change programatico (Set, load of profile) if  animates.
    local function fijarVisual(valor)
        local rel = math.clamp((valor - cfg.Min) / (cfg.Max - cfg.Min), 0, 1)
        local duracion = EventManager:HasActiveDrag() and SatUI.Motion.Direct or SatUI.Motion.Page
        Utils.Tween(relleno, {Size = UDim2.new(rel, 0, 1, 0)}, duracion, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
    end

    local function calcularYAplicar(input)
        local rel = math.clamp(
            (input.Position.X - fondo.AbsolutePosition.X) / fondo.AbsoluteSize.X, 0, 1
        )
        local v = cfg.Min + rel * (cfg.Max - cfg.Min)
        Utils.Tween(relleno, {Size = UDim2.new(rel, 0, 1, 0)}, SatUI.Motion.Direct)
        cfg.OnChange(v)
    end

    -- If  pidio a hitbox expanded,  creates a frame invisible
    -- HERMANO of 'background' (same padre), more height and centrado in the
    -- same franja horizontal, that is the that efectivamente escucha
    -- the input -- but calcularYAplicar() still leyendo
    -- background.AbsolutePosition/Absolutesize (the bar visual real), thus
    -- that the porcentaje of drag not  distorsiona by the size
    -- of the hitbox. Without HitboxHeight, the behavior is identico to the of
    -- always: 'background' same escucha its own input.
    local objetoInput = fondo
    if cfg.HitboxHeight and cfg.HitboxHeight > 0 then
        local hitbox = Utils.Frame({
            ParentRef = fondo,
            Size = UDim2.new(1, (cfg.PadHitboxX or 0) * 2, 0, cfg.HitboxHeight),
            Pos = UDim2.new(0.5, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5),
            Fade = 1, Radius = false,
        })
        hitbox.ZIndex = fondo.ZIndex + 1
        objetoInput = hitbox
    end

    objetoInput.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or
           input.UserInputType == Enum.UserInputType.Touch then
            if EventManager:HasActiveDrag() then return end

            -- Disambiguacion of gesture: to the touch, STILL not sabemos if
            -- the user wants arrastrar the slider o scrollear the
            -- pagina (if the slider lives inside of a ScrollingFrame,
            -- that is the case normal). By that the first contacto not moves
            -- the thumb nor desactiva the scroll of the ancestro: if it hiciera,
            -- any intento of scrollear that pasara over a slider
            -- would remain "atrapado" moviendolo in time of scrollear the
            -- pagina.
            --
            --  wait to that the finger  mueva a minimo
            -- (THRESHOLD_GESTURE) for just there decidir by the direccion
            -- dominante of the movimiento:
            --  |delta.X| > |delta.And|  -> drag of true: just
            --  here  desactiva the scroll of the ancestro and  moves
            --  the thumb, never before.
            --  |delta.And| > |delta.X|  -> is a scroll:  libera the
            --  gesture without touch the slider nor the scroll (that never 
            --  llego to desactivar), and the ScrollingFrame native still
            --  scrolleando normal, without no salto nor demora.
            -- A tap short (the finger  levanta without superar the threshold) moves the
            -- handle to the point tocado to the release: see the close of this gesture.
            local UMBRAL_GESTO = 10 -- px
            local TIEMPO_TOQUE = 0.4 -- s
            local inicio = Vector2.new(input.Position.X, input.Position.Y)
            local tInicio = os.clock()
            local decidido = false
            local esArrastre = false

            local scrollAncestro = fondo:FindFirstAncestorWhichIsA("ScrollingFrame")
            local scrollEstabaActivo = scrollAncestro and scrollAncestro.ScrollingEnabled

            local function candidato(inputMovido)
                if not decidido then
                    local actual = Vector2.new(inputMovido.Position.X, inputMovido.Position.Y)
                    local delta = actual - inicio
                    if delta.Magnitude < UMBRAL_GESTO then
                        return -- still not  movio it suficiente for decidir
                    end
                    decidido = true
                    if math.abs(delta.X) > math.abs(delta.Y) then
                        esArrastre = true
                        if scrollAncestro then scrollAncestro.ScrollingEnabled = false end
                        marcarArrastre(true)
                    else
                        -- Is scroll:  libera the gesture without touch nothing
                        -- more -- the scroll native never  desactivo,
                        -- thus that still andando without interrupcion.
                        EventManager:StopDrag()
                        return
                    end
                end
                if esArrastre then
                    calcularYAplicar(inputMovido)
                end
            end

            if input.UserInputType == Enum.UserInputType.MouseButton1 and SatUI.Options.DirectClickOnBars ~= false then
                decidido, esArrastre = true, true
                if scrollAncestro then scrollAncestro.ScrollingEnabled = false end
                marcarArrastre(true)
                calcularYAplicar(input)
            end

            EventManager:Drag(candidato, function()
                -- Tap short in screen touch: the finger  levanto without moverse
                -- nor decidirse a gesture (a scroll already  habria decidido, thus
                -- that not there is conflicto) -> the handle jumps to the point tocado.
                if not decidido and input.UserInputType == Enum.UserInputType.Touch
                    and os.clock() - tInicio < TIEMPO_TOQUE then
                    esArrastre = true
                    calcularYAplicar({ Position = inicio })
                end
                if esArrastre then marcarArrastre(false) end
                if scrollAncestro then scrollAncestro.ScrollingEnabled = scrollEstabaActivo end
                -- Fin of the gesture: it uses SoloAlSoltar (Slider) for disparar
                -- the Callback a alone time. Only if hubo drag of true
                -- (a gesture of scroll not counts).
                if esArrastre and cfg.OnDrop then pcall(cfg.OnDrop) end
            end)
        end
    end)

    return fondo, relleno, fijarVisual
end

-- ══════════════════════════════════════════════════════════════
--  SELECTOR 2D (saturacion/value + bar of matiz) — usado by
--  Colorpicker with Style = "2D".
--  The cuadrado  arma with CAPAS superpuestas over a background of the color
--  of matiz pure: a capa blanca that  desvanece toward the right
--  (saturacion) and a negra that  desvanece toward above (value). Not
--  can poner the two gradientes in the same frame: the
--  transparencia of the gradiente afectaria to the background same.
--  Returns { sincronizarDeColor3(c), conectarOnCambio(cb) }.
-- ══════════════════════════════════════════════════════════════
local function crearColorPicker2D(cfg)
    local cuadro = Utils.Frame({
        ParentRef = cfg.ParentRef, Size = UDim2.new(1, 0, 0, cfg.BoxHeight or 100),
        Order = cfg.BoxOrder or 1, Color = Color3.fromHSV(0, 1, 1), Radius = 6,
    })

    local capaBlanca = Utils.Frame({
        ParentRef = cuadro, Size = UDim2.new(1, 0, 1, 0), Color = Color3.new(1, 1, 1), Radius = 6,
    })
    capaBlanca.ZIndex = cuadro.ZIndex + 1
    local gradBlanco = Instance.new("UIGradient")
    gradBlanco.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1),
    })
    gradBlanco.Rotation = 0 -- izquierda (white) -> right (transparente)
    gradBlanco.Parent = capaBlanca

    local capaNegra = Utils.Frame({
        ParentRef = cuadro, Size = UDim2.new(1, 0, 1, 0), Color = Color3.new(0, 0, 0), Radius = 6,
    })
    capaNegra.ZIndex = cuadro.ZIndex + 2
    local gradNegro = Instance.new("UIGradient")
    gradNegro.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0),
    })
    gradNegro.Rotation = 90 -- above (transparente) -> below (black)
    gradNegro.Parent = capaNegra

    local indicador = Utils.Frame({
        ParentRef = cuadro, Size = UDim2.new(0, 12, 0, 12), Anchor = Vector2.new(0.5, 0.5),
        Color = Color3.new(1, 1, 1), Radius = 999,
    })
    indicador.ZIndex = cuadro.ZIndex + 3
    Utils.Stroke(indicador, Color3.new(0, 0, 0), 2, 0)

    local barraHue = Utils.Frame({
        ParentRef = cfg.ParentRef, Size = UDim2.new(1, 0, 0, cfg.HueHeight or 14),
        Order = cfg.HueOrder or 2, Color = Color3.new(1, 1, 1), Radius = 6,
    })
    local gradHue = Instance.new("UIGradient")
    gradHue.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0.000, Color3.fromRGB(255, 0, 0)),
        ColorSequenceKeypoint.new(0.167, Color3.fromRGB(255, 255, 0)),
        ColorSequenceKeypoint.new(0.333, Color3.fromRGB(0, 255, 0)),
        ColorSequenceKeypoint.new(0.500, Color3.fromRGB(0, 255, 255)),
        ColorSequenceKeypoint.new(0.667, Color3.fromRGB(0, 0, 255)),
        ColorSequenceKeypoint.new(0.833, Color3.fromRGB(255, 0, 255)),
        ColorSequenceKeypoint.new(1.000, Color3.fromRGB(255, 0, 0)),
    })
    gradHue.Parent = barraHue
    local manijaHue = Utils.Frame({
        ParentRef = barraHue, Size = UDim2.new(0, 8, 1, 6), Anchor = Vector2.new(0.5, 0.5),
        Pos = UDim2.new(0, 0, 0.5, 0), Color = Color3.new(1, 1, 1), Radius = 4,
    })
    manijaHue.ZIndex = barraHue.ZIndex + 2
    Utils.Stroke(manijaHue, Color3.new(0, 0, 0), 2, 0)

    -- State. The matiz (h)  conserva when the color is gris o black: there
    -- toHSV returns h = 0 and, without this, the matiz saltaria to red.
    local h, s, v = 0, 0, 1
    local alCambiar = nil

    local function refrescar()
        cuadro.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
        indicador.Position = UDim2.new(s, 0, 1 - v, 0)
        manijaHue.Position = UDim2.new(h, 0, 0.5, 0)
    end

    local function dispararCambio()
        refrescar()
        if alCambiar then alCambiar(Color3.fromHSV(h, s, v)) end
    end

    -- Zonas of input: BaseButton is transparente by default and receives the tap.
    local function conectarArrastre(zona, aplicar)
        zona.InputBegan:Connect(function(input)
            if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end
            if EventManager:HasActiveDrag() then return end
            -- Here not there is that decidir between "scroll" and "drag" as in a
            -- slider: touch the cuadrado always significa elegir color, thus that
            --  bloquea the scroll of the pagina while dura the gesture.
            local scrollAncestro = zona:FindFirstAncestorWhichIsA("ScrollingFrame")
            local scrollEstabaActivo = scrollAncestro and scrollAncestro.ScrollingEnabled
            if scrollAncestro then scrollAncestro.ScrollingEnabled = false end
            aplicar(input)
            EventManager:Drag(aplicar, function()
                if scrollAncestro then scrollAncestro.ScrollingEnabled = scrollEstabaActivo end
            end)
        end)
    end

    local zonaCuadro = Utils.BaseButton({ ParentRef = cuadro, Size = UDim2.new(1, 0, 1, 0) })
    zonaCuadro.ZIndex = cuadro.ZIndex + 4
    conectarArrastre(zonaCuadro, function(inp)
        s = math.clamp((inp.Position.X - cuadro.AbsolutePosition.X) / math.max(cuadro.AbsoluteSize.X, 1), 0, 1)
        v = 1 - math.clamp((inp.Position.Y - cuadro.AbsolutePosition.Y) / math.max(cuadro.AbsoluteSize.Y, 1), 0, 1)
        dispararCambio()
    end)

    local zonaHue = Utils.BaseButton({ ParentRef = barraHue, Size = UDim2.new(1, 0, 1, 0) })
    zonaHue.ZIndex = barraHue.ZIndex + 3
    conectarArrastre(zonaHue, function(inp)
        h = math.clamp((inp.Position.X - barraHue.AbsolutePosition.X) / math.max(barraHue.AbsoluteSize.X, 1), 0, 1)
        dispararCambio()
    end)

    return {
        sincronizarDeColor3 = function(c)
            local nh, ns, nv = Color3.toHSV(c)
            if ns > 0.001 and nv > 0.001 then h = nh end
            s, v = ns, nv
            refrescar()
        end,
        conectarOnCambio = function(cb) alCambiar = cb end,
    }
end

-- ══════════════════════════════════════════════════════════════
--  BAR ARRASTRABLE OF RANGO (doble handle) — usada by RangeSlider.
--  Variant of crearBarraArrastrable with TWO thumbs (Min and Max) over
--  a same background, and a fill central between both in time of from
--  the edge izquierdo. Reusa the same pattern of disambiguacion of
--  gesture (scroll vs drag) that the bar simple -- see the
--  comentarios of crearBarraArrastrable for the because of each part;
--  here only  is documented it that is DIFFERENT by have two manijas.
--
--  To difference of crearBarraArrastrable, the fill  moves direct
--  (without Tween) during the drag: changes Position And Size to the time
--  in each event, and tweenear ambas propiedades by separate with the
--  maquinaria generica of Utils.Tween in each pixel of drag seria
--  more costoso that the beneficio visual -- the slider simple only
--  tweenea Size because Position there is always 0,0.
-- ══════════════════════════════════════════════════════════════
local function crearBarraArrastrableRango(cfg)
    local fondo = Utils.Frame({
        ParentRef = cfg.ParentRef, Size = cfg.Size, Pos = cfg.Pos,
        Color = Theme.Input, Radius = 4,
    })
    SatUI:Register(fondo, "BackgroundColor3", "Input")

    local function relX(v)
        return math.clamp((v - cfg.Min) / (cfg.Max - cfg.Min), 0, 1)
    end

    -- Fill BETWEEN the two manijas (not from the edge izquierdo as
    -- in the slider simple).
    local relleno = Utils.Frame({
        ParentRef = fondo,
        Pos = UDim2.new(relX(cfg.MinValue), 0, 0, 0),
        Size = UDim2.new(relX(cfg.MaxValue) - relX(cfg.MinValue), 0, 1, 0),
        Color = Theme.Accent, Radius = 4,
    })
    SatUI:Register(relleno, "BackgroundColor3", "Accent")
    Utils.AccentGradient(relleno, 0.35)

    -- The two manijas are circulos (Frame + Corner to the 100%) more
    -- grandes that the height of the bar, ancladas to its own centro
    -- for that puedan pararse EXACT over the edge of the fill.
    local DIAMETRO_MANIJA = cfg.HandleDiameter or 16
    local function crearManija()
        local m = Utils.Frame({
            ParentRef = fondo,
            Size = UDim2.new(0, DIAMETRO_MANIJA, 0, DIAMETRO_MANIJA),
            Anchor = Vector2.new(0.5, 0.5),
            Color = Theme.Highlight, Radius = 999,
        })
        m.ZIndex = 3
        SatUI:Register(m, "BackgroundColor3", "Highlight")
        local aro = Utils.Stroke(m, Theme.AccentLight, 2, 1)
        SatUI:Register(aro, "Color", "AccentLight")
        return m, aro
    end
    local manijaMin, aroMin = crearManija()
    local manijaMax, aroMax = crearManija()

    local function posicionarManija(manija, v)
        manija.Position = UDim2.new(relX(v), 0, 0.5, 0)
    end
    posicionarManija(manijaMin, cfg.MinValue)
    posicionarManija(manijaMax, cfg.MaxValue)

    local function marcarArrastre(aro, activo)
        Utils.Tween(aro, {Transparency = activo and 0 or 1}, SatUI.Motion.Hover)
    end

    -- Redibuja ambas manijas and the fill for a par of values already
    -- calculados. Usado by Set() / load of saved -- not shape
    -- part of the loop of drag (that redibuja direct, see above).
    local function fijarVisual(vMin, vMax)
        posicionarManija(manijaMin, vMin)
        posicionarManija(manijaMax, vMax)
        relleno.Position = UDim2.new(relX(vMin), 0, 0, 0)
        relleno.Size = UDim2.new(relX(vMax) - relX(vMin), 0, 1, 0)
    end

    local function calcularValor(input)
        local rel = math.clamp(
            (input.Position.X - fondo.AbsolutePosition.X) / fondo.AbsoluteSize.X, 0, 1
        )
        return cfg.Min + rel * (cfg.Max - cfg.Min)
    end

    local objetoInputRango = fondo
    if cfg.HitboxHeight and cfg.HitboxHeight > 0 then
        objetoInputRango = Utils.Frame({
            ParentRef = fondo,
            Size = UDim2.new(1, (cfg.PadHitboxX or 0) * 2, 0, cfg.HitboxHeight),
            Pos = UDim2.new(0.5, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5),
            Fade = 1, Radius = false,
        })
        objetoInputRango.ZIndex = fondo.ZIndex + 1
    end

    objetoInputRango.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or
           input.UserInputType == Enum.UserInputType.Touch then
            if EventManager:HasActiveDrag() then return end

            local UMBRAL_GESTO = 10
            local TIEMPO_TOQUE = 0.4 -- s
            local inicio = Vector2.new(input.Position.X, input.Position.Y)
            local tInicio = os.clock()
            local decidido = false
            local esArrastre = false
            -- That handle  moves with this gesture:  decide A time,
            -- to the confirmarse that is drag (not before) -- by
            -- cercania to the point where arranco the tap. Empate (e.g..
            -- rango colapsado to a only point, same value in ambas):
            -- gana the handle that still has margen for moverse
            -- toward the side of the tap, for that the gesture never quede
            -- "trabado" without efecto visible.
            local moviendoMin = nil

            local scrollAncestro = fondo:FindFirstAncestorWhichIsA("ScrollingFrame")
            local scrollEstabaActivo = scrollAncestro and scrollAncestro.ScrollingEnabled

            local function elegirManija(inputInicial)
                local vToque = calcularValor(inputInicial)
                local vMin, vMax = cfg.GetMin(), cfg.GetMax()
                local distMin, distMax = math.abs(vToque - vMin), math.abs(vToque - vMax)
                if distMin < distMax then
                    moviendoMin = true
                elseif distMax < distMin then
                    moviendoMin = false
                else
                    moviendoMin = vToque <= vMin
                end
            end

            local function candidato(inputMovido)
                if not decidido then
                    local actual = Vector2.new(inputMovido.Position.X, inputMovido.Position.Y)
                    local delta = actual - inicio
                    if delta.Magnitude < UMBRAL_GESTO then return end
                    decidido = true
                    if math.abs(delta.X) > math.abs(delta.Y) then
                        esArrastre = true
                        elegirManija(input)
                        if scrollAncestro then scrollAncestro.ScrollingEnabled = false end
                        marcarArrastre(moviendoMin and aroMin or aroMax, true)
                    else
                        EventManager:StopDrag()
                        return
                    end
                end
                if not esArrastre then return end

                local v = calcularValor(inputMovido)
                local vMin, vMax = cfg.GetMin(), cfg.GetMax()
                if moviendoMin then
                    v = math.min(v, vMax) -- Min never cruza to Max
                    posicionarManija(manijaMin, v)
                    cfg.OnChange(v, vMax)
                else
                    v = math.max(v, vMin) -- Max never cruza to Min
                    posicionarManija(manijaMax, v)
                    cfg.OnChange(vMin, v)
                end
                -- Fill: always recalculado from the par current of
                -- values (not from 'v' only), thus that a OnChange that
                -- redondeara to the vuelo (via cfg.GetMin/Max, that
                -- leen the value ALREADY procesado) remains reflejado without
                -- desincronizarse of the thumb.
                local vMinReal, vMaxReal = cfg.GetMin(), cfg.GetMax()
                relleno.Position = UDim2.new(relX(vMinReal), 0, 0, 0)
                relleno.Size = UDim2.new(relX(vMaxReal) - relX(vMinReal), 0, 1, 0)
            end

            if input.UserInputType == Enum.UserInputType.MouseButton1 and SatUI.Options.DirectClickOnBars ~= false then
                decidido, esArrastre = true, true
                elegirManija(input)
                if scrollAncestro then scrollAncestro.ScrollingEnabled = false end
                marcarArrastre(moviendoMin and aroMin or aroMax, true)
                candidato(input)
            end

            EventManager:Drag(candidato, function()
                -- Tap short in screen touch: the handle more cercana jumps to the
                -- point tocado to the release (a scroll already  habria decidido).
                if not decidido and input.UserInputType == Enum.UserInputType.Touch
                    and os.clock() - tInicio < TIEMPO_TOQUE then
                    decidido, esArrastre = true, true
                    local toque = { Position = inicio }
                    elegirManija(toque)
                    candidato(toque)
                end
                if esArrastre then
                    marcarArrastre(moviendoMin and aroMin or aroMax, false)
                end
                if scrollAncestro then scrollAncestro.ScrollingEnabled = scrollEstabaActivo end
                if esArrastre and cfg.OnDrop then pcall(cfg.OnDrop) end
            end)
        end
    end)

    return fondo, fijarVisual
end

-- ── Panel expandible generico (Dropdown and Colorpicker) ─────────
-- The panel  closes to the return to touch the cabecera (o, in a
-- Dropdown of selection unica, to the elegir a option), and also with
-- a TAP in any other part of the screen while this
-- abierto. "Tap" = the tap empezo OUTSIDE of the panel and termino without
-- moverse more of the threshold of ReliableClick: if the finger/cursor 
-- movio, was a scroll o a drag and the panel still abierto. For
-- that there is two connections (Inputbegan + InputEnded), creadas AFTER of
-- that the click of apertura already disparo (not  auto-closes with its own
-- click).  registran with SatUI:RegisterConnection for remain
-- cubiertas by the auto-cleanup to the re-ejecutar the script, and 
-- desconectan juntas barely  closes (tap outside o click in the
-- cabecera) for not leave listeners sueltos with the panel cerrado.
-- Suffix of Slider / RangeSlider: can be a string fixed (as always)
-- o a function (value) -> string, for sufijos that cambian with the value
-- (e.g.. "m" until 1000 and "km" after). If the function fails o not returns
-- a string, not  shows sufijo (never rompe the control).
local function resolverSufijo(sufijoCfg, valor)
    if type(sufijoCfg) == "function" then
        local ok, s = pcall(sufijoCfg, valor)
        return (ok and type(s) == "string") and s or ""
    end
    return sufijoCfg or ""
end

local function hacerExpandible(marco, altoCerrado, obtenerAltoAbierto)
    local abierto = false
    -- Two connections (Inputbegan + InputEnded) that viven and mueren juntas.
    local conexionesCierre = {}

    local function estaFuera(input)
        local pos = marco.AbsolutePosition
        local tam = marco.AbsoluteSize
        local x, y = input.Position.X, input.Position.Y
        return x < pos.X or x > pos.X + tam.X or y < pos.Y or y > pos.Y + tam.Y
    end

    local function limpiarConexionesCierre()
        for _, conexion in ipairs(conexionesCierre) do
            SatUI:DisconnectAndCleanup(conexion)
        end
        conexionesCierre = {}
    end

    local function alternar()
        abierto = not abierto
        local alto = abierto and obtenerAltoAbierto() or altoCerrado
        Utils.Tween(marco, {Size = UDim2.new(1, 0, 0, alto)}, SatUI.Motion.Expand)

        -- DisconnectAndCleanup disconnects the connection And saca its input
        -- of the log global in a only paso -- this function the uses
        -- EACH Dropdown/panel expandible of the interface each time that
        --  abre and  closes.
        limpiarConexionesCierre()

        if abierto then
            -- Closes with a TAP real, not with the inicio of a scroll: to the
            -- touch outside  saves where empezo the tap, and just to the
            -- release  decide. If the finger/cursor  movio more of the threshold
            -- was a scroll o a drag (not  closes); if not, was a
            -- tap ( closes). Same criterio and umbrales that
            -- Utils.ReliableClick.
            local UMBRAL_MOVIMIENTO = SatUI.Capabilities.IsTouch and 18 or 10
            local inicio = nil
            table.insert(conexionesCierre, SatUI:RegisterConnection(
                UserInputService.InputBegan:Connect(function(input)
                    if input.UserInputType ~= Enum.UserInputType.MouseButton1 and
                       input.UserInputType ~= Enum.UserInputType.Touch then return end
                    if marco.Parent and estaFuera(input) then
                        inicio = {
                            tipo = input.UserInputType,
                            pos = Vector2.new(input.Position.X, input.Position.Y),
                        }
                    else
                        inicio = nil
                    end
                end)
            ))
            table.insert(conexionesCierre, SatUI:RegisterConnection(
                UserInputService.InputEnded:Connect(function(input)
                    if not inicio or input.UserInputType ~= inicio.tipo then return end
                    local movio = (Vector2.new(input.Position.X, input.Position.Y) - inicio.pos).Magnitude > UMBRAL_MOVIMIENTO
                    inicio = nil
                    if movio then return end -- was a scroll/drag, not a tap
                    if marco.Parent and abierto then alternar() end
                end)
            ))
        end

        return abierto
    end
    return alternar
end

-- ══════════════════════════════════════════════════════════════
--  TOOLTIPS
-- ══════════════════════════════════════════════════════════════
local function anchoTexto(texto, tamano)
    return TextService:GetTextSize(
        texto or "", tamano or 11, Enum.Font.Gotham, Vector2.new(1000, 20)
    ).X
end

local overlayGui, panelAyuda, lblAyuda, conexionCierreGlobal

local function obtenerOverlayTooltip()
    if overlayGui and overlayGui.Parent then return overlayGui end

    overlayGui = Instance.new("ScreenGui")
    overlayGui.Name = "SatUI_TooltipOverlay"
    overlayGui.ResetOnSpawn = false
    overlayGui.IgnoreGuiInset = true
    overlayGui.DisplayOrder = 999
    pcall(function() overlayGui.Parent = obtenerPadreGui() end)
    protegerGui(overlayGui)

    panelAyuda = Instance.new("Frame")
    panelAyuda.Name = "PanelAyuda"
    panelAyuda.BackgroundColor3 = Theme.Panel
    panelAyuda.BorderSizePixel = 0
    panelAyuda.Visible = false
    panelAyuda.ZIndex = 1000
    panelAyuda.Size = UDim2.new(0, 224, 0, 0)
    panelAyuda.AutomaticSize = Enum.AutomaticSize.Y
    panelAyuda.Parent = overlayGui
    SatUI:Register(panelAyuda, "BackgroundColor3", "Panel")
    Utils.Corner(panelAyuda, 6)
    local strokeTooltip = Utils.Stroke(panelAyuda, Theme.Accent, 1, 0.3)
    SatUI:Register(strokeTooltip, "Color", "Accent")

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft, pad.PaddingRight   = UDim.new(0, 12), UDim.new(0, 12)
    pad.PaddingTop,  pad.PaddingBottom  = UDim.new(0, 9), UDim.new(0, 9)
    pad.Parent = panelAyuda

    lblAyuda = Utils.Text({
        ParentRef = panelAyuda, Text = "",
        Size = UDim2.new(1, 0, 0, 0), Pos = UDim2.new(0, 0, 0, 0),
        Size = 11, Adjust = true,
    })
    lblAyuda.LineHeight = 1.15
    lblAyuda.AutomaticSize = Enum.AutomaticSize.Y
    lblAyuda.ZIndex = 1001
    SatUI:Register(lblAyuda, "TextColor3", "Text")

    return overlayGui
end

local function cerrarTooltipGlobal()
    if panelAyuda then panelAyuda.Visible = false end
    if conexionCierreGlobal then
        SatUI:DisconnectAndCleanup(conexionCierreGlobal)
        conexionCierreGlobal = nil
    end
end

-- Shows the panel of ayuda anclado to 'elementoRef' (any
-- GuiObject: the button "?" o directly the row entera). Compartida
-- between the click of the "?" and the new "keep presionado in the row".
local function mostrarTooltipEn(elementoRef, textoAyuda)
    obtenerOverlayTooltip()

    if panelAyuda.Visible and lblAyuda.Text == textoAyuda then
        cerrarTooltipGlobal()
        return
    end

    -- IMPORTANTE: if already there is other tooltip abierto (with OTHER text), its connection
    -- of "close to the touch outside"  disconnects before of save the new:
    -- sobreescribir the variable without desconectar sumaria a connection of
    -- UserInputService by each "?" tocado, that never  liberaria.
    cerrarTooltipGlobal()

    lblAyuda.Text = textoAyuda
    panelAyuda.Size = UDim2.new(0, 224, 0, 0)

    -- Pos in coordenadas absolutas of screen, just below
    -- of the elemento of reference (the overlay covers all the screen)
    local pos = elementoRef.AbsolutePosition
    local tam = elementoRef.AbsoluteSize
    local x = pos.X
    local y = pos.Y + tam.Y + 4
    local anchoPantalla = overlayGui.AbsoluteSize.X
    if anchoPantalla > 0 then
        x = math.min(x, anchoPantalla - 232)
    end
    panelAyuda.Position = UDim2.new(0, math.max(4, x), 0, y)
    panelAyuda.Visible = true
    task.defer(function()
        pcall(function()
            if not panelAyuda.Visible or lblAyuda.Text ~= textoAyuda then return end
            local altoPantalla, alto = overlayGui.AbsoluteSize.Y, panelAyuda.AbsoluteSize.Y
            if altoPantalla > 0 and alto > 0 and y + alto > altoPantalla - 4 then
                panelAyuda.Position = UDim2.new(0, math.max(4, x), 0, math.max(4, pos.Y - alto - 4))
            end
        end)
    end)

    -- Pop of input with Uiscale: the panel starts in 0.9x and sube to
    -- 1.0x with Back Out.  creates/reutiliza the Uiscale of the panel (same
    -- pattern defensivo that Utils.ClickFeedback, by if some dia 
    -- anade other system that use Uiscale in the same object).
    local escalaTip = panelAyuda:FindFirstChild("__SatUI_TooltipScale")
    if not escalaTip then
        escalaTip = Instance.new("UIScale")
        escalaTip.Name = "__SatUI_TooltipScale"
        escalaTip.Parent = panelAyuda
    end
    escalaTip.Scale = 0.9
    Utils.Tween(escalaTip, {Scale = 1}, SatUI.Motion.Expand, SatUI.Motion.EasePop, Enum.EasingDirection.Out)

    -- The SIGUIENTE click/tap, without import where sea, closes the
    -- tooltip. Not  closes with the same tap that it abrio (this
    -- connection  creates AFTER of that that Inputbegan already disparo), thus
    -- that only reacciona to a click/tap genuinamente new. Remains
    -- registrada in RegisterConnection and  disconnects with
    -- DisconnectAndCleanup (not with :Disconnect() released), for remain
    -- cubierta also if the window  destroys while the tooltip
    -- this abierto.
    conexionCierreGlobal = SatUI:RegisterConnection(
        UserInputService.InputBegan:Connect(function(input)
            if input.UserInputType ~= Enum.UserInputType.MouseButton1 and
               input.UserInputType ~= Enum.UserInputType.Touch then return end
            cerrarTooltipGlobal()
        end)
    )
end

local function agregarTooltip(fila, posicion, textoAyuda)
    if not textoAyuda then return end

    -- Style modern: the "?" leaves of be a circulo azul macizo that compite
    -- with the value of the row. Remains a circulo tenue with the signo in the
    -- color of accent; the area for tocarlo still being the same (20 px).
    local moderno = SatUI._estiloModerno == true
    local btnInfo = Utils.BaseButton({
        ParentRef = fila, Size = UDim2.new(0, 20, 0, 20),
        Pos = posicion, Color = Theme.AccentLight,
        Fade = moderno and 0.82 or 0, Radius = 10,
    })
    btnInfo.ZIndex = 5
    SatUI:Register(btnInfo, "BackgroundColor3", "AccentLight")

    local lblSigno = Utils.Text({
        ParentRef = btnInfo, Text = "?",
        Alignment = Enum.TextXAlignment.Center,
        Source = Enum.Font.GothamBold, Size = moderno and 11 or 12,
        Color = moderno and Theme.AccentLight or Theme.TextDark,
    })
    SatUI:Register(lblSigno, "TextColor3", moderno and "AccentLight" or "TextDark")
    if moderno then
        -- With mouse  enciende a little to the pass the cursor. In touch not there is
        -- hover, by that the "?" never  hides of the everything.
        btnInfo.MouseEnter:Connect(function() Utils.Tween(btnInfo, {BackgroundTransparency = 0.6}, SatUI.Motion.Hover) end)
        btnInfo.MouseLeave:Connect(function() Utils.Tween(btnInfo, {BackgroundTransparency = 0.82}, SatUI.Motion.Hover) end)
    end

    btnInfo.MouseButton1Click:Connect(function()
        mostrarTooltipEn(btnInfo, textoAyuda)
    end)

    return btnInfo
end

-- Atajo for rows with label of text.
-- 'lblInstancia' is optional: if  happens the instance real of the
-- TextLabel, the "?"  reposiciona only each time that the text changes
-- of size (e.g.. to the mover the slider "Size of the text general" in the
-- tab Builtin). Without this, the position of the "?" quedaba fixed
-- calculada a alone time with the size of letra ORIGINAL, and when the
-- user agrandaba the text after, the label  it comia by on top.
local function agregarTooltipTexto(fila, textoLabel, textoAyuda, lblInstancia, offsetDerecho)
    if not textoAyuda then return end
    -- The "?" not  posiciona according to the width of the TEXT: medir and reaccionar leaves
    -- always a window of time where remains on top of palabras.
    --  posiciona according to the 'lbl.Size' that each control ALREADY declaro to the
    -- create its label -- that Size is fixed (e.g.. UDim2.new(1, -50, 1, 0)
    -- in crearCabecera), reservado to purpose for dejarle place to the
    -- content of the right (switch, value, buttons). The "?" 
    -- ancla just TO THE END of that space already reservado, without medir
    -- absolutamente nothing of the content of the text. As the hueco is
    -- fixed by design, the "?" not invade the switch/value of the right
    -- (already was outside of that space of antemano) and the scale of text
    -- not it moves (not depends of that). The unica excepcion is a control
    -- that changes the WIDTH of its label in alive (the value of the Label it
    -- achica when grows): the "?" accompanies that change of width.
    --
    -- Unique costo: the "?" remains to a distancia FIXED of the edge
    -- derecho of the label, not "stuck exactly after of the ultima
    -- letra". If the text is short, can remain with more aire to the
    -- right of the text. Is a compromiso deliberado: a space in
    -- white ocasional is a problem cosmetico menor comparado with the
    -- "?" tapando palabras of shape cronica.
    if not (lblInstancia and lblInstancia.Size) then
        -- Without lblInstancia not there is Size fixed of where anclarse -- cae to the
        -- behavior minimo (position fixed generica) in time of
        -- fallar in silencio.
        agregarTooltip(fila, UDim2.new(0, 160, 0, 8), textoAyuda)
        return
    end

    local TAM_INFO = 20
    local RESERVE  = TAM_INFO + 12
    local sx = lblInstancia.Size.X.Scale
    local ox = offsetDerecho or lblInstancia.Size.X.Offset
    local px = lblInstancia.Position.X.Offset
    lblInstancia.Size = UDim2.new(sx, ox - RESERVE - px,
        lblInstancia.Size.Y.Scale, lblInstancia.Size.Y.Offset)

    local xInfo = ox - TAM_INFO - 6
    local anchoInicialLabel = lblInstancia.Size.X.Offset
    local btnInfo = agregarTooltip(fila, UDim2.new(sx, xInfo, 0.5, 0), textoAyuda)
    btnInfo.AnchorPoint = Vector2.new(0, 0.5)

    local function centrarY()
        if not (btnInfo.Parent and lblInstancia.Parent and fila.Parent) then return end
        if lblInstancia.AbsoluteSize.Y <= 0 then return end
        local e = Utils.UIScaleFactor(fila)
        local cy = (lblInstancia.AbsolutePosition.Y - fila.AbsolutePosition.Y
            + lblInstancia.AbsoluteSize.Y / 2) / e
        -- The "?" accompanies to the edge derecho of the label if the control changes its
        -- width in alive (the value of the Label it achica when
        -- grows). Only mide the change of width: with the size initial gives
        -- exactly xInfo, and mover the label without change its width not it touches.
        local xActual = xInfo + (lblInstancia.Size.X.Offset - anchoInicialLabel)
        btnInfo.Position = UDim2.new(sx, xActual, 0, math.floor(cy + 0.5))
    end
    SatUI:RegisterConnection(lblInstancia:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        centrarY(); task.defer(centrarY)
    end))
    SatUI:RegisterConnection(fila:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        centrarY(); task.defer(centrarY)
    end))
    task.defer(centrarY)

    -- Keep presionado in ANY part of the row (not only in
    -- the "?") also shows the same tooltip. Works in paralelo
    -- to the click of the "?" -- not it replaces, and not interfiere with the
    -- click normal of Toggle/Button/etc: this only OBSERVA the input,
    -- never it bloquea nor it retrasa, thus that a click short still
    -- disparando the Toggle/Button to the instant as always.
    --
    --  saves the position where empezo the tap: if  movio more of
    -- THRESHOLD_MOVIMIENTO px before of that  cumpla the time of wait, 
    -- asume that is a scroll and NOT  shows the tooltip. Thus  distingue
    -- "keep quieto for pedir ayuda" of "estoy scrolleando".
    --
    -- Detalles that it hacen confiable in touch (before was failing to the keep
    -- the finger in the Label and otras rows):
    --  * Threshold of movimiento same as to the of Utils.ReliableClick (18px in
    --  touch, 10px with mouse): the finger never this 100% quieto and 10px
    --  in touch is only ~3mm.
    --  *  vigila the tap each 50ms during the wait, in time of mirar
    --  a alone time to the end: if the finger  moves of true  cancels
    --  to the instant (scroll), and if not, the tooltip appears just to the
    --  0.45s without depend of that InputEnded there is llegado to this row.
    --  * Second disparador: the event TouchLongPress of the own row.
    --  Only ABRE the tooltip (never it closes), thus that if the two
    --  disparadores coinciden not  anulan between if.
    fila.Active = true
    local UMBRAL_MOVIMIENTO = SatUI.Capabilities.IsTouch and 18 or 10 -- px
    local TIEMPO_MANTENER = 0.45
    local toqueActual = nil

    local function abrirSiNoEstaAbierto()
        if EventManager:HasActiveDrag() then return end
        if panelAyuda and panelAyuda.Visible and lblAyuda and lblAyuda.Text == textoAyuda then return end
        pcall(mostrarTooltipEn, fila, textoAyuda)
    end

    fila.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
        toqueActual = input
        local posInicial = Vector2.new(input.Position.X, input.Position.Y)
        local inicio = os.clock()
        task.spawn(function()
            while toqueActual == input do
                if not (fila and fila.Parent) then return end
                if input.UserInputState == Enum.UserInputState.End then return end
                if EventManager:HasActiveDrag() then return end
                local pos = Vector2.new(input.Position.X, input.Position.Y)
                if (pos - posInicial).Magnitude > UMBRAL_MOVIMIENTO then
                    return --  movio: era a scroll, not a "keep quieto"
                end
                if os.clock() - inicio >= TIEMPO_MANTENER then
                    toqueActual = nil
                    abrirSiNoEstaAbierto()
                    return
                end
                task.wait(0.05)
            end
        end)
    end)
    fila.InputEnded:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
        toqueActual = nil
    end)
    pcall(function()
        fila.TouchLongPress:Connect(function(_, estado)
            if estado == Enum.UserInputState.Begin then abrirSiNoEstaAbierto() end
        end)
    end)

    -- Without recalculos: the position of btnInfo is UDim2.new(1, posXBoton, 0, 8),
    -- fixed relativa to the WIDTH OF ROW (Scale=1), not to the text. If the row
    -- changes of width, Roblox reubica the "?" only (as any
    -- elemento anclado by Scale); not depends of the content nor size
    -- of the text, thus that not does missing escuchar TextBounds/TextSize/
    -- Absolutesize of the label never more.

    return btnInfo
end

-- ══════════════════════════════════════════════════════════════
--  SEARCH BOX GLOBAL
-- ══════════════════════════════════════════════════════════════
local indiceBusqueda = {}

-- ══════════════════════════════════════════════════════════════
--  LOG OF SECTIONS COLAPSABLES
-- ══════════════════════════════════════════════════════════════
-- Every Tab:CreateSection adds here a input with its frame, its
-- container of controls, the flecha of the header (if is colapsable),
-- and metodos for change its state. The search box (filtrarBusqueda)
-- recorre this list for forzar expansion while there is busqueda
-- active and restore the state previo when  cleans.
--  vacia in the mismos colon where  vacian indiceBusqueda /
-- registroVisibilidad: CreateWindow, Window:Destroy, and the handler
-- of the button "Delete" of the dialogo of confirmacion.
local seccionesRegistradas = {}

-- ══════════════════════════════════════════════════════════════
--  LABELS AUTO-ACTUALIZABLES (log global)
-- ══════════════════════════════════════════════════════════════
-- Every Label creado with Every > 0 and Refresh(fn)  registers here.
-- Key weak (__mode = "k"): if the label  destroys (window
-- cerrada o recreada),  libera only of the log without that there is
-- that limpiarlo to by hand. A only loop global (see more below) itera
-- this table and fires the actualizaciones that correspondan according to
-- the timestamp of each input -- NEVER a thread by label, that
-- would be a desastre with several labels to the time.
local _labelsAutoActualizables = setmetatable({}, {__mode = "k"})

-- A only loop for ALL the labels auto-actualizables.  conecta
-- a time to nivel of module and never  disconnects (not depends of
-- window active); itera the table weak -- if not there is labels vivos,
-- the costo by Heartbeat is a iteration empty, despreciable.
--
-- Every input  jumps until that happens its own 'each' (saved
-- as 'proxima' timestamp). That gives the granularidad exacta that asked
-- each Label without have that create a RunService by label.
--
-- pcall by callback: if the 'Refresh' of the developer tira error,
--  loguea and  still with the rest (same criterio that the rest
-- of the library for callbacks of the developer).
--
if type(_G.SatUI_ModuleConnections) == "table" then
    for _, c in ipairs(_G.SatUI_ModuleConnections) do
        pcall(function() c:Disconnect() end)
    end
end
_G.SatUI_ModuleConnections = {}

local conexionHeartbeatLabels
local function iniciarHeartbeatLabels()
    if conexionHeartbeatLabels and conexionHeartbeatLabels.Connected then return end
    conexionHeartbeatLabels = RunService.Heartbeat:Connect(function()
        local ahora = os.clock()
        for entrada, config in pairs(_labelsAutoActualizables) do
            if not (entrada and entrada.Parent) then
                -- Label destruido:  quita the input for release its closures
                -- (referencian to the label and evitan that the key debil  libere).
                _labelsAutoActualizables[entrada] = nil
            elseif ahora >= config.proxima then
                config.proxima = ahora + config.cada
                local ok, nuevo = pcall(config.fn)
                if ok and nuevo ~= nil then
                    pcall(config.aplicar, nuevo)
                elseif not ok then
                    SatUI:_LogError("Label auto-update ('" .. tostring(config.flag) .. "')", nuevo)
                end
            end
        end
    end)
    registrarConexionModulo("SatUI_ModuleConnections", conexionHeartbeatLabels)
end
iniciarHeartbeatLabels()

-- ── LIBERACION OF CONNECTIONS OF MODULE ──────────────────────────
-- The connections of engine that the library creates a alone time to the cargarse
-- (viewport, drag, auto-actualizacion of Labels)  sueltan when the
-- ultima window  closes of shape definitiva, for not leave escuchando
-- each movimiento of mouse and each frame without none interface open. If
-- after  calls CreateWindow of new,  vuelven to enganchar solas.
-- The connections to SatUI.Events (senales propias, without costo of engine)
-- not  tocan: keep being the mismas to the reabrir.
local _moduloLiberado = false

local function liberarConexionesModulo()
    -- Only  sueltan the connections that THIS load of the file creo.
    for _, entrada in ipairs(conexionesModuloPropias) do
        pcall(function() if entrada.conexion.Connected then entrada.conexion:Disconnect() end end)
        local lista = _G[entrada.slot]
        if type(lista) == "table" then
            local idx = table.find(lista, entrada.conexion)
            if idx then table.remove(lista, idx) end
        end
    end
    conexionesModuloPropias = {}
    conexionHeartbeatLabels = nil
    EventManager._activo = nil
    EventManager._alFinalizar = nil
    _moduloLiberado = true
end

local function reiniciarConexionesModulo()
    if not _moduloLiberado then return end
    _moduloLiberado = false
    iniciarConexionesCapacidades(true)
    iniciarConexionesEventManager(true)
    iniciarHeartbeatLabels()
end

-- ══════════════════════════════════════════════════════════════
--  VISIBILIDAD CONDICIONAL BETWEEN CONTROLS (VisibleSi)
-- ══════════════════════════════════════════════════════════════
-- Allows ocultar/show the ROW of a control according to the value of
-- OTHER flag, without that the developer has that llamar Set() to by hand each
-- time that changes the control of the that depends. Example tipico (the that
-- motiva this): show "Distancia"/"Priority" only when "AutoFarm"
-- this active.
--
--  Section:Slider({
--  Text = "Distancia",
--  VisibleSi = function() return SatUI.Flags.AutoFarm == true end,
--  })
--
--  re-evalua each time that ANY flag changes (enganchado to
-- SatUI.Events.FlagCambiada of purpose, not only the flag puntual of
-- the that depends) -- evaluar some few functions booleanas in each
-- change of flag is insignificante in costo, and thus  avoids have that
-- declarar of that flag depends each control by separate.
--
-- Key debil (__mode = "k"): if the row  destroys (window cerrada
-- o recreada) and nothing more the reference, Lua can recolectarla alone without
-- that there is that limpiar this log to by hand in each reset of window.
local registroVisibilidad = setmetatable({}, {__mode = "k"}) -- [row] = funcionCondicion

local function cumpleVisibilidadCondicional(fila)
    local condicion = registroVisibilidad[fila]
    if not condicion then return true end
    local ok, resultado = pcall(condicion)
    if not ok then
        SatUI:_LogError("VisibleSi", resultado)
        return true -- if the condition of the developer tira error,  prefiere SHOW the control before that esconderlo without explicacion
    end
    return resultado and true or false
end

local function registrarVisibilidadCondicional(fila, visibleSi)
    if type(visibleSi) ~= "function" or not fila then return end
    registroVisibilidad[fila] = visibleSi
    fila.Visible = cumpleVisibilidadCondicional(fila)
end

-- BloqueadoSi: same as that VisibleSi but bloquea the control (Lock/Unlock)
-- in time of ocultarlo.  evalua to the create the control and each time that changes
-- a Flag. Only desbloquea it that ella same bloqueo: a control with
-- Locked = true of nacimiento not  desbloquea because the condition sea falsa.
local registroBloqueo = setmetatable({}, {__mode = "k"}) -- [elem] = { condition, reason, porMi }

local function evaluarBloqueoCondicional(elem, datos)
    local ok, resultado = pcall(datos.condicion)
    if not ok then
        SatUI:_LogError("BloqueadoSi", resultado)
        resultado = false -- if the condition fails,  prefiere NOT bloquear
    end
    if resultado and not datos.porMi then
        -- If the control ALREADY was bloqueado by other via (Locked = true,
        -- o a Lock() of the script), not  remains with that bloqueo: thus not it
        -- suelta when the condition deje of cumplirse.
        if elem.IsLocked and elem.IsLocked() then return end
        datos.porMi = true
        if elem.Lock then elem.Lock(datos.motivo) end
    elseif not resultado and datos.porMi then
        datos.porMi = false
        if elem.Unlock then elem.Unlock() end
    end
end

local function registrarBloqueoCondicional(elem, condicion, motivo)
    if type(condicion) ~= "function" or type(elem) ~= "table" then return end
    local datos = { condicion = condicion, motivo = motivo, porMi = false }
    registroBloqueo[elem] = datos
    evaluarBloqueoCondicional(elem, datos)
end

local function reevaluarVisibilidadCondicional()
    for fila, _ in pairs(registroVisibilidad) do
        if fila and fila.Parent then
            fila.Visible = cumpleVisibilidadCondicional(fila)
        end
    end
    for elem, datos in pairs(registroBloqueo) do
        local fila = rawget(elem, "Row")
        if fila and fila.Parent then evaluarBloqueoCondicional(elem, datos) end
    end
end

table.insert(_G.SatUI_ModuleConnections, SatUI.Events.FlagCambiada:Connect(reevaluarVisibilidadCondicional))

do
    local ACCENTS = {
        ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
        ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "n",
    }
    function Utils.NormalizeSearch(texto)
        return (tostring(texto or ""):gsub("\195[\128-\191]", ACCENTS)):lower()
    end
end

local function registrarBuscable(fila, texto, visibleSi)
    table.insert(indiceBusqueda, {fila = fila, texto = Utils.NormalizeSearch(texto)})
    registrarVisibilidadCondicional(fila, visibleSi)
end

-- ══════════════════════════════════════════════════════════════
--  NOTIFICATIONS
-- ══════════════════════════════════════════════════════════════
local contenedorNotif

local function crearContenedorNotif(padreGui)
    if contenedorNotif and contenedorNotif.Parent then return end
    contenedorNotif = Utils.Frame({
        ParentRef = padreGui, Fade = 1,
        Size = UDim2.new(0, 260, 0, 0),
        Pos = UDim2.new(1, -270, 0, 10),
        Radius = false,
    })
    contenedorNotif.Name = "SatUI_Notifications"
    contenedorNotif.AutomaticSize = Enum.AutomaticSize.Y
    contenedorNotif.ZIndex = 500
    contenedorNotif.Active = false

    local layout = Instance.new("UIListLayout")
    layout.Padding           = UDim.new(0, 0)
    layout.SortOrder         = Enum.SortOrder.LayoutOrder
    layout.VerticalAlignment = Enum.VerticalAlignment.Top
    layout.Parent = contenedorNotif
end

-- Tope of notifications simultaneas. If a script fires many
-- notifications seguidas (e.g.. a loop detectando errors), the rest
--  saves in a queue and goes apareciendo to medida that the anteriores
--  cierran, in time of saturar the screen.
local MAX_NOTIF_SIMULTANEAS = 4
local colaNotif   = {}
local _avisoColaNotifLlena = false -- the aviso of queue llena exits a alone time
-- Tarjetas visibles that  can update by Id: [Id] = { vigente, update }
local notifPorId = {}
local notifActivas = 0

-- Colors of accent according to 'Kind' (Propuesta 12). Without Kind, o with
-- Kind="Info",  mantiene the behavior of always (accent of the
-- theme, reactivo to ThemeManager). With a Kind especifico the color
-- remains fixed to that semantico -- not tendria sense that a error 
-- vuelva green only because cambiaste of theme while was in screen.
local COLORES_TIPO_NOTIF = {
    Success = Color3.fromRGB(46, 204, 113),
    Warning = Color3.fromRGB(241, 196, 15),
    Error   = Color3.fromRGB(231, 76, 60),
}

local CLAVE_TEMA_TIPO_NOTIF = { Success = "Achieved", Warning = "Notice", Error = "Danger" }

local function mostrarTarjetaNotif(config)
    notifActivas = notifActivas + 1

    local colorAcento  = COLORES_TIPO_NOTIF[config.Kind]
    local claveTipo    = CLAVE_TEMA_TIPO_NOTIF[config.Kind]
    if claveTipo and Theme[claveTipo] then colorAcento = Theme[claveTipo] end
    local esTipoFijo   = colorAcento ~= nil
    colorAcento = colorAcento or Theme.Accent

    local hueco = Utils.Frame({
        ParentRef = contenedorNotif, Size = UDim2.new(1, 0, 0, 0),
        Fade = 1, Radius = false,
    })
    hueco.AutomaticSize = Enum.AutomaticSize.Y
    local rellenoHueco = Instance.new("UIPadding")
    rellenoHueco.PaddingBottom = UDim.new(0, 6)
    rellenoHueco.Parent = hueco

    local tarjeta = Utils.Frame({
        ParentRef = hueco, Color = Theme.Panel,
        Size = UDim2.new(1, 0, 0, 0), Radius = 8,
        Edge = true, ColorBorde = colorAcento, EdgeFade = 0.3,
        -- If the Kind fixed a color semantico (Warning/Error/Success),
        -- not  registers against the theme --  remains in that color fixed
        -- while the card this in screen.
        ThemeEdgeKey = (not esTipoFijo) and "Accent" or nil,
    })
    if SatUI._estiloPremium then
        local borde = tarjeta:FindFirstChildOfClass("UIStroke")
        if borde then
            borde.Thickness, borde.Transparency = 1.5, 0
            local luz = Instance.new("UIGradient")
            luz.Rotation = 60
            luz.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0),
                NumberSequenceKeypoint.new(0.5, 0.75),
                NumberSequenceKeypoint.new(1, 0.15),
            })
            luz.Parent = borde
        end
    end
    tarjeta.AutomaticSize    = Enum.AutomaticSize.Y
    tarjeta.ClipsDescendants = true
    tarjeta.Active           = false -- not bloquea the tap of it that there is behind
    SatUI:Register(tarjeta, "BackgroundColor3", "Panel")

    -- Gradient diagonal very sutil: the color of type (Success/Warning/
    -- Error) o the accent of the theme, tintando the background in the corner
    -- superior-izquierda to the 8%, desvaneciendose toward Panel. Does that
    -- the notif "pertenezca" visualmente to its type without be agresivo.
    local gradNotif = Instance.new("UIGradient")
    gradNotif.Rotation = 135
    gradNotif.Color = ColorSequence.new(
        Theme.Panel:Lerp(colorAcento, 0.08),
        Theme.Panel
    )
    gradNotif.Parent = tarjeta
    -- Not  registers against the theme: if the type is fixed (Success/
    -- Warning/Error) the color not must change with the theme, and if not
    -- it is,  recalculated to the create the card of all formas.

    -- Scale 1 from the first cuadro: the card enters already to its size end
    -- (only  desliza) and not grows nor  "acomoda" to the finish the input. 
    -- uses in the salida (achique) and as base of the rebote to the tocarla.
    local escalaTarjeta = Instance.new("UIScale")
    escalaTarjeta.Scale = 1
    escalaTarjeta.Parent = tarjeta

    -- Franja of accent (3 px) and 6 px of aire until the text, that starts in x = 9.
    -- Does of bar of progreso:  goes consumiendo during
    -- the duracion of the notification (a bar inferior posicionada to by hand
    -- alteraria the height of the card, that is AutomaticSize and has padding).
    local franjaAcento = Utils.Frame({ParentRef = tarjeta, Size = UDim2.new(0, 3, 1, 0), Color = colorAcento, Radius = false})

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft,  pad.PaddingRight  = UDim.new(0, 12), UDim.new(0, 10)
    pad.PaddingTop,   pad.PaddingBottom = UDim.new(0, 8),  UDim.new(0, 8)
    pad.Parent = tarjeta

    local lblTituloNotif = Utils.Text({
        ParentRef = tarjeta, Text = config.Title or "Notification",
        Size = UDim2.new(1, -9, 0, 16), Pos = UDim2.new(0, 9, 0, 0),
        Source = Enum.Font.GothamBold, Size = 12, Color = Theme.Highlight,
    })

    local lblTexto = Utils.Text({
        ParentRef = tarjeta, Text = config.Text or "",
        Size = UDim2.new(1, -9, 0, 0), Pos = UDim2.new(0, 9, 0, 16),
        Size = 11, Adjust = true, Color = Theme.Text,
    })
    lblTexto.AutomaticSize = Enum.AutomaticSize.Y

    -- Input: only deslizamiento, to size end
    tarjeta.Position = UDim2.new(1.2, 0, 0, 0)
    Utils.Tween(tarjeta, {Position = UDim2.new(0, 0, 0, 0)}, SatUI.Motion.Modal, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)

    local tarjetaCerrada = false
    local entradaId -- log by Id ( llena more below if the notification brings Id)
    local function cerrarTarjeta()
        if not (tarjeta and tarjeta.Parent) or tarjetaCerrada then return end
        tarjetaCerrada = true
        -- Salida: deslizamiento + achique fast, more seco that the input
        local t = Utils.Tween(tarjeta, {Position = UDim2.new(1.2, 0, 0, 0)}, SatUI.Motion.Page, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)
        Utils.Tween(escalaTarjeta, {Scale = 0.85}, SatUI.Motion.Page, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)
        t.Completed:Connect(function()
            local altoHueco = hueco.AbsoluteSize.Y
            hueco.AutomaticSize = Enum.AutomaticSize.None
            hueco.Size = UDim2.new(1, 0, 0, altoHueco)
            local colapso = Utils.Tween(hueco, {Size = UDim2.new(1, 0, 0, 0)}, SatUI.Motion.Page, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
            local function terminar()
                local okDestruir, errDestruir = pcall(function() hueco:Destroy() end)
                if not okDestruir then SatUI:_LogError("Notificaciones (destruir tarjeta)", errDestruir) end

                notifActivas = math.max(0, notifActivas - 1)
                if config.Id ~= nil and notifPorId[config.Id] == entradaId then notifPorId[config.Id] = nil end
                local siguiente = table.remove(colaNotif, 1)
                if siguiente then
                    local okSig, errSig = pcall(mostrarTarjetaNotif, siguiente)
                    if not okSig then SatUI:_LogError("Notificaciones (siguiente en cola)", errSig) end
                end
            end
            if colapso then colapso.Completed:Connect(terminar) else terminar() end
        end)
    end

    if config.Persistente or type(config.AlClick) == "function" then
        -- Not  autocierra by time --  adds a button invisible
        -- that covers all the card for to be able descartarla with a click
        -- when the user already the vio.  does ONLY in this case (and not
        -- for all the notifications) for not change the
        -- behavior of "Active = false" of the normales, that to
        -- purpose dejan pass the click to it that there is detras.
        local botonCerrar = Instance.new("TextButton")
        botonCerrar.BackgroundTransparency = 1
        botonCerrar.Text     = ""
        botonCerrar.Size     = UDim2.new(1, 0, 1, 0)
        botonCerrar.ZIndex   = tarjeta.ZIndex + 1
        botonCerrar.Parent   = tarjeta
        -- Feedback visible before of irse: pop of scale + the edge 
        -- enciende, and just after exits. If the click arrives while the
        -- card still this entrando,  closes direct (the pop
        -- pisaria the animation of input).
        local cerrando = false
        local entradaTerminada = false
        task.delay(SatUI.Motion.Modal, function() entradaTerminada = true end)
        botonCerrar.MouseButton1Click:Connect(function()
            if cerrando then return end
            cerrando = true
            if type(config.AlClick) == "function" then
                ejecutarConFallback(config.AlClick, config.Title or "Notification")
            end
            if entradaTerminada and tarjeta.Parent then
                Utils.ClickFeedback(tarjeta) -- reusa escalaTarjeta (unique Uiscale of the card)
                local borde = tarjeta:FindFirstChildOfClass("UIStroke")
                if borde then Utils.Tween(borde, {Transparency = 0}, SatUI.Motion.FlashIn) end
                task.delay(SatUI.Motion.Press, cerrarTarjeta)
            else
                cerrarTarjeta()
            end
        end)
    end

    -- Temporizador of the notifications that  autocierran.  can
    -- reiniciar (actualizacion by Id) and, with the style modern and mouse,
    -- pausar while the cursor this on top. A "number of generacion"
    -- invalida the task.delay viejos in time of cancelarlos.
    local generacionTimer, tweenFranja = 0, nil
    local duracionTotal, restante, inicioTimer, pausada = 0, 0, 0, false
    local function programarCierre(segundos)
        generacionTimer = generacionTimer + 1
        local mia = generacionTimer
        task.delay(segundos, function()
            if generacionTimer == mia and not pausada then cerrarTarjeta() end
        end)
    end
    local function correrFranja(segundos, desdeFraccion)
        if tweenFranja then pcall(function() tweenFranja:Cancel() end) end
        franjaAcento.Size = UDim2.new(0, 3, desdeFraccion or 1, 0)
        tweenFranja = Utils.Tween(franjaAcento, {Size = UDim2.new(0, 3, 0, 0)}, segundos, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
    end
    local function iniciarTimer(segundos)
        duracionTotal, restante, inicioTimer = segundos, segundos, os.clock()
        if pausada then
            -- The cursor still on top: remains in pausa with the time complete.
            if tweenFranja then pcall(function() tweenFranja:Cancel() end) end
            franjaAcento.Size = UDim2.new(0, 3, 1, 0)
            generacionTimer = generacionTimer + 1
        else
            correrFranja(segundos, 1)
            programarCierre(segundos)
        end
    end
    if not config.Persistente then
        iniciarTimer(config.Duration or 4)
        -- Pausa to the pass the cursor: only style modern and with mouse (in touch
        -- not there is hover, and the card not must remain fixed by a tap released).
        if SatUI._estiloModerno and not SatUI.Capabilities.IsTouch then
            tarjeta.MouseEnter:Connect(function()
                if pausada or tarjetaCerrada then return end
                pausada = true
                restante = math.max(0.3, restante - (os.clock() - inicioTimer))
                generacionTimer = generacionTimer + 1
                if tweenFranja then pcall(function() tweenFranja:Cancel() end) end
                franjaAcento.Size = UDim2.new(0, 3, math.clamp(restante / math.max(duracionTotal, 0.1), 0, 1), 0)
            end)
            tarjeta.MouseLeave:Connect(function()
                if not pausada or tarjetaCerrada then return end
                pausada = false
                inicioTimer = os.clock()
                correrFranja(restante, math.clamp(restante / math.max(duracionTotal, 0.1), 0, 1))
                programarCierre(restante)
            end)
        end
    end

    -- Id: if arrives other notification with the same Id while this card
    -- still visible,  updates this (text and temporizador) in time of
    -- apilar a new.
    if config.Id ~= nil then
        entradaId = {
            vigente = function() return not tarjetaCerrada and tarjeta.Parent ~= nil end,
            actualizar = function(nuevo)
                lblTituloNotif.Text = nuevo.Title or "Notification"
                lblTexto.Text = nuevo.Text or ""
                if not config.Persistente then iniciarTimer(nuevo.Duration or config.Duration or 4) end
                pcall(Utils.ClickFeedback, tarjeta)
            end,
        }
        notifPorId[config.Id] = entradaId
    end
end

-- ── Bloqueo and resaltado of controls ────────────────────────────
function Utils.WrapInstance(inst)
    local proxy = setmetatable({}, {
        __index = function(_, clave)
            local ok, valor = pcall(function() return inst[clave] end)
            if not ok then return nil end
            if type(valor) == "function" then
                return function(_, ...) return valor(inst, ...) end
            end
            return valor
        end,
        __newindex = function(_, clave, valor) inst[clave] = valor end,
    })
    rawset(proxy, "Inst", inst)
    return proxy
end

function Utils.AttachLock(elem, fila)
    local overlay, lblMotivo, insignia
    local bloqueado, motivo = false, nil
    local POS_INSIGNIA = UDim2.new(1, -8, 0.5, 0)
    local tokenSacudida = 0
    rawset(elem, "Row", fila)
    if rawget(elem, "Inst") == nil then rawset(elem, "Inst", fila) end
    local trazo, tokenResaltado = nil, 0

    local function sinSelf(a, b)
        if a == elem then return b end
        return a
    end

    local function refrescarTexto()
        if lblMotivo then
            lblMotivo.Text = "🔒 " .. (motivo and motivo ~= "" and motivo or "Bloqueado")
        end
    end

    local function asegurarOverlay()
        if overlay and overlay.Parent then return end
        overlay = Instance.new("TextButton")
        overlay.Name = "SatUI_Locked"
        overlay.Size = UDim2.new(1, 0, 1, 0)
        overlay.BackgroundColor3 = Theme.BackgroundDark
        overlay.BackgroundTransparency = 0.35
        overlay.BorderSizePixel = 0
        overlay.AutoButtonColor = false
        overlay.Text = ""
        overlay.ZIndex = 100
        overlay.Visible = false
        overlay.Parent = fila
        local esquina = fila:FindFirstChildOfClass("UICorner")
        if esquina then Utils.Corner(overlay, esquina.CornerRadius.Offset) end
        SatUI:Register(overlay, "BackgroundColor3", "BackgroundDark")
        insignia = Utils.Frame({
            ParentRef = overlay, Size = UDim2.new(0.55, -8, 0, 26),
            Pos = POS_INSIGNIA, Anchor = Vector2.new(1, 0.5),
            Color = Theme.Panel, Radius = 6,
        })
        insignia.ZIndex = 101
        SatUI:Register(insignia, "BackgroundColor3", "Panel")
        lblMotivo = Utils.Text({
            ParentRef = insignia, Text = "",
            Size = UDim2.new(1, -12, 1, 0), Pos = UDim2.new(0, 6, 0, 0),
            Alignment = Enum.TextXAlignment.Center, Size = 12, Truncate = true,
        })
        lblMotivo.ZIndex = 102

        -- Touch a control bloqueado: the insignia  sacude and destella in
        -- red ("not  can").  sacude the INSIGNIA and not the row: the row
        -- lives inside of a Uilistlayout that pisaria its Position in each
        -- recalculo; the insignia is hija of the overlay, that not has layout.
        Utils.ReliableClick(overlay, function()
            if not (insignia and insignia.Parent) then return end
            tokenSacudida = tokenSacudida + 1
            local mio = tokenSacudida
            Utils.FlashFeedback(insignia, false, Theme.Panel)
            task.spawn(function()
                for _, dx in ipairs({-3, 3, -3, 3, 0}) do
                    if tokenSacudida ~= mio or not (insignia and insignia.Parent) then return end
                    Utils.Tween(insignia, {
                        Position = UDim2.new(POS_INSIGNIA.X.Scale, POS_INSIGNIA.X.Offset + dx, POS_INSIGNIA.Y.Scale, POS_INSIGNIA.Y.Offset),
                    }, 0.05, SatUI.Motion.EaseSmooth, Enum.EasingDirection.InOut)
                    task.wait(0.05)
                end
            end)
        end, insignia)
    end

    -- Input animada of the bloqueo: the velo  desvanece and the insignia
    -- enters deslizando from the right with rebote. Only when the control
    -- already this in screen (a Locked = true of nacimiento remains direct).
    local function animarEntradaBloqueo()
        local transparenciaVelo = overlay.BackgroundTransparency
        local transparenciaInsignia = insignia.BackgroundTransparency
        local transparenciaTexto = lblMotivo.TextTransparency
        overlay.BackgroundTransparency = 1
        insignia.BackgroundTransparency = 1
        lblMotivo.TextTransparency = 1
        insignia.Position = UDim2.new(POS_INSIGNIA.X.Scale, POS_INSIGNIA.X.Offset + 24, POS_INSIGNIA.Y.Scale, POS_INSIGNIA.Y.Offset)
        Utils.Tween(overlay, {BackgroundTransparency = transparenciaVelo}, SatUI.Motion.Expand, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
        Utils.Tween(insignia, {BackgroundTransparency = transparenciaInsignia, Position = POS_INSIGNIA}, SatUI.Motion.Expand, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
        Utils.Tween(lblMotivo, {TextTransparency = transparenciaTexto}, SatUI.Motion.Expand, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
    end

    local function bloquear(nuevoMotivo, animar)
        local yaBloqueado = bloqueado
        motivo = nuevoMotivo
        asegurarOverlay()
        refrescarTexto()
        overlay.Visible = true
        bloqueado = true
        if animar and not yaBloqueado and fila.AbsoluteSize.X > 0 then
            animarEntradaBloqueo()
        end
    end

    rawset(elem, "Lock", function(a, b)
        bloquear(sinSelf(a, b), true)
    end)

    rawset(elem, "Unlock", function()
        local estabaBloqueado = bloqueado
        bloqueado = false
        -- The velo real  hides ALREADY (IsLocked and overlay.Visible are
        -- inmediatos, same as that always). The desvanecimiento it does a
        -- copy temporal that not shape part of the control.
        if overlay then overlay.Visible = false end
        if estabaBloqueado and overlay and fila.Parent and fila.AbsoluteSize.X > 0 then
            local fantasma = Instance.new("Frame")
            fantasma.Name = "__SatUI_LockFade"
            fantasma.Size = UDim2.new(1, 0, 1, 0)
            fantasma.BackgroundColor3 = overlay.BackgroundColor3
            fantasma.BackgroundTransparency = overlay.BackgroundTransparency
            fantasma.BorderSizePixel = 0
            fantasma.Active = false
            fantasma.ZIndex = overlay.ZIndex
            local esquinaOverlay = overlay:FindFirstChildOfClass("UICorner")
            if esquinaOverlay then Utils.Corner(fantasma, esquinaOverlay.CornerRadius.Offset) end
            fantasma.Parent = fila
            Utils.Tween(fantasma, {BackgroundTransparency = 1}, SatUI.Motion.Expand, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)
            task.delay(SatUI.Motion.Expand + 0.05, function()
                if fantasma.Parent then fantasma:Destroy() end
            end)
        end
    end)

    rawset(elem, "IsLocked", function() return bloqueado end)

    rawset(elem, "SetLockedTitle", function(a, b)
        motivo = sinSelf(a, b)
        refrescarTexto()
    end)

    rawset(elem, "Highlight", function(a, b)
        local opciones = sinSelf(a, b)
        local duracion = 2
        if type(opciones) == "number" then
            duracion = opciones
        elseif type(opciones) == "table" and type(opciones.Duration) == "number" then
            duracion = opciones.Duration
        end
        duracion = math.clamp(duracion, 0.5, 10)

        tokenResaltado = tokenResaltado + 1
        local mio = tokenResaltado
        if trazo then trazo:Destroy() end
        trazo = Instance.new("UIStroke")
        trazo.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        trazo.Thickness = 2
        trazo.Color = Theme.AccentLight
        trazo.Transparency = 1
        trazo.Parent = fila

        local pulsos = math.max(1, math.floor(duracion / 0.8))
        local propio = trazo
        if SatUI.Options.Animations == "ninguna" then
            propio.Transparency = 0
        else
            local tween = TweenService:Create(propio,
                TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, pulsos - 1, true),
                {Transparency = 0})
            tween:Play()
        end
        task.delay(duracion + 0.2, function()
            if propio.Parent then propio:Destroy() end
            if tokenResaltado == mio then trazo = nil end
        end)
    end)

    -- Bloqueo initial (Locked = true to the create the control): without animation.
    return function(nuevoMotivo) bloquear(nuevoMotivo, false) end
end

function Utils.WrapLockableControl(Section, contenedor, nombre)
    local original = Section[nombre]
    if type(original) ~= "function" then return end
    Section[nombre] = function(self, cfg)
        local previos = {}
        for _, hijo in ipairs(contenedor:GetChildren()) do previos[hijo] = true end
        local resultado = original(self, cfg)
        local fila
        for _, hijo in ipairs(contenedor:GetChildren()) do
            if not previos[hijo] and hijo:IsA("GuiObject")
                and (not fila or hijo.LayoutOrder > fila.LayoutOrder) then
                fila = hijo
            end
        end
        if not fila then return resultado end
        local elem = resultado
        if typeof(resultado) == "Instance" then elem = Utils.WrapInstance(resultado) end
        if type(elem) ~= "table" then return resultado end
        local bloquearInicial = Utils.AttachLock(elem, fila)
        if type(cfg) == "table" and cfg.Locked then bloquearInicial(cfg.LockedTitle or cfg.BloqueadoMotivo) end
        if type(cfg) == "table" and cfg.BloqueadoSi ~= nil then
            registrarBloqueoCondicional(elem, cfg.BloqueadoSi, cfg.BloqueadoMotivo or cfg.LockedTitle)
        end
        return elem
    end
end

function Utils.MergeInput(raiz, duracion, incluirRaiz, retraso)
    local objetivos = {}
    local function registrar(inst)
        if inst:IsA("GuiObject") then
            if inst.BackgroundTransparency < 0.99 then
                table.insert(objetivos, {inst, "BackgroundTransparency", inst.BackgroundTransparency})
            end
            if (inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox")) and inst.TextTransparency < 0.99 then
                table.insert(objetivos, {inst, "TextTransparency", inst.TextTransparency})
            end
            if (inst:IsA("ImageLabel") or inst:IsA("ImageButton")) and inst.ImageTransparency < 0.99 then
                table.insert(objetivos, {inst, "ImageTransparency", inst.ImageTransparency})
            end
        elseif inst:IsA("UIStroke") and inst.Transparency < 0.99 then
            table.insert(objetivos, {inst, "Transparency", inst.Transparency})
        end
    end
    if incluirRaiz then registrar(raiz) end
    for _, d in ipairs(raiz:GetDescendants()) do registrar(d) end
    for _, o in ipairs(objetivos) do o[1][o[2]] = 1 end
    local function iniciar()
        for _, o in ipairs(objetivos) do
            if o[1].Parent then
                Utils.Tween(o[1], {[o[2]] = o[3]}, duracion, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            end
        end
    end
    if retraso and retraso > 0 then task.delay(retraso, iniciar) else iniciar() end
end

-- ══════════════════════════════════════════════════════════════
--  EDGES WITH GRADIENT And ANIMATION (with the colors of the interface)
--  Utils.ApplyEdge(frame, spec) -> { Refresh(spec), Trace }
--
--  'spec' admite it same that a tag and besides colors of the THEME:
--  nil / false / "ninguno"  returns to the edge of always
--  "theme"  gradient Accent -> AccentLight (still to the theme)
--  "accent"  color liso Accent (still to the theme)
--  "edge"  the color of edge of the theme
--  "rainbow"  arcoiris animado
--  "info" | "success" | "warning" | "danger" | "neutral"  colors of the tag
--  Color3  color liso
--  { c1, c2, ... }  gradient of 2 o more; each c is a Color3, a key of the
--  theme ("Accent", "AccentLight", "Highlight"...) o a color
--  of the tag ("success"...). The claves of the theme keep to the theme.
--  { Color = <cualquiera of above>, Thickness2 = 2, Animate = true,
--  Speed = 4, Fade = 0 }  table of configuration
--  Animate gira the gradient (Speed = seconds by vuelta). With "rainbow" 
--  animates only, salvo Animate = false. The gradient  closes over if same to the
--  animarse, for that the vuelta not has costura.
--
--  Reusa the UIStroke that the frame already has (not  can apilar two edges) and
--  to it changes the key of theme; to the quitar the edge  restaura such which was.
-- ══════════════════════════════════════════════════════════════
local COLORES_SEMANTICOS = {
    info = Color3.fromRGB(70, 130, 210), warning = Color3.fromRGB(215, 160, 50),
    success = Color3.fromRGB(70, 170, 100), danger = Color3.fromRGB(190, 60, 60),
    neutral = Color3.fromRGB(95, 100, 110),
}
local COLORES_ARCOIRIS = {
    Color3.fromRGB(235, 70, 70), Color3.fromRGB(240, 150, 50), Color3.fromRGB(235, 210, 60),
    Color3.fromRGB(80, 200, 110), Color3.fromRGB(70, 150, 235), Color3.fromRGB(160, 90, 220),
}

local function resolverColorBorde(elemento)
    if typeof(elemento) == "Color3" then return elemento end
    if type(elemento) == "string" then
        return Theme[elemento] or COLORES_SEMANTICOS[elemento] or Theme.Accent
    end
    return Theme.Accent
end

function Utils.ApplyEdge(marco, spec)
    local trazo = marco:FindFirstChildOfClass("UIStroke")
    if not trazo then
        trazo = Instance.new("UIStroke")
        trazo.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        trazo.Thickness = 2
        trazo.Transparency = 1
        trazo.Color = Theme.Border
        trazo.Parent = marco
    end
    local grosorOriginal, transparenciaOriginal, colorOriginal = trazo.Thickness, trazo.Transparency, trazo.Color

    local function buscarEntrada()
        for _, e in ipairs(registroTema) do
            if e.instancia == trazo and e.propiedad == "Color" and not e.muerta then return e end
        end
        return nil
    end
    local entradaInicial = buscarEntrada()
    local claveOriginal = entradaInicial and entradaInicial.claveTema or nil

    local function fijarColorTrazo(clave)
        local entrada = buscarEntrada()
        if entrada then entrada.claveTema = clave else SatUI:Register(trazo, "Color", clave) end
        local valor = (type(clave) == "function") and clave() or Theme[clave]
        if typeof(valor) == "Color3" then trazo.Color = valor end
    end

    local gradiente, tween
    local function limpiar()
        if tween then tween:Cancel(); tween = nil end
        if gradiente then gradiente:Destroy(); gradiente = nil end
    end
    marco.Destroying:Connect(function() if tween then tween:Cancel() end end)

    local manejador = { Trace = trazo }

    function manejador.Refresh(nuevo)
        limpiar()

        if nuevo == nil or nuevo == false or nuevo == "ninguno" then
            fijarColorTrazo(claveOriginal or function() return colorOriginal end)
            trazo.Thickness = grosorOriginal
            trazo.Transparency = transparenciaOriginal
            return
        end

        local colorSpec, grosor, animar, velocidad, transparencia = nuevo, 2, nil, 4, 0
        if type(nuevo) == "table" and nuevo[1] == nil then
            colorSpec = nuevo.Color
            grosor = tonumber(nuevo.Thickness2) or 2
            animar = nuevo.Animate
            velocidad = tonumber(nuevo.Speed) or 4
            transparencia = tonumber(nuevo.Fade) or 0
        end
        if colorSpec == nil then colorSpec = "tema" end
        trazo.Thickness = math.clamp(grosor, 1, 8)
        trazo.Transparency = math.clamp(transparencia, 0, 1)

        local elementos = nil
        if colorSpec == "tema" then
            elementos = { "Accent", "AccentLight" }
        elseif colorSpec == "rainbow" then
            elementos = COLORES_ARCOIRIS
            if animar == nil then animar = true end
        elseif type(colorSpec) == "table" and #colorSpec >= 2 then
            elementos = colorSpec
        end

        if elementos then
            local cerrarBucle = (animar == true)
            local function construir()
                local n = #elementos
                local total = n + (cerrarBucle and 1 or 0)
                local puntos = {}
                for i = 1, total do
                    local e = elementos[((i - 1) % n) + 1]
                    table.insert(puntos, ColorSequenceKeypoint.new((i - 1) / (total - 1), resolverColorBorde(e)))
                end
                return ColorSequence.new(puntos)
            end
            gradiente = Instance.new("UIGradient")
            gradiente.Color = construir()
            gradiente.Parent = trazo
            SatUI:Register(gradiente, "Color", construir)
            -- The color of the trazo  MULTIPLICA with the of the gradient: goes in white.
            fijarColorTrazo(function() return Color3.new(1, 1, 1) end)
            if animar == true and SatUI.Options.Animations ~= "ninguna" then
                tween = TweenService:Create(
                    gradiente,
                    TweenInfo.new(math.max(0.5, velocidad), Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1),
                    {Rotation = 360}
                )
                tween:Play()
            end
            return
        end

        if colorSpec == "acento" then
            fijarColorTrazo("Accent")
        elseif colorSpec == "borde" then
            fijarColorTrazo("Border")
        elseif typeof(colorSpec) == "Color3" then
            local fijo = colorSpec
            fijarColorTrazo(function() return fijo end)
        elseif type(colorSpec) == "string" and (Theme[colorSpec] or COLORES_SEMANTICOS[colorSpec]) then
            fijarColorTrazo(function() return resolverColorBorde(colorSpec) end)
        else
            advertirDev("Edge", nil, "Color '" .. tostring(colorSpec) .. "' not recognized. Kept the normal edge.")
            fijarColorTrazo(claveOriginal or function() return colorOriginal end)
            trazo.Thickness = grosorOriginal
            trazo.Transparency = transparenciaOriginal
        end
    end

    if spec ~= nil then manejador.Refresh(spec) end
    return manejador
end

-- Anillo of foco for a box of text: a edge of accent that appears to the
-- enfocarla and  apaga to the salir. Before write in a field not tenia no
-- feedback of "this is the field active". The cajas of text of SatUI not
-- tienen no UIStroke own, thus that not there is choque with other edge.
function Utils.FocusRing(caja)
    local trazo = Instance.new("UIStroke")
    trazo.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    trazo.Thickness = 1.5
    trazo.Color = Theme.Accent
    trazo.Transparency = 1
    trazo.Parent = caja
    SatUI:Register(trazo, "Color", "Accent")
    SatUI:RegisterConnection(caja.Focused:Connect(function()
        Utils.Tween(trazo, {Transparency = 0.1}, SatUI.Motion.Hover)
    end))
    SatUI:RegisterConnection(caja.FocusLost:Connect(function()
        Utils.Tween(trazo, {Transparency = 1}, SatUI.Motion.Expand)
    end))
    return trazo
end

-- Animation of insercion for elementos that viven inside of a layout
-- (divisores): the frame GROWS from 0 in the eje indicado empujando
-- suavemente to its vecinos, while its children hacen fade. Only for
-- elementos NUEVOS (MergeInput reads the transparencia current as
-- objetivo, thus that not must llamarse to mitad of other animation).
function Utils.AnimateInsertion(marco, eje)
    if not (marco and marco.Parent) then return end
    local tamFinal = marco.Size
    local clipOriginal = marco.ClipsDescendants
    marco.ClipsDescendants = true
    if eje == "x" then
        marco.Size = UDim2.new(tamFinal.X.Scale, 0, tamFinal.Y.Scale, tamFinal.Y.Offset)
    else
        marco.Size = UDim2.new(tamFinal.X.Scale, tamFinal.X.Offset, tamFinal.Y.Scale, 0)
    end
    Utils.MergeInput(marco, SatUI.Motion.Expand, false)
    Utils.Tween(marco, {Size = tamFinal}, SatUI.Motion.Expand, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
    task.delay(SatUI.Motion.Expand + 0.05, function()
        if marco.Parent then
            marco.Size = tamFinal
            marco.ClipsDescendants = clipOriginal
        end
    end)
end

function Utils.ModalInput(fondo, card)
    -- The cuadro enters already to its size end: only  funde (the background oscuro and the
    -- content). Without scale animada not grows nor  "acomoda" to the finish.
    local transparenciaFondo = fondo.BackgroundTransparency
    fondo.BackgroundTransparency = 1
    Utils.MergeInput(card, SatUI.Motion.Modal, true)
    Utils.Tween(fondo, {BackgroundTransparency = transparenciaFondo}, SatUI.Motion.Expand, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
end

-- Precarga of icons (Options.PreloadIcons): the engine descarga each imagen
-- the first time that  dibuja, thus that to the bajar fast by a list the icons
-- aparecian tarde. The icons just creados  juntan and, in a only thread of
-- background,  piden to the engine in lotes chicos and without repetir the same asset.
do
    local cola, enCurso, precargados = {}, false, {}
    function Utils.QueueIconPreload(img)
        if SatUI.Options.PreloadIcons == false then return end
        cola[#cola + 1] = img
        if enCurso then return end
        enCurso = true
        SatUI:RegisterThread(task.spawn(function()
            task.wait(0.3) -- leaves finish of be created the interface
            while #cola > 0 do
                local lote = {}
                while #lote < 16 and #cola > 0 do
                    local candidato = table.remove(cola, 1)
                    local asset = candidato.Image
                    if candidato.Parent and asset ~= "" and not precargados[asset] then
                        precargados[asset] = true
                        lote[#lote + 1] = candidato
                    end
                end
                if #lote > 0 then
                    pcall(function() game:GetService("ContentProvider"):PreloadAsync(lote) end)
                end
                task.wait()
            end
            enCurso = false
        end))
    end
end

function Utils.IconImage(padre, asset, color, tamano, posicion, etiquetaRespaldo, textoRespaldo)
    -- A asset vacio o with id 0 never load: not  it asks to the engine (that it
    -- registraria as error in the console) and  uses direct the respaldo.
    local invalido = type(asset) == "string" and (asset == "" or asset:match("(%d+)%s*$") == "0")
    local img = Instance.new("ImageLabel")
    img.BackgroundTransparency = 1
    img.BorderSizePixel = 0
    img.Image = invalido and "" or asset
    img.ImageColor3 = color or Color3.new(1, 1, 1)
    img.ScaleType = Enum.ScaleType.Fit
    img.Size = UDim2.new(0, tamano, 0, tamano)
    img.AnchorPoint = Vector2.new(0.5, 0.5)
    img.Position = posicion
    img.Parent = padre
    if invalido then
        if etiquetaRespaldo and textoRespaldo then
            img.Visible = false
            pcall(function()
                if type(etiquetaRespaldo) == "function" then
                    etiquetaRespaldo(textoRespaldo)
                else
                    etiquetaRespaldo.Text = textoRespaldo
                end
            end)
        end
        return img
    end
    Utils.QueueIconPreload(img)
    if etiquetaRespaldo and textoRespaldo then
        task.spawn(function()
            pcall(function()
                game:GetService("ContentProvider"):PreloadAsync({img}, function(_, estado)
                    pcall(function()
                        if estado ~= Enum.AssetFetchStatus.Success and img.Parent then
                            img.Visible = false
                            if type(etiquetaRespaldo) == "function" then
                                etiquetaRespaldo(textoRespaldo)
                            else
                                etiquetaRespaldo.Text = textoRespaldo
                            end
                        end
                    end)
                end)
            end)
        end)
    end
    return img
end

-- ── Avisos for the developer to the create controls ─────────────────
-- All the controls pasan by the wrapper of WrapVisibleInMini
-- (more below), thus that there  revisan two cosas:
--  1) Flag repetida:  warns ALWAYS (a rawget by control). The control
--  new replaces to the previous in SatUI.Elements; the old still in
--  screen but already not  it can alcanzar with GetElement.
--  2) Claves desconocidas: only with SatUI.Options.DevMode (o DebugMode).
--  Compara against the claves of config that the own library reads. If
--  adds a key new to some control, sumarla to this list.
-- Controls that, without cfg.Flag, use its cfg.Text as Flag.
local CONTROLES = { Definition = {
    { nombre = "Button", bloqueable = true, mini = true, columnas = true, esquema = true, corto = { "Text" } },
    { nombre = "Toggle", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Default" } },
    { nombre = "Checkbox", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Default" } },
    { nombre = "Slider", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Min", "Max", "Default" } },
    { nombre = "RangeSlider", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Min", "Max", "Default" } },
    { nombre = "NumberStepper", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Min", "Max", "Default" } },
    { nombre = "Input", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Default" } },
    { nombre = "TagInput", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Default" } },
    { nombre = "Dropdown", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Options", "Default" } },
    { nombre = "RadioGroup", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Options", "Default" } },
    { nombre = "ColorPicker", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Default" } },
    { nombre = "Keybind", bloqueable = true, mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Default" } },
    { nombre = "Label", mini = true, columnas = true, esquema = true, corto = { "Text", "Val" } },
    { nombre = "Progress", mini = true, columnas = true, esquema = true, flagPorTexto = true, corto = { "Text", "Default" } },
    { nombre = "Paragraph", mini = true, columnas = true, esquema = true, corto = { "Title", "Content" } },
    { nombre = "Divider", mini = true, columnas = true, esquema = true },
    { nombre = "Image", mini = true, columnas = true, esquema = true },
    -- Group not enters in the esquema: that format not can expresar its buttons children.
    { nombre = "Group", mini = true, columnas = true },
    -- Build not is a control: only  admite inside of Columns.
    { nombre = "Build", columnas = true },
} }
CONTROLES.FlagPorTexto, CONTROLES.Bloqueables, CONTROLES.InMini = {}, {}, {}
CONTROLES.Columns, CONTROLES.Esquema, CONTROLES.Short = {}, {}, {}
for _, def in ipairs(CONTROLES.Definition) do
    if def.flagPorTexto then CONTROLES.FlagPorTexto[def.nombre] = true end
    if def.bloqueable then table.insert(CONTROLES.Bloqueables, def.nombre) end
    if def.mini then table.insert(CONTROLES.InMini, def.nombre) end
    if def.columnas then table.insert(CONTROLES.Columns, def.nombre) end
    if def.esquema then CONTROLES.Esquema[def.nombre] = true end
    if def.corto then CONTROLES.Short[def.nombre] = def.corto end
end

-- Shape corta of a control: Toggle("Text", false, callback) equivale to
-- Toggle({ Text = "Text", Default = false, Callback = callback }). The
-- functions  toman as Callback; the rest of values van in the orden of 'short' and a
-- nil ocupa its place (Slider("Vel", nil, 100) leaves Min by default and fixed Max).
function CONTROLES.AFormaLarga(nombreControl, texto, ...)
    local orden = CONTROLES.Short[nombreControl]
    local cfg = { [orden[1]] = texto }
    local posicion = 2
    for i = 1, select("#", ...) do
        local valor = select(i, ...)
        if type(valor) == "function" then
            cfg.Callback = valor
        elseif orden[posicion] then
            if valor ~= nil then cfg[orden[posicion]] = valor end
            posicion = posicion + 1
        end
    end
    return cfg
end
local CLAVES_CFG_CONOCIDAS = {}
for clave in ([[
    Refresh Adjust Alignment Height BoxHeight HitboxHeight HueHeight AlturaMaximaMini Width
    AnchoMinimo AnchorPoint Anchor Animate Aspecto Async AutoLoad AutoSave Edge
    DraggableEdges AcceptButton CancelButton Buttons Search Every Callback Checkbox
    Category ThemeEdgeKey Collapsible CollapsedByDefault Color ColorBorde ThemeColor
    WithModifiers Content Decimales Default Desactivar Description HandleDiameter
    Duration Escala MiniScale Style Row Flag Source EdgeThickness SavePosition Icon
    ImagenAlto ImagenEscala ImagenUrl Increment Inst Interact Locked LockedTitle
    Handle Max MaxChars MaxTags Min Mini MiniaturaUrl MinWidth Modo Modulos
    MostrarCancelar Multi DisplayName ConfigName GetMax GetMin HideCounter
    OnChange Options Order BoxOrder HueOrder Orientation PadHitboxX ParentRef
    Parent Pasos Persistente BuiltinTab Placeholder Folded Pos
    InitialPos Prefijo Prioridad Ratio Radius Truncate Regex RichText Spacing
    Size Subtitle Suffix Size TamanoMiniX MiniSizeY SizeX SizeY Key ToggleKey
    Text TextFade Kind Title Tooltip Fade EdgeFade Truncate
    Url Val MaxValue MinValue Variant Visible VisibleInMini VisibleSi ZIndex
    BloqueadoMotivo BloqueadoSi SoloAlSoltar NoSave Excluir Format Palette
    Support PlaceVersion AlActualizarse Counter
]]):gmatch("%S+") do CLAVES_CFG_CONOCIDAS[clave] = true end

local function distanciaEdicion(a, b)
    local la, lb = #a, #b
    if math.abs(la - lb) > 3 then return 99 end
    local previa = {}
    for j = 0, lb do previa[j] = j end
    for i = 1, la do
        local actual = { [0] = i }
        for j = 1, lb do
            local costo = (a:byte(i) == b:byte(j)) and 0 or 1
            actual[j] = math.min(previa[j] + 1, actual[j - 1] + 1, previa[j - 1] + costo)
        end
        previa = actual
    end
    return previa[lb]
end

local function sugerirClave(clave)
    -- Palabras largas toleran a error more (e.g.. 'Defaut' -> 'Default').
    local mejor, mejorDist = nil, (#clave >= 6) and 4 or 3
    local minuscula = clave:lower()
    for conocida in pairs(CLAVES_CFG_CONOCIDAS) do
        local d = (conocida:lower() == minuscula) and 0 or distanciaEdicion(minuscula, conocida:lower())
        if d < mejorDist or (d == mejorDist and mejor and conocida < mejor) then
            mejor, mejorDist = conocida, d
        end
    end
    return mejor
end

local function avisarClavesDesconocidas(nombreControl, cfg)
    for clave in pairs(cfg) do
        if type(clave) == "string" and not CLAVES_CFG_CONOCIDAS[clave] then
            local sugerida = sugerirClave(clave)
            advertirDev(nombreControl, cfg.Text or cfg.Flag,
                "clave desconocida '" .. clave .. "' (se ignora)"
                .. (sugerida and (": ¿quisiste decir '" .. sugerida .. "'?") or "."))
        end
    end
end

do
    local OPCIONES_VALIDAS = { DefaultWindowEdge = true }
    for clave in pairs(SatUI.Options) do OPCIONES_VALIDAS[clave] = true end
    setmetatable(SatUI.Options, {
        __newindex = function(tabla, clave, valor)
            if (tabla.DevMode == true or SatUI.DebugMode == true)
                and type(clave) == "string" and not OPCIONES_VALIDAS[clave] then
                local mejor, mejorDist = nil, 3
                for valida in pairs(OPCIONES_VALIDAS) do
                    local d = distanciaEdicion(clave:lower(), valida:lower())
                    if d < mejorDist then mejor, mejorDist = valida, d end
                end
                advertirDev("Options", clave, "unknown option"
                    .. (mejor and (": ¿quisiste decir '" .. mejor .. "'?") or "."))
            end
            rawset(tabla, clave, valor)
        end,
    })
end

local function emitirControlRegistrado(nombreControl, cfg)
    if type(cfg) ~= "table" then return end
    local flag = cfg.Flag
    if flag == nil and CONTROLES.FlagPorTexto[nombreControl] then flag = cfg.Text end
    SatUI.Events.RegisteredControl:Fire({ Kind = nombreControl, Flag = flag, Text = cfg.Text })
end

function Utils.WrapVisibleInMini(Section, contenedor, nombreControl)
    local original = Section[nombreControl]
    if type(original) ~= "function" then return end
    local envuelto
    envuelto = function(self, cfg, ...)
        if type(cfg) == "string" and CONTROLES.Short[nombreControl] then
            return envuelto(self, CONTROLES.AFormaLarga(nombreControl, cfg, ...))
        end
        if type(cfg) == "table" then
            -- The controls that guardan value use cfg.Flag and, if missing, its Text
            -- as Flag: two with the same Text and without Flag also chocan.
            local flagEfectiva, derivada = cfg.Flag, false
            if flagEfectiva == nil and CONTROLES.FlagPorTexto[nombreControl] and cfg.Text ~= nil then
                flagEfectiva, derivada = cfg.Text, true
            end
            if flagEfectiva ~= nil and rawget(SatUI.Elements, flagEfectiva) ~= nil then
                advertirDev(nombreControl, cfg.Text or flagEfectiva,
                    derivada
                        and ("este control no tiene Flag y usa su Text '" .. tostring(flagEfectiva) .. "' como Flag, pero otro control ya la usa: pasa una Flag propia a cada uno.")
                        or  ("la Flag '" .. tostring(flagEfectiva) .. "' ya la usa otro control: el anterior deja de ser accesible por GetElement."))
                --  libera the input for that the control new  registre of
                -- true (with its value by default and its Set normalizado) in time
                -- of pisar the table without pass by the log.
                rawset(SatUI.Elements, flagEfectiva, nil)
            end
            if cfg.NoSave == true and flagEfectiva ~= nil then _flagsNoPersistir[flagEfectiva] = true end
            if SatUI.Options.DevMode == true or SatUI.DebugMode == true then
                avisarClavesDesconocidas(nombreControl, cfg)
            end
        end
        if not (SatUI._layoutCompacto and type(cfg) == "table" and cfg.VisibleInMini == false) then
            local resultado = original(self, cfg, ...)
            emitirControlRegistrado(nombreControl, cfg)
            return resultado
        end
        local previos = {}
        for _, hijo in ipairs(contenedor:GetChildren()) do previos[hijo] = true end
        local resultado = original(self, cfg, ...)
        for _, hijo in ipairs(contenedor:GetChildren()) do
            if not previos[hijo] and hijo:IsA("GuiObject") then
                registrarVisibilidadCondicional(hijo, function() return not SatUI._modoMini end)
            end
        end
        emitirControlRegistrado(nombreControl, cfg)
        return resultado
    end
    Section[nombreControl] = envuelto
end

function Utils.IconOverShapes(nombre, padre, formas, color, tamano, claveTema, estaVisible)
    if SatUI.Options.CustomIcons ~= true then return nil end
    local asset = Utils.ResolveIcon("@" .. nombre)
    if not asset then return nil end
    local img = Utils.IconImage(padre, asset, color, tamano, UDim2.new(0.5, 0, 0.5, 0))
    img.ImageTransparency = 1
    if claveTema then SatUI:Register(img, "ImageColor3", claveTema) end
    task.spawn(function()
        pcall(function()
            game:GetService("ContentProvider"):PreloadAsync({img}, function(_, estado)
                pcall(function()
                    if estado == Enum.AssetFetchStatus.Success and img.Parent then
                        img.ImageTransparency = (estaVisible == nil or estaVisible()) and 0 or 1
                        for _, forma in ipairs(formas) do forma.Visible = false end
                    end
                end)
            end)
        end)
    end)
    return img
end

function Utils.ResolveIcon(valor)
    if type(valor) ~= "string" or valor:sub(1, 1) ~= "@" then return nil end
    local entrada = SatUI.Icons[valor:sub(2)]
    local respaldo, color
    if type(entrada) == "table" then
        respaldo, color = entrada.Backup, entrada.Color
        entrada = entrada.Id
    end
    if type(entrada) == "number" then entrada = "rbxassetid://" .. tostring(math.floor(entrada)) end
    if type(entrada) ~= "string" or entrada == "" then return nil, respaldo, color end
    return entrada, respaldo, color
end

function Utils.AttachDescription(fila, padre, orden, texto, anchoZona)
    local panel = Utils.Frame({
        ParentRef = padre, Size = UDim2.new(1, 0, 0, 0),
        Color = Theme.Row, Order = orden, Radius = 8,
    })
    panel.AutomaticSize = Enum.AutomaticSize.Y
    panel.Visible = false
    SatUI:Register(panel, "BackgroundColor3", "Row")
    local relleno = Instance.new("UIPadding")
    relleno.PaddingTop, relleno.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8)
    relleno.PaddingLeft, relleno.PaddingRight = UDim.new(0, 28), UDim.new(0, 12)
    relleno.Parent = panel
    local lblDescripcion = Utils.Text({
        ParentRef = panel, Text = tostring(texto),
        Size = UDim2.new(1, 0, 0, 0), Pos = UDim2.new(0, 0, 0, 0),
        Adjust = true, Size = 11, Color = Theme.TextDark, ThemeColor = "TextDark",
    })
    lblDescripcion.AutomaticSize = Enum.AutomaticSize.Y

    local zona = Utils.BaseButton({
        ParentRef = fila, Size = anchoZona or UDim2.new(1, 0, 1, 0),
        Color = Theme.Row, Fade = 1, Radius = 8,
    })
    local flecha = Instance.new("ImageLabel")
    flecha.BackgroundTransparency = 1
    flecha.Image = "rbxassetid://83472139709682"
    flecha.ScaleType = Enum.ScaleType.Fit
    flecha.Size = UDim2.new(0, 10, 0, 10)
    flecha.AnchorPoint = Vector2.new(0.5, 0.5)
    flecha.Position = UDim2.new(0, 14, 0.5, 0)
    flecha.Rotation = -90
    flecha.Parent = fila
    SatUI:Register(flecha, "ImageColor3", "Text")

    Utils.ReliableClick(zona, function()
        panel.Visible = not panel.Visible
        Utils.Tween(flecha, {Rotation = panel.Visible and 0 or -90}, SatUI.Motion.Expand)
    end)
    return panel
end

-- ── History of changes (Undo / Redo) ───────────────────
SatUI._historial = { deshacer = {}, rehacer = {}, ultimos = {}, pausa = 0 }
local MAX_HISTORIAL = 50

local function avisarHistorial()
    local h = SatUI._historial
    SatUI.Events.HistoryChanged:Fire(#h.deshacer, #h.rehacer)
end

table.insert(_G.SatUI_ModuleConnections, SatUI.Events.FlagCambiada:Connect(function(flag, valor)
    local h = SatUI._historial
    local previo = h.ultimos[flag]
    h.ultimos[flag] = copiarDefecto(valor)
    if h.pausa > 0 or _flagsUI[flag] or _flagsNoPersistir[flag] then return end
    local elem = SatUI.Elements[flag]
    if previo == nil and elem then previo = elem._defecto end
    if previo == nil then return end
    if type(valor) ~= "table" and previo == valor then return end

    local ahora = os.clock()
    local ultima = h.deshacer[#h.deshacer]
    if ultima and #ultima.cambios == 1 and ultima.cambios[1].flag == flag and ahora - ultima.t < 0.6 then
        ultima.cambios[1].despues = copiarDefecto(valor)
        ultima.t = ahora
        if type(valor) ~= "table" and ultima.cambios[1].antes == valor then
            table.remove(h.deshacer)
        end
    elseif ultima and ahora - ultima.t < 0.05 then
        table.insert(ultima.cambios, { flag = flag, antes = copiarDefecto(previo), despues = copiarDefecto(valor) })
        ultima.t = ahora
    else
        table.insert(h.deshacer, {
            t = ahora,
            cambios = { { flag = flag, antes = copiarDefecto(previo), despues = copiarDefecto(valor) } },
        })
        if #h.deshacer > MAX_HISTORIAL then table.remove(h.deshacer, 1) end
    end
    h.rehacer = {}
    avisarHistorial()
end))

local function aplicarCambiosHistorial(cambios, usarAntes, enReverso)
    local h = SatUI._historial
    h.pausa = h.pausa + 1
    local total = #cambios
    for i = 1, total do
        local c = cambios[enReverso and (total - i + 1) or i]
        local elem = SatUI.Elements[c.flag]
        if elem and type(elem.Set) == "function" then
            local fuente = c.despues
            if usarAntes then fuente = c.antes end
            local valor = copiarDefecto(fuente)
            pcall(elem.Set, valor, true)
            h.ultimos[c.flag] = copiarDefecto(valor)
        end
    end
    h.pausa = h.pausa - 1
end

function SatUI:Undo()
    local h = self._historial
    local entrada = table.remove(h.deshacer)
    if not entrada then return false end
    aplicarCambiosHistorial(entrada.cambios, true, true)
    table.insert(h.rehacer, entrada)
    avisarHistorial()
    return true, entrada
end

function SatUI:Redo()
    local h = self._historial
    local entrada = table.remove(h.rehacer)
    if not entrada then return false end
    aplicarCambiosHistorial(entrada.cambios, false, false)
    table.insert(h.deshacer, entrada)
    avisarHistorial()
    return true, entrada
end

function SatUI:CanUndo() return #self._historial.deshacer > 0 end
function SatUI:CanRedo() return #self._historial.rehacer > 0 end

function SatUI:GetHistory()
    return { Undo = #self._historial.deshacer, Redo = #self._historial.rehacer }
end

function SatUI:ClearHistory()
    local h = self._historial
    h.deshacer, h.rehacer, h.ultimos = {}, {}, {}
    for flag, elem in pairs(self.Elements) do
        if type(elem) == "table" and type(elem.Get) == "function" then
            local ok, valor = pcall(elem.Get)
            if ok and valor ~= nil then h.ultimos[flag] = copiarDefecto(valor) end
        end
    end
    avisarHistorial()
end

function SatUI:DescribeChange(entrada)
    if type(entrada) ~= "table" or not entrada.cambios or #entrada.cambios == 0 then return "" end
    local primero = entrada.cambios[1]
    local function texto(v)
        if type(v) == "table" then return "[tabla]" end
        return tostring(v)
    end
    local resumen = tostring(primero.flag) .. ": " .. texto(primero.antes) .. " -> " .. texto(primero.despues)
    if #entrada.cambios > 1 then resumen = resumen .. " (+" .. (#entrada.cambios - 1) .. ")" end
    return resumen
end

function SatUI:Confirm(cfg)
    cfg = cfg or {}
    local gui = self._guiConfirmar
    if not (gui and gui.Parent) then
        self:_LogError("Confirm", "no hay una ventana activa donde mostrar el modal")
        return nil
    end

    local botones = {}
    if type(cfg.Buttons) == "table" and #cfg.Buttons > 0 then
        for _, b in ipairs(cfg.Buttons) do table.insert(botones, clonarTabla(b)) end
    else
        if cfg.CancelButton then
            local b = clonarTabla(cfg.CancelButton)
            b.Text = b.Text or "Cancelar"
            b.Variant = b.Variant or "neutral"
            b.Cancelar = true
            table.insert(botones, b)
        end
        local aceptar = clonarTabla(cfg.AcceptButton or {})
        aceptar.Text = aceptar.Text or "Aceptar"
        aceptar.Variant = aceptar.Variant or "primary"
        table.insert(botones, aceptar)
    end

    -- A window emergente new replaces to the previous (without ejecutar its
    -- buttons). With Stack = true  mantienen the two.
    if not cfg.Stack and self._modalActivo and self._modalActivo.Parent then
        self._modalActivo:Destroy()
    end

    self._modalesAbiertos = (self._modalesAbiertos or 0) + 1
    local zBase = 500 + (self._modalesAbiertos - 1) * 10
    local tituloError = cfg.Title or "Confirm"

    local fondo = Utils.Frame({
        ParentRef = gui, Size = UDim2.new(1, 0, 1, 0),
        Color = Color3.new(0, 0, 0), Fade = 0.5, Radius = false,
    })
    fondo.ZIndex = zBase
    fondo.Active = true
    self._modalActivo = fondo

    local cerrado = false
    fondo.Destroying:Connect(function()
        if cerrado then return end
        cerrado = true
        self._modalesAbiertos = math.max(0, (self._modalesAbiertos or 1) - 1)
        for i = #registroTema, 1, -1 do
            local inst = registroTema[i].instancia
            if inst == fondo or inst:IsDescendantOf(fondo) then table.remove(registroTema, i) end
        end
        for i = #registroEscalaTexto, 1, -1 do
            local inst = registroEscalaTexto[i].instancia
            if inst == fondo or inst:IsDescendantOf(fondo) then table.remove(registroEscalaTexto, i) end
        end
        task.defer(function()
            local activa = _G.SatUI_ActiveInstance
            if not activa then return end
            for i = #activa.Connections, 1, -1 do
                if activa.Connections[i].Connected == false then table.remove(activa.Connections, i) end
            end
        end)
    end)

    -- 'Width' (240-480, default 300) and 'ColorBorde' (Color3): a edge of color
    -- own is more grueso and not still to the theme; without the, the edge is the of always.
    local anchoCard = math.clamp(tonumber(cfg.Width) or 300, 240, 480)
    local colorBordePropio = typeof(cfg.ColorBorde) == "Color3" and cfg.ColorBorde or nil
    local card = Utils.Frame({
        ParentRef = fondo, Size = UDim2.new(0, anchoCard, 0, 0),
        Pos = UDim2.new(0.5, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5),
        Color = Theme.Panel, Radius = 10,
        Edge = true, ColorBorde = colorBordePropio or Theme.Border,
        EdgeThickness = colorBordePropio and 2 or 1,
        ThemeEdgeKey = (not colorBordePropio) and "Border" or nil,
    })
    card.ZIndex = zBase + 1
    -- 'Edge' (same format that Window:SetBorder): gradient and/o
    -- animation in the edge of the modal. Has priority over 'ColorBorde'.
    if cfg.Edge ~= nil then Utils.ApplyEdge(card, cfg.Edge) end
    card.AutomaticSize = Enum.AutomaticSize.Y
    SatUI:Register(card, "BackgroundColor3", "Panel")

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 12)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = card

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 16), UDim.new(0, 16)
    pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 16), UDim.new(0, 16)
    pad.Parent = card

    local orden = 0
    if cfg.Icon then
        orden = orden + 1
        local textoIcono = tostring(cfg.Icon)
        local assetIcono, respaldoIcono, colorIconoModal
        if textoIcono:sub(1, 1) == "@" then
            assetIcono, respaldoIcono, colorIconoModal = Utils.ResolveIcon(textoIcono)
            textoIcono = assetIcono and "" or (respaldoIcono or "▪")
        end
        local lblIcono = Utils.Text({
            ParentRef = card, Text = textoIcono,
            Size = UDim2.new(1, 0, 0, 28), Order = orden,
            Alignment = Enum.TextXAlignment.Center, Size = 24,
        })
        lblIcono.ZIndex = zBase + 2
        if assetIcono then
            lblIcono.Size = UDim2.new(1, 0, 0, 50)
            local imgIcono = Utils.IconImage(lblIcono, assetIcono, colorIconoModal or Theme.Text, 44, UDim2.new(0.5, 0, 0.5, 0), lblIcono, respaldoIcono)
            imgIcono.ZIndex = zBase + 3
            if not colorIconoModal then SatUI:Register(imgIcono, "ImageColor3", "Text") end
        end
    end

    if cfg.Title then
        orden = orden + 1
        local lblTitulo = Utils.Text({
            ParentRef = card, Text = tostring(cfg.Title),
            Size = UDim2.new(1, 0, 0, 0), Order = orden,
            Source = Enum.Font.GothamBold, Size = 15, Adjust = true,
            Alignment = cfg.Icon and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left,
        })
        lblTitulo.AutomaticSize = Enum.AutomaticSize.Y
        lblTitulo.ZIndex = zBase + 2
    end

    if cfg.Content then
        orden = orden + 1
        local lblCuerpo = Utils.Text({
            ParentRef = card, Text = tostring(cfg.Content),
            Size = UDim2.new(1, 0, 0, 0), Order = orden,
            Adjust = true, Size = 12, TextFade = 0.15,
            Alignment = cfg.Icon and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left,
        })
        lblCuerpo.AutomaticSize = Enum.AutomaticSize.Y
        lblCuerpo.ZIndex = zBase + 2
    end

    -- Checkbox optional ("Not return to preguntar", "Recordar mi choice"...). Its
    -- state  to it happens to the Callback of the buttons: Callback(marcada).
    local casillaMarcada = type(cfg.Checkbox) == "table" and cfg.Checkbox.Default == true
    if type(cfg.Checkbox) == "table" then
        orden = orden + 1
        local filaCasilla = Utils.Frame({
            ParentRef = card, Size = UDim2.new(1, 0, 0, 26), Order = orden, Fade = 1,
        })
        filaCasilla.ZIndex = zBase + 2
        local caja = Utils.BaseButton({
            ParentRef = filaCasilla, Size = UDim2.new(0, 18, 0, 18),
            Pos = UDim2.new(0, 0, 0.5, -9),
            Color = casillaMarcada and Theme.Accent or Theme.Input,
            Fade = 0, Radius = 4,
        })
        caja.ZIndex = zBase + 3
        local trazoCaja = Utils.Stroke(caja, Theme.Border, 1, 0.3)
        SatUI:Register(trazoCaja, "Color", "Border")
        -- Same drawing that Section:Checkbox: two barritas rotadas in time of the
        -- glifo "✓", that  ve different according to the font of each ejecutor.
        local trazoCorto = Utils.Frame({
            ParentRef = caja, Size = UDim2.new(0, 6, 0, 2),
            Pos = UDim2.new(0.5, -6, 0.5, 1), Color = Theme.Text,
            Fade = casillaMarcada and 0 or 1, Radius = 1,
        })
        trazoCorto.ZIndex = zBase + 4
        trazoCorto.Rotation = 45
        local trazoLargo = Utils.Frame({
            ParentRef = caja, Size = UDim2.new(0, 10, 0, 2),
            Pos = UDim2.new(0.5, -2, 0.5, -3), Color = Theme.Text,
            Fade = casillaMarcada and 0 or 1, Radius = 1,
        })
        trazoLargo.ZIndex = zBase + 4
        trazoLargo.Rotation = -45
        SatUI:Register(trazoCorto, "BackgroundColor3", "Text")
        SatUI:Register(trazoLargo, "BackgroundColor3", "Text")
        local imgCheckModal = Utils.IconOverShapes("check", caja, {trazoCorto, trazoLargo}, Theme.Text, 17, "Text", function() return casillaMarcada end)
        if imgCheckModal then imgCheckModal.ZIndex = zBase + 4 end

        local lblCasilla = Utils.Text({
            ParentRef = filaCasilla, Text = tostring(cfg.Checkbox.Text or ""),
            Size = UDim2.new(1, -26, 1, 0), Pos = UDim2.new(0, 26, 0, 0),
            Size = 11, TextFade = 0.15, Truncate = true,
        })
        lblCasilla.ZIndex = zBase + 3

        -- All the row is clickeable (not only the cuadradito).
        local zonaClick = Utils.BaseButton({
            ParentRef = filaCasilla, Size = UDim2.new(1, 0, 1, 0), Fade = 1,
        })
        zonaClick.ZIndex = zBase + 5
        zonaClick.MouseButton1Click:Connect(function()
            casillaMarcada = not casillaMarcada
            Utils.Tween(caja, {BackgroundColor3 = casillaMarcada and Theme.Accent or Theme.Input}, SatUI.Motion.Hover)
            Utils.Tween(trazoCorto, {BackgroundTransparency = casillaMarcada and 0 or 1}, SatUI.Motion.Hover)
            Utils.Tween(trazoLargo, {BackgroundTransparency = casillaMarcada and 0 or 1}, SatUI.Motion.Hover)
            if imgCheckModal then Utils.Tween(imgCheckModal, {ImageTransparency = casillaMarcada and 0 or 1}, SatUI.Motion.Hover) end
        end)
    end

    -- Field of text optional. Its content arrives as second argumento of the
    -- Callback of each button: Callback(casillaMarcada, text). 'Validate' 
    -- evalua to the press any button that not sea of cancelar (the of
    -- CancelButton, o one of 'Buttons' with Cancelar = true).
    local inputCfg = type(cfg.Input) == "table" and cfg.Input or nil
    local cajaInput, validarInput
    if inputCfg then
        local area = inputCfg.Area == true
        orden = orden + 1
        local filaInput = Utils.Frame({
            ParentRef = card, Size = UDim2.new(1, 0, 0, area and 84 or 34), Order = orden,
            Color = Theme.Input, Radius = 6,
            Edge = true, ColorBorde = Theme.Border, EdgeThickness = 1, ThemeEdgeKey = "Border",
        })
        filaInput.ZIndex = zBase + 2
        SatUI:Register(filaInput, "BackgroundColor3", "Input")

        cajaInput = Instance.new("TextBox")
        cajaInput.Size = UDim2.new(1, -16, 1, area and -12 or 0)
        cajaInput.Position = UDim2.new(0, 8, 0, area and 6 or 0)
        cajaInput.BackgroundTransparency = 1
        cajaInput.BorderSizePixel = 0
        cajaInput.Font = inputCfg.Monospaced == true and Enum.Font.Code or Enum.Font.Gotham
        cajaInput.TextSize = 13
        cajaInput.TextColor3 = Theme.Text
        cajaInput.PlaceholderText = tostring(inputCfg.Placeholder or "")
        cajaInput.Text = tostring(inputCfg.Default or "")
        cajaInput.ClearTextOnFocus = false
        cajaInput.TextXAlignment = Enum.TextXAlignment.Left
        cajaInput.TextYAlignment = area and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center
        cajaInput.MultiLine = area
        cajaInput.TextWrapped = area
        cajaInput.ZIndex = zBase + 3
        cajaInput.Parent = filaInput
        if inputCfg.ReadOnly == true then
            pcall(function() cajaInput.TextEditable = false end)
        end
        SatUI:Register(cajaInput, "TextColor3", "Text")
        Utils.FocusRing(cajaInput)
        if area then
            cajaInput.ClipsDescendants = true
            local function seguirTexto()
                cajaInput.TextYAlignment = cajaInput.TextBounds.Y > cajaInput.AbsoluteSize.Y
                    and Enum.TextYAlignment.Bottom or Enum.TextYAlignment.Top
            end
            SatUI:RegisterConnection(cajaInput:GetPropertyChangedSignal("TextBounds"):Connect(seguirTexto))
        end
        if tonumber(inputCfg.Counter) then
            orden = orden + 1
            local lblContador = Utils.Text({
                ParentRef = card, Text = "", Size = UDim2.new(1, 0, 0, 12), Order = orden,
                Size = 10, TextFade = 0.35, Alignment = Enum.TextXAlignment.Right,
            })
            lblContador.ZIndex = zBase + 2
            local function contar()
                lblContador.Text = (utf8.len(cajaInput.Text) or #cajaInput.Text) .. " / " .. inputCfg.Counter
            end
            SatUI:RegisterConnection(cajaInput:GetPropertyChangedSignal("Text"):Connect(contar))
            contar()
        end

        orden = orden + 1
        local lblErrorInput = Utils.Text({
            ParentRef = card, Text = "", Size = UDim2.new(1, 0, 0, 0),
            Pos = UDim2.new(0, 0, 0, 0), Order = orden,
            Size = 11, Adjust = true, ThemeColor = "Danger",
        })
        lblErrorInput.AutomaticSize = Enum.AutomaticSize.Y
        lblErrorInput.ZIndex = zBase + 2
        lblErrorInput.Visible = false
        SatUI:RegisterConnection(cajaInput:GetPropertyChangedSignal("Text"):Connect(function()
            lblErrorInput.Visible = false
        end))

        validarInput = function(texto)
            if type(inputCfg.Validate) ~= "function" then return true end
            local ok, valido, mensaje = pcall(inputCfg.Validate, texto)
            if not ok then
                -- A validador that fails not leaves to the user atrapado in the modal.
                SatUI:_LogError("Confirm.Input.Validate", valido)
                return true
            end
            if valido == false then
                lblErrorInput.Text = tostring(mensaje or "Invalid value")
                lblErrorInput.Visible = true
                Utils.FlashFeedback(filaInput, false, Theme.Input)
                return false
            end
            return true
        end
    end

    local total = #botones
    local vertical = total > 3
    orden = orden + 1
    local filaBotones = Utils.Frame({
        ParentRef = card, Size = UDim2.new(1, 0, 0, vertical and 0 or 34),
        Fade = 1, Order = orden,
    })
    filaBotones.ZIndex = zBase + 2
    if vertical then filaBotones.AutomaticSize = Enum.AutomaticSize.Y end

    local layoutBotones = Instance.new("UIListLayout")
    layoutBotones.FillDirection = vertical and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
    layoutBotones.Padding = UDim.new(0, 8)
    layoutBotones.SortOrder = Enum.SortOrder.LayoutOrder
    layoutBotones.Parent = filaBotones

    local blanco = Color3.fromRGB(255, 255, 255)
    local function cerrar()
        if fondo.Parent then fondo:Destroy() end
    end
    local function presionar(i)
        local boton = botones[i]
        if not boton then return end
        local textoFinal
        if cajaInput then
            textoFinal = cajaInput.Text
            if boton.Cancelar ~= true and not validarInput(textoFinal) then return end
        end
        cerrar()
        if type(boton.Callback) == "function" then
            ejecutarConFallback(boton.Callback, boton.Text or tituloError, casillaMarcada, textoFinal)
        end
    end

    for i, boton in ipairs(botones) do
        local variante = boton.Variant or "neutral"
        local anchoBtn = vertical and UDim2.new(1, 0, 0, 34)
            or UDim2.new(1 / total, -math.ceil(8 * (total - 1) / total), 1, 0)
        local color, claveTema, colorTexto, conBorde = Theme.Row, "Row", nil, false
        local transparencia = 0
        if variante == "primary" then
            color, claveTema, colorTexto = Theme.Accent, "Accent", blanco
        elseif variante == "danger" then
            color, claveTema, colorTexto = Color3.fromRGB(190, 60, 60), nil, blanco
        elseif variante == "tertiary" then
            color, claveTema, conBorde, transparencia = Theme.Panel, nil, true, 1
        end

        local btn = Utils.BaseButton({
            ParentRef = filaBotones, Size = anchoBtn,
            Color = color, Fade = transparencia, Radius = 6,
        })
        btn.LayoutOrder = i
        btn.ZIndex = zBase + 3
        if claveTema then SatUI:Register(btn, "BackgroundColor3", claveTema) end
        if conBorde then
            local trazo = Utils.Stroke(btn, Theme.Border, 1, 0)
            SatUI:Register(trazo, "Color", "Border")
        else
            Utils.Hover(btn, btn)
        end

        local lbl = Utils.Text({
            ParentRef = btn, Text = tostring(boton.Text or "OK"),
            Alignment = Enum.TextXAlignment.Center, Size = 12,
            Source = Enum.Font.GothamMedium, Color = colorTexto, Truncate = true,
        })
        lbl.ZIndex = zBase + 4

        btn.MouseButton1Click:Connect(function() presionar(i) end)
    end

    Utils.ModalInput(fondo, card)

    return {
        Cerrar = cerrar, Press2 = presionar, Backdrop = fondo,
        GetCheckbox = function() return casillaMarcada end,
        GetText = function() return cajaInput and cajaInput.Text or nil end,
    }
end

-- ══════════════════════════════════════════════════════════════
--  DIALOGO() — modal semantico over Confirm
-- ══════════════════════════════════════════════════════════════
-- A only field ('Kind') pre-configura icon, color of edge and button of
-- aceptar. Not there is a segunda implementacion of modal: uses Confirm.
--  SatUI:Dialog({ Kind = "error", Title = "Fallo to the save",
--  Content = "The file was bloqueado." })
-- Icon, Buttons, AcceptButton, CancelButton, Width, ColorBorde and Checkbox
-- explicitos sobreescriben the preset.
local PRESETS_DIALOGO = {
    info     = { icono = "ℹ️", propio = "info",        aceptar = "Entendido", variante = "primary", borde = nil },
    question = { icono = "❓", propio = "pregunta",    aceptar = "Yes",        variante = "primary", borde = nil },
    success  = { icono = "✅", propio = "exito",       aceptar = "Genial",    variante = "primary", borde = Color3.fromRGB(46, 204, 113) },
    warning  = { icono = "⚠️", propio = "advertencia", aceptar = "Aceptar",   variante = "primary", borde = Color3.fromRGB(241, 196, 15) },
    error    = { icono = "❌", propio = "error",       aceptar = "Cerrar",    variante = "danger",  borde = Color3.fromRGB(231, 76, 60) },
}

function SatUI:Dialog(cfg)
    cfg = cfg or {}
    local tipo = cfg.Kind or "info"
    local preset = PRESETS_DIALOGO[tipo]
    if not preset then
        advertirDev("Dialog", cfg.Title, "Kind '" .. tostring(tipo) .. "' not recognized (info, question, success, warning, error). Used \"info\".")
        tipo, preset = "info", PRESETS_DIALOGO.info
    end

    local cfgConfirmar = {
        Title     = cfg.Title or (tipo:sub(1, 1):upper() .. tipo:sub(2)),
        Content  = cfg.Content,
        Icon      = cfg.Icon or (SatUI.Options.CustomIcons and ("@" .. preset.propio) or preset.icono),
        Width      = cfg.Width,
        ColorBorde = cfg.ColorBorde or preset.borde,
        Edge      = cfg.Edge,
        Checkbox    = cfg.Checkbox,
    }

    if cfg.Buttons then
        cfgConfirmar.Buttons = cfg.Buttons
    else
        -- 'Cancelar' appears by default only where has sense (pregunta and
        -- advertencia); in info/exito/error basta with a button.
        local mostrarCancelar = cfg.MostrarCancelar
        if mostrarCancelar == nil then mostrarCancelar = (tipo == "question" or tipo == "warning") end
        if cfg.CancelButton then
            cfgConfirmar.CancelButton = cfg.CancelButton
        elseif mostrarCancelar then
            cfgConfirmar.CancelButton = { Text = "Cancelar" }
        end
        local aceptar = clonarTabla(cfg.AcceptButton or {})
        aceptar.Text = aceptar.Text or preset.aceptar
        aceptar.Variant = aceptar.Variant or preset.variante
        cfgConfirmar.AcceptButton = aceptar
    end

    return SatUI:Confirm(cfgConfirmar)
end

function SatUI:Notify(config, texto)
    if type(config) == "string" or type(config) == "number" then
        config = { Title = tostring(config), Text = texto }
    elseif type(config) ~= "table" then
        config = {}
    end
    -- Copy own with Title and Text always as text: a value strange (table,
    -- function...) never arrives to a propiedad Text and the table of the llamador not
    --  modifica.
    local copia = {}
    for clave, valor in pairs(config) do copia[clave] = valor end
    for _, clave in ipairs({ "Title", "Text" }) do
        local tipoValor = type(copia[clave])
        if tipoValor == "number" or tipoValor == "boolean" then
            copia[clave] = tostring(copia[clave])
        elseif tipoValor ~= "string" then
            copia[clave] = nil
        end
    end
    config = copia
    if not contenedorNotif then
        if SatUI.Options.DevMode == true or SatUI.DebugMode == true then
            advertirDev("Notify", config.Title, "no interface has been created yet: the notification was discarded. Call CreateWindow first.")
        end
        return
    end

    -- Id (optional): a notification with the same Id that other ALREADY visible
    -- the updates; if the other still wait in the queue, replaces its
    -- content. Without Id, everything works as always.
    if config.Id ~= nil then
        local viva = notifPorId[config.Id]
        if viva and viva.vigente() then
            viva.actualizar(config)
            return
        end
        for i, enCola in ipairs(colaNotif) do
            if enCola.Id == config.Id then
                colaNotif[i] = config
                return
            end
        end
    end

    if notifActivas >= MAX_NOTIF_SIMULTANEAS then
        -- Priority (Propuesta 12): a number more height jumps adelante
        -- of it that already this esperando with priority menor, in time of
        -- always irse to the end of the queue. Without Priority  comporta
        -- exactly same as that before (FIFO pure, priority 0).
        local prioridad = config.Prioridad or 0
        local posicion  = #colaNotif + 1
        for i, enCola in ipairs(colaNotif) do
            if (enCola.Prioridad or 0) < prioridad then
                posicion = i
                break
            end
        end
        -- Tope of the queue (Options.MaxNotificationQueue, 0 = without tope):
        -- a script that notifica in loop not must llenar the memory. If
        -- this llena,  descarta the ULTIMA of the queue (the of menor
        -- priority; between iguales, the more new). If the entrante iria
        -- ella same to the end, the descartada is the entrante. Without
        -- Priority everything is FIFO pure and  descartan the new.
        local maximo = tonumber(SatUI.Options.MaxNotificationQueue) or 50
        if maximo > 0 and #colaNotif >= maximo then
            if not _avisoColaNotifLlena then
                _avisoColaNotifLlena = true
                advertirDev("Notify", config.Title,
                    ("la cola de notificaciones llego al tope (%d): se descartan las de menor prioridad. Ajustable con SatUI.Options.MaxNotificationQueue (0 = sin tope)."):format(maximo))
            end
            if posicion > #colaNotif then return end
            table.remove(colaNotif)
        end
        table.insert(colaNotif, posicion, config)
        return
    end
    mostrarTarjetaNotif(config)
end

-- ══════════════════════════════════════════════════════════════
--  WINDOW MAIN
-- ══════════════════════════════════════════════════════════════
-- 🪟 CREATE WINDOW — creates the window main; everything it rest (Tabs, Sections, controls) cuelga of here.
local function normalizarConfigVentana(config)
    if type(config) == "string" then return { Title = config } end
    if type(config) ~= "table" then return config end
    local conScriptId = config.ScriptId ~= nil and config.ConfigName == nil
    local conPosicion = config.InitialPos == nil and typeof(config.Pos) == "UDim2"
    if not (conScriptId or conPosicion) then return config end
    local copia = {}
    for k, v in pairs(config) do copia[k] = v end
    if conScriptId then copia.ConfigName = (tostring(config.ScriptId):gsub('[/\\:*?"<>|%c]', "_")) end
    if conPosicion then copia.InitialPos = config.Pos end
    return copia
end

function SatUI:CreateWindow(config)
    local ok, resultado = pcall(function()
    config = normalizarConfigVentana(config or {})
    local titulo    = config.Title    or "SatUI"
    -- The developer that uses SatUI can poner any Subtitle for
    -- ITS own script (that is its own identidad/credito) -- but
    --  to it adds "• SatUI vX.X" to the end ALWAYS, without none shape
    -- of sacarlo from 'config'. Thus the name of the library remains
    -- fixed without import that tanto rebranding haga the developer in its
    -- Title -- and the version that  ve is ALWAYS the real (reads
    -- SatUI.Version in alive), thus that although the developer escriba
    -- a number of version old to by hand inside of its own Subtitle
    -- (e.g.. "by Fulano (v2.4)"), to the side always appears the version
    -- real and actualizada of the library for that not quede as the
    -- unica font of true a text that  can desactualizar.
    local subtitulo = (config.Subtitle or "by s4tr1x") .. "  •  SatUI v" .. SatUI.Version
    local modoMini  = config.Mini == true
    local permiteModo = config.AllowModeToggle == true or (config.AllowModeToggle == nil and modoMini)
    local capazMini = modoMini or permiteModo
    local plegadoMini = false
    local controlPliegueMini = nil
    local aplicarPliegueInicial = nil
    local controlGuardadoMini = nil
    local controlCambiarModo = nil
    local crearPreinstaladaSegunConfig = nil
    local posRestauracionMini = nil
    local recalcularAltoMini = nil
    local aplicarAltoInicial = nil
    local aplicarPielMini = nil
    local alturaMiniFija = tonumber(config.MiniSizeY) or ((modoMini and config.MiniSizeY ~= "auto") and config.SizeY or nil)
    local alturaAutoMini = capazMini and (config.MiniSizeY == "auto" or alturaMiniFija == nil)
    local alturaMaximaMini = tonumber(config.AlturaMaximaMini) or 440
    local ultimoAltoAutoMini = 160
    local anchoXMini = tonumber(config.TamanoMiniX) or ((modoMini and config.SizeX) or 260)
    local anchoYMini = alturaAutoMini and 160 or alturaMiniFija or 440
    -- A window that nace while other still open and not brings size own hereda the
    -- size base of the previous: thus comparten the same scale automatica in screen.
    local tamanoHeredado = SatUI._tamanoBaseVentana
    if tamanoHeredado and not obtenerPadreGui():FindFirstChild("SatUI_ScreenGui") then tamanoHeredado = nil end
    local anchoXCompleto = (not modoMini and config.SizeX) or tonumber(config.TamanoXCompleto) or (tamanoHeredado and tamanoHeredado.x) or 560
    local anchoYCompleto = (not modoMini and config.SizeY) or tonumber(config.TamanoYCompleto) or (tamanoHeredado and tamanoHeredado.y) or 340
    SatUI._tamanoBaseVentana = { x = anchoXCompleto, y = anchoYCompleto }
    SatUI._modoMini = modoMini
    SatUI._layoutCompacto = capazMini
    -- Aspecto visual of THIS window (see Options.VisualStyle). The
    -- controls it leen to the be created, thus that  fixed before that cualquiera.
    -- "premium" incluye everything it of "modern" and suma its own acabados.
    -- It that the user eligio in Appearance manda over it that asks the script.
    local estiloElegido = SatUI:GetSavedStyle() or config.VisualStyle or SatUI.Options.VisualStyle
    SatUI._estiloPremium = estiloElegido == "premium"
    local estiloModerno = estiloElegido == "moderno" or SatUI._estiloPremium
    SatUI._estiloModerno = estiloModerno
    -- Identidad of "modern" (without premium): flat, very redondeado and with color solido.
    local estiloPlano = estiloElegido == "moderno"
    SatUI._estiloPlano = estiloPlano
    SatUI._estilo = SatUI.Styles[estiloElegido] or SatUI.Styles.clasico
    -- The aire extra between sections only  applies to the windows that not are
    -- Mini nor can pass to Mini (there the space is part of the design compacto).
    local aireModerno = estiloModerno and not capazMini
    local anchoX    = modoMini and anchoXMini or anchoXCompleto
    local anchoY    = modoMini and anchoYMini or anchoYCompleto
    local teclaUI   = config.ToggleKey or Enum.KeyCode.RightControl

    -- Auto-cleanup: if the script  re-ejecuto (e.g.. the user to it dio
    -- of new to "Execute" in its ejecutor without close the game), this
    -- disconnects and destroys EVERYTHING it that there is quedado running of the
    -- execution previous (connections, threads, Drawing, GUIs) before of
    -- create the window new.
    pcall(limpiarInstanciaPrevia)
    _G.SatUI_ActiveInstance = crearRegistroInstancia(titulo)
    -- If the window previous  cerro of shape definitiva, the connections of
    -- module (viewport, drag, labels)  habian soltado:  re-enganchan.
    pcall(reiniciarConexionesModulo)
    -- Log of THIS window: the close (sg.Destroying, more below) cleans
    -- exactly this, although for then already exista other window new.
    local registroEstaVentana = _G.SatUI_ActiveInstance

    local padreGui = obtenerPadreGui()
    local viejo    = padreGui:FindFirstChild("SatUI_ScreenGui")
    if viejo then viejo:Destroy() end

    -- Limpiar registros of the window previous
    registroTema          = {}
    indiceBusqueda        = {}
    registroEscalaTexto   = {}
    SatUI.Elements      = nuevaTablaElementos()
    _keybindsRegistrados  = {}
    seccionesRegistradas  = {}
    for k in pairs(_flagsReales) do _flagsReales[k] = nil end
    _flagsNoPersistir     = {}
    _flagsUI              = {}
    hayCambiosSinGuardar  = false
    alCambiarEstadoGuardado = nil
    SatUI:ClearHistory()

    -- Size initial of interface and text. BEFORE the sliders of the Builtin
    -- MOSTRABAN 125% and 150% but the interface arrancaba to the 100%: the Slider not
    -- ejecuta its Callback to the be created. Now those values  aplican of true.
    -- 'escalasTexto' is a variable of the MODULE (the comparten all the
    -- windows):  reinicia here for that a window new nazca as the
    -- first time and not herede the size of text that dejo the previous.
    local function redondearA5(valor, minimo, maximo)
        return math.clamp(math.floor(valor / 5 + 0.5) * 5, minimo, maximo)
    end
    local ESCALA_INTERFAZ_INICIAL = redondearA5(tonumber(SatUI.Options.DefaultUIScale) or 125, 70, 130)
    local ESCALA_TEXTO_INICIAL    = redondearA5(tonumber(SatUI.Options.DefaultTextScale) or 150, 80, 150)
    escalasTexto.tabs, escalasTexto.general, escalasTexto.titulo = ESCALA_TEXTO_INICIAL / 100, ESCALA_TEXTO_INICIAL / 100, 1
    if hayCambiosSinGuardar and ventanaActivaGuardado and ventanaActivaGuardado.ConfigName then
        pcall(function() SatUI.SaveManager:SaveSilent(ventanaActivaGuardado.ConfigName) end)
    end
    SatUI._cicloGuardado = (SatUI._cicloGuardado or 0) + 1
    ventanaActivaGuardado = nil -- avoids that a window new with AutoSave=false siga guardando under the ConfigName of the window previous (already destruida)
    loopAutoguardadoActivo = false -- detiene the loop of the window previous; CreateWindow it reactiva if the new has AutoSave habilitado
    contenedorNotif  = nil   -- fuerza recrear the container in the new padre
    colaNotif        = {}
    _avisoColaNotifLlena = false
    notifPorId = {}
    notifActivas     = 0

    local sg = Instance.new("ScreenGui")
    sg.Name           = "SatUI_ScreenGui"
    sg.ResetOnSpawn   = false
    sg.IgnoreGuiInset = true
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.Parent = padreGui
    protegerGui(sg)

    crearContenedorNotif(sg)
    SatUI._guiConfirmar = sg
    SatUI._modalesAbiertos = 0

    -- The window starts in size 0 (centrada) and  expande with a
    -- efecto of rebote suave until its size end. Is a only Tween
    -- native of TweenService: not consume nothing a time terminado (not
    -- there is loops nor threads detras).
    local main = Utils.Frame({
        ParentRef = sg,
        Size = UDim2.new(0, 0, 0, 0),
        Pos = UDim2.new(0.5, 0, 0.5, 0),
        Anchor = Vector2.new(0.5, 0.5),
        Color = Theme.Panel, Radius = 14, Truncate = true,
        Edge = true, ColorBorde = Theme.Border, EdgeThickness = 2,
        ThemeEdgeKey = "Border",
    })
    main.Active = true
    SatUI:Register(main, "BackgroundColor3", "Panel")

    -- Edge of the window: CreateWindow({ Edge = ... }) o, if not  happens,
    -- SatUI.Options.DefaultWindowEdge. See Utils.ApplyEdge for
    -- the formatos.  changes then with Window:SetBorder(spec).
    local especBordeInicial = config.Edge
    if especBordeInicial == nil then especBordeInicial = SatUI.Options.DefaultWindowEdge end
    local manejadorBordeVentana = Utils.ApplyEdge(main, especBordeInicial)

    if SatUI._estiloPremium then
        -- Profundidad: gradient very suave that oscurece the part baja.
        local fondo = Instance.new("UIGradient")
        fondo.Rotation = 90
        fondo.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 200, 208))
        fondo.Parent = main
        -- Edge type cristal, only if not  pidio a edge own.
        local trazo = especBordeInicial == nil and main:FindFirstChildOfClass("UIStroke")
        if trazo then
            trazo.Thickness = 1.5
            local brillo = Instance.new("UIGradient")
            brillo.Rotation = 60
            brillo.Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0),
                NumberSequenceKeypoint.new(0.5, 0.7),
                NumberSequenceKeypoint.new(1, 0.2),
            })
            brillo.Parent = trazo
        end
    end

    -- Overlay of sombra: a Frame that covers ALL the screen, detras
    -- of the window, with a transparencia very alta (95%) for that
    -- the efecto sea sutil but perceptible in any background of the
    -- game (incluidos fondos claros). To difference of a halo
    -- ajustado to the edge of the window (that only  nota in the
    -- pixeles inmediatos to the edge), this to it gives to the window a
    -- sensacion real of "estar flotando by on top" of the rest of the
    -- screen, without llegar to oscurecer the game of shape molesta.
    local sombraPantalla = Utils.Frame({
        ParentRef = sg,
        Size = UDim2.new(1, 0, 1, 0),
        Pos = UDim2.new(0, 0, 0, 0),
        Color = Color3.new(0, 0, 0),
        Fade = 1, -- starts invisible; the fade-in of below the lleva to 0.95
        Radius = false,
    })
    sombraPantalla.ZIndex = -10
    -- Fade-in of the sombra. Before the propiedad era 'Fade' (not exists in
    -- Roblox): the tween was failing in silencio and the sombra never aparecia.
    Utils.Tween(sombraPantalla, {BackgroundTransparency = SatUI._estiloPremium and 0.85 or 0.95}, SatUI.Motion.Modal, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
    -- The sombra still the visibilidad of 'main' (not its size/position,
    -- already that the overlay covers all the screen fixed): to the minimize the
    -- window (main.Visible = false), the overlay  hides with ella.
    --  liga to Visible in time of ocultarlo to by hand in each point that
    -- tap main.Visible, for cubrir also any point futuro
    -- without have that acordarse.
    SatUI:RegisterConnection(main:GetPropertyChangedSignal("Visible"):Connect(function()
        sombraPantalla.Visible = main.Visible
    end))

    -- Pos of nacimiento of the window: the centro of the screen, o
    -- 'InitialPos' (UDim2) if the script the happens.  saves apart for
    -- to be able restaurarla each time that the window  returns to open with the
    -- key of toggle o the button of minimize: the user can arrastrarla to
    -- any place while this open, but to the close and return to open
    -- NOT must remain "pegada" to where the solto the ultima time.
    local POSICION_CENTRO = typeof(config.InitialPos) == "UDim2" and config.InitialPos
        or UDim2.new(0.5, 0, 0.5, 0)
    local POSICION_ORIGINAL_VENTANA = POSICION_CENTRO

    -- ── Recordar the position BETWEEN EJECUCIONES ──────────────────────
    -- SavePosition (default true; global: SatUI.Options.SaveWindowPosition).
    -- Decisiones of design:
    --  * File OWN by script (SatUI/Config/_ui/position_<ConfigName>.json),
    --  not the of settings of UI: that is global for all the scripts and only 
    --  writes with the button "Save" of the Builtin.
    --  *  READS here same, of shape sincrona, before of the animation of apertura
    --  (not depends of the task.defer of LoadUI), thus the window not jumps.
    --  *  saves the OFFSET respecto to the centro as fraccion of the viewport:
    --  Utils.Draggable moves the window cambiando the Offset (the Scale remains
    --  fixed in 0.5) and thus the position sobrevive to a change of resolucion.
    --  * If not there is soporte of files, simply not  recuerda nothing.
    local guardarPosActual = (config.SavePosition ~= false)
        and (SatUI.Options.SaveWindowPosition ~= false)

    local function viewportActual()
        local c = workspace.CurrentCamera
        local vp = c and c.ViewportSize or SatUI.Capabilities.ViewportSize
        if not vp or vp.X <= 0 or vp.Y <= 0 then return Vector2.new(800, 360) end
        return vp
    end

    local function rutaArchivoPosicion()
        local nombre = tostring(config.ConfigName or "autosave")
        nombre = nombre:gsub('[/\\:*?"<>|%c]', "_")
        if modoMini then nombre = nombre .. "_mini" end
        return "SatUI/Config/_ui/posicion_" .. nombre .. ".json"
    end

    local function leerPosicionGuardada()
        if not (guardarPosActual and fsDisponible() and type(isfile) == "function") then return nil end
        local ruta = rutaArchivoPosicion()
        if not isfile(ruta) then return nil end
        local okLeer, texto = pcall(readfile, ruta)
        if not okLeer then return nil end
        local okJson, datos = pcall(function() return HttpService:JSONDecode(texto) end)
        if not (okJson and type(datos) == "table"
            and type(datos.ox) == "number" and type(datos.oy) == "number") then
            return nil
        end
        return { ox = math.clamp(datos.ox, -1, 1), oy = math.clamp(datos.oy, -1, 1), plegado = datos.plegado == true }
    end

    local function escribirPosicionAhora()
        if not (guardarPosActual and fsDisponible()) then return false end
        if not (main and main.Parent) then return false end
        local vp = viewportActual()
        local p = main.Position
        local compensacionPliegue = 0
        if modoMini and plegadoMini then
            local escalaVisual = (main.Size.Y.Offset > 0) and (main.AbsoluteSize.Y / main.Size.Y.Offset) or 1
            compensacionPliegue = (anchoY - 34) * escalaVisual / 2
        end
        local datos = {
            ox = (p.X.Offset - POSICION_CENTRO.X.Offset) / vp.X,
            oy = (p.Y.Offset + compensacionPliegue - POSICION_CENTRO.Y.Offset) / vp.Y,
        }
        if modoMini then datos.plegado = plegadoMini end
        if type(isfolder) == "function" and type(makefolder) == "function" then
            for _, carpeta in ipairs({ "SatUI", "SatUI/Config", "SatUI/Config/_ui" }) do
                if not isfolder(carpeta) then pcall(makefolder, carpeta) end
            end
        end
        return (pcall(function()
            writefile(rutaArchivoPosicion(), HttpService:JSONEncode(datos))
        end))
    end

    local posGuardada = leerPosicionGuardada()
    local plegadoInicial = false
    if modoMini then
        if config.Folded ~= nil then
            plegadoInicial = config.Folded == true
        elseif posGuardada and posGuardada.plegado then
            plegadoInicial = true
        end
    end
    if posGuardada then
        local vp = viewportActual()
        POSICION_ORIGINAL_VENTANA = UDim2.new(
            POSICION_CENTRO.X.Scale, POSICION_CENTRO.X.Offset + math.floor(posGuardada.ox * vp.X + 0.5),
            POSICION_CENTRO.Y.Scale, POSICION_CENTRO.Y.Offset + math.floor(posGuardada.oy * vp.Y + 0.5)
        )
    end

    -- Apertura of the window: same time in all the dispositivos
    -- (Motion.Modal). The rebote Back/Out  siente "alive" without volverse
    -- lento in celulares.
    local duracionApertura = SatUI.Motion.Modal
    local tweenApertura = Utils.Tween(main, {
        Size     = UDim2.new(0, anchoX, 0, anchoY),
        Position = POSICION_ORIGINAL_VENTANA,
    }, duracionApertura, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
    -- CLOSE DEFINITIVO (button ✕, Window:Destroy() o the ScreenGui
    -- destruido from outside):  cleans EVERYTHING it that this window dejo
    -- alive -- connections, threads, Drawing, instances sueltas and GUIs --
    -- without esperar to a proxima execution. Window:Destroy() the calls
    -- BEFORE of sg:Destroy(), and sg.Destroying the returns to llamar: is
    -- idempotente (limpiarRegistroInstancia vacia the listas and the log
    -- active already quedo in nil), thus that the segunda pasada not does nothing. If already
    -- there is a window new (re-execution) not touches nothing of ella: only
    -- cleans the log of this.
    local function cerrarDefinitivo()
        pcall(limpiarRegistroInstancia, registroEstaVentana, sg)
        if _G.SatUI_ActiveInstance == registroEstaVentana then
            _G.SatUI_ActiveInstance = nil
            registroTema         = {}
            indiceBusqueda       = {}
            registroEscalaTexto  = {}
            SatUI.Elements     = nuevaTablaElementos()
            _keybindsRegistrados = {}
            seccionesRegistradas = {}
            pcall(liberarConexionesModulo)
        end
    end

    sg.Destroying:Connect(function()
        if tweenApertura then pcall(function() tweenApertura:Cancel() end) end
        cerrarDefinitivo()
        -- The overlay of the tooltip (overlayGui) is a ScreenGui APART of
        -- 'sg', cacheado to nivel of module -- sobrevive to sg:Destroy()
        -- by if only. If habia a tooltip abierto just when 
        -- closes the window, its connection to Inputbegan quedaba viva
        -- for always, apuntando to a panel that already not has sense.
        pcall(cerrarTooltipGlobal)
    end)

    -- ══════════════════════════════════════════════════════════════
    --  SCREEN OF LOAD (splash) TO THE INICIAR
    -- ══════════════════════════════════════════════════════════════
    --  shows by on top of everything while  ends of construir
    -- the interface: name of the library (SatUI), below the credito
    -- of the SCRIPT (the 'Subtitle' that already happens the developer, e.g.. "by
    -- TuNombre" — not is a text own of the library), and a bar
    -- of progreso.
    --
    -- The duracion NOT is a number fixed inventado: 'task.spawn' starts
    -- this wait BEFORE of that CreateWindow termine of retornar, and the
    -- first wait to RunService.Heartbeat does that this thread 
    -- pause here until the proximo frame. As the llamadas of the
    -- developer to CreateTab/CreateSection/controls are sincronas (without
    -- yields) and ocurren IMMEDIATELY after of recibir the Window
    -- that retorna this function, for when this thread  reanuda in the
    -- siguiente frame, ALL the controls (the own of the library
    -- and the of the developer) already fueron creados and registrados in
    -- 'indiceBusqueda'. With that number real  calcula cuanto must
    -- durar the bar — a interface with few controls load fast,
    -- a with many tarda a little more.
    -- false while the splash tapa the window: during the armado initial not
    --  animates nothing (would remain oculto below and seria trabajo tirado).
    local ventanaRevelada = false
    SatUI._ventanaRevelada = false

    -- Saved of the position: any change of Position AFTER of that the
    -- window already is visible (drag, recentrado by the sliders of size,
    -- ResetPosition...) programa a escritura with debounce of 0.8s, for not
    -- touch the disco in each pixel of the drag.
    local guardadoPosPendiente = false
    local function programarGuardadoPos()
        if guardadoPosPendiente then return end
        guardadoPosPendiente = true
        task.delay(0.8, function()
            guardadoPosPendiente = false
            if main and main.Parent then escribirPosicionAhora() end
        end)
    end
    SatUI:RegisterConnection(main:GetPropertyChangedSignal("Position"):Connect(function()
        if ventanaRevelada and guardarPosActual then programarGuardadoPos() end
    end))

    -- If the window quedo (parcial o fully) outside of the screen -- by
    -- a position guardada in other resolucion, by example --, the brings of
    -- vuelta usando its size REAL. Returns the position new, o nil if not
    -- hizo missing moverla.
    local function mantenerEnPantalla()
        if not (main and main.Parent) then return nil end
        local vp = viewportActual()
        local pos, tam = main.AbsolutePosition, main.AbsoluteSize
        if tam.X <= 0 or tam.Y <= 0 then return nil end
        local dx, dy = 0, 0
        if tam.X >= vp.X or pos.X < 0 then dx = -pos.X
        elseif pos.X + tam.X > vp.X then dx = vp.X - (pos.X + tam.X) end
        if tam.Y >= vp.Y or pos.Y < 0 then dy = -pos.Y
        elseif pos.Y + tam.Y > vp.Y then dy = vp.Y - (pos.Y + tam.Y) end
        if math.abs(dx) < 1 and math.abs(dy) < 1 then return nil end
        local p = main.Position
        local destino = UDim2.new(p.X.Scale, p.X.Offset + math.floor(dx + 0.5), p.Y.Scale, p.Y.Offset + math.floor(dy + 0.5))
        Utils.Tween(main, {Position = destino}, SatUI.Motion.Page, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
        return destino
    end
    if posGuardada then
        task.delay(duracionApertura + 0.5, function()
            local corregido = mantenerEnPantalla()
            if corregido then POSICION_ORIGINAL_VENTANA = corregido end
        end)
    end
    local splash = Utils.Frame({
        ParentRef = sg, Color = Theme.Panel, Radius = 10,
        Size = UDim2.new(2, 0, 2, 0),
        Pos = UDim2.new(0.5, 0, 0.5, 0),
        Anchor = Vector2.new(0.5, 0.5),
    })
    splash.ZIndex = 2000
    splash.Active = true
    SatUI:Register(splash, "BackgroundColor3", "Panel")

    -- Logo of the creador (rbxassetid own). Is puramente decorativo:
    -- if the asset alguna time not load (moderacion, id invalido, etc.),
    -- a ImageLabel simply not shows nothing there — not tira error, not
    -- rompe the splash. The text "SatUI" of below still funcionando
    -- as respaldo of identidad in any case.
    local logoImagen = Instance.new("ImageLabel")
    logoImagen.BackgroundTransparency = 1
    logoImagen.Image = "rbxassetid://123994745552712"
    logoImagen.ScaleType = Enum.ScaleType.Fit
    logoImagen.Size = UDim2.new(0, 64, 0, 64)
    logoImagen.Position = UDim2.new(0.5, -32, 0.5, -100)
    logoImagen.Parent = splash

    local lblMarcaSplash = Utils.Text({
        ParentRef = splash, Text = "SatUI",
        Size = UDim2.new(1, 0, 0, 28), Pos = UDim2.new(0, 0, 0.5, -28),
        Alignment = Enum.TextXAlignment.Center,
        Source = Enum.Font.GothamBold, Size = 22, Color = Theme.AccentLight,
    })
    SatUI:Register(lblMarcaSplash, "TextColor3", "AccentLight")
    local lblCreditoSplash = Utils.Text({
        ParentRef = splash, Text = subtitulo,
        Size = UDim2.new(1, 0, 0, 16), Pos = UDim2.new(0, 0, 0.5, 2),
        Alignment = Enum.TextXAlignment.Center,
        Size = 12, Color = Theme.TextDark, TextFade = 0.3,
    })
    SatUI:Register(lblCreditoSplash, "TextColor3", "TextDark")

    local barraSplashFondo = Utils.Frame({
        ParentRef = splash, Color = Theme.Input, Radius = 4,
        Size = UDim2.new(0, 180, 0, 6), Pos = UDim2.new(0.5, -90, 0.5, 34),
    })
    SatUI:Register(barraSplashFondo, "BackgroundColor3", "Input")
    local barraSplashRelleno = Utils.Frame({
        ParentRef = barraSplashFondo, Color = Theme.Accent, Radius = 4,
        Size = UDim2.new(0, 0, 1, 0),
    })
    SatUI:Register(barraSplashRelleno, "BackgroundColor3", "Accent")
    Utils.AccentGradient(barraSplashRelleno)
    Utils.MergeInput(splash, SatUI.Motion.Modal, true) -- incluye the panel, not only its children

    SatUI:RegisterThread(task.spawn(function()
        local ok, err = pcall(function()
            local RunService = game:GetService("RunService")
            for _ = 1, 3 do
                if not (splash and splash.Parent) then return end
                RunService.Heartbeat:Wait()
            end
            if not (splash and splash.Parent) then return end

            local totalControles = #indiceBusqueda
            -- Bar of load cosmetica: the trabajo real already termino; the bar
            -- only accompanies. Tope short for not retrasar the first impresion.
            local duracion = math.clamp(0.35 + totalControles * 0.008, 0.35, 1.0)

            Utils.Tween(barraSplashRelleno, {Size = UDim2.new(1, 0, 1, 0)}, duracion, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            task.wait(duracion)
            if not (splash and splash.Parent) then return end

            --  desliza toward above and desaparece, revelando the
            -- window already list (and already animada) below.
            if aplicarAltoInicial then pcall(aplicarAltoInicial) end
            if aplicarPliegueInicial then pcall(aplicarPliegueInicial) end
            ventanaRevelada = true
            SatUI._ventanaRevelada = true
            local tSplash = Utils.Tween(splash, {Position = UDim2.new(0.5, 0, -1.5, 0)}, SatUI.Motion.Modal, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)
            tSplash.Completed:Connect(function()
                pcall(function() if splash and splash.Parent then splash:Destroy() end end)
            end)
        end)
        if not ok then
            if aplicarAltoInicial then pcall(aplicarAltoInicial) end
            if aplicarPliegueInicial then pcall(aplicarPliegueInicial) end
            ventanaRevelada = true
            SatUI._ventanaRevelada = true
            SatUI:_LogError("Splash inicial", err)
            pcall(function() if splash and splash.Parent then splash:Destroy() end end)
        end
    end))

    if SatUI.Options.HistoryShortcuts ~= false then
        SatUI:RegisterConnection(UserInputService.InputBegan:Connect(function(input, procesado)
            if procesado or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
            if not (UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)) then return end
            if not (ventanaRevelada and main and main.Parent and main.Visible) then return end
            local conShift = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
            local rehacer = input.KeyCode == Enum.KeyCode.Y or (input.KeyCode == Enum.KeyCode.Z and conShift)
            if input.KeyCode ~= Enum.KeyCode.Z and not rehacer then return end
            local ok, entrada
            if rehacer then ok, entrada = SatUI:Redo() else ok, entrada = SatUI:Undo() end
            SatUI:Notify({
                Id = "alanui_historial",
                Title = ok and (rehacer and "↪️ Rehecho" or "↩️ Deshecho") or "Historial",
                Text = ok and SatUI:DescribeChange(entrada) or (rehacer and "No hay nada que rehacer" or "No hay nada que deshacer"),
                Duration = 1.5,
            })
        end))
    end

    -- ==========================================
    -- SCALE AUTOMATICA BY RESOLUCION (Responsive, style Rayfield)
    -- ==========================================
    -- In time of a razon fixed over a resolucion of reference
    -- (1920x1080),  calcula cuanto there is that escalar the window for
    -- that quepa inside of a porcentaje COMODO of the screen real of the
    -- user. In celulares (screen angosta)  allows ocupar almost
    -- everything the width; in PC/tablets  mantiene more compacta. This
    -- garantiza that the window ALWAYS between in screen, sea which sea
    -- the dispositivo, in time of a piso of scale fixed that in telefonos
    -- very angostos could make that the window  saliera of the edges.
    --  combina with a slider manual in the tab Builtin
    -- (70%-130%) for that the user setting the size to its gusto by
    -- on top of this base automatica.
    local escalaUI = Instance.new("UIScale")
    escalaUI.Scale = 1
    escalaUI.Parent = main

    local escalaManual = ESCALA_INTERFAZ_INICIAL / 100 -- 1 = 100%; the slider "Size of the interface" it moves between 0.7 and 1.3
    -- Scale to the that remains the window open (the ultima calculada by
    -- recalcularEscala): the fantasma of the animation of open the uses for
    -- have the same size visual that the window real.
    local escalaVigente = 1

    -- NEW: width and height of the window ajustables of shape INDEPENDIENTE
    -- (to difference of escalaManual, that agranda/achica everything of shape
    -- uniforme). anchoXBase/anchoYBase are the size of reference
    -- (the that puso the developer in config); factorAncho/factorAlto the
    -- mueven the sliders of the tab Builtin by separate.
    local anchoXBase, anchoYBase = anchoX, anchoY
    local factorAncho, factorAlto = 1, 1

    local function actualizarTamanoVentana()
        local nuevoAncho = anchoXBase * factorAncho
        local nuevoAlto  = anchoYBase * factorAlto
        -- Arrastrando a slider: without tween (feedback direct). Change
        -- programatico (load of profile, code of the dev): animado.
        local duracion = EventManager:HasActiveDrag() and SatUI.Motion.Direct or SatUI.Motion.Page
        Utils.Tween(main, {
            Size     = UDim2.new(0, nuevoAncho, 0, nuevoAlto),
            Position = UDim2.new(0.5, 0, 0.5, 0),
        }, duracion, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
    end

    local function recalcularEscala()
        local camara = Workspace.CurrentCamera
        if not camara then return end
        local tam = camara.ViewportSize
        if tam.X <= 0 or tam.Y <= 0 then return end

        if modoMini then
            local escalaBaseMini = (tam.X < 700 or tam.Y < 500) and 0.6 or 0.85
            local escalaMini = math.clamp(tonumber(config.MiniScale) or escalaBaseMini, 0.4, 1.5)
            local limiteMini = (tam.X * 0.94) / (anchoXBase * factorAncho)
            local duracionMini = EventManager:HasActiveDrag() and SatUI.Motion.Direct or SatUI.Motion.Page
            escalaVigente = math.max(0.3, math.min(escalaMini, limiteMini))
            Utils.Tween(escalaUI, {Scale = escalaVigente}, duracionMini, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
            return
        end

        local esMovil = tam.X < 700 or tam.Y < 500
        local pctAncho = esMovil and 0.94 or 0.75
        local pctAlto  = esMovil and 0.82 or 0.75

        local anchoActual = anchoXBase * factorAncho
        local altoActual  = anchoYBase * factorAlto

        local escalaPorAncho = (tam.X * pctAncho) / anchoActual
        local escalaPorAlto  = (tam.Y * pctAlto)  / altoActual
        local escalaAuto = math.min(escalaPorAncho, escalaPorAlto, 1.15)
        escalaAuto = math.max(escalaAuto, 0.45) -- piso only for legibilidad, not for the setting

        local limiteEscala = math.min((tam.X * 0.98) / anchoActual, (tam.Y * 0.88) / altoActual)
        local escalaFinal = math.max(0.3, math.min(escalaAuto * escalaManual, limiteEscala))
        local duracion = EventManager:HasActiveDrag() and SatUI.Motion.Direct or SatUI.Motion.Page
        escalaVigente = escalaFinal
        Utils.Tween(escalaUI, {Scale = escalaFinal}, duracion, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
    end

    recalcularEscala()

    --  re-engancha alone each time that Workspace.CurrentCamera changes
    -- (personaje new, camara cinematica custom, etc.), in time of
    -- remain atada for always to the that was active to the open.
    local conexionViewport = nil
    local function engancharCamara()
        if conexionViewport then
            SatUI:DisconnectAndCleanup(conexionViewport)
            conexionViewport = nil
        end
        local camaraActual = Workspace.CurrentCamera
        if camaraActual then
            conexionViewport = SatUI:RegisterConnection(
                camaraActual:GetPropertyChangedSignal("ViewportSize"):Connect(recalcularEscala)
            )
        end
    end
    engancharCamara()
    SatUI:RegisterConnection(
        Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
            engancharCamara()
            recalcularEscala()
        end)
    )

    -- ==========================================
    -- MINIMIZE STYLE RAYFIELD
    -- ==========================================
    -- To the minimize, the window  hides by complete (not  encoge) and
    -- appears a small text flotante above of the screen; with a
    -- clic returns to abrirse the interface complete.
    -- The width of the pildora  calcula according to the text real
    -- ("🔧 " + title, with a piso and a techo for that not quede
    -- gigante nor diminuta), with a margen extra fixed besides of the
    -- padding general: TextService:GetTextSize mide according to the font
    -- PEDIDA (Gotham, without glifo real for 🔧), not according to the font of
    -- reemplazo that Roblox uses to the renderizar the emoji -- that font
    -- of reemplazo suele dibujarlo more width of it calculado.
    -- Every style has its pildora: clasico conserva the llave.
    local marcaPill = SatUI._estiloPremium and "◆" or (estiloModerno and "●" or "🔧")
    local textoPill = marcaPill .. "  " .. titulo
    local anchoPill = math.clamp(anchoTexto(textoPill, 12) + 28 + 14, 120, 280)

    local pillRestaurar = Utils.BaseButton({
        ParentRef = sg,
        Size = UDim2.new(0, anchoPill, 0, 30),
        Pos = UDim2.new(0.5, 0, 0, 29), Anchor = Vector2.new(0.5, 0.5),
        Color = Theme.Panel, Fade = 0, Radius = estiloModerno and 15 or 8,
    })
    pillRestaurar.Visible = false
    pillRestaurar.ZIndex  = 50
    pillRestaurar.Active  = true
    SatUI:Register(pillRestaurar, "BackgroundColor3", "Panel")
    local strokePill = Utils.Stroke(pillRestaurar, Theme.Accent, 1, 0.3)
    SatUI:Register(strokePill, "Color", "Accent")
    strokePill.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    if SatUI._estiloPremium then
        -- Aro of two tonos and volumen.
        strokePill.Thickness, strokePill.Transparency = 2, 0
        local aro = Instance.new("UIGradient")
        aro.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(215, 165, 255))
        aro.Parent = strokePill
        Utils.Glass(pillRestaurar, false)
    elseif estiloModerno then
        strokePill.Transparency = 0.6
    else
        strokePill.Thickness, strokePill.Transparency = 1.5, 0
    end

    Utils.Text({
        ParentRef = pillRestaurar, Text = textoPill,
        Size = UDim2.new(1, -12, 1, 0),
        Pos = UDim2.new(0, 6, 0, 0),
        Alignment = Enum.TextXAlignment.Center,
        Truncate = true,
        Source = Enum.Font.GothamBold, Size = 12,
    })

    local ventanaAbierta = true
    local animandoVentana = false
    local alAbrirMini = nil
    local idOperacionVentana = 0

    -- REESCRITO To BACKGROUND: the versiones anteriores dependian of that the
    -- event 'Completed' of each Tween  disparara for avanzar the
    -- cadena (open pill -> open main -> listo). The problem of raiz
    -- is that 'Completed' ONLY  fires if the Tween arrives only to its
    -- state end -- if  cancels by ANY reason (other Tween
    -- over the same object, a reejecucion of the script, a error of
    -- timing of the ejecutor, etc.) 'Completed' not  fires NEVER, and
    -- all the cadena  quedaba to mitad of camino: 'main' with
    -- Size=(0,0,0,0) but Visible=true (osea invisible same as, because
    -- not has size), o the pill without return to mostrarse.
    --
    -- Now not  depends of 'Completed' in absoluto:  fires the
    -- Tween (for that  vea the animation when everything goes well) and in
    -- paralelo  wait the time ALREADY CONOCIDO of that animation with
    -- task.wait(), and to the end  FUERZA the value end to by hand. If the
    -- Tween  cancelo by it that sea, the value already quedo well puesto
    -- of all modos -- the window ALWAYS ends in the state
    -- correct,  vea o not the animation of by medio.
    -- Fantasma of the animation: a frame liviano (background and edge, without children)
    -- that does of window while  animates. The window real not  animates: nor
    -- its Size nor its Uiscale, because both obligan to the engine to recalcular the
    -- layout of all its controls in each fotograma (Roblox it confirma: a
    -- tween of Uiscale also provoca relayouts). Only appears o desaparece
    -- of golpe, a time. See SatUI.Options.WindowAnimation.
    local fantasma
    local function mostrarFantasma(posicion, tamano)
        if not fantasma then
            fantasma = Utils.Frame({
                ParentRef = sg, Size = tamano, Pos = posicion, Anchor = main.AnchorPoint,
                Color = main.BackgroundColor3, Radius = 14,
                Edge = true, ColorBorde = Theme.Border, EdgeThickness = 2,
            })
            fantasma.Active = false
        end
        fantasma.BackgroundColor3 = main.BackgroundColor3
        fantasma.BackgroundTransparency = main.BackgroundTransparency
        local trazoFantasma = fantasma:FindFirstChildOfClass("UIStroke")
        if trazoFantasma then trazoFantasma.Color = Theme.Border end
        fantasma.AnchorPoint = main.AnchorPoint
        fantasma.Position = posicion
        fantasma.Size = tamano
        fantasma.Visible = true
        return fantasma
    end

    local function alternarVentana(abrir)
        if animandoVentana or abrir == ventanaAbierta then return end
        animandoVentana = true
        ventanaAbierta = abrir

        -- Avoids that a operacion "vieja" (by example if the user
        -- alcanza to touch two times fast) pise the state of a more
        -- new that already this in curso.
        local idOperacion = idOperacionVentana + 1
        idOperacionVentana = idOperacion
        local function esOperacionVigente() return idOperacionVentana == idOperacion end

        local modoAnimacion = SatUI.Options.WindowAnimation
        if modoAnimacion == "auto" or modoAnimacion == nil then modoAnimacion = SatUI.Options.Animations end
        if modoAnimacion ~= "tamano" and modoAnimacion ~= "ninguna" then modoAnimacion = "fantasma" end

        if abrir then
            plegadoMini = false
            if alAbrirMini then alAbrirMini() end
            local tamanoObjetivo = UDim2.new(0, anchoXBase * factorAncho, 0, anchoYBase * factorAlto)
            Utils.Tween(pillRestaurar, {Size = UDim2.new(0, 0, 0, 0)}, SatUI.Motion.Expand, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)

            -- Returns always to the position original, without import to
            -- where the there is arrastrado the user before of cerrarla
            -- (in mode Mini returns exactly to where was).
            local posicionObjetivo = (capazMini and posRestauracionMini) or POSICION_ORIGINAL_VENTANA
            main.Position = posicionObjetivo
            if modoAnimacion == "tamano" then
                main.Visible = true
                main.Size = UDim2.new(0, 0, 0, 0)
                Utils._forzarAnimacion = true
                Utils.Tween(main, {Size = tamanoObjetivo}, SatUI.Motion.Modal, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
                Utils._forzarAnimacion = false
            elseif modoAnimacion == "ninguna" then
                main.Size = tamanoObjetivo
                main.Visible = true
            else
                main.Size = tamanoObjetivo
                local marco = mostrarFantasma(posicionObjetivo, UDim2.new(0, 0, 0, 0))
                Utils.Tween(marco, {Size = UDim2.new(0, tamanoObjetivo.X.Offset * escalaVigente, 0, tamanoObjetivo.Y.Offset * escalaVigente)},
                    SatUI.Motion.Modal, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
            end

            task.spawn(function()
                task.wait(SatUI.Motion.Expand) -- it that dura the tween of the pill
                if esOperacionVigente() then
                    pcall(function()
                        pillRestaurar.Visible = false
                        pillRestaurar.Size = UDim2.new(0, anchoPill, 0, 30)
                    end)
                end
                task.wait(math.max(0, SatUI.Motion.Modal - SatUI.Motion.Expand)) -- rest until cubrir the animation
                if esOperacionVigente() then
                    --  fuerza the state end EXACT,  there is visto
                    -- the animation complete o not.
                    pcall(function()
                        main.Size = tamanoObjetivo
                        main.Visible = true
                        if fantasma then fantasma.Visible = false end
                    end)
                    animandoVentana = false
                end
            end)
        else
            if capazMini then
                local p = main.Position
                local compensacion = 0
                if modoMini and plegadoMini then
                    local escalaVisual = (main.Size.Y.Offset > 0) and (main.AbsoluteSize.Y / main.Size.Y.Offset) or 1
                    compensacion = (anchoYBase * factorAlto - 34) * escalaVisual / 2
                end
                posRestauracionMini = UDim2.new(p.X.Scale, p.X.Offset, p.Y.Scale, p.Y.Offset + compensacion)
            end
            if modoAnimacion == "tamano" then
                Utils._forzarAnimacion = true
                Utils.Tween(main, {Size = UDim2.new(0, 0, 0, 0)}, SatUI.Motion.Expand, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)
                Utils._forzarAnimacion = false
            elseif modoAnimacion == "fantasma" then
                local tamanoActual = main.AbsoluteSize
                local marco = mostrarFantasma(main.Position, UDim2.new(0, tamanoActual.X, 0, tamanoActual.Y))
                main.Visible = false
                Utils.Tween(marco, {Size = UDim2.new(0, 0, 0, 0)}, SatUI.Motion.Expand, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)
            else
                main.Visible = false
            end

            task.spawn(function()
                task.wait(SatUI.Motion.Expand + 0.04)
                if not esOperacionVigente() then return end
                pcall(function()
                    main.Visible = false
                    if fantasma then fantasma.Visible = false end
                    if modoAnimacion == "tamano" then
                        main.Size = UDim2.new(0, 0, 0, 0) -- fuerza the size end by if the tween not arrived
                    end
                    pillRestaurar.Size = UDim2.new(0, 0, 0, 0)
                    pillRestaurar.Visible = true
                end)
                Utils.Tween(pillRestaurar, {Size = UDim2.new(0, anchoPill, 0, 30)}, SatUI.Motion.Modal, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
                task.wait(SatUI.Motion.Modal + 0.01)
                if esOperacionVigente() then
                    pcall(function() pillRestaurar.Size = UDim2.new(0, anchoPill, 0, 30) end)
                    animandoVentana = false
                end
            end)
        end
    end

    pillRestaurar.MouseButton1Click:Connect(function() alternarVentana(true) end)

    -- Bar superior
    local barraTitulo = Utils.Frame({
        ParentRef = main, Size = UDim2.new(1, 0, 0, 34),
        Color = estiloPlano and Theme.Panel or Theme.Background, Radius = 10,
    })
    barraTitulo.Active = true
    SatUI:Register(barraTitulo, "BackgroundColor3", estiloPlano and "Panel" or "Background")

    if SatUI._estiloPremium then
        -- Line of accent under the title, desvanecida in the extremos.
        local linea = Utils.Frame({
            ParentRef = barraTitulo, Size = UDim2.new(1, -24, 0, 1),
            Pos = UDim2.new(0, 12, 1, -1), Color = Theme.Accent, Radius = false,
        })
        linea.ZIndex = barraTitulo.ZIndex + 1
        SatUI:Register(linea, "BackgroundColor3", "Accent")
        linea.Size = UDim2.new(1, -24, 0, 2)
        local desvanecido = Instance.new("UIGradient")
        desvanecido.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.5, 0),
            NumberSequenceKeypoint.new(1, 1),
        })
        desvanecido.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(215, 165, 255))
        desvanecido.Parent = linea
    end

    local tapa = Utils.Frame({
        ParentRef = barraTitulo,
        Size = UDim2.new(1, 0, 0, 10),
        Pos = UDim2.new(0, 0, 1, -10),
        Color = estiloPlano and Theme.Panel or Theme.Background, Radius = false,
    })
    SatUI:Register(tapa, "BackgroundColor3", estiloPlano and "Panel" or "Background")

    -- Gradient horizontal very sutil in the header (Background →
    -- +8% toward white). Gives a sensacion of "profundidad" without
    -- alterar the color percibido of the theme. Horizontal (not vertical)
    -- to purpose: the 'tapa' inferior of the header (10px that cubren
    -- the edges redondeados) tapa the part of below, and with a
    -- gradiente vertical  veria a corte visible there.
    local function secuenciaHeader()
        local base = Theme.Background
        return ColorSequence.new(base, base:Lerp(Color3.new(1, 1, 1), 0.08))
    end
    local gradHeader = Instance.new("UIGradient")
    gradHeader.Rotation = 0
    gradHeader.Color = secuenciaHeader()
    gradHeader.Parent = barraTitulo
    SatUI:Register(gradHeader, "Color", secuenciaHeader)

    -- Same gradiente in the 'tapa' inferior (by below).  applies
    -- the same, with the same Rotation=0, for that the gradient 
    -- vea continuo between header and tapa -- without the, the part inferior
    -- (10px) would remain in color flat and  notaria the discontinuidad.
    local gradTapa = Instance.new("UIGradient")
    gradTapa.Rotation = 0
    gradTapa.Color = secuenciaHeader()
    gradTapa.Parent = tapa
    SatUI:Register(gradTapa, "Color", secuenciaHeader)

    local lineaAcento = Utils.Frame({
        ParentRef = main, Size = UDim2.new(1, -24, 0, 2),
        Pos = UDim2.new(0, 12, 0, 33), Color = Theme.Accent, Radius = false,
    })
    lineaAcento.ZIndex = barraTitulo.ZIndex + 2
    SatUI:Register(lineaAcento, "BackgroundColor3", "Accent")
    local gradLinea = Instance.new("UIGradient")
    gradLinea.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1),
        NumberSequenceKeypoint.new(0.2, 0.15),
        NumberSequenceKeypoint.new(0.8, 0.15),
        NumberSequenceKeypoint.new(1, 1),
    })
    gradLinea.Parent = lineaAcento

    -- Reutiliza the connection global of EventManager
    Utils.Draggable(barraTitulo, main, EventManager)

    -- Indicador of saved (SatUI.Options.SaveIndicator): a puntito in
    -- the corner of the bar of title. Gris without changes, amber with changes
    -- pendientes and green a par of seconds after the autosave.
    if SatUI.Options.SaveIndicator == true and config.AutoSave ~= false then
        local punto = Utils.Frame({
            ParentRef = barraTitulo, Size = UDim2.new(0, 7, 0, 7), Pos = UDim2.new(1, -5, 0, 6),
            Anchor = Vector2.new(0.5, 0.5), Color = Theme.Off, Radius = 4,
        })
        punto.Name = "SaveIndicator"
        local tokenGuardado = 0
        alCambiarEstadoGuardado = function(estado)
            if not punto.Parent then return end
            tokenGuardado = tokenGuardado + 1
            local mio = tokenGuardado
            if estado == "pendiente" then
                Utils.Tween(punto, {BackgroundColor3 = Theme.Notice}, SatUI.Motion.Hover)
            elseif estado == "error" then
                -- Red fixed until that a saved termine well.
                Utils.Tween(punto, {BackgroundColor3 = Color3.fromRGB(220, 70, 70)}, SatUI.Motion.Hover)
            else
                Utils.Tween(punto, {BackgroundColor3 = Theme.Achieved}, SatUI.Motion.Hover)
                task.delay(2, function()
                    if tokenGuardado == mio and punto.Parent then
                        Utils.Tween(punto, {BackgroundColor3 = Theme.Off}, SatUI.Motion.Page)
                    end
                end)
            end
        end
    end

    -- Watermark (optional): etiqueta arrastrable over the screen, with the
    -- colors of the theme. Lives in the ScreenGui, thus that  goes with the interface.
    if type(config.Watermark) == "string" and config.Watermark ~= "" then
        local fondoMarca = Utils.BaseButton({
            ParentRef = sg, Size = UDim2.new(0, 0, 0, 24), Pos = UDim2.new(0, 14, 0, 14),
            Color = Theme.Panel, Fade = 0.1, Radius = 6,
        })
        fondoMarca.AutomaticSize = Enum.AutomaticSize.X
        SatUI:Register(fondoMarca, "BackgroundColor3", "Panel")
        local trazoMarca = Utils.Stroke(fondoMarca, Theme.Border, 1, 0.3)
        SatUI:Register(trazoMarca, "Color", "Border")
        local padMarca = Instance.new("UIPadding")
        padMarca.PaddingLeft, padMarca.PaddingRight = UDim.new(0, 10), UDim.new(0, 10)
        padMarca.Parent = fondoMarca
        local lblMarca = Utils.Text({
            ParentRef = fondoMarca, Text = config.Watermark,
            Size = UDim2.new(0, 0, 1, 0), Pos = UDim2.new(0, 0, 0, 0),
            Size = 12, Source = Enum.Font.GothamMedium, ThemeColor = "AccentLight",
        })
        lblMarca.AutomaticSize = Enum.AutomaticSize.X
        Utils.Draggable(fondoMarca, fondoMarca, EventManager)
    end

    local zonasBorde = {}
    local bordesSiempre = config.DraggableEdges == true
    if (config.DraggableEdges == nil and capazMini) or bordesSiempre then
        local ANCHO_BORDE = 8
        for _, borde in ipairs({
            { Size = UDim2.new(0, ANCHO_BORDE, 1, -34), Pos = UDim2.new(0, 0, 0, 34) },
            { Size = UDim2.new(0, ANCHO_BORDE, 1, -34), Pos = UDim2.new(1, -ANCHO_BORDE, 0, 34) },
            { Size = UDim2.new(1, 0, 0, ANCHO_BORDE), Pos = UDim2.new(0, 0, 1, -ANCHO_BORDE) },
        }) do
            local zonaBorde = Utils.Frame({
                ParentRef = main, Size = borde.Size, Pos = borde.Pos,
                Fade = 1, Radius = false,
            })
            zonaBorde.Active = true
            zonaBorde.ZIndex = 20
            zonaBorde.Visible = modoMini or bordesSiempre
            zonasBorde[#zonasBorde + 1] = zonaBorde
            Utils.Draggable(zonaBorde, main, EventManager)
        end
    end

    -- The title and the subtitulo use everything the width libre of the bar (until the
    -- buttons). The title goes in the color of text main and the version of
    -- SatUI of the subtitulo  resalta with the color of accent.
    local claveColorTitulo = "Text"
    local lblTitulo = Utils.Text({
        ParentRef = barraTitulo, Text = titulo,
        Pos = UDim2.new(0, 12, 0, 2),
        Size = UDim2.new(1, -108, 0, 18),
        Source = Enum.Font.GothamBold, Size = 15, Color = Theme[claveColorTitulo],
        Category = "titulo", Truncate = true,
    })
    SatUI:Register(lblTitulo, "TextColor3", claveColorTitulo)
    if SatUI._estiloPremium then
        local tinte = Instance.new("UIGradient")
        tinte.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
            ColorSequenceKeypoint.new(0.35, Color3.fromRGB(215, 190, 255)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(215, 165, 255)),
        })
        tinte.Parent = lblTitulo
    end
    local entradaTitulo
    for indice = #registroEscalaTexto, math.max(1, #registroEscalaTexto - 6), -1 do
        if registroEscalaTexto[indice].instancia == lblTitulo then entradaTitulo = registroEscalaTexto[indice] break end
    end

    local function subtituloConAcento()
        local base = tostring(config.Subtitle or "by s4tr1x")
        base = base:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
        local c = Theme.AccentLight
        local hex = string.format("#%02X%02X%02X",
            math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
        return base .. '  •  <font color="' .. hex .. '">SatUI v' .. SatUI.Version .. '</font>'
    end
    local lblSub = Utils.Text({
        ParentRef = barraTitulo, Text = subtituloConAcento(),
        Pos = UDim2.new(0, 12, 0, 19),
        Size = UDim2.new(1, -108, 0, 13),
        RichText = true,
        -- Contrast ajustado (0.35 -> 0.22): seguia being legible,
        -- but more apagado of it necessary for a text that incluye
        -- info useful (autor + version of SatUI), not only decorativo.
        Size = 11, Color = Theme.TextDark, TextFade = 0.22,
        Category = "titulo", Truncate = true,
    })
    SatUI:Register(lblSub, "TextColor3", "TextDark")
    SatUI:Register(lblSub, "Text", subtituloConAcento)
    for indice = #registroEscalaTexto, math.max(1, #registroEscalaTexto - 6), -1 do
        if registroEscalaTexto[indice].instancia == lblSub then
            registroEscalaTexto[indice].medirSinEtiquetas = true
            break
        end
    end
    local posTituloCompleto, tamTituloCompleto, alineacionTituloCompleto = lblTitulo.Position, lblTitulo.Size, lblTitulo.TextYAlignment
    local flechaMini, zonaTitulo, grupoBotonesMini, btnModoFull, escalaBtnModo
    if capazMini then
        flechaMini = Instance.new("ImageLabel")
        flechaMini.BackgroundTransparency = 1
        flechaMini.Image = "rbxassetid://83472139709682"
        flechaMini.ScaleType = Enum.ScaleType.Fit
        flechaMini.Size = UDim2.new(0, 14, 0, 14)
        flechaMini.AnchorPoint = Vector2.new(0.5, 0.5)
        flechaMini.Position = UDim2.new(0, 14, 0.5, 0)
        flechaMini.Rotation = 180
        flechaMini.Parent = barraTitulo
        SatUI:Register(flechaMini, "ImageColor3", "TextDark")

        zonaTitulo = Utils.Frame({
            ParentRef = barraTitulo, Size = UDim2.new(1, -140, 1, 0),
            Fade = 1, Radius = false,
        })
        zonaTitulo.ZIndex = barraTitulo.ZIndex + 3

        local animandoPliegue = false
        local function alternarPliegueMini(plegar, instantaneo)
            if not modoMini then return end
            if instantaneo then
                if plegar == plegadoMini then return end
                plegadoMini = plegar
                if tweenApertura then pcall(function() tweenApertura:Cancel() end) end
                local altoCompleto = anchoYBase * factorAlto
                local base = POSICION_ORIGINAL_VENTANA
                local desplazamiento = plegar and ((34 - altoCompleto) * Utils.UIScaleFactor(main) / 2) or 0
                main.Size = UDim2.new(0, anchoXBase * factorAncho, 0, plegar and 34 or altoCompleto)
                main.Position = UDim2.new(base.X.Scale, base.X.Offset, base.Y.Scale, base.Y.Offset + desplazamiento)
                flechaMini.Rotation = plegar and 0 or 180
                return
            end
            if plegar == plegadoMini or animandoPliegue or animandoVentana or not ventanaAbierta then return end
            animandoPliegue = true
            plegadoMini = plegar
            local altoCompleto = anchoYBase * factorAlto
            local altoNuevo = plegar and 34 or altoCompleto
            local altoVisualActual = main.AbsoluteSize.Y
            local escalaVisual = (main.Size.Y.Offset > 0) and (altoVisualActual / main.Size.Y.Offset) or 1
            local desplazamiento = (altoNuevo * escalaVisual - altoVisualActual) / 2
            local p = main.Position
            local nuevaPos = UDim2.new(p.X.Scale, p.X.Offset, p.Y.Scale, p.Y.Offset + desplazamiento)
            local nuevoTam = UDim2.new(0, anchoXBase * factorAncho, 0, altoNuevo)
            Utils.Tween(main, {Size = nuevoTam, Position = nuevaPos}, SatUI.Motion.Page,
                plegar and SatUI.Motion.EaseOut2 or SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
            Utils.Tween(flechaMini, {Rotation = plegar and 0 or 180}, SatUI.Motion.Hover)
            task.delay(SatUI.Motion.Page + 0.02, function()
                if ventanaAbierta and plegadoMini == plegar then
                    pcall(function() main.Size = nuevoTam; main.Position = nuevaPos end)
                    if not plegar then mantenerEnPantalla() end
                end
                animandoPliegue = false
            end)
        end
        alAbrirMini = function() flechaMini.Rotation = 180 end
        controlPliegueMini = alternarPliegueMini
        if plegadoInicial then
            aplicarPliegueInicial = function() alternarPliegueMini(true, true) end
        end

        local inicioClic, tiempoClic = nil, 0
        SatUI:RegisterConnection(zonaTitulo.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                inicioClic = Vector2.new(input.Position.X, input.Position.Y)
                tiempoClic = os.clock()
            end
        end))
        SatUI:RegisterConnection(zonaTitulo.InputEnded:Connect(function(input)
            if inicioClic and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
                local fin = Vector2.new(input.Position.X, input.Position.Y)
                local esToque = (fin - inicioClic).Magnitude < 8 and (os.clock() - tiempoClic) < 0.35
                inicioClic = nil
                if esToque then alternarPliegueMini(not plegadoMini) end
            end
        end))
    end

    -- Buttons close / minimize
    local TAMANO_ICONO       = 20 -- size visible of the icon (flat, without background)
    local TAMANO_MINIMO_TOQUE = 32 -- size minimo of the area touch invisible

    local actualizadoresBotones = {}
    local function crearCompensadorTamano(boton)
        local escalaBoton = Instance.new("UIScale")
        escalaBoton.Parent = boton
        local function actualizar()
            local escalaGlobal = escalaUI.Scale
            if escalaGlobal <= 0 then escalaGlobal = 1 end
            -- Only compensa the AREA TOUCH (invisible), never the icon
            local escalaBase = math.max(1, TAMANO_MINIMO_TOQUE / (TAMANO_ICONO * escalaGlobal))
            escalaBoton:SetAttribute("__SatUI_BaseScale", escalaBase)
            escalaBoton.Scale = escalaBase
        end
        actualizar()
        table.insert(actualizadoresBotones, actualizar)
        return escalaBoton
    end

    -- ── Confirmation before of remove the interface ──────────────────
    -- The button "✕" asks confirmar before of destroy the window.
    -- Destruccion of the interface with the same cleanup of registros that
    -- Window:Destroy() (sg.Destroying already cancels tweens/loops activos).
    local function destruirInterfaz()
        registroTema         = {}
        indiceBusqueda       = {}
        registroEscalaTexto  = {}
        SatUI.Elements     = nuevaTablaElementos()
        _keybindsRegistrados = {}
        seccionesRegistradas = {}
        sg:Destroy()
    end

    local function mostrarConfirmacionDestruir()
        SatUI:Confirm({
            Title = "⚠️ ¿Cerrar la interfaz?",
            Content = "This action cannot be undone. The interface will close and all its connections will be removed.",
            Width = 280,
            CancelButton = { Text = "Cancelar" },
            AcceptButton = { Text = "Cerrar", Variant = "danger", Callback = function() destruirInterfaz() end },
        })
    end

    local btnCerrar = Utils.BaseButton({
        ParentRef = barraTitulo,
        Size = UDim2.new(0, TAMANO_ICONO + 12, 0, TAMANO_ICONO + 6),
        Pos = UDim2.new(1, -20, 0, 17), Anchor = Vector2.new(0.5, 0.5),
        Color = Color3.fromRGB(200, 60, 60), Fade = 1, Radius = 6,
    })
    -- Icon "X" dibujado with two barras rotadas, in time of the emoji ❌: the emoji
    -- changes of shape and of color according to the font of each ejecutor. Same pattern
    -- that the tilde of Checkbox.
    local barrasX = {}
    -- Style modern: the X reposa in gris and  pone roja only to the pass the
    -- cursor (o to the tocarla), for that not llame the atencion everything the time.
    local colorXRojo  = Color3.fromRGB(232, 76, 76)
    local colorXReposo = estiloModerno and Color3.fromRGB(150, 154, 163) or colorXRojo
    for _, rotacion in ipairs({45, -45}) do
        local barraX = Utils.Frame({
            ParentRef = btnCerrar, Size = UDim2.new(0, 18, 0, 3),
            Pos = UDim2.new(0.5, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5),
            Color = colorXReposo, Radius = 2,
        })
        barraX.Rotation = rotacion
        barrasX[#barrasX + 1] = barraX
    end
    local imgX = Utils.IconOverShapes("cerrar", btnCerrar, barrasX, colorXReposo, 28)
    if SatUI._estiloPremium then Utils.Chip(btnCerrar, imgX, barrasX, 14) end
    if estiloModerno then
        local function colorearX(color)
            for _, b in ipairs(barrasX) do Utils.Tween(b, {BackgroundColor3 = color}, SatUI.Motion.Hover) end
            if imgX then Utils.Tween(imgX, {ImageColor3 = color}, SatUI.Motion.Hover) end
        end
        btnCerrar.MouseEnter:Connect(function() colorearX(colorXRojo) end)
        btnCerrar.MouseLeave:Connect(function() colorearX(colorXReposo) end)
        btnCerrar.MouseButton1Down:Connect(function() colorearX(colorXRojo) end)
    end
    -- Leve destello of color to the touch (feedback sutil, without box fixed) —
    -- style flat type Rayfield in time of a button solido always visible.
    btnCerrar.MouseButton1Down:Connect(function()
        Utils.Tween(btnCerrar, {BackgroundTransparency = 0.75}, SatUI.Motion.FlashIn)
    end)
    btnCerrar.MouseButton1Up:Connect(function()
        Utils.Tween(btnCerrar, {BackgroundTransparency = 1}, SatUI.Motion.Hover)
    end)
    Utils.ReliableClick(btnCerrar, function()
        -- SatUI.Options.ConfirmClose = false: the X destroys direct.
        if SatUI.Options.ConfirmClose == false then
            destruirInterfaz()
        else
            mostrarConfirmacionDestruir()
        end
    end)
    local escalaBtnCerrar = crearCompensadorTamano(btnCerrar)

    -- The area touch invisible of each button is more grande that its
    -- icon visible (crearCompensadorTamano the agranda to
    -- SIZE_MINIMO_TAP of diametro, for that sea more facil tocarlos
    -- in movil), thus that the separacion between the centros of "close"
    -- and "minimize" has that be suficiente for that those zonas
    -- invisibles tampoco  pisen between if -- not only the icons
    -- visibles.
    local btnMin = Utils.BaseButton({
        ParentRef = barraTitulo,
        Size = UDim2.new(0, TAMANO_ICONO + 12, 0, TAMANO_ICONO + 6),
        Pos = UDim2.new(1, -62, 0, 17), Anchor = Vector2.new(0.5, 0.5),
        Color = Theme.BackgroundDark, Fade = 1, Radius = 6,
    })
    local lineaMin = Utils.Frame({
        ParentRef = btnMin, Size = UDim2.new(0, 16, 0, 3),
        Pos = UDim2.new(0.5, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5),
        Color = Theme.TextDark, Radius = 2,
    })
    SatUI:Register(lineaMin, "BackgroundColor3", "TextDark")
    local imgMin = Utils.IconOverShapes("minimizar", btnMin, {lineaMin}, Theme.TextDark, 28, "TextDark")
    if SatUI._estiloPremium then Utils.Chip(btnMin, imgMin, {lineaMin}, 12) end
    SatUI:Register(btnMin, "BackgroundColor3", "BackgroundDark")
    btnMin.MouseButton1Down:Connect(function()
        Utils.Tween(btnMin, {BackgroundTransparency = 0.7}, SatUI.Motion.FlashIn)
    end)
    btnMin.MouseButton1Up:Connect(function()
        Utils.Tween(btnMin, {BackgroundTransparency = 1}, SatUI.Motion.Hover)
    end)
    local xTags = -86
    local contenedorTags

    local function crearGlifoModo(boton, nombreIcono, emoji, tamanoIcono)
        local etiqueta = Utils.Text({
            ParentRef = boton, Text = emoji,
            Size = UDim2.new(1, 0, 1, 0), Pos = UDim2.new(0, 0, 0, 0),
            Alignment = Enum.TextXAlignment.Center, Size = 16,
        })
        etiqueta.TextYAlignment = Enum.TextYAlignment.Center
        local asset, respaldo, color = Utils.ResolveIcon("@" .. nombreIcono)
        if SatUI.Options.CustomIcons == true and asset then
            etiqueta.Text = ""
            local img = Utils.IconImage(boton, asset, color or Theme.Text, tamanoIcono, UDim2.new(0.5, 0, 0.5, 0), etiqueta, respaldo)
            if not color then SatUI:Register(img, "ImageColor3", "Text") end
        end
    end

    local function prepararBotonConRebote(boton)
        local glifo = Instance.new("Frame")
        glifo.BackgroundTransparency = 1
        glifo.BorderSizePixel = 0
        glifo.AnchorPoint = Vector2.new(0.5, 0.5)
        glifo.Position = UDim2.new(0.5, 0, 0.5, 0)
        glifo.Size = UDim2.new(1, 0, 1, 0)
        glifo.Parent = boton
        local rebote = Instance.new("UIScale")
        rebote.Parent = glifo
        SatUI:RegisterConnection(boton.MouseButton1Down:Connect(function()
            Utils.Tween(boton, {BackgroundTransparency = 0.7}, SatUI.Motion.FlashIn)
            Utils.Tween(rebote, {Scale = 0.78}, SatUI.Motion.FlashIn)
        end))
        local function soltar()
            Utils.Tween(boton, {BackgroundTransparency = 1}, SatUI.Motion.Hover)
            Utils.Tween(rebote, {Scale = 1}, SatUI.Motion.Press, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
        end
        SatUI:RegisterConnection(boton.MouseButton1Up:Connect(soltar))
        SatUI:RegisterConnection(boton.MouseLeave:Connect(soltar))
        return glifo
    end

    if permiteModo then
        btnModoFull = Utils.BaseButton({
            ParentRef = barraTitulo,
            Size = UDim2.new(0, TAMANO_ICONO + 12, 0, TAMANO_ICONO + 6),
            Pos = UDim2.new(1, -104, 0, 17), Anchor = Vector2.new(0.5, 0.5),
            Color = Theme.BackgroundDark, Fade = 1, Radius = 6,
        })
        crearGlifoModo(prepararBotonConRebote(btnModoFull), "contraer", "⤡", 22)
        Utils.ReliableClick(btnModoFull, function()
            if controlCambiarModo then controlCambiarModo(true) end
        end)
        escalaBtnModo = crearCompensadorTamano(btnModoFull)
    end

    do
        local escalaBtnMin = crearCompensadorTamano(btnMin)
        local function reposicionarBotonMin()
            if not btnMin.Parent then return end
            local x, xT = -62, -86
            if SatUI.Capabilities.IsTouch then
                local anchoCerrar = btnCerrar.Size.X.Offset * escalaBtnCerrar.Scale
                local anchoMin = btnMin.Size.X.Offset * escalaBtnMin.Scale
                x = -math.ceil(20 + anchoCerrar / 2 + anchoMin / 2)
                xT = x - math.ceil(anchoMin / 2) - 4
            end
            if btnModoFull then
                local separacion = 42
                if SatUI.Capabilities.IsTouch then
                    separacion = math.ceil((btnMin.Size.X.Offset * escalaBtnMin.Scale + btnModoFull.Size.X.Offset * escalaBtnModo.Scale) / 2) + 2
                end
                btnModoFull.Position = UDim2.new(1, x - separacion, 0, 17)
                xT = xT - separacion
            end
            btnMin.Position = UDim2.new(1, x, 0, 17)
            xTags = xT
            if contenedorTags then
                contenedorTags.Position = UDim2.new(1, xTags, 0, 17)
            end
        end
        reposicionarBotonMin()
        table.insert(actualizadoresBotones, reposicionarBotonMin)
        SatUI:RegisterConnection(SatUI.Events.KindChanged:Connect(reposicionarBotonMin))
    end

    Utils.ReliableClick(btnMin, function()
        alternarVentana(false)
    end)

    if capazMini then
        local ANCHO_BTN_MINI = 32
        local cantidadBotones = 3 + (permiteModo and 1 or 0)
        local anchoGrupoMini = cantidadBotones * ANCHO_BTN_MINI
        grupoBotonesMini = Instance.new("Frame")
        grupoBotonesMini.BackgroundTransparency = 1
        grupoBotonesMini.BorderSizePixel = 0
        grupoBotonesMini.AnchorPoint = Vector2.new(1, 0.5)
        grupoBotonesMini.Position = UDim2.new(1, -4, 0, 17)
        grupoBotonesMini.Size = UDim2.new(0, anchoGrupoMini, 0, 34)
        grupoBotonesMini.Parent = barraTitulo

        local disposicionBotones = Instance.new("UIListLayout")
        disposicionBotones.FillDirection = Enum.FillDirection.Horizontal
        disposicionBotones.HorizontalAlignment = Enum.HorizontalAlignment.Right
        disposicionBotones.VerticalAlignment = Enum.VerticalAlignment.Center
        disposicionBotones.SortOrder = Enum.SortOrder.LayoutOrder
        disposicionBotones.Parent = grupoBotonesMini

        local function nuevoBotonMini(orden, colorFondo)
            local boton = Utils.BaseButton({
                ParentRef = grupoBotonesMini, Size = UDim2.new(0, ANCHO_BTN_MINI, 0, 34),
                Color = colorFondo, Fade = 1, Radius = 6,
            })
            boton.LayoutOrder = orden
            return boton, prepararBotonConRebote(boton)
        end

        local btnGuardar, glifoGuardar = nuevoBotonMini(1, Theme.BackgroundDark)
        crearGlifoModo(glifoGuardar, "guardar", "💾", 26)
        Utils.ReliableClick(btnGuardar, function()
            local ok = controlGuardadoMini and controlGuardadoMini()
            SatUI:Notify({
                Title = "Guardado manual",
                Text = ok and "Configuration saved" or "No se pudo guardar",
                Duration = 1.5,
            })
        end)

        if permiteModo then
            local btnExpandir, glifoExpandir = nuevoBotonMini(2, Theme.BackgroundDark)
            crearGlifoModo(glifoExpandir, "expandir", "⤢", 26)
            Utils.ReliableClick(btnExpandir, function()
                if controlCambiarModo then controlCambiarModo(false) end
            end)
        end

        local miniMin, glifoMin = nuevoBotonMini(3, Theme.BackgroundDark)
        local lineaMiniMin = Utils.Frame({
            ParentRef = glifoMin, Size = UDim2.new(0, 18, 0, 3),
            Pos = UDim2.new(0.5, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5),
            Color = Theme.TextDark, Radius = 2,
        })
        SatUI:Register(lineaMiniMin, "BackgroundColor3", "TextDark")
        Utils.IconOverShapes("minimizar", glifoMin, {lineaMiniMin}, Theme.TextDark, 30, "TextDark")
        Utils.ReliableClick(miniMin, function()
            alternarVentana(false)
        end)

        local miniCerrar, glifoCerrar = nuevoBotonMini(4, Color3.fromRGB(200, 60, 60))
        local barrasMiniX = {}
        for _, rotacion in ipairs({45, -45}) do
            local barra = Utils.Frame({
                ParentRef = glifoCerrar, Size = UDim2.new(0, 20, 0, 3),
                Pos = UDim2.new(0.5, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5),
                Color = Color3.fromRGB(232, 76, 76), Radius = 2,
            })
            barra.Rotation = rotacion
            barrasMiniX[#barrasMiniX + 1] = barra
        end
        Utils.IconOverShapes("cerrar", glifoCerrar, barrasMiniX, Color3.fromRGB(232, 76, 76), 30)
        Utils.ReliableClick(miniCerrar, function()
            if SatUI.Options.ConfirmClose == false then
                destruirInterfaz()
            else
                mostrarConfirmacionDestruir()
            end
        end)

        aplicarPielMini = function(esMini)
            lblSub.Visible = not esMini
            if esMini then
                lblTitulo.Position = UDim2.new(0, 28, 0, 0)
                lblTitulo.Size = UDim2.new(1, -(28 + anchoGrupoMini + 8), 0, 34)
                lblTitulo.TextYAlignment = Enum.TextYAlignment.Center
                zonaTitulo.Size = UDim2.new(1, -(anchoGrupoMini + 8), 1, 0)
            else
                lblTitulo.Position, lblTitulo.Size = posTituloCompleto, tamTituloCompleto
                lblTitulo.TextYAlignment = alineacionTituloCompleto
            end
            if entradaTitulo then
                local baseTitulo = esMini and 18 or 15
                if entradaTitulo.base ~= baseTitulo then
                    entradaTitulo.base = baseTitulo
                    calcularYAplicarTamano(entradaTitulo)
                end
            end
            flechaMini.Visible = esMini
            zonaTitulo.Visible = esMini
            grupoBotonesMini.Visible = esMini
            btnCerrar.Visible = not esMini
            btnMin.Visible = not esMini
            if btnModoFull then btnModoFull.Visible = not esMini end
            if contenedorTags then contenedorTags.Visible = not esMini end
            for _, zona in ipairs(zonasBorde) do zona.Visible = esMini or bordesSiempre end
        end
        aplicarPielMini(modoMini)
    end

    -- Every time that changes the scale general (auto by resolution, o the
    -- slider manual "Size of the interface"),  recalculan the
    -- compensadores of the buttons for that mantengan its size minimum
    -- comfortable of touch.
    SatUI:RegisterConnection(
        escalaUI:GetPropertyChangedSignal("Scale"):Connect(function()
            for _, actualizar in ipairs(actualizadoresBotones) do
                pcall(actualizar)
            end
        end)
    )

    -- Reference to main for AddBuiltinTab
    local Ventana_main = main

    -- Orientation: "vertical" (sidebar) o "horizontal" (top bar)
    local modoHorizontal = config.Orientation == "horizontal"

    -- Bar side (tabs verticales)
    -- ScrollingFrame (not Frame flat): with many tabs (15+), the
    -- bar side  desbordaba toward below without shape of scrollear
    -- -- to difference of barraHoriz (more below), that always was
    -- scrolleable in its eje. Same configuration that that, but in And.
    local barraLat = Instance.new("ScrollingFrame")
    barraLat.Size                  = UDim2.new(0, 150, 1, -34)
    barraLat.Position              = UDim2.new(0, 0, 0, 34)
    barraLat.BackgroundColor3      = Theme.LightPanel
    barraLat.BorderSizePixel       = 0
    barraLat.Visible               = not modoHorizontal and not modoMini
    barraLat.ScrollingDirection    = Enum.ScrollingDirection.Y
    barraLat.CanvasSize            = UDim2.new(0, 0, 0, 0)
    barraLat.AutomaticCanvasSize   = Enum.AutomaticSize.Y
    barraLat.ScrollBarThickness    = 3
    barraLat.ScrollBarImageColor3  = Theme.Accent
    barraLat.Parent                = main
    SatUI:Register(barraLat, "BackgroundColor3", "LightPanel")

    local layoutTabs = Instance.new("UIListLayout")
    layoutTabs.Padding   = UDim.new(0, 4)
    layoutTabs.SortOrder = Enum.SortOrder.LayoutOrder
    layoutTabs.Parent    = barraLat

    local padTabs = Instance.new("UIPadding")
    padTabs.PaddingTop   = UDim.new(0, 8)
    padTabs.PaddingLeft  = UDim.new(0, 6)
    padTabs.PaddingRight = UDim.new(0, 6)
    padTabs.Parent       = barraLat

    -- Bar horizontal (tabs horizontales, always creada, hides according to orientacion)
    local barraHoriz = Instance.new("ScrollingFrame")
    barraHoriz.Size                  = UDim2.new(1, -166, 0, 46) -- leaves sitio to the search box
    barraHoriz.Position              = UDim2.new(0, 0, 0, 34)
    barraHoriz.BackgroundColor3      = Theme.LightPanel
    barraHoriz.BorderSizePixel       = 0
    barraHoriz.Visible               = modoHorizontal and not modoMini
    barraHoriz.ScrollingDirection    = Enum.ScrollingDirection.X
    barraHoriz.CanvasSize            = UDim2.new(0, 0, 0, 0)
    barraHoriz.AutomaticCanvasSize   = Enum.AutomaticSize.X
    barraHoriz.ScrollBarThickness    = 3
    barraHoriz.ScrollBarImageColor3  = Theme.Accent
    barraHoriz.Parent                = main
    SatUI:Register(barraHoriz, "BackgroundColor3", "LightPanel")

    -- Backdrop of all the franja, also detras of the search box.
    do
        local franja = Utils.Frame({
            ParentRef = main, Size = UDim2.new(1, 0, 0, 46), Pos = UDim2.new(0, 0, 0, 34),
            Color = Theme.LightPanel, Radius = false,
        })
        franja.ZIndex = 0
        franja.Visible = barraHoriz.Visible
        SatUI:Register(franja, "BackgroundColor3", "LightPanel")
        SatUI:RegisterConnection(barraHoriz:GetPropertyChangedSignal("Visible"):Connect(function()
            franja.Visible = barraHoriz.Visible
        end))
    end

    local layoutHoriz = Instance.new("UIListLayout")
    layoutHoriz.FillDirection       = Enum.FillDirection.Horizontal
    layoutHoriz.Padding             = UDim.new(0, 4)
    layoutHoriz.SortOrder           = Enum.SortOrder.LayoutOrder
    layoutHoriz.VerticalAlignment   = Enum.VerticalAlignment.Center
    layoutHoriz.Parent              = barraHoriz

    local padHoriz = Instance.new("UIPadding")
    padHoriz.PaddingLeft  = UDim.new(0, 8)
    padHoriz.PaddingRight = UDim.new(0, 8)
    padHoriz.PaddingTop   = UDim.new(0, 4)
    padHoriz.PaddingBottom = UDim.new(0, 4)
    padHoriz.Parent       = barraHoriz

    -- Container of paginas — position according to orientacion active
    local function posContenedor()
        if modoMini then
            return UDim2.new(0, 0, 0, 34), UDim2.new(1, 0, 1, -34)
        elseif modoHorizontal then
            return UDim2.new(0, 0, 0, 80), UDim2.new(1, 0, 1, -80)
        else
            return UDim2.new(0, 150, 0, 34), UDim2.new(1, -150, 1, -34)
        end
    end

    local posP, sizeP = posContenedor()
    local contenedorPaginas = Utils.Frame({
        ParentRef = main,
        Size = sizeP, Pos = posP,
        Fade = 1, Radius = false,
    })

    local function aplicarTransparenciaVentana(valor)
        local transparencia = math.clamp(tonumber(valor) or 0, 0, 0.6)
        for _, marco in ipairs({ main, barraTitulo, tapa, barraLat }) do
            marco.BackgroundTransparency = transparencia
        end
        if SatUI.Options.ControlsTransparency == true then
            SatUI._transp.actualizar(main, transparencia * 0.6)
        elseif SatUI._transp.valor > 0 then
            SatUI._transp.actualizar(main, 0)
        end
    end
    aplicarTransparenciaVentana(config.Fade)

    SatUI:RegisterConnection(
        UserInputService.InputBegan:Connect(function(input, procesado)
            if not procesado and input.KeyCode == teclaUI then
                alternarVentana(not ventanaAbierta)
            end
        end)
    )

    local Window = {Tabs = {}}

    -- The tabs  reparten the space. To partir of the sexta,  desplaza.
    function Window:_DistributeTabs()
        local total = #self.Tabs
        if total == 0 then return end
        local enPantalla = math.min(total, 5)
        local premium = SatUI._estiloPremium

        if barraLat.Visible and barraLat.AbsoluteSize.Y > 0 then
            local libre = barraLat.AbsoluteSize.Y / Utils.UIScaleFactor(barraLat) - 16
            local esTab = {}
            for _, t in ipairs(self.Tabs) do esTab[t.ButtonSide] = true end
            -- The search box and otros elementos fijos ocupan its part.
            for _, hijo in ipairs(barraLat:GetChildren()) do
                if hijo:IsA("GuiObject") and hijo.Visible and not esTab[hijo] then
                    libre = libre - hijo.Size.Y.Offset - layoutTabs.Padding.Offset
                end
            end
            local hueco = premium and 6 or 4
            layoutTabs.Padding = UDim.new(0, hueco)
            local alto = math.clamp(math.floor((libre - hueco * (enPantalla - 1)) / enPantalla),
                premium and 40 or 34, premium and 46 or 40)
            for _, t in ipairs(self.Tabs) do
                local final = math.max(alto, t.ButtonSide:GetAttribute("AltoTexto") or 0)
                if t.ButtonSide.Size.Y.Offset ~= final then
                    t.ButtonSide.Size = UDim2.new(1, 0, 0, final)
                end
            end
        end

        local anchoBarra = 0
        if barraHoriz.AbsoluteSize.X > 0 then
            anchoBarra = barraHoriz.AbsoluteSize.X / Utils.UIScaleFactor(barraHoriz) - 16
        end
        local parejo = anchoBarra > 0 and math.floor((anchoBarra - 4 * (enPantalla - 1)) / enPantalla) or 110
        for _, t in ipairs(self.Tabs) do
            local nombre = t.ButtonHoriz:GetAttribute("DisplayName") or ""
            local etiqueta = t.ButtonHoriz:FindFirstChild("NombreTab")
            local ok, medida = pcall(TextService.GetTextSize, TextService, nombre,
                etiqueta and etiqueta.TextSize or 14, Enum.Font.GothamMedium, Vector2.new(10000, 60))
            local contenido = (ok and math.ceil(medida.X) or 80) + 36
            -- Without tope: a name largo ensancha its tab.
            local ancho = math.max(parejo, premium and 130 or 110, contenido + 24)
            if t.ButtonHoriz.Size.X.Offset ~= ancho then
                t.ButtonHoriz.Size = UDim2.new(0, ancho, 0, 36)
            end
            -- The icon and the name remain centrados in the tab.
            local relleno = t.ButtonHoriz:FindFirstChildOfClass("UIPadding")
            if relleno then
                local margen = math.max(8, math.floor((ancho - contenido) / 2))
                relleno.PaddingLeft, relleno.PaddingRight = UDim.new(0, margen), UDim.new(0, margen)
            end
        end
    end
    do
        local repartir = Utils.Defer(function() Window:_DistributeTabs() end)
        for _, barra in ipairs({ barraLat, barraHoriz }) do
            SatUI:RegisterConnection(barra:GetPropertyChangedSignal("AbsoluteSize"):Connect(repartir))
            SatUI:RegisterConnection(barra:GetPropertyChangedSignal("Visible"):Connect(repartir))
        end
    end
    local ordenTab, primeraTab = 0, true

    if alturaAutoMini then
        local function aplicarAltoMini(animado)
            if not modoMini or not ventanaAbierta or animandoVentana then return end
            local paginaActiva
            for _, t in ipairs(Window.Tabs) do
                if t.Page2.Visible then paginaActiva = t.Page2 break end
            end
            local disposicion = paginaActiva and paginaActiva:FindFirstChildOfClass("UIListLayout")
            if not disposicion then return end
            local factor = Utils.UIScaleFactor(paginaActiva)
            local contenido = disposicion.AbsoluteContentSize.Y / factor + 12
            local tope = math.max(100, math.min(alturaMaximaMini, (viewportActual().Y * 0.9) / factor))
            local nuevo = math.floor(math.clamp(34 + contenido, 94, tope))
            if nuevo == anchoY then return end
            anchoY, anchoYBase, ultimoAltoAutoMini = nuevo, nuevo, nuevo
            if plegadoMini then return end
            if tweenApertura then pcall(function() tweenApertura:Cancel() end) end
            local altoVisualActual = main.AbsoluteSize.Y
            local escalaVisual = (main.Size.Y.Offset > 0) and (altoVisualActual / main.Size.Y.Offset) or 1
            local desplazamiento = (nuevo * escalaVisual - altoVisualActual) / 2
            local p = main.Position
            local nuevaPos = UDim2.new(p.X.Scale, p.X.Offset, p.Y.Scale, p.Y.Offset + desplazamiento)
            local nuevoTam = UDim2.new(0, anchoXBase * factorAncho, 0, nuevo)
            if animado then
                Utils.Tween(main, {Size = nuevoTam, Position = nuevaPos}, SatUI.Motion.Page, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
                task.delay(SatUI.Motion.Page + 0.05, function()
                    if ventanaAbierta and not plegadoMini then mantenerEnPantalla() end
                end)
            else
                main.Size, main.Position = nuevoTam, nuevaPos
            end
        end
        recalcularAltoMini = Utils.Defer(function() aplicarAltoMini(ventanaRevelada) end)
        aplicarAltoInicial = function() aplicarAltoMini(false) end
    end
    -- Fade of the tinte with the that  marks the tab active in the bar
    -- side (accent very suave; 1 = without tinte).
    local TINTE_TAB_ACTIVA = SatUI._estilo.TabTint

    -- ── SEARCH BOX GLOBAL ─────────────────────────────────────────
    -- State "without resultados": if the busqueda not coincide with nothing, all the
    -- sections remain ocultas and the pagina  veia in white. This cartel (
    -- creates the first time that does missing) explica that not there is coincidencias.
    local estadoSinResultados, lblSinResultados = nil, nil
    local function actualizarSinResultados(mostrar, texto)
        if not mostrar then
            if estadoSinResultados then estadoSinResultados.Visible = false end
            return
        end
        if not estadoSinResultados then
            estadoSinResultados = Utils.Frame({
                ParentRef = contenedorPaginas, Size = UDim2.new(1, 0, 1, 0),
                Fade = 1, Radius = false,
            })
            estadoSinResultados.ZIndex = 5
            Utils.Text({
                ParentRef = estadoSinResultados, Text = "🔍",
                Size = UDim2.new(1, 0, 0, 36), Pos = UDim2.new(0, 0, 0.5, -42),
                Alignment = Enum.TextXAlignment.Center, Size = 26, TextFade = 0.3,
            })
            lblSinResultados = Utils.Text({
                ParentRef = estadoSinResultados, Text = "",
                Size = UDim2.new(1, -24, 0, 18), Pos = UDim2.new(0, 12, 0.5, 0),
                Alignment = Enum.TextXAlignment.Center, Size = 12, Truncate = true,
            })
            Utils.Text({
                ParentRef = estadoSinResultados, Text = "Prueba con otra palabra",
                Size = UDim2.new(1, -24, 0, 16), Pos = UDim2.new(0, 12, 0.5, 20),
                Alignment = Enum.TextXAlignment.Center, Size = 10, TextFade = 0.45,
            })
        end
        lblSinResultados.Text = 'Sin resultados para "' .. texto .. '"'
        estadoSinResultados.Visible = true
    end

    local function filtrarBusqueda(texto)
        local textoOriginal = texto or ""
        texto = Utils.NormalizeSearch(texto)
        local buscandoActivo = texto ~= ""

        -- ── Sections colapsables + search box ──────────────────
        -- While there is search active,  expanden all the
        -- sections colapsables (the that not tengan match will remain
        -- invisibles same as by the logic of below, but keep
        -- the state consistent avoids parpadeos). To the limpiar the
        -- search,  restaura the state previo saved.
        --
        -- The saved is perezoso: only  captures the state the
        -- FIRST time that  enters to search active for each
        -- section, and  cleans to the restore. Thus not  pisa the
        -- state previo if the user writes/borra several times
        -- without llegar to text empty.
        for _, entrada in ipairs(seccionesRegistradas) do
            if entrada.colapsable then
                if buscandoActivo then
                    if entrada.colapsadaAntesDeBuscar == nil then
                        entrada.colapsadaAntesDeBuscar = entrada.colapsada
                    end
                    if entrada.colapsada then
                        entrada.ApplyCollapsed(false)
                    end
                else
                    if entrada.colapsadaAntesDeBuscar ~= nil then
                        entrada.ApplyCollapsed(entrada.colapsadaAntesDeBuscar)
                        entrada.colapsadaAntesDeBuscar = nil
                    end
                end
            end
        end

        for _, entrada in ipairs(indiceBusqueda) do
            -- A control is visible if coincide with the busqueda (o not
            -- there is busqueda) And BESIDES cumple its own condition
            -- VisibleSi (if has a) -- if not  combinaran the two,
            -- buscar could "revivir" temporalmente a control that its
            -- VisibleSi queria keep oculto.
            local coincide = texto == "" or entrada.texto:find(texto, 1, true) ~= nil
            entrada.fila.Visible = coincide and cumpleVisibilidadCondicional(entrada.fila)
        end

        local primerTabConMatch = nil
        for _, t in ipairs(Window.Tabs) do
            local tabTieneMatch = false
            for _, s in ipairs(t.Sections) do
                local seccionTieneMatch = false
                for _, hijo in ipairs(s.contenedor:GetChildren()) do
                    if hijo:IsA("GuiObject") and hijo.Visible then
                        seccionTieneMatch = true
                        break
                    end
                end
                s.marco.Visible = (texto == "") or seccionTieneMatch
                if seccionTieneMatch then tabTieneMatch = true end
            end
            if texto ~= "" and tabTieneMatch and not primerTabConMatch then
                primerTabConMatch = t
            end
        end

        if texto ~= "" and primerTabConMatch and not primerTabConMatch.Page2.Visible then
            primerTabConMatch.Select()
        end

        actualizarSinResultados(texto ~= "" and primerTabConMatch == nil, textoOriginal)
    end

    function Window:Search(texto)
        return filtrarBusqueda(texto)
    end

    if config.Search ~= false then
        -- OPTIMIZACION: debounce of 120ms. Without this, each key
        -- presionada filtraba ALL the controls buscables of
        -- inmediato; with debounce, only  filtra a time that the
        -- user leaves of teclear a instant (avoids filtrar 5 times
        -- if writes "combo" fast).  comparte between the 2 cajas
        -- (vertical/horizontal) for not duplicar the logic.
        local busquedaId = 0
        local hiloBusqueda
        local function conectarBuscador(caja)
            caja:GetPropertyChangedSignal("Text"):Connect(function()
                busquedaId = busquedaId + 1
                local idActual = busquedaId
                local texto = caja.Text
                if hiloBusqueda then pcall(task.cancel, hiloBusqueda) end
                hiloBusqueda = task.delay(SatUI.Motion.Hover, function()
                    if idActual == busquedaId then
                        filtrarBusqueda(texto)
                    end
                end)
            end)
        end

        -- Lupa vectorial (a circulo with contorno + a mango) for the style
        -- modern: replaces to the emoji, that changes of shape according to the ejecutor.
        local function anadirLupa(caja)
            local pad = Instance.new("UIPadding")
            pad.PaddingLeft = UDim.new(0, 26)
            pad.Parent = caja
            local lente = Utils.Frame({
                ParentRef = caja, Size = UDim2.new(0, 10, 0, 10),
                Pos = UDim2.new(0, 9, 0.5, -6), Color = Theme.TextDark, Radius = 5,
            })
            lente.BackgroundTransparency = 1
            local trazoLente = Utils.Stroke(lente, Theme.TextDark, 1.5, 0.45)
            SatUI:Register(trazoLente, "Color", "TextDark")
            local mango = Utils.Frame({
                ParentRef = caja, Size = UDim2.new(0, 6, 0, 1.5),
                Pos = UDim2.new(0, 18, 0.5, 4), Color = Theme.TextDark, Radius = 1,
            })
            mango.Rotation = 45
            mango.BackgroundTransparency = 0.45
            SatUI:Register(mango, "BackgroundColor3", "TextDark")
        end

        local function crearCajaBuscador()
            local caja = Instance.new("TextBox")
            caja.BackgroundColor3 = Theme.Input
            caja.PlaceholderText  = estiloModerno and "Search..." or "🔍 Search..."
            caja.Text             = ""
            caja.TextColor3       = Theme.Text
            caja.Font             = Enum.Font.Gotham
            caja.TextSize         = 11
            caja.ClearTextOnFocus = false
            caja.BorderSizePixel  = 0
            Utils.Corner(caja, 5)
            SatUI:Register(caja, "BackgroundColor3", "Input")
            SatUI:Register(caja, "TextColor3", "Text")
            Utils.FocusRing(caja)
            if estiloModerno then anadirLupa(caja) end
            conectarBuscador(caja)
            return caja
        end

        -- Search for mode VERTICAL (sidebar): without changes respecto
        -- to the behavior original, above of the list of tabs.
        local buscadorBox = crearCajaBuscador()
        buscadorBox.Size        = UDim2.new(1, 0, 0, 22)
        buscadorBox.LayoutOrder = 0
        buscadorBox.Parent      = barraLat

        -- Search for mode HORIZONTAL: before NOT existia ninguno
        -- visible, because this box era hija of barraLat and that bar
        --  hides entera (barraLat.Visible = false) to the change to
        -- tabs horizontales. This second search box is child of 'main'
        -- directly, thus that not depends of barraLat for mostrarse,
        -- and  ubica above to the right of the bar of tabs.
        local buscadorBoxHoriz = crearCajaBuscador()
        buscadorBoxHoriz.Size     = UDim2.new(0, 150, 0, 26)
        buscadorBoxHoriz.Position = UDim2.new(1, -158, 0, 44)
        buscadorBoxHoriz.ZIndex   = 10
        buscadorBoxHoriz.Visible  = modoHorizontal
        buscadorBoxHoriz.Parent   = main

        Window._buscadorBoxHoriz = buscadorBoxHoriz
    end

    -- ── SELECTOR OF TEMAS ────────────────────────────────────────
    function Window:AddThemeSelector()
        if self._btnSelectorTemas then return self._btnSelectorTemas end

        local nombres = {}
        for nombre in pairs(SatUI.ThemeManager.Themes) do
            table.insert(nombres, nombre)
        end
        table.sort(nombres)
        if #nombres == 0 then return end

        local indice = 1
        local btn = Utils.BaseButton({
            ParentRef = barraLat,
            Size = UDim2.new(1, 0, 0, 26),
            Color = Theme.Row, Fade = 0,
            Order = 9999, Radius = 8,
        })
        SatUI:Register(btn, "BackgroundColor3", "Row")
        Utils.Hover(btn, btn)
        local lbl = Utils.Text({
            ParentRef = btn, Text = "🎨 " .. nombres[indice],
            Size = 11, Alignment = Enum.TextXAlignment.Center,
        })

        btn.MouseButton1Click:Connect(function()
            indice = (indice % #nombres) + 1
            lbl.Text = "🎨 " .. nombres[indice]
            SatUI.ThemeManager:ApplyTheme(nombres[indice])
        end)

        -- Allows that TM:ApplyTheme (llamado from ANY side: the
        -- Dropdown of the tab Builtin, a theme custom by code,
        -- etc.) sincronice this label and the indice internal.
        self._btnSelectorTemas = btn
        self._SincronizarSelectorTemas = function(nombreAplicado)
            lbl.Text = "🎨 " .. (nombreAplicado or "Personalizado")
            if nombreAplicado then
                for i, n in ipairs(nombres) do
                    if n == nombreAplicado then indice = i break end
                end
            end
        end
        _ventanasConSelectorTemas[self] = true
        return btn
    end

    -- ── DESTROY ─────────────────────────────────────────────────
    -- Destroys the GUI of shape programatica and cleans the
    -- registros internos, equivalente to press the button of close.
    function Window:Destroy()
        -- Primero  cleans the log and after  destroys the GUI;
        -- sg.Destroying returns to llamar to cerrarDefinitivo (idempotente).
        cerrarDefinitivo()
        if sg and sg.Parent then
            sg:Destroy()
        end
        -- Llamar Destroy() of new, o over a window vieja when already
        -- exists a new, not must pisar the registros of the window viva.
        local activa = _G.SatUI_ActiveInstance
        if activa == nil or activa == registroEstaVentana then
            registroTema         = {}
            indiceBusqueda       = {}
            registroEscalaTexto  = {}
            SatUI.Elements     = nuevaTablaElementos() -- fix of auditoria: see comment in CreateWindow
            _keybindsRegistrados = {}
            seccionesRegistradas = {}
        end
    end

    -- Window:SetBorder(spec)  edge with color, gradient and animation.
    --  Window:SetBorder("theme")
    --  Window:SetBorder({ Color = { "Accent", Color3.fromRGB(255, 80, 120) }, Animate = true })
    --  Window:SetBorder(nil)  -- returns to the edge of always
    function Window:SetBorder(spec)
        manejadorBordeVentana.Refresh(spec)
    end

    -- ── POSITION OF THE WINDOW (API) ────────────────────────────
    -- Window:ResetPosition()  returns to the centro (o to 'InitialPos').
    -- Window:SavePosition()  writes the position current ALREADY (true/false).
    -- Window:LoadPosition()  applies the position guardada (true/false).
    function Window:ResetPosition()
        POSICION_ORIGINAL_VENTANA = POSICION_CENTRO
        Utils.Tween(main, {Position = POSICION_CENTRO}, SatUI.Motion.Page,
            SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
    end

    function Window:SavePosition()
        return escribirPosicionAhora()
    end

    function Window:ChangeMiniScale(valor)
        if not modoMini then return false end
        config.MiniScale = tonumber(valor) and math.clamp(tonumber(valor), 0.4, 1.5) or nil
        recalcularEscala()
        if recalcularAltoMini then task.delay(SatUI.Motion.Page + 0.05, recalcularAltoMini) end
        return true
    end

    function Window:Fold()
        if controlPliegueMini then controlPliegueMini(true) end
    end

    function Window:Deploy()
        if controlPliegueMini then controlPliegueMini(false) end
    end

    function Window:ToggleFold()
        if controlPliegueMini then controlPliegueMini(not plegadoMini) end
    end

    function Window:IsFolded()
        return modoMini and plegadoMini or false
    end

    local animandoModo = false
    local factorAnchoCompleto, factorAltoCompleto = 1, 1

    local cubiertaModo = nil

    controlCambiarModo = function(irAMini)
        if irAMini == modoMini or animandoModo or animandoVentana or not ventanaAbierta then return false end
        animandoModo = true

        if not cubiertaModo then
            cubiertaModo = Utils.Frame({
                ParentRef = main, Size = UDim2.new(1, -12, 1, -40), Pos = UDim2.new(0, 6, 0, 34),
                Color = Theme.Panel, Radius = 8, Fade = 1,
            })
            cubiertaModo.ZIndex = 50
            cubiertaModo.Active = true
            SatUI:Register(cubiertaModo, "BackgroundColor3", "Panel")
        end
        cubiertaModo.BackgroundTransparency = 1
        cubiertaModo.Visible = true
        Utils.Tween(cubiertaModo, {BackgroundTransparency = 0}, SatUI.Motion.Hover)

        task.delay(SatUI.Motion.Hover + 0.02, function()
            local ok, err = pcall(function()
                if modoMini and plegadoMini then
                    local escalaVisual = (main.Size.Y.Offset > 0) and (main.AbsoluteSize.Y / main.Size.Y.Offset) or 1
                    local compensacion = (anchoYBase * factorAlto - 34) * escalaVisual / 2
                    local p = main.Position
                    main.Position = UDim2.new(p.X.Scale, p.X.Offset, p.Y.Scale, p.Y.Offset + compensacion)
                    main.Size = UDim2.new(0, main.Size.X.Offset, 0, anchoYBase * factorAlto)
                    plegadoMini = false
                    if flechaMini then flechaMini.Rotation = 180 end
                end

                contenedorPaginas.Visible = false
                barraLat.Visible = false
                barraHoriz.Visible = false

                if irAMini then
                    factorAnchoCompleto, factorAltoCompleto = factorAncho, factorAlto
                    factorAncho, factorAlto = 1, 1
                    anchoX = anchoXMini
                    anchoY = alturaAutoMini and ultimoAltoAutoMini or anchoYMini
                else
                    factorAncho, factorAlto = factorAnchoCompleto, factorAltoCompleto
                    anchoX, anchoY = anchoXCompleto, anchoYCompleto
                end
                anchoXBase, anchoYBase = anchoX, anchoY
                modoMini = irAMini
                SatUI._modoMini = irAMini

                if aplicarPielMini then aplicarPielMini(irAMini) end
                for _, tab in ipairs(Window.Tabs) do
                    if tab._layoutPagina then tab._layoutPagina.Padding = UDim.new(0, irAMini and 10 or 22) end
                    if tab._padPagina then
                        local margen = irAMini and 6 or 12
                        tab._padPagina.PaddingTop, tab._padPagina.PaddingBottom = UDim.new(0, margen), UDim.new(0, margen)
                        tab._padPagina.PaddingLeft, tab._padPagina.PaddingRight = UDim.new(0, margen), UDim.new(0, margen)
                    end
                end

                if irAMini then
                    for _, tab in ipairs(Window.Tabs) do
                        if not tab._esPreinstalada then tab.Select() break end
                    end
                else
                    local hayPreinstalada = false
                    for _, tab in ipairs(Window.Tabs) do
                        if tab._esPreinstalada then hayPreinstalada = true break end
                    end
                    if not hayPreinstalada and crearPreinstaladaSegunConfig then crearPreinstaladaSegunConfig() end
                end

                reevaluarVisibilidadCondicional()
                local posNueva, tamNuevo = posContenedor()
                contenedorPaginas.Position, contenedorPaginas.Size = posNueva, tamNuevo
                recalcularEscala()
                -- The content this oculto while  animates the size (barato): the
                -- regla of contenedores pesados of Utils.Tween not applies here.
                Utils._contenidoOculto = true
                Utils.Tween(main, {Size = UDim2.new(0, anchoXBase * factorAncho, 0, anchoYBase * factorAlto)},
                    SatUI.Motion.Page, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
                Utils._contenidoOculto = false
            end)
            if not ok then SatUI:_LogError("ChangeMode", err) end

            task.delay(SatUI.Motion.Page + 0.03, function()
                pcall(function()
                        main.Size = UDim2.new(0, anchoXBase * factorAncho, 0, anchoYBase * factorAlto)
                        barraLat.Visible = not modoHorizontal and not modoMini
                        barraHoriz.Visible = modoHorizontal and not modoMini
                        local posNueva, tamNuevo = posContenedor()
                        contenedorPaginas.Position, contenedorPaginas.Size = posNueva, tamNuevo
                        contenedorPaginas.Visible = true
                        mantenerEnPantalla()
                        programarGuardadoPos()
                        if modoMini and recalcularAltoMini then recalcularAltoMini() end
                end)
                Utils.Tween(cubiertaModo, {BackgroundTransparency = 1}, SatUI.Motion.Expand)
                task.delay(SatUI.Motion.Expand + 0.02, function()
                    cubiertaModo.Visible = false
                    animandoModo = false
                end)
            end)
        end)
        return true
    end

    function Window:ChangeMode(modo)
        if not capazMini then
            advertirDev("ChangeMode", tostring(modo), "this window does not support mini mode. Create it with Mini = true or AllowModeToggle = true.")
            return false
        end
        if modo == "mini" or modo == true then
            return controlCambiarModo(true)
        elseif modo == "completo" or modo == false then
            return controlCambiarModo(false)
        end
        advertirDev("ChangeMode", tostring(modo), "el modo debe ser \"mini\" o \"completo\".")
        return false
    end

    function Window:GetMode()
        return modoMini and "mini" or "completo"
    end

    function Window:LoadPosition()
        local datos = leerPosicionGuardada()
        if not datos then return false end
        local vp = viewportActual()
        POSICION_ORIGINAL_VENTANA = UDim2.new(
            POSICION_CENTRO.X.Scale, POSICION_CENTRO.X.Offset + math.floor(datos.ox * vp.X + 0.5),
            POSICION_CENTRO.Y.Scale, POSICION_CENTRO.Y.Offset + math.floor(datos.oy * vp.Y + 0.5)
        )
        Utils.Tween(main, {Position = POSICION_ORIGINAL_VENTANA}, SatUI.Motion.Page,
            SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
        task.delay(SatUI.Motion.Page + 0.1, function()
            local corregido = mantenerEnPantalla()
            if corregido then POSICION_ORIGINAL_VENTANA = corregido end
        end)
        return true
    end

    function Window:Minimize()
        alternarVentana(false)
    end

    function Window:Show()
        alternarVentana(true)
    end

    function Window:IsVisible()
        return ventanaAbierta
    end

    function Window:Reset()
        for flag, elem in pairs(SatUI.Elements) do
            if elem._defecto ~= nil and not _flagsUI[flag] and not _flagsNoPersistir[flag]
                and type(elem.Set) == "function" then
                pcall(elem.Set, copiarDefecto(elem._defecto), true)
            end
        end
    end

    do
        local ACCIONES_ATAJO = { "Hide", "Reset", "ReRun", "Cerrar" }
        local MODIFIERS = {
            Ctrl = { Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl },
            Shift = { Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift },
            Alt = { Enum.KeyCode.LeftAlt, Enum.KeyCode.RightAlt },
            LeftControl = { Enum.KeyCode.LeftControl }, RightControl = { Enum.KeyCode.RightControl },
            LeftShift = { Enum.KeyCode.LeftShift }, RightShift = { Enum.KeyCode.RightShift },
            LeftAlt = { Enum.KeyCode.LeftAlt }, RightAlt = { Enum.KeyCode.RightAlt },
        }
        local function analizarAtajo(texto)
            local partes = {}
            for parte in tostring(texto):gmatch("[^%+%s]+") do partes[#partes + 1] = parte end
            if #partes == 0 then return nil end
            local okTecla, tecla = pcall(function() return Enum.KeyCode[partes[#partes]] end)
            if not okTecla or typeof(tecla) ~= "EnumItem" then return nil end
            local modificadores = {}
            for i = 1, #partes - 1 do
                if not MODIFIERS[partes[i]] then return nil end
                modificadores[#modificadores + 1] = MODIFIERS[partes[i]]
            end
            return { tecla = tecla, modificadores = modificadores }
        end

        local base, propios = SatUI.Options.Shortcuts, config.Shortcuts
        local atajos, textos = {}, {}
        if base ~= false and propios ~= false then
            for _, accion in ipairs(ACCIONES_ATAJO) do
                local valor
                if type(propios) == "table" and propios[accion] ~= nil then
                    valor = propios[accion]
                elseif type(base) == "table" then
                    valor = base[accion]
                end
                if type(valor) == "string" then
                    local definicion = analizarAtajo(valor)
                    if definicion then
                        atajos[accion], textos[accion] = definicion, valor
                    else
                        advertirDev("CreateWindow", "Shortcuts." .. accion, "invalid shortcut: '" .. valor .. "'. Usa por ejemplo \"RightShift+H\".")
                    end
                end
            end
        end
        Window._atajosTexto = textos

        local acciones = {
            Hide = function() sg.Enabled = not sg.Enabled end,
            Reset = function()
                SatUI:Confirm({
                    Title = "↺ ¿Reset los valores?",
                    Content = "Todos los controles del script vuelven a su valor inicial. Los ajustes de la interfaz no se tocan.",
                    Width = 280,
                    CancelButton = { Text = "Cancelar" },
                    AcceptButton = { Text = "Reset", Variant = "danger", Callback = function()
                        Window:Reset()
                        SatUI:Notify({ Title = "↺ Valores reseteados", Duration = 2 })
                    end },
                })
            end,
            ReRun = function()
                if type(config.OnReRun) == "function" then
                    local okLlamada, err = pcall(config.OnReRun, Window)
                    if not okLlamada then SatUI:_LogError("OnReRun", err) end
                else
                    SatUI:Notify({ Title = "Re-ejecutar", Text = "This script did not define OnReRun in CreateWindow", Duration = 3 })
                end
            end,
            Cerrar = function() mostrarConfirmacionDestruir() end,
        }

        if next(atajos) ~= nil then
            SatUI:RegisterConnection(UserInputService.InputBegan:Connect(function(input, procesado)
                if procesado or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
                if not (ventanaRevelada and main and main.Parent) then return end
                for accion, definicion in pairs(atajos) do
                    if input.KeyCode == definicion.tecla then
                        local completo = true
                        for _, grupo in ipairs(definicion.modificadores) do
                            local alguna = false
                            for _, tecla in ipairs(grupo) do
                                if UserInputService:IsKeyDown(tecla) then alguna = true break end
                            end
                            if not alguna then completo = false break end
                        end
                        if completo and (accion == "Hide" or sg.Enabled) then
                            acciones[accion]()
                            return
                        end
                    end
                end
            end))
        end
    end

    -- ── CHANGE ORIENTATION OF TABS ──────────────────────────────
    -- Changes between tabs laterales and tabs superiores in caliente.
    -- Window:ChangeOrientation("horizontal")
    -- Window:ChangeOrientation("vertical")
    local animandoOrientacion = false
    function Window:ChangeOrientation(modo)
        if modoMini then return end
        local nuevoHorizontal = (modo == "horizontal")
        local hayCambio = nuevoHorizontal ~= modoHorizontal
        modoHorizontal = nuevoHorizontal
        barraLat.Visible   = not modoHorizontal
        barraHoriz.Visible = modoHorizontal
        if self._buscadorBoxHoriz then
            self._buscadorBoxHoriz.Visible = modoHorizontal
        end
        local pos, size = posContenedor()
        Utils.Tween(contenedorPaginas, {Position = pos, Size = size}, SatUI.Motion.Page)
        -- The tab active NOT  pinta with Theme.Accent: the background of the button
        -- is neutro and the active  marks with the barrita and the tinte. As
        -- seleccionar() not deshace a change of background, the tab would remain
        -- "pegada" in accent to the change of tab after of alternar the
        -- orientacion.

        -- Animation: the bar that appears  desliza from its edge with
        -- fade (the side from the izquierda, the superior from above)
        -- while the content  reacomoda with the tween of above. Only
        -- with the window already visible, and not if there is other animation of
        -- orientacion in curso (MergeInput toma as objetivo the value
        -- current, and to mitad of animation dejaria transparencias to medias).
        if hayCambio and ventanaRevelada and not animandoOrientacion then
            animandoOrientacion = true
            local barra = modoHorizontal and barraHoriz or barraLat
            local final = barra.Position
            local dx, dy = 0, 0
            if modoHorizontal then dy = -16 else dx = -24 end
            barra.Position = UDim2.new(final.X.Scale, final.X.Offset + dx, final.Y.Scale, final.Y.Offset + dy)
            Utils.Tween(barra, {Position = final}, SatUI.Motion.Page, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
            Utils.MergeInput(barra, SatUI.Motion.Page, false)
            if modoHorizontal and self._buscadorBoxHoriz then
                Utils.MergeInput(self._buscadorBoxHoriz, SatUI.Motion.Page, true)
            end
            task.delay(SatUI.Motion.Page + 0.05, function()
                if barra.Parent then barra.Position = final end
                animandoOrientacion = false
            end)
        end
    end

    -- 📑 CREATE TAB — adds a tab new to the window.
    function Window:BuildFromSchema(schema)
        local resultado = {}
        if type(schema) ~= "table" or type(schema.Tabs) ~= "table" then
            SatUI:_LogError("BuildFromSchema", "se esperaba { Tabs = { { DisplayName, Icon, Sections = { { DisplayName, Controls } } } } }")
            return resultado
        end
        for _, defTab in ipairs(schema.Tabs) do
            local tab = Window:CreateTab(defTab.DisplayName or "Tab", defTab.Icon)
            for _, defSec in ipairs(defTab.Sections or {}) do
                local opcionesSeccion
                if defSec.Collapsible ~= nil or defSec.CollapsedByDefault ~= nil then
                    opcionesSeccion = { Collapsible = defSec.Collapsible, CollapsedByDefault = defSec.CollapsedByDefault }
                end
                local seccion = tab:CreateSection(defSec.DisplayName or "Section", opcionesSeccion)
                for flag, elemento in pairs(seccion:Build(defSec.Controls or {})) do
                    if type(flag) == "string" then resultado[flag] = elemento end
                end
            end
        end
        return resultado
    end

    local tagsLista = {}
    local anchosTags = {}
    local COLORES_TAG = COLORES_SEMANTICOS -- the mismos colors that use the edges

    function Window:AddTag(cfg)
        if type(cfg) == "string" then cfg = { Text = cfg } end
        if type(cfg) ~= "table" or cfg == Window then cfg = {} end
        if not contenedorTags then
            contenedorTags = Utils.Frame({
                ParentRef = barraTitulo, Size = UDim2.new(0.5, 0, 0, 18),
                Pos = UDim2.new(1, xTags, 0, 17), Anchor = Vector2.new(1, 0.5),
                Fade = 1, Radius = false,
            })
            contenedorTags.ClipsDescendants = true
            if modoMini then contenedorTags.Visible = false end
            lblTitulo.Size = UDim2.new(0.42, 0, 0, 18)
            lblSub.Size = UDim2.new(0.42, 0, 0, 13)
            local layoutTags = Instance.new("UIListLayout")
            layoutTags.FillDirection = Enum.FillDirection.Horizontal
            layoutTags.HorizontalAlignment = Enum.HorizontalAlignment.Right
            layoutTags.VerticalAlignment = Enum.VerticalAlignment.Center
            layoutTags.SortOrder = Enum.SortOrder.LayoutOrder
            layoutTags.Padding = UDim.new(0, 4)
            layoutTags.Parent = contenedorTags
        end

        local pastilla = Utils.Frame({
            ParentRef = contenedorTags, Size = UDim2.new(0, 0, 0, 16),
            Color = COLORES_TAG.info, Order = #contenedorTags:GetChildren(), Radius = 8,
        })
        pastilla.AutomaticSize = Enum.AutomaticSize.X
        local relleno = Instance.new("UIPadding")
        relleno.PaddingLeft, relleno.PaddingRight = UDim.new(0, 7), UDim.new(0, 7)
        relleno.Parent = pastilla
        table.insert(tagsLista, pastilla)
        local escalaEntrada = Instance.new("UIScale")
        escalaEntrada.Name = "__SatUI_InputScale"
        escalaEntrada.Scale = 0.6
        escalaEntrada.Parent = pastilla
        Utils.Tween(escalaEntrada, {Scale = 1}, SatUI.Motion.Expand, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
        local function reLayoutTags()
            if not (contenedorTags and contenedorTags.Parent) then return end
            local disponible = contenedorTags.AbsoluteSize.X
            local usado = 0
            for i = #tagsLista, 1, -1 do
                local t = tagsLista[i]
                if t.Parent then
                    if t.Visible and t.AbsoluteSize.X > 0 then anchosTags[t] = t.AbsoluteSize.X end
                    local ancho = anchosTags[t] or 0
                    local necesario = ancho + (usado > 0 and 4 * Utils.UIScaleFactor(contenedorTags) or 0)
                    local cabe = usado + necesario <= disponible + 0.5
                    t.Visible = cabe
                    if cabe then usado = usado + necesario end
                end
            end
        end
        local reLayoutTagsDiferido = Utils.Defer(reLayoutTags)
        SatUI:RegisterConnection(pastilla:GetPropertyChangedSignal("AbsoluteSize"):Connect(reLayoutTagsDiferido))
        SatUI:RegisterConnection(contenedorTags:GetPropertyChangedSignal("AbsoluteSize"):Connect(reLayoutTagsDiferido))
        task.defer(reLayoutTags)
        local lblTag = Utils.Text({
            ParentRef = pastilla,
            Text = ((cfg.Icon and (tostring(cfg.Icon) .. " ")) or "") .. tostring(cfg.Text or "TAG"),
            Size = UDim2.new(0, 0, 1, 0), Pos = UDim2.new(0, 0, 0, 0),
            Alignment = Enum.TextXAlignment.Center, Source = Enum.Font.GothamBold,
            Size = 10, Color = Color3.fromRGB(255, 255, 255), Category = "titulo",
        })
        lblTag.AutomaticSize = Enum.AutomaticSize.X

        local gradiente, tween
        local function limpiarColor()
            if tween then tween:Cancel(); tween = nil end
            if gradiente then gradiente:Destroy(); gradiente = nil end
            lblTag.TextStrokeTransparency = 1
        end
        local function animarGradiente()
            if SatUI.Options.Animations == "ninguna" then return end
            tween = TweenService:Create(gradiente,
                TweenInfo.new(4, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1),
                {Rotation = 360})
            tween:Play()
        end
        local function aplicarColor(color, animar)
            limpiarColor()
            if color == "rainbow" then
                pastilla.BackgroundColor3 = Color3.new(1, 1, 1)
                gradiente = Instance.new("UIGradient")
                gradiente.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, Color3.fromRGB(235, 70, 70)),
                    ColorSequenceKeypoint.new(0.17, Color3.fromRGB(240, 150, 50)),
                    ColorSequenceKeypoint.new(0.33, Color3.fromRGB(235, 210, 60)),
                    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(80, 200, 110)),
                    ColorSequenceKeypoint.new(0.67, Color3.fromRGB(70, 150, 235)),
                    ColorSequenceKeypoint.new(0.83, Color3.fromRGB(160, 90, 220)),
                    ColorSequenceKeypoint.new(1, Color3.fromRGB(235, 70, 70)),
                })
                gradiente.Parent = pastilla
                lblTag.TextStrokeTransparency = 0.45
                if animar ~= false then animarGradiente() end
                return
            end
            if type(color) == "table" and #color >= 2 then
                local valida = true
                for _, c in ipairs(color) do
                    if typeof(c) ~= "Color3" then valida = false end
                end
                if valida then
                    local puntos = {}
                    for i, c in ipairs(color) do
                        table.insert(puntos, ColorSequenceKeypoint.new((i - 1) / (#color - 1), c))
                    end
                    pastilla.BackgroundColor3 = Color3.new(1, 1, 1)
                    gradiente = Instance.new("UIGradient")
                    gradiente.Color = ColorSequence.new(puntos)
                    gradiente.Parent = pastilla
                    if animar == true then animarGradiente() end
                    return
                end
            end
            if type(color) == "string" then color = COLORES_TAG[color] or COLORES_TAG.info end
            if typeof(color) ~= "Color3" then color = COLORES_TAG.info end
            pastilla.BackgroundColor3 = color
        end
        aplicarColor(cfg.Color, cfg.Animate)
        pastilla.Destroying:Connect(function()
            if tween then tween:Cancel() end
        end)

        if type(cfg.Callback) == "function" then
            local botonTag = Utils.BaseButton({
                ParentRef = pastilla, Size = UDim2.new(1, 0, 1, 0),
                Color = Color3.new(1, 1, 1), Fade = 1, Radius = 8,
            })
            botonTag.ZIndex = lblTag.ZIndex + 1
            Utils.ReliableClick(botonTag, function()
                ejecutarConFallback(cfg.Callback, "Tag " .. tostring(cfg.Text or ""))
            end)
        end

        local retorno = { Inst = pastilla }
        local function sinSelf(a, b, c)
            if a == retorno then return b, c end
            return a, b
        end
        retorno.SetText = function(a, b)
            local texto = sinSelf(a, b)
            lblTag.Text = ((cfg.Icon and (tostring(cfg.Icon) .. " ")) or "") .. tostring(texto)
        end
        retorno.SetColor = function(a, b, c)
            local color, animar = sinSelf(a, b, c)
            aplicarColor(color, animar)
        end
        retorno.Remove = function()
            limpiarColor()
            for i, t in ipairs(tagsLista) do
                if t == pastilla then table.remove(tagsLista, i) break end
            end
            anchosTags[pastilla] = nil
            if pastilla.Parent then pastilla:Destroy() end
            task.defer(reLayoutTags)
        end
        return retorno
    end

    function Window:AddSidebarDivider(cfg)
        if type(cfg) ~= "table" or cfg == Window then cfg = {} end
        ordenTab = ordenTab + 1
        local alto = cfg.Text and 22 or 9
        local marcoLat = Utils.Frame({
            ParentRef = barraLat, Size = UDim2.new(1, 0, 0, alto),
            Fade = 1, Order = ordenTab, Radius = false,
        })
        if cfg.Text then
            Utils.Text({
                ParentRef = marcoLat, Text = tostring(cfg.Text),
                Size = UDim2.new(1, -8, 1, -4), Pos = UDim2.new(0, 4, 0, 0),
                Source = Enum.Font.GothamBold, Size = 10, ThemeColor = "TextDark",
                Category = "tabs", Truncate = true, TextFade = 0.2,
            })
        end
        local lineaLat = Utils.Frame({
            ParentRef = marcoLat, Size = UDim2.new(1, -8, 0, 1),
            Pos = UDim2.new(0, 4, 1, -2), Color = Theme.Border,
            Fade = 0.4, Radius = false,
        })
        SatUI:Register(lineaLat, "BackgroundColor3", "Border")

        local marcoHoriz = Utils.Frame({
            ParentRef = barraHoriz, Size = UDim2.new(0, 9, 0, 36),
            Fade = 1, Order = ordenTab, Radius = false,
        })
        local lineaHoriz = Utils.Frame({
            ParentRef = marcoHoriz, Size = UDim2.new(0, 1, 0, 18),
            Pos = UDim2.new(0, 4, 0.5, -9), Color = Theme.Border,
            Fade = 0.4, Radius = false,
        })
        SatUI:Register(lineaHoriz, "BackgroundColor3", "Border")
        if ventanaRevelada then
            Utils.AnimateInsertion(marcoLat, "y")
            Utils.AnimateInsertion(marcoHoriz, "x")
        end
        return { SideInst = marcoLat, HorizInst = marcoHoriz }
    end

    function Window:CreateTab(nombre, icono)
        if type(nombre) == "table" then
            icono = icono or nombre.Icon
            nombre = nombre.Text or nombre.DisplayName
        end
        nombre = nombre or "Tab"
        local colorIcono
        if type(icono) == "table" then
            colorIcono = icono.ColorIcono
            icono = icono.Icon
        end
        local iconoPropio, respaldoIcono, colorPropio = false, nil, nil
        if type(icono) == "string" and icono:sub(1, 1) == "@" then
            local assetPropio, respaldo, colorEntrada = Utils.ResolveIcon(icono)
            if assetPropio then
                icono, iconoPropio, respaldoIcono, colorPropio = assetPropio, true, respaldo, colorEntrada
            else
                icono = respaldo or "▪"
            end
        end
        if type(icono) == "number" then icono = "rbxassetid://" .. tostring(math.floor(icono)) end
        icono = icono or (SatUI._estiloPremium and "◆" or "▪")
        local esImagen = type(icono) == "string" and icono:match("^rbxassetid://") ~= nil

        for _, tExistente in ipairs(self.Tabs) do
            if tExistente.DisplayName == nombre then
                pcall(function()
                    SatUI:Notify({
                        Title = "⚠️ Duplicate tab",
                        Text  = "A tab named '' already exists" .. nombre .. "'. The duplicate was skipped.",
                        Duration = 4,
                    })
                end)
                return tExistente
            end
        end

        ordenTab = ordenTab + 1

        local nombreMostrado = nombre
        if icono ~= "" and not esImagen then
            local prefijoConEspacio = icono .. " "
            if nombre:sub(1, #prefijoConEspacio) == prefijoConEspacio then
                nombreMostrado = nombre:sub(#prefijoConEspacio + 1)
            elseif nombre:sub(1, #icono) == icono then
                nombreMostrado = nombre:sub(#icono + 1):gsub("^%s+", "")
            end
        end

        -- Button side (bar vertical)
        local botonLat = Utils.BaseButton({
            ParentRef = barraLat,
            Size = UDim2.new(1, 0, 0, SatUI._estiloPremium and 34 or 30),
            Color = Theme.Row, Fade = 0,
            Order = ordenTab, Radius = 8,
        })
        -- Hitbox expanded (30px visual -> 44px efectivo). Child of
        -- 'botonLat', not hermano inside of 'barraLat' (that has its
        -- own Uilistlayout vertical of tabs, with only 4px of gap
        -- between tabs -- by that the padding here is more conservador that
        -- in a control aislado as Toggle/Checkbox: with 4px of gap,
        -- a padding of 7 already genera ~10px of solape between the hitbox of
        -- a tab and the of the vecino. To vigilar in the retest.
        local hitboxTabLat = Utils.ExpandedHitbox(botonLat, 7)
        Utils.Hover(hitboxTabLat, botonLat)
        -- Registrado against the theme for that the background  actualice to the
        -- change of theme.
        SatUI:Register(botonLat, "BackgroundColor3", "Row")

        -- The tab active  marks with the barrita side (accent = "this
        -- this active") and with a tinte of accent VERY suave over the background. The
        -- background of the button in if still being neutro. Only in the bar side:
        -- the button horizontal has UIPadding and AutomaticSize.X, and a child of
        -- size relativo there  mediria mal; in horizontal manda the line.
        local tinteLat = Utils.Frame({
            ParentRef = botonLat, Size = UDim2.new(1, 0, 1, 0),
            Color = Theme.Accent, Radius = estiloModerno and 999 or 8,
        })
        tinteLat.BackgroundTransparency = 1
        SatUI:Register(tinteLat, "BackgroundColor3", "Accent")

        local indicadorLat = Utils.Frame({
            ParentRef = botonLat, Size = UDim2.new(0, 3, 1, -8),
            Pos = UDim2.new(0, 0, 0, 4),
            Color = Theme.Accent, Radius = 2,
        })
        indicadorLat.BackgroundTransparency = 1
        indicadorLat.Visible = SatUI._estilo.TabBar
        SatUI:Register(indicadorLat, "BackgroundColor3", "Accent")

        local iconoLat = Utils.Text({
            ParentRef = botonLat, Text = esImagen and "" or icono,
            Size = UDim2.new(0, 26, 1, 0), Pos = UDim2.new(0, 4, 0, 0), Size = 13,
            Alignment = Enum.TextXAlignment.Center, Truncate = true,
            Category = "tabs", Color = colorIcono,
        })
        if esImagen then
            local imgLat = Utils.IconImage(botonLat, icono, colorIcono or colorPropio or (iconoPropio and Theme.Text or nil), iconoPropio and 24 or 16, UDim2.new(0, 17, 0.5, 0), iconoLat, respaldoIcono)
            if iconoPropio and not colorIcono and not colorPropio then SatUI:Register(imgLat, "ImageColor3", "Text") end
        end
        local lblNombreLat = Utils.Text({
            ParentRef = botonLat, Text = nombreMostrado,
            Size = UDim2.new(1, -36, 1, 0), Pos = UDim2.new(0, 34, 0, 0),
            Source = Enum.Font.GothamMedium, Size = 12,
            Category = "tabs", Adjust = true,
        })
        local function ajustarAltoTabLat()
            if not (botonLat.Parent and lblNombreLat.Parent) then return end
            local ancho = lblNombreLat.AbsoluteSize.X / Utils.UIScaleFactor(lblNombreLat)
            if ancho <= 0 then return end
            local okMedida, medida = pcall(TextService.GetTextSize, TextService,
                lblNombreLat.Text, lblNombreLat.TextSize, lblNombreLat.Font, Vector2.new(ancho, 10000))
            if not okMedida then return end
            botonLat:SetAttribute("AltoTexto", math.ceil(medida.Y) + 12)
            Window:_DistributeTabs()
        end
        local ajustarDiferido = Utils.Defer(ajustarAltoTabLat)
        SatUI:RegisterConnection(lblNombreLat:GetPropertyChangedSignal("AbsoluteSize"):Connect(ajustarDiferido))
        SatUI:RegisterConnection(lblNombreLat:GetPropertyChangedSignal("TextSize"):Connect(ajustarDiferido))
        SatUI:RegisterConnection(lblNombreLat:GetPropertyChangedSignal("Text"):Connect(ajustarDiferido))
        task.defer(ajustarAltoTabLat)
        task.defer(function() Window:_DistributeTabs() end)

        -- Button horizontal (bar superior)
        local botonHoriz = Utils.BaseButton({
            ParentRef = barraHoriz,
            Size = UDim2.new(0, 100, 0, 36),
            Color = Theme.Row, Fade = 0,
            Order = ordenTab, Radius = 8,
        })
        -- Same hitbox expanded that botonLat (see comment there) -- the
        -- bar horizontal has the same gap chico (4px) between tabs.
        local hitboxTabHoriz = Utils.ExpandedHitbox(botonHoriz, 7)
        Utils.Hover(hitboxTabHoriz, botonHoriz)
        -- Same as that botonLat:  registers against the theme for that the
        -- background  actualice to the change of theme, not only to the create the tab.
        SatUI:Register(botonHoriz, "BackgroundColor3", "Row")
        local padH = Instance.new("UIPadding")
        padH.PaddingLeft  = UDim.new(0, 8)
        padH.PaddingRight = UDim.new(0, 8)
        padH.Parent = botonHoriz
        -- The width it calcula _DistributeTabs. With AutomaticSize, the rayita that
        --  desliza from the tab previous estiraba the button.
        botonHoriz:SetAttribute("DisplayName", nombreMostrado)

        -- Same concepto that the indicador side, but as a
        -- line below (more natural for tabs horizontales).
        local indicadorHoriz = Utils.Frame({
            ParentRef = botonHoriz, Size = UDim2.new(1, -8, 0, 2),
            Pos = UDim2.new(0, 4, 1, -3),
            Color = Theme.Accent, Radius = 1,
        })
        indicadorHoriz.BackgroundTransparency = 1
        indicadorHoriz.Visible = SatUI._estilo.TabBar
        if SatUI._estiloPremium then
            -- Resplandor that appears and desaparece together with the bar.
            for _, barra in ipairs({ indicadorLat, indicadorHoriz }) do
                local brillo = Utils.Stroke(barra, Theme.AccentLight, 2, 1)
                SatUI:Register(brillo, "Color", "AccentLight")
                SatUI:RegisterConnection(barra:GetPropertyChangedSignal("BackgroundTransparency"):Connect(function()
                    brillo.Transparency = 0.6 + 0.4 * barra.BackgroundTransparency
                end))
            end
        end
        SatUI:Register(indicadorHoriz, "BackgroundColor3", "Accent")

        -- Icon and text as labels separados (same as that already toward the
        -- button side): in time of a only text "icon + name"
        -- concatenado, the icon remains in a width fixed and the text
        -- trunca of shape independiente if not enters, in time of
        -- desbordar o achicarse together with the icon in pantallas
        -- angostas (movil).
        if icono ~= "" then
            local iconoHoriz = Utils.Text({
                ParentRef = botonHoriz, Text = esImagen and "" or icono,
                Size = UDim2.new(0, 18, 1, 0), Pos = UDim2.new(0, 8, 0, 0),
                Alignment = Enum.TextXAlignment.Center, Size = 14,
                Category = "tabs", Color = colorIcono,
            })
            if esImagen then
                local imgHoriz = Utils.IconImage(botonHoriz, icono, colorIcono or colorPropio or (iconoPropio and Theme.Text or nil), iconoPropio and 22 or 14, UDim2.new(0, 17, 0.5, 0), iconoHoriz, respaldoIcono)
                if iconoPropio and not colorIcono and not colorPropio then SatUI:Register(imgHoriz, "ImageColor3", "Text") end
            end
            Utils.Text({
                ParentRef = botonHoriz, Text = nombreMostrado,
                Size = UDim2.new(1, -30, 1, 0), Pos = UDim2.new(0, 26, 0, 0),
                Alignment = Enum.TextXAlignment.Left,
                Source = Enum.Font.GothamMedium, Size = 14,
                Category = "tabs",
            }).Name = "NombreTab"
        else
            Utils.Text({
                ParentRef = botonHoriz,
                Text = nombreMostrado,
                Alignment = Enum.TextXAlignment.Center,
                Source = Enum.Font.GothamMedium, Size = 14,
                Category = "tabs",
            }).Name = "NombreTab"
        end
        -- If changes the size of the text (setting of the user), the tab  rehace.
        do
            local etiqueta = botonHoriz:FindFirstChild("NombreTab")
            SatUI:RegisterConnection(etiqueta:GetPropertyChangedSignal("TextSize"):Connect(function()
                Window:_DistributeTabs()
            end))
        end
        local pagina = Instance.new("ScrollingFrame")
        pagina.Size                 = UDim2.new(1, 0, 1, 0)
        pagina.BackgroundTransparency = 1
        pagina.BorderSizePixel      = 0
        pagina.ScrollBarThickness   = 4
        pagina.ScrollBarImageColor3 = Theme.Accent
        pagina.CanvasSize           = UDim2.new(0, 0, 0, 0)
        pagina.AutomaticCanvasSize  = Enum.AutomaticSize.Y
        pagina.Visible              = primeraTab
        pagina.Parent               = contenedorPaginas

        local layoutPagina = Instance.new("UIListLayout")
        layoutPagina.Padding   = UDim.new(0, modoMini and 10 or SatUI._estilo.Sections)
        layoutPagina.SortOrder = Enum.SortOrder.LayoutOrder
        layoutPagina.Parent    = pagina

        local padPagina = Instance.new("UIPadding")
        local paddingPagina = modoMini and 6 or 12
        padPagina.PaddingTop,    padPagina.PaddingBottom = UDim.new(0, paddingPagina), UDim.new(0, paddingPagina)
        padPagina.PaddingLeft,   padPagina.PaddingRight  = UDim.new(0, paddingPagina), UDim.new(0, paddingPagina)
        padPagina.Parent = pagina

        if primeraTab then
            indicadorLat.BackgroundTransparency   = 0
            indicadorHoriz.BackgroundTransparency = 0
            tinteLat.BackgroundTransparency       = TINTE_TAB_ACTIVA
        end
        primeraTab = false

        local function seleccionar()
            local anterior = Window._tabActual
            Window._tabActual = { Side = botonLat, Horiz = botonHoriz }
            for _, t in ipairs(Window.Tabs) do
                t.Page2.Visible = false
                t.ButtonSide.ZIndex = 1
                t.ButtonHoriz.ZIndex = 1
                Utils.Tween(t.SideIndicator,   {BackgroundTransparency = 1}, SatUI.Motion.Hover)
                Utils.Tween(t.HorizIndicator, {BackgroundTransparency = 1}, SatUI.Motion.Hover)
                Utils.Tween(t.SideTint,       {BackgroundTransparency = 1}, SatUI.Motion.Hover)
            end
            pagina.Position = UDim2.new(0, 0, 0, 14)
            pagina.Visible = true
            Utils.Tween(pagina, {Position = UDim2.new(0, 0, 0, 0)}, SatUI.Motion.Page, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            Utils.Tween(indicadorLat,   {BackgroundTransparency = 0}, SatUI.Motion.Hover)
            Utils.Tween(indicadorHoriz, {BackgroundTransparency = 0}, SatUI.Motion.Hover)
            Utils.Tween(tinteLat,       {BackgroundTransparency = TINTE_TAB_ACTIVA}, SatUI.Motion.Hover)
            botonLat.ZIndex = 2
            botonHoriz.ZIndex = 2
            if anterior and anterior.Side ~= botonLat and ventanaRevelada then
                pcall(function()
                    if barraLat.Visible and anterior.Side.AbsoluteSize.Y > 0 and botonLat.AbsoluteSize.Y > 0 then
                        local desplazamiento = (anterior.Side.AbsolutePosition.Y - botonLat.AbsolutePosition.Y) / (botonLat.AbsoluteSize.Y / math.max(botonLat.Size.Y.Offset, 1))
                        indicadorLat.Position = UDim2.new(0, 0, 0, 4 + desplazamiento)
                        Utils.Tween(indicadorLat, {Position = UDim2.new(0, 0, 0, 4)}, SatUI.Motion.Page, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                    elseif barraHoriz.Visible and anterior.Horiz.AbsoluteSize.Y > 0 and botonHoriz.AbsoluteSize.Y > 0 then
                        local desplazamiento = (anterior.Horiz.AbsolutePosition.X - botonHoriz.AbsolutePosition.X) / (botonHoriz.AbsoluteSize.Y / 36)
                        indicadorHoriz.Position = UDim2.new(0, 4 + desplazamiento, 1, -3)
                        Utils.Tween(indicadorHoriz, {Position = UDim2.new(0, 4, 1, -3)}, SatUI.Motion.Page, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                    end
                end)
            end
            SatUI.Events.TabChanged:Fire(nombre)
            if alturaAutoMini then task.defer(recalcularAltoMini) end
        end
        Utils.ReliableClick(hitboxTabLat, seleccionar, botonLat)
        Utils.ReliableClick(hitboxTabHoriz, seleccionar, botonHoriz)

        -- ButtonSide = side, ButtonHoriz = horizontal, Button = alias side
        local Tab = {
            _layoutPagina = layoutPagina,
            _padPagina = padPagina,
            DisplayName     = nombre,
            Button      = botonLat,
            ButtonSide   = botonLat,
            ButtonHoriz = botonHoriz,
            SideIndicator   = indicadorLat,
            HorizIndicator = indicadorHoriz,
            SideTint       = tinteLat,
            Page2     = pagina,
            Select = seleccionar,
            Sections  = {},
        }
        table.insert(Window.Tabs, Tab)
        if alturaAutoMini then
            SatUI:RegisterConnection(layoutPagina:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
                if pagina.Visible then recalcularAltoMini() end
            end))
        end

        local ordenSeccion = 0

        -- 📦 CREATE SECTION — agrupa controls relacionados inside of a tab.
        -- Second parameter optional 'cfg':
        --  Collapsible = false  -> desactiva the colapso (header only text, as before).
        --  CollapsedByDefault = true  -> starts colapsada (only has efecto if Collapsible ~= false).
        -- The state colapsado NOT persiste between sesiones: is a setting
        -- visual ephemeral, not  saves in the .json.
        function Tab:CreateDivider(cfg)
            cfg = cfg or {}
            ordenSeccion = ordenSeccion + 1
            local marcoDivisor = Utils.Frame({
                ParentRef = pagina, Size = UDim2.new(1, 0, 0, cfg.Text and 28 or 10),
                Fade = 1, Order = ordenSeccion, Radius = false,
            })
            if cfg.Text then
                Utils.Text({
                    ParentRef = marcoDivisor, Text = tostring(cfg.Text),
                    Size = UDim2.new(1, -24, 1, -6), Pos = UDim2.new(0, 12, 0, 0),
                    Source = Enum.Font.GothamBold, Size = 12, ThemeColor = "TextDark",
                })
            end
            local linea = Utils.Frame({
                ParentRef = marcoDivisor, Size = UDim2.new(1, -24, 0, 1),
                Pos = UDim2.new(0, 12, 1, -2), Color = Theme.Border,
                Fade = 0.4, Radius = false,
            })
            SatUI:Register(linea, "BackgroundColor3", "Border")
            if ventanaRevelada then Utils.AnimateInsertion(marcoDivisor, "y") end
            return { Inst = marcoDivisor }
        end

        function Tab:CreateSection(nombreSeccion, cfg)
            if type(nombreSeccion) == "table" then
                cfg = cfg or nombreSeccion
                nombreSeccion = nombreSeccion.Text or nombreSeccion.DisplayName or nombreSeccion.Title
            end
            nombreSeccion = nombreSeccion or "Section"
            local iconoSeccion, respaldoSeccion, colorSeccion
            if type(nombreSeccion) == "string" then
                local nombreIc, resto = nombreSeccion:match("^@([%w_]+)%s+(.+)$")
                if nombreIc then
                    local assetSec, resp, colSec = Utils.ResolveIcon("@" .. nombreIc)
                    nombreSeccion = resto
                    if assetSec then
                        iconoSeccion, respaldoSeccion, colorSeccion = assetSec, resp, colSec
                    elseif resp then
                        nombreSeccion = resp .. " " .. resto
                    end
                end
            end
            cfg = cfg or {}
            ordenSeccion = ordenSeccion + 1
            local colapsable = cfg.Collapsible ~= false
            local colapsadaPorDefecto = colapsable and (cfg.CollapsedByDefault == true)
            -- Same height that the header current (label 22px + 4px of margen),
            -- for that the sections colapsables and not colapsables midan
            -- exactly it same of height when estan expandidas.
            local ALTO_HEADER = 26

            local marco = Utils.Frame({
                ParentRef = pagina,
                Size = UDim2.new(1, 0, 0, 0),
                Color = Theme.Panel, Order = ordenSeccion, Radius = 8,
                Edge = true, ColorBorde = Theme.Border, EdgeFade = 0.5,
                ThemeEdgeKey = "Border",
            })
            marco.AutomaticSize = Enum.AutomaticSize.Y
            SatUI:Register(marco, "BackgroundColor3", "Panel")

            -- Header: button transparente full-width with flecha + title
            -- if is colapsable; TextLabel released if not it is (behavior
            -- identico to the current).
            local lblSeccion
            local flecha = nil
            local btnHeader = nil

            if colapsable then
                btnHeader = Utils.BaseButton({
                    ParentRef = marco,
                    Size = UDim2.new(1, 0, 0, ALTO_HEADER),
                    Pos = UDim2.new(0, 0, 0, 0),
                    Fade = 1, Radius = false,
                })
                -- Hover over the header entero (not only the flecha): thus
                --  siente same as of interactivo that any other
                -- control clickeable of the library (row, button,
                -- RadioGroup...), in time of be the unique place of all
                -- the interface where a flechita alone has that
                -- comunicar without ayuda "this  can touch". The color
                -- base of the header never changes of state by if only
                -- (to difference of a RadioGroup), thus that
                -- obtenerColorBase this fixed in Theme.Panel -- only
                -- does missing for that the hover not pise the color real
                -- if the theme changes while the cursor this on top.
                Utils.Hover(btnHeader, marco, nil, nil, function() return Theme.Panel end)

                -- Icon own in time of text "▶"/"▼": a only asset
                -- (chevron apuntando below) rotado -90° for the state
                -- colapsado, in time of two glifos of text different --
                -- same reason that the rest of the reemplazos (the glifo
                -- not renderizaba in all the dispositivos).
                flecha = Instance.new("ImageLabel")
                flecha.BackgroundTransparency = 1
                flecha.Image = "rbxassetid://83472139709682"
                flecha.ImageColor3 = Theme.AccentLight
                flecha.ScaleType = Enum.ScaleType.Fit
                flecha.Size = UDim2.new(0, 14, 0, 14)
                flecha.AnchorPoint = Vector2.new(0.5, 0.5)
                flecha.Position = UDim2.new(0, 13, 0.5, 0)
                flecha.Rotation = colapsadaPorDefecto and -90 or 0
                flecha.Parent = btnHeader
                SatUI:Register(flecha, "ImageColor3", "AccentLight")

                lblSeccion = Utils.Text({
                    ParentRef = btnHeader, Text = nombreSeccion or "Section",
                    Size = UDim2.new(1, -28, 0, ALTO_HEADER),
                    Pos = UDim2.new(0, 24, 0, 0),
                    Source = Enum.Font.GothamBold, Size = 12,
                    Color = Theme.AccentLight,
                })
                SatUI:Register(lblSeccion, "TextColor3", "AccentLight")
            else
                lblSeccion = Utils.Text({
                    ParentRef = marco, Text = nombreSeccion or "Section",
                    Size = UDim2.new(1, -14, 0, 22), Pos = UDim2.new(0, 10, 0, 4),
                    Source = Enum.Font.GothamBold, Size = 12, Color = Theme.AccentLight,
                })
                SatUI:Register(lblSeccion, "TextColor3", "AccentLight")
            end

            if not SatUI._estiloModerno then
                local divisor = Utils.Frame({
                    ParentRef = lblSeccion, Size = UDim2.new(1, 0, 0, 1),
                    Pos = UDim2.new(0, 0, 1, -1), Color = Theme.Border, Radius = false,
                })
                SatUI:Register(divisor, "BackgroundColor3", "Border")
            end

            if SatUI._estiloPlano then
                lblSeccion.TextSize = 15
                lblSeccion.TextColor3 = Theme.Text
                SatUI:Register(lblSeccion, "TextColor3", "Text")
            end

            if SatUI._estiloPremium then
                -- Subrayado short under the title of section.
                local marca = Utils.Frame({
                    ParentRef = lblSeccion, Size = UDim2.new(0, 28, 0, 2),
                    Pos = UDim2.new(0, 0, 1, -2), Color = Theme.Accent, Radius = 999,
                })
                SatUI:Register(marca, "BackgroundColor3", "Accent")
            end

            if iconoSeccion then
                local posOriginal, tamOriginal = lblSeccion.Position, lblSeccion.Size
                lblSeccion.Position = UDim2.new(posOriginal.X.Scale, posOriginal.X.Offset + 32, posOriginal.Y.Scale, posOriginal.Y.Offset)
                lblSeccion.Size = UDim2.new(tamOriginal.X.Scale, tamOriginal.X.Offset - 32, tamOriginal.Y.Scale, tamOriginal.Y.Offset)
                local imgSeccion = Utils.IconImage(lblSeccion.Parent, iconoSeccion, colorSeccion or Theme.AccentLight, 24,
                    UDim2.new(0, posOriginal.X.Offset + 14, 0, posOriginal.Y.Offset + tamOriginal.Y.Offset / 2),
                    function(emoji)
                        lblSeccion.Text = emoji .. " " .. lblSeccion.Text
                        lblSeccion.Position, lblSeccion.Size = posOriginal, tamOriginal
                    end, respaldoSeccion)
                if not colorSeccion then SatUI:Register(imgSeccion, "ImageColor3", "AccentLight") end
            end

            local contenedor = Utils.Frame({
                ParentRef = marco,
                Size = UDim2.new(1, 0, 0, 0), Pos = UDim2.new(0, 0, 0, ALTO_HEADER),
                Fade = 1, Radius = false,
            })
            contenedor.AutomaticSize = Enum.AutomaticSize.Y
            contenedor.Visible = not colapsadaPorDefecto

            -- Pop of input with Uiscale (replaces to the fade via CanvasGroup,
            -- that in Android era demasiado caro by the compositing offscreen
            -- that exige animate GroupTransparency each frame). Uiscale is a
            -- transform pure -- cero costo extra of render.
            local escalaContenedor = Instance.new("UIScale")
            escalaContenedor.Scale = 1
            escalaContenedor.Parent = contenedor

            local layoutC = Instance.new("UIListLayout")
            layoutC.Padding   = UDim.new(0, SatUI._estilo.Controls)
            layoutC.SortOrder = Enum.SortOrder.LayoutOrder
            layoutC.Parent    = contenedor

            local padC = Instance.new("UIPadding")
            padC.PaddingLeft,  padC.PaddingRight  = UDim.new(0, 10), UDim.new(0, 10)
            padC.PaddingTop    = UDim.new(0, 10)
            padC.PaddingBottom = UDim.new(0, 12)
            padC.Parent = contenedor

            -- Input of the log global of sections.  saves with
            -- reference directa to frame/container/flecha, more metodos
            -- for change the state -- filtrarBusqueda the uses for
            -- forzar expansion during busqueda active and for restore.
            local entradaSeccion = {
                marco = marco,
                contenedor = contenedor,
                flecha = flecha,
                colapsable = colapsable,
                colapsada = colapsadaPorDefecto,
                colapsadaAntesDeBuscar = nil,
                nombre = nombreSeccion,
            }

            local function aplicarColapsada(v, animar)
                entradaSeccion.colapsada = v
                -- Token: the task.delay / task.defer of below only actuan if NOT
                -- hubo other change of state between medio (colapsar-expandir-
                -- colapsar fast dejaba that a temporizador old tocara the
                -- animation new).
                entradaSeccion._cambioId = (entradaSeccion._cambioId or 0) + 1
                local miCambio = entradaSeccion._cambioId
                if entradaSeccion.flecha then
                    local rotObjetivo = v and -90 or 0
                    if animar then
                        Utils.Tween(entradaSeccion.flecha, {Rotation = rotObjetivo}, SatUI.Motion.Expand)
                    else
                        entradaSeccion.flecha.Rotation = rotObjetivo
                    end
                end

                local cont = entradaSeccion.contenedor
                if not animar then
                    -- Instantaneo: it that uses filtrarBusqueda to the forzar
                    -- expansion/restauracion during a busqueda. With
                    -- many sections to the time, animate each a 
                    -- sentiria lento and caotico -- there  prioriza that
                    -- the resultado of the busqueda aparezca already.
                    cont.Visible = not v
                    return
                end

                -- Animado: it that fires the click in the header. The
                -- truco is apagar AutomaticSize ONLY during the
                -- animation (for to be able animate Size.And to by hand) and
                -- reactivarlo to the finish, for that 'frame' (that has
                -- its own AutomaticSize.And siguiendo to 'cont')  vea
                -- encoger/crecer in sincro without pelear against the engine
                -- of layout the rest of the time.
                local DURACION = SatUI.Motion.Expand
                if v then
                    -- Colapsar: animate from the height current until 0, and
                    -- just there ocultar (if for then still
                    -- colapsada -- by if the user the reabrio to mitad
                    -- of the animation).
                    -- Reset inmediato (without tween) of the scale BEFORE of
                    -- medir the height: if the user colapsa to mitad of the
                    -- animation of apertura (see rama expandir), Scale
                    -- can estar in a value intermedio (e.g.. 0.95) and
                    -- Absolutesize.And reportaria a height ligeramente
                    -- afectado by that scale parcial, not the real.
                    if escalaContenedor.Scale ~= 1 then
                        escalaContenedor.Scale = 1
                    end
                    local altoActual = cont.AbsoluteSize.Y
                    cont.ClipsDescendants = true
                    cont.AutomaticSize = Enum.AutomaticSize.None
                    cont.Size = UDim2.new(1, 0, 0, altoActual)
                    Utils.Tween(cont, {Size = UDim2.new(1, 0, 0, 0)}, DURACION, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)
                    task.delay(DURACION, function()
                        if entradaSeccion.colapsada and entradaSeccion._cambioId == miCambio then
                            cont.Visible = false
                        end
                    end)
                else
                    -- Expandir: medir the height real PRIMERO, with 'cont'
                    -- still invisible (Roblox calcula Absolutesize
                    -- same as without necesidad of that  vea, thus that not there is
                    -- flash of content to size complete before of
                    -- animate). Just with the height objetivo in by hand 
                    -- fixed Size=0,  shows, and  animates toward above.
                    cont.AutomaticSize = Enum.AutomaticSize.Y
                    task.defer(function()
                        if entradaSeccion.colapsada or entradaSeccion._cambioId ~= miCambio then return end --  volvio to change while esperabamos the frame
                        local altoObjetivo = cont.AbsoluteSize.Y
                        cont.AutomaticSize = Enum.AutomaticSize.None
                        cont.Size = UDim2.new(1, 0, 0, 0)
                        cont.ClipsDescendants = true
                        cont.Visible = true
                        -- Pop of scale in time of fade: starts to the 92% and
                        -- sube to 100% together with the crecimiento of height.
                        -- Sensacion similar to the fade, but without compositing
                        -- offscreen (by that not traba in Android).
                        escalaContenedor.Scale = 0.92
                        Utils.Tween(escalaContenedor, {Scale = 1}, DURACION, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
                        Utils.Tween(cont, {Size = UDim2.new(1, 0, 0, altoObjetivo)}, DURACION, SatUI.Motion.EaseIn2, Enum.EasingDirection.Out)
                        task.delay(DURACION, function()
                            if not entradaSeccion.colapsada and entradaSeccion._cambioId == miCambio then
                                cont.AutomaticSize = Enum.AutomaticSize.Y
                                cont.ClipsDescendants = false
                            end
                        end)
                    end)
                end
            end
            entradaSeccion.ApplyCollapsed = aplicarColapsada

            if colapsable and btnHeader then
                Utils.ReliableClick(btnHeader, function()
                    aplicarColapsada(not entradaSeccion.colapsada, true)
                end)
            end

            table.insert(Tab.Sections, {marco = marco, contenedor = contenedor})
            table.insert(seccionesRegistradas, entradaSeccion)

            local Section = {}
            local orden   = 0
            local function siguienteOrden() orden = orden + 1; return orden end

            -- Helper: row with label to the izquierda
            local function crearCabecera(alto, texto, anchoLabel, offsetX, modo)
                local fila = Utils.Row(contenedor, alto, siguienteOrden(), Theme.Row)
                SatUI:Register(fila, "BackgroundColor3", "Row")
                Utils.Hover(fila, fila)
                if modo ~= "fijo" then
                    local lblD = Utils.Text({ParentRef = fila, Text = texto,
                        Size = UDim2.new(anchoLabel or 1, offsetX or -50, 1, 0),
                        Size = 12, Adjust = true})
                    if modo ~= "manual" then Utils.MakeDynamicRow(fila, lblD, alto, 7) end
                    return fila, lblD
                end
                -- Truncate = true (in time of asignar .TextTruncate here
                -- outside) active the setting automatico of width of
                -- Utils.Text -- the text  achica it necessary for
                -- entrar complete before of recurrir to the corte with "...".
                local lbl = Utils.Text({ParentRef = fila, Text = texto, Size = UDim2.new(anchoLabel or 1, offsetX or -50, 1, 0), Size = 12, Truncate = true})
                return fila, lbl
            end

            -- Sub-section that writes inside of 'destino' (a columna o the
            -- frame of a Content) in time of in 'container'. As the
            -- controls capturan 'container' by upvalue, each call creates the
            -- control in the section and moves to 'destino' the rows NEW: 
            -- toma a foto of the children of 'container' BEFORE of the call and
            --  moves everything child grafico that aparezca AFTER. (The foto has
            -- that be of the container, not of the destino: if not, "everything is new" and
            --  moves the row equivocada.) Admite the shape corta
            -- (sub:Slider("FOV", 0, 120, 90)). The use Columns and Toggle/Checkbox
            -- with Content.
            local function crearSubseccionEn(destino)
                local sub = { Inst = destino }
                for _, nombre in ipairs(CONTROLES.Columns) do
                    sub[nombre] = function(_, cfgControl, ...)
                        local funcion = Section[nombre]
                        if type(funcion) ~= "function" then
                            advertirDev("Columns", nombre, "este control no existe en Section.")
                            return nil
                        end
                        local previos = {}
                        for _, hijo in ipairs(contenedor:GetChildren()) do previos[hijo] = true end
                        local resultado = funcion(Section, cfgControl, ...)
                        for _, hijo in ipairs(contenedor:GetChildren()) do
                            if not previos[hijo] and hijo:IsA("GuiObject") then
                                hijo.Parent = destino
                            end
                        end
                        return resultado
                    end
                end
                return sub
            end

            -- Frame of the 'Content' of Toggle/Checkbox: remains in the section just
            -- below of the row, with its own layout vertical, and only  ve
            -- while the control this active and its own row is visible
            -- (VisibleSi, search box).
            local function crearMarcoContenido(fila, activoInicial)
                local marcoC = Utils.Frame({
                    ParentRef = contenedor, Size = UDim2.new(1, 0, 0, 0),
                    Order = siguienteOrden(), Fade = 1, Radius = false,
                })
                marcoC.AutomaticSize = Enum.AutomaticSize.Y
                local layoutM = Instance.new("UIListLayout")
                layoutM.Padding = layoutC.Padding
                layoutM.SortOrder = Enum.SortOrder.LayoutOrder
                layoutM.Parent = marcoC
                local activo = activoInicial == true
                local function actualizarVisibilidad(v)
                    if v ~= nil then activo = v == true end
                    marcoC.Visible = activo and fila.Visible
                end
                actualizarVisibilidad()
                SatUI:RegisterConnection(fila:GetPropertyChangedSignal("Visible"):Connect(function()
                    actualizarVisibilidad()
                end))
                return { marco = marcoC, actualizar = actualizarVisibilidad }
            end

            -- Helper internal compartido by Toggle and Checkbox (auditoria,
            -- Propuesta 4: "REFACCIONAR CONTROLS BASE"). Before this
            -- logic -- Flag, log in Elements, bind of Key,
            -- disparo of Callback, Set/Get -- was duplicada palabra
            -- by palabra in the two controls. The unica difference real
            -- between Toggle and Checkbox is the DRAWING (perilla+circulo vs
            -- box+check), thus that that is it unique that remains outside,
            -- in the function 'crearVisual' that receives each one.
            --
            -- 'crearVisual(row, obtenerValor)' must devolver:
            --  clicable  -> instance with MouseButton1Click (it that  touches for alternar)
            --  actualizarVisual(v) -> animates the drawing especifico to a value dado
            -- 'obtenerValor()' exists for that 'crearVisual' can leer
            -- the value VIGENTE (not only the initial) from closures of
            -- theme (SatUI:Register) that  re-evaluan more adelante,
            -- exactly same as to as funcionaba before with the upvalue
            -- 'value' direct.
            local function crearControlBooleano(tipoNombre, cfg, crearVisual)
                cfg = cfg or {}
                validarCallback(tipoNombre, cfg)
                local flag  = cfg.Flag or cfg.Text or (tipoNombre .. "_" .. tostring(math.random(1e5, 1e6)))
                local valor = cfg.Default or false
                SatUI.Flags[flag] = valor

                local fila, lbl = crearCabecera(32, cfg.Text or tipoNombre)
                agregarTooltipTexto(fila, cfg.Text or tipoNombre, cfg.Tooltip, lbl)
                registrarBuscable(fila, cfg.Text or tipoNombre, cfg.VisibleSi)

                local function obtenerValor() return valor end
                local visual = crearVisual(fila, obtenerValor)
                -- Content = function(sub): controls that aparecen below only
                -- while the control this active (see crearMarcoContenido).
                local marcoContenido = type(cfg.Content) == "function"
                    and crearMarcoContenido(fila, valor) or nil

                local function actualizar(v, disparar)
                    if type(v) ~= "boolean" then
                        SatUI:_LogError(tipoNombre .. ".Set (valor no booleano)",
                            "flag '" .. tostring(flag) .. "' received " .. typeof(v) ..
                            " instead of boolean. Ignored.")
                        return
                    end
                    valor = v
                    SatUI.Flags[flag] = v
                    visual.actualizarVisual(v)
                    if marcoContenido then marcoContenido.actualizar(v) end

                    aplicarDesactivarSiCorresponde(cfg, v)

                    if disparar and cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "control", v)
                    end
                end
                -- Hitbox expanded: the tap responds in a area 10px more
                -- grande by side that the visual (22px -> 42px efectivo),
                -- without change the size nor the position of the perilla/box
                -- that  ve in screen. See Utils.ExpandedHitbox. This
                -- control this aislado (not has other control stuck to the
                -- side in the same row), thus that  can subir the
                -- padding without generar riesgo of solape with a vecino.
                local hitboxBooleano = Utils.ExpandedHitbox(visual.clicable, 10)
                Utils.ReliableClick(hitboxBooleano, function() actualizar(not valor, true) end, visual.clicable)

                if cfg.Key then
                    SatUI:RegisterConnection(
                        UserInputService.InputBegan:Connect(function(input, procesado)
                            if procesado then return end
                            if input.KeyCode == cfg.Key then actualizar(not valor, true) end
                        end)
                    )
                end

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        actualizar(v, dispararCallback or false)
                    end,
                    Get = function() return valor end,
                }
                if marcoContenido then
                    ejecutarConFallback(cfg.Content, (cfg.Text or tipoNombre) .. " (Content)",
                        crearSubseccionEn(marcoContenido.marco))
                end
                if cfg.Callback then ejecutarConFallback(cfg.Callback, cfg.Text or "control", valor) end
                return {
                    Set = function(...) actualizar(normalizarArgSet(...), true) end,
                    Get = function() return valor end,
                }
            end

            -- 🔘 BUTTON — ejecuta a Callback to the presionarlo (Async = true shows a spinner while runs).
            function Section:Button(cfg)
                cfg = cfg or {}
                validarCallback("Button", cfg)
                -- To difference of Toggle/Checkbox (that can usarse only
                -- for save a flag without Callback), a Button WITHOUT
                -- Callback not has none utilidad -- not persiste
                -- state for leer after. Here if vale the pena avisar
                -- although the Callback this simply ausente.
                if cfg.Callback == nil then
                    advertirDev("Button", cfg.Text, "has no 'Callback'. This button will do nothing when pressed.")
                end
                local fila = Utils.BaseButton({
                    ParentRef = contenedor,
                    Size = UDim2.new(1, 0, 0, 32),
                    Color = Theme.Row, Fade = 0,
                    Order = siguienteOrden(), Radius = 8,
                })
                SatUI:Register(fila, "BackgroundColor3", "Row")
                Utils.Hover(fila, fila)
                -- Icon optional (emoji o caracter unicode): 
                -- antepone to the text of the same label, same as that already
                -- does CreateTab with its parametro 'icon' -- not adds
                -- a segunda instance of text, only concatena.
                local textoConIcono = cfg.Text or "Button"
                local assetBoton, respaldoBoton, colorBoton
                if cfg.Icon and cfg.Icon ~= "" then
                    if tostring(cfg.Icon):sub(1, 1) == "@" then
                        assetBoton, respaldoBoton, colorBoton = Utils.ResolveIcon(cfg.Icon)
                        if not assetBoton then textoConIcono = (respaldoBoton or "▪") .. " " .. textoConIcono end
                    else
                        textoConIcono = cfg.Icon .. " " .. textoConIcono
                    end
                end
                local lblBoton = Utils.Text({ParentRef = fila, Text = textoConIcono, RichText = cfg.RichText})
                -- Modern: button of contorno with the text centrado.
                if SatUI._estiloPlano then
                    local contorno = Utils.Stroke(fila, Theme.Accent, 1.5, 0)
                    contorno.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    local forma = fila:FindFirstChildOfClass("UICorner")
                    if forma then forma.CornerRadius = UDim.new(1, 0) end
                    SatUI:Register(contorno, "Color", "Accent")
                    lblBoton.TextColor3 = Theme.AccentLight
                    SatUI:Register(lblBoton, "TextColor3", "AccentLight")
                    if cfg.Interact == nil and not cfg.Async and not cfg.Tooltip then
                        lblBoton.Position = UDim2.new(0, 4, 0, 0)
                        lblBoton.TextXAlignment = Enum.TextXAlignment.Center
                    end
                end
                -- Premium: flecha that indica that the row  can touch.
                if SatUI._estiloPremium and cfg.Interact == nil and not cfg.Async and not cfg.Tooltip then
                    Utils.Text({
                        ParentRef = fila, Text = "›", Size = UDim2.new(0, 14, 1, 0),
                        Pos = UDim2.new(1, -20, 0, 0), Alignment = Enum.TextXAlignment.Center,
                        Source = Enum.Font.GothamBold, Size = 18,
                        Color = Theme.AccentLight, ThemeColor = "AccentLight",
                    })
                end
                local lblInteract
                if cfg.Interact ~= nil then
                    local margenDer = cfg.Async and 36 or 10
                    lblBoton.Size = UDim2.new(0.6, -12, 1, 0)
                    lblInteract = Utils.Text({
                        ParentRef = fila, Text = tostring(cfg.Interact),
                        Size = UDim2.new(0.4, -margenDer, 1, 0), Pos = UDim2.new(0.6, 0, 0, 0),
                        Alignment = Enum.TextXAlignment.Right, Size = 12,
                        Color = Theme.AccentLight, ThemeColor = "AccentLight", Truncate = true,
                    })
                end
                if assetBoton then
                    lblBoton.Position = UDim2.new(0, 46, 0, 0)
                    lblBoton.Size = UDim2.new(lblBoton.Size.X.Scale, lblBoton.Size.X.Offset - 38, lblBoton.Size.Y.Scale, lblBoton.Size.Y.Offset)
                    local imgBoton = Utils.IconImage(fila, assetBoton, colorBoton or Theme.Text, 28, UDim2.new(0, 25, 0.5, 0),
                        function(emoji) lblBoton.Text = emoji .. " " .. lblBoton.Text end, respaldoBoton)
                    if not colorBoton then SatUI:Register(imgBoton, "ImageColor3", "Text") end
                end
                agregarTooltipTexto(fila, cfg.Text or "Button", cfg.Tooltip, lblBoton)
                registrarBuscable(fila, cfg.Text or "Button", cfg.VisibleSi)

                -- Spinner optional (only  creates if Async = true alguna time
                --  active), a small caracter giratorio to the right.
                local spinner
                local giroId = 0 -- token: invalida the loop of giro previous to the reactivar
                local function activarSpinner(activo)
                    if activo and not spinner then
                        spinner = Utils.Text({
                            ParentRef = fila, Text = "◐",
                            Size = UDim2.new(0, 20, 1, 0),
                            Pos = UDim2.new(1, -28, 0, 0),
                            Alignment = Enum.TextXAlignment.Center,
                            Size = 14, Color = Theme.AccentLight,
                        })
                        SatUI:Register(spinner, "TextColor3", "AccentLight")
                    end
                    if not spinner then return end
                    spinner.Visible = activo
                    -- Every activacion/desactivacion invalida the loop previous: if
                    --  returns to touch the button before of that the old salga of its
                    -- task.wait, not remain two bucles girando to the time.
                    giroId = giroId + 1
                    if activo then
                        local miGiro = giroId
                        SatUI:RegisterThread(task.spawn(function()
                            while spinner and spinner.Visible and giroId == miGiro do
                                Utils.Tween(spinner, {Rotation = spinner.Rotation + 360}, SatUI.Motion.Spin, SatUI.Motion.EaseLinear)
                                task.wait(SatUI.Motion.Spin)
                            end
                        end))
                    end
                end

                local flashId = 0
                -- RACE CONDITION CORREGIDA: a button Async=true not tenia
                -- no candado against return to tocarlo while its
                -- Callback previous STILL was running (e.g..
                -- "Save now" tocado 3 times fast = 3 saved
                -- running in paralelo, each one terminando in a
                -- moment different e intentando apagar the spinner by
                -- its counts). With Callbacks not-idempotentes this could
                -- be a problem real, not only cosmetico.
                local enCurso = false
                Utils.ReliableClick(fila, function()
                    if cfg.Async and enCurso then return end
                    flashId = flashId + 1
                    local idActual = flashId
                    Utils.Tween(fila, {BackgroundColor3 = Theme.Accent}, SatUI.Motion.FlashIn)
                    task.delay(0.1, function()
                        if idActual == flashId and fila and fila.Parent then
                            Utils.Tween(fila, {BackgroundColor3 = Theme.Row}, SatUI.Motion.Expand)
                        end
                    end)
                    if cfg.Callback then
                        if cfg.Async then
                            enCurso = true
                            activarSpinner(true)
                            task.spawn(function()
                                ejecutarConFallback(cfg.Callback, cfg.Text or "control")
                                enCurso = false
                                if fila and fila.Parent then activarSpinner(false) end
                            end)
                        else
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control")
                        end
                    end
                end)
                if lblInteract then
                    local proxy = Utils.WrapInstance(fila)
                    rawset(proxy, "SetInteract", function(a, b)
                        local texto = (a == proxy) and b or a
                        lblInteract.Text = tostring(texto)
                    end)
                    rawset(proxy, "GetInteract", function() return lblInteract.Text end)
                    return proxy
                end
                return fila
            end

            -- ── COLUMNAS ────────────────────────────────────────────────
            -- Divide a section in two columnas. Returns TWO sub-sections with
            -- the mismos controls that Section (Toggle, Slider, Input...), each
            -- a escribiendo in its columna:
            --  local izq, der = Section:Columns({ Ratio = 0.5, Spacing = 12, MinWidth = 400 })
            --  izq:Toggle({ Text = "To", Flag = "to" })
            --  der:Toggle({ Text = "B", Flag = "b" })
            -- By below of MinWidth (in px "base", without contar the scale of the
            -- interface) the columnas  apilan in a alone.
            --
            -- As the controls capturan 'container' by upvalue, not  can
            -- apuntar to other padre. By that each call creates the control in the
            -- section and moves to its columna the rows NEW:  toma a foto of
            -- the children of 'container' BEFORE of the call and  moves everything child
            -- grafico that aparezca AFTER. (The foto has that be of the container,
            -- not of the columna: if not, "everything is new" and  moves the row
            -- equivocada.)
            function Section:Columns(cfg)
                if type(cfg) ~= "table" or cfg == Section then cfg = {} end
                local proporcion  = math.clamp(tonumber(cfg.Ratio) or 0.5, 0.15, 0.85)
                local separacion  = math.clamp(tonumber(cfg.Spacing) or 12, 0, 40)
                local minimoAncho = tonumber(cfg.MinWidth) or 400

                local filaCols = Utils.Frame({
                    ParentRef = contenedor, Size = UDim2.new(1, 0, 0, 0),
                    Order = siguienteOrden(), Fade = 1, Radius = false,
                })
                filaCols.AutomaticSize = Enum.AutomaticSize.Y

                local layoutCols = Instance.new("UIListLayout")
                layoutCols.FillDirection = Enum.FillDirection.Horizontal
                layoutCols.SortOrder = Enum.SortOrder.LayoutOrder
                layoutCols.Padding = UDim.new(0, separacion)
                layoutCols.Parent = filaCols

                local function crearColumna(orden)
                    local col = Utils.Frame({
                        ParentRef = filaCols, Size = UDim2.new(0.5, 0, 0, 0),
                        Order = orden, Fade = 1, Radius = false,
                    })
                    col.AutomaticSize = Enum.AutomaticSize.Y
                    local layout = Instance.new("UIListLayout")
                    layout.Padding = UDim.new(0, 12)
                    layout.SortOrder = Enum.SortOrder.LayoutOrder
                    layout.Parent = col
                    return col
                end
                local colIzq, colDer = crearColumna(1), crearColumna(2)

                local apilado = nil
                local function reLayoutColumnas()
                    if not (filaCols and filaCols.Parent) then return end
                    local ancho = filaCols.AbsoluteSize.X / Utils.UIScaleFactor(filaCols)
                    if ancho <= 0 then return end
                    local debeApilar = ancho < minimoAncho
                    if debeApilar == apilado then return end
                    apilado = debeApilar
                    if debeApilar then
                        layoutCols.FillDirection = Enum.FillDirection.Vertical
                        colIzq.Size = UDim2.new(1, 0, 0, 0)
                        colDer.Size = UDim2.new(1, 0, 0, 0)
                    else
                        layoutCols.FillDirection = Enum.FillDirection.Horizontal
                        colIzq.Size = UDim2.new(proporcion, -separacion / 2, 0, 0)
                        colDer.Size = UDim2.new(1 - proporcion, -separacion / 2, 0, 0)
                    end
                end
                SatUI:RegisterConnection(
                    filaCols:GetPropertyChangedSignal("AbsoluteSize"):Connect(Utils.Defer(reLayoutColumnas))
                )
                -- Before of medir, the columnas arrancan in mode "two columnas".
                colIzq.Size = UDim2.new(proporcion, -separacion / 2, 0, 0)
                colDer.Size = UDim2.new(1 - proporcion, -separacion / 2, 0, 0)
                task.defer(reLayoutColumnas)

                return crearSubseccionEn(colIzq), crearSubseccionEn(colDer)
            end

            function Section:Group(cfg)
                if type(cfg) ~= "table" or cfg == Section then cfg = {} end
                local ALTO_GRUPO = math.clamp(cfg.Height or 32, 26, 60)
                local ANCHO_MINIMO = cfg.AnchoMinimo or 120
                local GAP = 8
                local filaGrupo = Utils.Frame({
                    ParentRef = contenedor, Size = UDim2.new(1, 0, 0, ALTO_GRUPO),
                    Fade = 1, Order = siguienteOrden(), Radius = false,
                })
                local layoutGrupo = Instance.new("UIListLayout")
                layoutGrupo.FillDirection = Enum.FillDirection.Horizontal
                layoutGrupo.SortOrder = Enum.SortOrder.LayoutOrder
                layoutGrupo.Padding = UDim.new(0, GAP)
                layoutGrupo.Parent = filaGrupo

                local botonesGrupo = {}
                local function reLayoutGrupo()
                    if not (filaGrupo and filaGrupo.Parent) then return end
                    local total = #botonesGrupo
                    if total == 0 then return end
                    local ancho = filaGrupo.AbsoluteSize.X / Utils.UIScaleFactor(filaGrupo)
                    local vertical = total > 1 and ancho > 0 and ancho < total * ANCHO_MINIMO
                    layoutGrupo.FillDirection = vertical and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
                    for i, fila in ipairs(botonesGrupo) do
                        fila.LayoutOrder = i
                        fila.Size = vertical and UDim2.new(1, 0, 0, ALTO_GRUPO)
                            or UDim2.new(1 / total, -math.ceil(GAP * (total - 1) / total), 1, 0)
                    end
                    filaGrupo.Size = vertical
                        and UDim2.new(1, 0, 0, total * ALTO_GRUPO + (total - 1) * GAP)
                        or UDim2.new(1, 0, 0, ALTO_GRUPO)
                end
                SatUI:RegisterConnection(filaGrupo:GetPropertyChangedSignal("AbsoluteSize"):Connect(Utils.Defer(reLayoutGrupo)))

                local grupo = { Inst = filaGrupo }
                function grupo:Button(cfgBoton)
                    if self ~= grupo then cfgBoton = self end
                    local boton = Section:Button(cfgBoton or {})
                    local fila = boton.Row or boton.Inst
                    if not fila then return boton end
                    fila.Parent = filaGrupo
                    table.insert(botonesGrupo, fila)
                    reLayoutGrupo()
                    task.defer(reLayoutGrupo)
                    return boton
                end
                return grupo
            end

            function Section:Image(cfg)
                cfg = cfg or {}
                if type(cfg.Url) ~= "string" or cfg.Url == "" then
                    advertirDev("Image", cfg.Text, "falta 'Url' (usa rbxassetid://...).")
                elseif cfg.Url:match("^https?://") then
                    advertirDev("Image", cfg.Text, "Roblox does not load images from web URLs; use rbxassetid://...")
                end
                local relacion
                if type(cfg.Aspecto) == "string" then
                    local w, h = cfg.Aspecto:match("^(%d+):(%d+)$")
                    if w and h and tonumber(h) > 0 then relacion = tonumber(w) / tonumber(h) end
                elseif type(cfg.Aspecto) == "number" and cfg.Aspecto > 0 then
                    relacion = cfg.Aspecto
                end
                local altoFijo = math.clamp(cfg.Height or 120, 40, 400)

                local fila = Utils.Frame({
                    ParentRef = contenedor, Size = UDim2.new(1, 0, 0, relacion and 0 or altoFijo),
                    Fade = 1, Order = siguienteOrden(), Radius = false,
                })
                if relacion then
                    local aspecto = Instance.new("UIAspectRatioConstraint")
                    aspecto.AspectRatio = relacion
                    aspecto.DominantAxis = Enum.DominantAxis.Width
                    aspecto.Parent = fila
                end
                local img = Instance.new("ImageLabel")
                img.BackgroundColor3 = Theme.Row
                img.BorderSizePixel = 0
                img.Image = type(cfg.Url) == "string" and cfg.Url or ""
                local escalas = { Fit = Enum.ScaleType.Fit, Crop = Enum.ScaleType.Crop, Stretch = Enum.ScaleType.Stretch }
                img.ScaleType = escalas[cfg.Escala] or (relacion and Enum.ScaleType.Crop or Enum.ScaleType.Fit)
                img.Size = UDim2.new(1, 0, 1, 0)
                img.Parent = fila
                Utils.Corner(img, cfg.Radius or 8)
                SatUI:Register(img, "BackgroundColor3", "Row")

                return {
                    Set = function(...)
                        local url = normalizarArgSet(...)
                        if type(url) == "string" then img.Image = url end
                    end,
                    Get = function() return img.Image end,
                    Inst = img,
                }
            end

            -- 📄 PARRAFO — bloque of text informativo, without interaction.
            function Section:Paragraph(cfg)
                cfg = cfg or {}
                local marco2 = Utils.Frame({
                    ParentRef = contenedor, Size = UDim2.new(1, 0, 0, 0),
                    Color = Theme.Row, Order = siguienteOrden(), Radius = 8,
                })
                marco2.AutomaticSize = Enum.AutomaticSize.Y
                SatUI:Register(marco2, "BackgroundColor3", "Row")

                local interno = Utils.Frame({ParentRef = marco2, Size = UDim2.new(1, 0, 0, 0), Fade = 1})
                interno.AutomaticSize = Enum.AutomaticSize.Y

                local layoutP = Instance.new("UIListLayout")
                layoutP.Padding   = UDim.new(0, 2)
                layoutP.SortOrder = Enum.SortOrder.LayoutOrder
                layoutP.Parent    = interno

                local padP = Instance.new("UIPadding")
                padP.PaddingTop,    padP.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8)
                padP.PaddingLeft,   padP.PaddingRight  = UDim.new(0, 10), UDim.new(0, cfg.MiniaturaUrl and 72 or 10)
                padP.Parent = interno

                if type(cfg.ImagenUrl) == "string" and cfg.ImagenUrl ~= "" then
                    local imagenParrafo = Instance.new("ImageLabel")
                    imagenParrafo.BackgroundColor3 = Theme.Input
                    imagenParrafo.BorderSizePixel = 0
                    imagenParrafo.Image = cfg.ImagenUrl
                    imagenParrafo.ScaleType = cfg.ImagenEscala == "Fit" and Enum.ScaleType.Fit or Enum.ScaleType.Crop
                    imagenParrafo.Size = UDim2.new(1, 0, 0, math.clamp(cfg.ImagenAlto or 110, 40, 300))
                    imagenParrafo.LayoutOrder = 0
                    imagenParrafo.Parent = interno
                    Utils.Corner(imagenParrafo, 6)
                    SatUI:Register(imagenParrafo, "BackgroundColor3", "Input")
                end

                if type(cfg.MiniaturaUrl) == "string" and cfg.MiniaturaUrl ~= "" then
                    local miniatura = Instance.new("ImageLabel")
                    miniatura.BackgroundColor3 = Theme.Input
                    miniatura.BorderSizePixel = 0
                    miniatura.Image = cfg.MiniaturaUrl
                    miniatura.ScaleType = Enum.ScaleType.Crop
                    miniatura.Size = UDim2.new(0, 52, 0, 52)
                    miniatura.AnchorPoint = Vector2.new(1, 0)
                    miniatura.Position = UDim2.new(1, -10, 0, 8)
                    miniatura.Parent = marco2
                    Utils.Corner(miniatura, 8)
                    SatUI:Register(miniatura, "BackgroundColor3", "Input")
                    local altoMinimo = Instance.new("UISizeConstraint")
                    altoMinimo.MinSize = Vector2.new(0, 68)
                    altoMinimo.Parent = marco2
                end

                if cfg.Title then
                    local lblTituloP = Utils.Text({
                        ParentRef = interno, Text = cfg.Title,
                        Size = UDim2.new(1, 0, 0, 0),
                        Source = Enum.Font.GothamBold, Size = 13,
                        Color = Theme.Highlight, Adjust = true, Order = 1,
                        RichText = cfg.RichText,
                    })
                    lblTituloP.AutomaticSize = Enum.AutomaticSize.Y
                    SatUI:Register(lblTituloP, "TextColor3", "Highlight")
                end

                local lblContenido = Utils.Text({
                    ParentRef = interno, Text = cfg.Content or "",
                    Size = UDim2.new(1, 0, 0, 0),
                    Size = 12, Color = Theme.Text, Adjust = true,
                    Order = 2, RichText = cfg.RichText,
                })
                lblContenido.AutomaticSize = Enum.AutomaticSize.Y
                SatUI:Register(lblContenido, "TextColor3", "Text")

                if cfg.Description then
                    local botonMas = Utils.BaseButton({
                        ParentRef = interno, Size = UDim2.new(1, 0, 0, 22),
                        Color = Theme.Row, Fade = 1, Order = 3, Radius = 4,
                    })
                    local lblMas = Utils.Text({
                        ParentRef = botonMas, Text = "+ More information",
                        Size = UDim2.new(1, 0, 1, 0), Pos = UDim2.new(0, 0, 0, 0),
                        Size = 11, Color = Theme.AccentLight, ThemeColor = "AccentLight",
                    })
                    local lblExtra = Utils.Text({
                        ParentRef = interno, Text = tostring(cfg.Description),
                        Size = UDim2.new(1, 0, 0, 0), Size = 11, Adjust = true,
                        Color = Theme.TextDark, ThemeColor = "TextDark", Order = 4, RichText = cfg.RichText,
                    })
                    lblExtra.AutomaticSize = Enum.AutomaticSize.Y
                    lblExtra.Visible = false
                    Utils.ReliableClick(botonMas, function()
                        lblExtra.Visible = not lblExtra.Visible
                        lblMas.Text = lblExtra.Visible and "- Less information" or "+ More information"
                    end)
                end

                local botonesParrafo = {}
                if type(cfg.Buttons) == "table" and #cfg.Buttons > 0 then
                    local totalBotones = #cfg.Buttons
                    local filaBotonesP = Utils.Frame({
                        ParentRef = interno, Size = UDim2.new(1, 0, 0, 30),
                        Fade = 1, Order = 5, Radius = false,
                    })
                    local layoutBotonesP = Instance.new("UIListLayout")
                    layoutBotonesP.FillDirection = Enum.FillDirection.Horizontal
                    layoutBotonesP.Padding = UDim.new(0, 8)
                    layoutBotonesP.SortOrder = Enum.SortOrder.LayoutOrder
                    layoutBotonesP.Parent = filaBotonesP
                    for i, defBoton in ipairs(cfg.Buttons) do
                        local principal = defBoton.Variant == "primary"
                        local peligro = defBoton.Variant == "danger"
                        local btnP = Utils.BaseButton({
                            ParentRef = filaBotonesP,
                            Size = UDim2.new(1 / totalBotones, -math.ceil(8 * (totalBotones - 1) / totalBotones), 1, 0),
                            Color = peligro and Color3.fromRGB(190, 60, 60) or (principal and Theme.Accent or Theme.Input),
                            Fade = 0, Radius = 6,
                        })
                        btnP.LayoutOrder = i
                        if principal then SatUI:Register(btnP, "BackgroundColor3", "Accent")
                        elseif not peligro then SatUI:Register(btnP, "BackgroundColor3", "Input") end
                        Utils.Text({
                            ParentRef = btnP, Text = tostring(defBoton.Text or "OK"),
                            Alignment = Enum.TextXAlignment.Center, Size = 12, Truncate = true,
                            Source = Enum.Font.GothamMedium,
                            Color = (principal or peligro) and Color3.fromRGB(255, 255, 255) or nil,
                        })
                        Utils.ReliableClick(btnP, function()
                            if type(defBoton.Callback) == "function" then
                                ejecutarConFallback(defBoton.Callback, defBoton.Text or "Paragraph")
                            end
                        end, btnP)
                        table.insert(botonesParrafo, btnP)
                    end
                end

                return {
                    Inst = marco2,
                    Buttons = botonesParrafo,
                    Set = function(...)
                        local texto = normalizarArgSet(...)
                        if type(texto) ~= "string" and type(texto) ~= "number" then
                            SatUI:_LogError("Paragraph.Set (invalid value)",
                                "received " .. typeof(texto) .. " instead of string/number. Ignored.")
                            return
                        end
                        lblContenido.Text = tostring(texto)
                    end,
                }
            end

            -- 📊 PROGRESO — bar of progreso NOT interactiva (only
            -- lectura visual, actualizable with Set(0-100)). Pensada
            -- for cooldowns, progreso of auto-farm, load of data,
            -- etc. -- to difference of Slider, the user not can
            -- arrastrarla.
            function Section:Progress(cfg)
                cfg = cfg or {}
                local flag  = cfg.Flag or cfg.Text or ("Progreso_" .. tostring(math.random(1e5, 1e6)))
                local valor = math.clamp(cfg.Default or 0, 0, 100)
                --  marks as not-persistente BEFORE of write, and 
                -- writes direct to _flagsReales (not via SatUI.Flags):
                -- same pattern that Label -- if  escribiera by the
                -- proxy, each Progress creado dispararia
                -- marcarCambioPendiente() and forzaria a ciclo of
                -- autosave that, for when runs, not saves nothing
                -- useful (the flag already this marcado as not-persistente).
                _flagsNoPersistir[flag] = true
                _flagsReales[flag] = valor

                local ALTO_FILA = 44
                local fila, lbl = crearCabecera(ALTO_FILA, cfg.Text or "Progress", nil, nil, "fijo")
                lbl.Size = UDim2.new(1, -70, 0, 18)
                lbl.Position = UDim2.new(0, 10, 0, 4)
                agregarTooltipTexto(fila, cfg.Text or "Progress", cfg.Tooltip, lbl)
                registrarBuscable(fila, cfg.Text or "Progress", cfg.VisibleSi)

                local lblValor = Utils.Text({
                    ParentRef = fila, Text = math.floor(valor) .. "%",
                    Size = UDim2.new(0, 50, 0, 18),
                    Pos = UDim2.new(1, -60, 0, 4),
                    Alignment = Enum.TextXAlignment.Right,
                    Color = Theme.AccentLight, Size = 11,
                })
                SatUI:Register(lblValor, "TextColor3", "AccentLight")

                local fondo = Utils.Frame({
                    ParentRef = fila, Size = UDim2.new(1, -20, 0, 6),
                    Pos = UDim2.new(0, 10, 0, 28),
                    Color = Theme.Input, Radius = 3,
                })
                SatUI:Register(fondo, "BackgroundColor3", "Input")

                local relleno = Utils.Frame({
                    ParentRef = fondo, Size = UDim2.new(valor / 100, 0, 1, 0),
                    Color = Theme.Accent, Radius = 3,
                })
                SatUI:Register(relleno, "BackgroundColor3", "Accent")
                Utils.AccentGradient(relleno)

                local ultimoProgresoAnimado = valor
                local function fijar(v)
                    if type(v) ~= "number" then
                        SatUI:_LogError("Progress.Set (non-numeric value)",
                            "flag '" .. tostring(flag) .. "' received " .. typeof(v) ..
                            " instead of number. Ignored.")
                        return
                    end
                    valor = math.clamp(v, 0, 100)
                    Utils.Tween(relleno, {Size = UDim2.new(valor / 100, 0, 1, 0)}, SatUI.Motion.Expand)
                    -- The number also sube suavemente (not only the bar).
                    local desde = ultimoProgresoAnimado
                    ultimoProgresoAnimado = valor
                    Utils.TweenNumber(desde, valor, SatUI.Motion.Page, function(n)
                        if lblValor and lblValor.Parent then
                            lblValor.Text = math.floor(n + 0.5) .. "%"
                        end
                    end, SatUI.Motion.EaseIn2)
                    _flagsReales[flag] = valor
                end

                SatUI.Elements[flag] = {
                    Set = function(v) fijar(v) end,
                    Get = function() return valor end,
                }
                return {
                    -- Set(...) normalizado: accepts tanto Progress.Set(40)
                    -- (correct) as Progress:Set(40) (error of sintaxis
                    -- common) -- see comment together to normalizarArgSet.
                    Set = function(...) fijar(normalizarArgSet(...)) end,
                    Get = function() return valor end,
                }
            end

            -- ➖ DIVIDER — separador visual liviano between grupos of
            -- controls relacionados inside of a same section.
            -- To difference of Paragraph (that brings box of background, title,
            -- padding internal), this is only a line delgada with a
            -- text optional to the side -- designed for not competir
            -- visualmente with the controls reales.
            function Section:Divider(cfg)
                cfg = cfg or {}
                local conTexto = cfg.Text ~= nil
                local altoDivider = conTexto and 38 or 18
                if cfg.Height ~= nil then
                    -- Height own (8 to 120); with Text not baja of 38 for not cortarlo.
                    altoDivider = math.clamp(tonumber(cfg.Height) or altoDivider, conTexto and 38 or 8, 120)
                end
                local fila = Utils.Frame({
                    ParentRef = contenedor, Size = UDim2.new(1, 0, 0, altoDivider),
                    Order = siguienteOrden(), Fade = 1, Radius = false,
                })

                if conTexto then
                    local barraAcento = Utils.Frame({
                        ParentRef = fila, Size = UDim2.new(0, 3, 0, 16),
                        Pos = UDim2.new(0, 2, 0, 13), Color = Theme.Accent, Radius = 2,
                    })
                    SatUI:Register(barraAcento, "BackgroundColor3", "Accent")
                    Utils.Text({
                        ParentRef = fila, Text = tostring(cfg.Text),
                        Size = UDim2.new(1, -16, 0, 22), Pos = UDim2.new(0, 14, 0, 10),
                        Source = Enum.Font.GothamBold, Size = 12, ThemeColor = "AccentLight",
                        Truncate = true,
                    })
                    local linea = Utils.Frame({
                        ParentRef = fila, Size = UDim2.new(1, 0, 0, 2),
                        Pos = UDim2.new(0, 0, 1, -4), Color = Theme.Accent, Radius = false,
                    })
                    SatUI:Register(linea, "BackgroundColor3", "Accent")
                    local degradado = Instance.new("UIGradient")
                    degradado.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.1),
                        NumberSequenceKeypoint.new(0.6, 0.65),
                        NumberSequenceKeypoint.new(1, 1),
                    })
                    degradado.Parent = linea
                else
                    local linea = Utils.Frame({
                        ParentRef = fila, Size = UDim2.new(1, 0, 0, 2),
                        Pos = UDim2.new(0, 0, 0.5, -1), Color = Theme.Accent, Radius = false,
                    })
                    SatUI:Register(linea, "BackgroundColor3", "Accent")
                    if SatUI._estiloPremium then
                        local fundido = Instance.new("UIGradient")
                        fundido.Transparency = NumberSequence.new({
                            NumberSequenceKeypoint.new(0, 1),
                            NumberSequenceKeypoint.new(0.5, 0),
                            NumberSequenceKeypoint.new(1, 1),
                        })
                        fundido.Parent = linea
                    end
                    local degradado = Instance.new("UIGradient")
                    degradado.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 1),
                        NumberSequenceKeypoint.new(0.5, 0.4),
                        NumberSequenceKeypoint.new(1, 1),
                    })
                    degradado.Parent = linea
                end
                return { Inst = fila }
            end

            -- ── LABEL (text dynamic) ──────────────────────────
            -- Control simple for show a value that changes (usage internal).
            -- Useful for estados, contadores, info in time real.
            -- Retorna: { Set(value), Get() }
            function Section:Label(cfg)
                cfg = cfg or {}
                local flag  = cfg.Flag or ("Label_" .. tostring(math.random(1e5, 1e6)))
                local valor = tostring(cfg.Val or cfg.Default or "")
                _flagsNoPersistir[flag] = true

                -- The value not  corta with "...". Uses the width that needs its
                -- text (until the 60% of the row) and, if aun thus not enters, jumps of
                -- line and the row grows.
                local fila, lbl = crearCabecera(32, cfg.Text or "Label", 1, -126, "manual")
                if cfg.Description then
                    lbl.Position = UDim2.new(0, 28, lbl.Position.Y.Scale, lbl.Position.Y.Offset)
                    lbl.Size = UDim2.new(lbl.Size.X.Scale, lbl.Size.X.Offset - 20, lbl.Size.Y.Scale, lbl.Size.Y.Offset)
                    Utils.AttachDescription(fila, contenedor, siguienteOrden(), cfg.Description, UDim2.new(1, -126, 1, 0))
                end
                agregarTooltipTexto(fila, cfg.Text or "Label", cfg.Tooltip, lbl)
                registrarBuscable(fila, cfg.Text or "Label", cfg.VisibleSi)

                local offsetTituloBase = lbl.Size.X.Offset
                local lblValor = Utils.Text({
                    ParentRef = fila,
                    Text = valor,
                    Size = UDim2.new(0, 120, 0, 0),
                    Pos = UDim2.new(1, -6, 0.5, 0),
                    Alignment = Enum.TextXAlignment.Right,
                    Color = Theme.AccentLight,
                    Size = 12,
                    Adjust = true,
                    RichText = cfg.RichText,
                })
                lblValor.AnchorPoint = Vector2.new(1, 0.5)
                -- Without AutomaticSize: the height of the value  mide with TextService (same as
                -- that the pestanas laterales), thus the row grows of shape fiable.
                Utils.MakeDynamicRow(fila, lbl, 32, 7, { lblValor })
                local function ajustarAnchoValor()
                    if not (fila.Parent and lblValor.Parent) then return end
                    local anchoFila = fila.AbsoluteSize.X / Utils.UIScaleFactor(fila)
                    if anchoFila <= 0 then return end
                    local textoMedido = lblValor.Text
                    if lblValor.RichText then textoMedido = (textoMedido:gsub("<[^>]+>", "")) end
                    local okMedida, medida = pcall(TextService.GetTextSize, TextService,
                        textoMedido, lblValor.TextSize, lblValor.Font, Vector2.new(10000, 10000))
                    if not okMedida then return end
                    local maximo = math.max(120, math.floor(anchoFila * 0.6))
                    local ancho = math.clamp(math.ceil(medida.X) + 4, 120, maximo)
                    -- Height according to the text already ajustado to that width (a line, o several
                    -- if not enters aun in the 60% of the row).
                    local okAlto, medidaAlto = pcall(TextService.GetTextSize, TextService,
                        textoMedido, lblValor.TextSize, lblValor.Font, Vector2.new(ancho, 10000))
                    local alto = okAlto and (math.ceil(medidaAlto.Y) + 1) or 0
                    local nuevoTam = UDim2.new(0, ancho, 0, alto)
                    if lblValor.Size ~= nuevoTam then lblValor.Size = nuevoTam end
                    local extra = ancho - 120
                    local nuevoOffset = offsetTituloBase - extra - (extra > 0 and 8 or 0)
                    if lbl.Size.X.Offset ~= nuevoOffset then
                        lbl.Size = UDim2.new(lbl.Size.X.Scale, nuevoOffset, lbl.Size.Y.Scale, lbl.Size.Y.Offset)
                    end
                end
                local ajustarDiferido = Utils.Defer(ajustarAnchoValor)
                SatUI:RegisterConnection(fila:GetPropertyChangedSignal("AbsoluteSize"):Connect(ajustarDiferido))
                SatUI:RegisterConnection(lblValor:GetPropertyChangedSignal("Text"):Connect(ajustarDiferido))
                SatUI:RegisterConnection(lblValor:GetPropertyChangedSignal("TextSize"):Connect(ajustarDiferido))
                task.defer(ajustarAnchoValor)
                -- Registrado with a FUNCTION (not the key fixed
                -- "AccentLight") for that SetColor() sobreviva to a
                -- change of theme: if  registrara against the key fixed,
                -- the proximo ApplyTheme() pisaria silenciosamente the
                -- color personalizado with the color of the theme, without that the
                -- developer it there is pedido. With the function, each refresco
                -- of theme pregunta "which is the color correct now" and
                -- returns 'colorPersonalizado' while siga seteado.
                local colorPersonalizado = nil
                SatUI:Register(lblValor, "TextColor3", function()
                    return colorPersonalizado or Theme.AccentLight
                end)

                --  writes direct to _flagsReales (still being
                -- legible with SatUI:GetFlag(flag) / Elements[flag]
                -- .Get(), as always), without pass by the proxy that
                -- fires saved, and 'flag' remains marcado in
                -- _flagsNoPersistir for that tampoco  cuele in the
                -- .json if the saved  fires by OTHER control
                -- while tanto.
                local function fijar(v)
                    if type(v) ~= "string" and type(v) ~= "number" then
                        SatUI:_LogError("Label.Set (invalid value)",
                            "flag '" .. tostring(flag) .. "' received " .. typeof(v) ..
                            " instead of string/number. Ignored.")
                        return
                    end
                    valor = tostring(v)
                    lblValor.Text = valor
                    _flagsReales[flag] = v
                end

                _flagsReales[flag] = cfg.Val
                SatUI.Elements[flag] = {
                    Set = function(v) fijar(v) end,
                    Get = function() return valor end,
                }

                -- SetColor: changes the color of the value mostrado, puntualmente.
                -- Gracias to the log by function of above, sobrevive to
                -- changes of theme -- remains "stuck" until that the developer
                -- llame SetColor() of new with other value.
                local function setColor(color)
                    if typeof(color) ~= "Color3" then
                        SatUI:_LogError("Label.SetColor (valor no es Color3)",
                            "flag '" .. tostring(flag) .. "' received " .. typeof(color) ..
                            " instead of Color3. Ignored.")
                        return
                    end
                    colorPersonalizado = color
                    lblValor.TextColor3 = color
                end

                SatUI.Elements[flag].SetColor = setColor
                SatUI.Elements[flag].SetText = function(v) fijar(v) end

                -- Auto-update: optional, only if the dev paso 'Every' + 'Refresh'.
                -- The callback 'Refresh'  calls each 'Every' seconds, and its
                -- retorno  applies to the label as if outside a Set() (but without
                -- disparar Callback -- a Label not has Callback, is only display).
                --  registers in _labelsAutoActualizables (weak key = the instance
                -- of the label) -- see the loop unique of Heartbeat more above in the
                -- file, that is the that realmente calls to 'Refresh'.
                if cfg.Every and cfg.Refresh and type(cfg.Refresh) == "function" then
                    local cada = tonumber(cfg.Every)
                    if cada and cada >= 0.05 then -- piso of 50ms: avoids that alguien ponga 0.001 and sature
                        _labelsAutoActualizables[lblValor] = {
                            cada    = cada,
                            fn      = cfg.Refresh,
                            aplicar = fijar,
                            flag    = flag,
                            proxima = os.clock() + cada,
                        }
                    else
                        advertirDev("Label", cfg.Text,
                            "'Every' must be a number >= 0.05. Auto-update disabled.")
                    end
                end

                return {
                    Set      = function(...) fijar(normalizarArgSet(...)) end,
                    SetText = function(...) fijar(normalizarArgSet(...)) end, -- alias
                    SetColor = setColor,
                    Get      = function() return valor end,
                }
            end

            -- ✅ TOGGLE — interruptor on/off, with exclusion mutua optional via Desactivar.
            function Section:Toggle(cfg)
                return crearControlBooleano("Toggle", cfg, function(fila, obtenerValor)
                    local perilla = Utils.BaseButton({
                        ParentRef = fila, Size = UDim2.new(0, 44, 0, 22),
                        Pos = UDim2.new(1, -50, 0.5, -11),
                        Color = obtenerValor() and Theme.Accent or Theme.Off,
                        Fade = 0, Radius = 11,
                    })
                    SatUI:Register(perilla, "BackgroundColor3", function()
                        return obtenerValor() and Theme.Accent or Theme.Off
                    end)
                    local circulo = Utils.Frame({
                        ParentRef = perilla, Size = UDim2.new(0, 18, 0, 18),
                        Pos = obtenerValor()
                            and UDim2.new(1, -20, 0.5, -9)
                            or  UDim2.new(0,  2, 0.5, -9),
                        Color = Theme.Text, Radius = 9,
                    })
                    SatUI:Register(circulo, "BackgroundColor3", "Text")

                    -- Premium: halo suave alrededor of the interruptor encendido.
                    local halo = nil
                    if SatUI._estiloPremium then
                        halo = Utils.Stroke(perilla, Theme.AccentLight, 2, obtenerValor() and 0.45 or 1)
                        SatUI:Register(halo, "Color", "AccentLight")
                        Utils.Glass(perilla, false)
                    end

                    return {
                        clicable = perilla,
                        actualizarVisual = function(v)
                            if halo then
                                Utils.Tween(halo, {Transparency = v and 0.45 or 1}, SatUI.Motion.Expand)
                            end
                            Utils.Tween(perilla, {BackgroundColor3 = v and Theme.Accent or Theme.Off}, SatUI.Motion.Expand, SatUI.Motion.EaseSmooth, Enum.EasingDirection.Out)
                            Utils.Tween(circulo, {
                                Position = v
                                    and UDim2.new(1, -20, 0.5, -9)
                                    or  UDim2.new(0,  2, 0.5, -9)
                            }, SatUI.Motion.Page, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
                        end,
                    }
                end)
            end

            -- ☑️ CASILLA — checkbox equivalente to Toggle, with other style visual.
            function Section:Checkbox(cfg)
                return crearControlBooleano("Checkbox", cfg, function(fila, obtenerValor)
                    local caja = Utils.BaseButton({
                        ParentRef = fila, Size = UDim2.new(0, 22, 0, 22),
                        Pos = UDim2.new(1, -30, 0.5, -11),
                        Color = obtenerValor() and Theme.Accent or Theme.Input,
                        Fade = 0, Radius = 5,
                    })
                    SatUI:Register(caja, "BackgroundColor3", function()
                        return obtenerValor() and Theme.Accent or Theme.Input
                    end)
                    local strokeCasilla = Utils.Stroke(caja, Theme.Border, 1, 0.3)
                    SatUI:Register(strokeCasilla, "Color", "Border")

                    -- The check  dibuja with 2 barritas rotadas in time of
                    -- usar the caracter of font "✓": that glifo  renderiza
                    -- different (and to times mal centrado, pareciendo a
                    -- flechita) according to the font that use each ejecutor. With
                    -- formas propias  ve identico in all lados.
                    local check = Utils.Frame({
                        ParentRef = caja, Size = UDim2.new(1, 0, 1, 0), Color = Theme.Text, Fade = 1,
                    })
                    local trazoCorto = Utils.Frame({
                        ParentRef = check, Size = UDim2.new(0, 7, 0, 2),
                        Pos = UDim2.new(0.5, -7, 0.5, 1), Color = Theme.Text,
                        Fade = obtenerValor() and 0 or 1, Radius = 1,
                    })
                    trazoCorto.Rotation = 45
                    local trazoLargo = Utils.Frame({
                        ParentRef = check, Size = UDim2.new(0, 12, 0, 2),
                        Pos = UDim2.new(0.5, -3, 0.5, -4), Color = Theme.Text,
                        Fade = obtenerValor() and 0 or 1, Radius = 1,
                    })
                    trazoLargo.Rotation = -45
                    SatUI:Register(trazoCorto, "BackgroundColor3", "Text")
                    SatUI:Register(trazoLargo, "BackgroundColor3", "Text")
                    local imgCheck = Utils.IconOverShapes("check", caja, {trazoCorto, trazoLargo}, Theme.Text, 20, "Text", obtenerValor)

                    return {
                        clicable = caja,
                        actualizarVisual = function(v)
                            Utils.Tween(caja, {BackgroundColor3 = v and Theme.Accent or Theme.Input}, SatUI.Motion.Hover)
                            Utils.Tween(trazoCorto, {BackgroundTransparency = v and 0 or 1}, SatUI.Motion.Hover)
                            Utils.Tween(trazoLargo, {BackgroundTransparency = v and 0 or 1}, SatUI.Motion.Hover)
                            if imgCheck then Utils.Tween(imgCheck, {ImageTransparency = v and 0 or 1}, SatUI.Motion.Hover) end
                        end,
                    }
                end)
            end

            -- 🎚️ SLIDER — elige a number inside of a rango, arrastrando o escribiendo the value.
            function Section:Slider(cfg)
                cfg = cfg or {}
                validarCallback("Slider", cfg)
                local flag      = cfg.Flag or cfg.Text or ("Slider_" .. tostring(math.random(1e5, 1e6)))
                local minimo    = cfg.Min or 0
                local maximo    = cfg.Max or 100
                if minimo >= maximo then
                    advertirDev("Slider", cfg.Text, "'Min' (" .. minimo .. ") es mayor o igual a 'Max' (" .. maximo .. "). Adjusted Max to Min + 1 to avoid breaking the bar.")
                    maximo = minimo + 1
                end
                local incremento = cfg.Increment or 1
                if incremento <= 0 then
                    advertirDev("Slider", cfg.Text, "'Increment' (" .. tostring(cfg.Increment) .. ") must be greater than 0. Used 1.")
                    incremento = 1
                end
                do
                    local pasos = (maximo - minimo) / incremento
                    if math.abs(pasos - math.floor(pasos + 0.5)) > 1e-6 then
                        advertirDev("Slider", cfg.Text, "'Increment' (" .. incremento .. ") no divide el rango " .. minimo .. "-" .. maximo .. ": the maximum cannot be reached (the last value is " .. (minimo + math.floor(pasos) * incremento) .. ").")
                    end
                end
                local sufijoCfg = cfg.Suffix
                local function sufijoPara(v) return resolverSufijo(sufijoCfg, v) end
                -- Format = function(value) -> text: replaces by complete to the
                -- text "number + Suffix" of the box of value (e.g.. "50 FPS").
                local formatoCfg = type(cfg.Format) == "function" and cfg.Format or nil
                if cfg.Default == nil then
                    advertirDev("Slider", cfg.Text, "has no 'Default'. Used the minimum (" .. minimo .. ") por defecto.")
                end
                local valor     = math.clamp(cfg.Default or minimo, minimo, maximo)
                SatUI.Flags[flag] = valor

                local fila = Utils.Row(contenedor, 54, siguienteOrden(), Theme.Row)
                SatUI:Register(fila, "BackgroundColor3", "Row")
                Utils.Hover(fila, fila)
                registrarBuscable(fila, cfg.Text or "Slider", cfg.VisibleSi)
                local anchoCajaSlider = SatUI._layoutCompacto and 72 or 110
                local lblSlider = Utils.Text({
                    ParentRef = fila, Text = cfg.Text or "Slider",
                    Size = UDim2.new(1, -(anchoCajaSlider + 10), 0, 0),
                    Pos = UDim2.new(0, 8, 0, 7),
                    Adjust = true,
                })
                lblSlider.AutomaticSize = Enum.AutomaticSize.Y

                agregarTooltipTexto(fila, cfg.Text or "Slider", cfg.Tooltip, lblSlider, -(anchoCajaSlider + 8))

                local inputValor = Instance.new("TextBox")
                inputValor.Size             = UDim2.new(0, anchoCajaSlider, 0, 34)
                inputValor.Position         = UDim2.new(1, -(anchoCajaSlider + 6), 0, 7)
                inputValor.BackgroundColor3 = Theme.Input
                inputValor.Text             = tostring(valor) .. sufijoPara(valor)
                inputValor.TextColor3       = Theme.Highlight
                inputValor.Font             = Enum.Font.GothamBold
                inputValor.TextSize         = 16
                inputValor.TextXAlignment   = Enum.TextXAlignment.Center
                inputValor.BorderSizePixel  = 0
                inputValor.ClearTextOnFocus = false
                inputValor.Parent = fila
                Utils.Corner(inputValor, 6)
                SatUI:Register(inputValor, "BackgroundColor3", "Input")
                SatUI:Register(inputValor, "TextColor3", "Highlight")
                Utils.FocusRing(inputValor)

                local function redondear(v)
                    -- With incrementos not enteros (e.g.. 0.3) dividir/multiplicar
                    -- by 'incremento' directly acumula error of point
                    -- flotante.  opera with the factor inverso (1/incremento)
                    -- for minimizarlo.
                    local factor = 1 / incremento
                    return math.clamp(
                        math.floor((v - minimo) * factor + 0.5) / factor + minimo,
                        minimo, maximo
                    )
                end

                -- Quita the sufijo WITHOUT patrones Lua (avoids bugs with "%" in sliders %)
                local function quitarSufijo(texto)
                    if formatoCfg then
                        -- Format own:  toma the first number of the text.
                        return texto:match("%-?%d*%.?%d+") or texto
                    end
                    if type(sufijoCfg) == "function" then
                        -- Suffix dinamico: it that the user writes can
                        -- llevar cualquiera of the sufijos posibles, thus that
                        --  quita everything the text not numerico of the end.
                        return (texto:gsub("[^%d%.%-]+$", ""))
                    end
                    local sufijo = sufijoCfg or ""
                    if sufijo ~= "" and texto:sub(-#sufijo) == sufijo then
                        return texto:sub(1, -#sufijo - 1)
                    end
                    return texto
                end

                -- OPTIMIZACION: not reescribe the Textbox if the text that
                -- mostraria is identico to the that already has (avoids touch the
                -- instance in each event of drag).
                -- Counter animado ONLY in changes by code (Set, load
                -- of profile): the Textbox shows the number subiendo o
                -- bajando suavemente to the value new. During a drag
                -- the text still to the cursor without tween (feedback direct).
                -- The value real (SatUI.Flags, Callback) always 
                -- updates instantaneo -- this only touches the TEXT.
                -- 'ultimoTextoAnimado'  uses as key of cancelacion
                -- of the tween active (same callback in each call).
                -- Cantidad of decimales of the Increment (0.25 -> 2). Thus the
                -- counter shows 0.30 and not 0 o 1 to the animate values decimales.
                local decimales = 0
                do
                    local dec = tostring(incremento):match("%.(%d+)$")
                    if dec then decimales = #dec end
                end
                local function formatearValor(n)
                    if decimales > 0 then return string.format("%." .. decimales .. "f", n) end
                    return tostring(math.floor(n + 0.5))
                end
                local function textoValor(v)
                    if formatoCfg then
                        local ok, texto = pcall(formatoCfg, v)
                        if ok and (type(texto) == "string" or type(texto) == "number") then
                            return tostring(texto)
                        end
                    end
                    return formatearValor(v) .. sufijoPara(v)
                end
                if formatoCfg then inputValor.Text = textoValor(valor) end

                local ultimoTextoAnimado = valor
                local function animarTextoVisible(v, instantaneo)
                    if instantaneo or math.abs(ultimoTextoAnimado - v) < 0.01 then
                        ultimoTextoAnimado = v
                        local nuevoTexto = textoValor(v)
                        if inputValor.Text ~= nuevoTexto then
                            inputValor.Text = nuevoTexto
                        end
                        return
                    end
                    local desde = ultimoTextoAnimado
                    ultimoTextoAnimado = v
                    Utils.TweenNumber(desde, v, SatUI.Motion.Page, function(n)
                        if inputValor and inputValor.Parent then
                            --  shows in the grilla of the slider (not values intermedios)
                            inputValor.Text = textoValor(redondear(n))
                        end
                    end, SatUI.Motion.EaseIn2)
                end
                local function actualizarTextoVisible(v)
                    -- Compatibility: the llamados existentes of this
                    -- function keep comportandose same as (instantaneo).
                    -- The flujo animado only it uses Set (changes by
                    -- code); the drag updates the text without
                    -- animate, see procesarNuevoValor.
                    animarTextoVisible(v, true)
                end

                -- OPTIMIZACION MAIN: cache of the last value ALREADY
                -- PROCESADO. The bar visual (fill, inside of
                -- crearBarraArrastrable)  still moviendo with each
                -- pixel for that the drag  sienta fluido, but
                -- update SatUI.Flags, the Textbox and ejecutar the
                -- Callback of the developer is it "caro" — with
                -- Increment > 1 is common that several movimientos
                -- consecutivos redondeen to the same escalon (e.g.. 51..55
                -- all dan 55). Only runs when the value
                -- redondeado changes of true.
                local ultimoProcesado = valor
                local callbackPendiente = false

                local function procesarNuevoValor(vCrudo)
                    local v = redondear(vCrudo)
                    if v == ultimoProcesado then return end
                    ultimoProcesado = v
                    valor = v
                    SatUI.Flags[flag] = v
                    -- During the drag the number of the Textbox still to the
                    -- cursor without tween (feedback direct). The value real
                    -- already was actualizado above -- this only touches the
                    -- TEXT of display.
                    animarTextoVisible(v, true)
                    if cfg.Callback then
                        if cfg.SoloAlSoltar then
                            -- The value, the Flags and the text keep in alive;
                            -- only the Callback wait to that  suelte the bar.
                            callbackPendiente = true
                        else
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control", v)
                        end
                    end
                end

                -- SoloAlSoltar: the Callback  fires A time to the release, with the
                -- value end, and only if the value change during the gesture.
                local function alSoltarBarra()
                    if not (cfg.SoloAlSoltar and callbackPendiente) then return end
                    callbackPendiente = false
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "control", valor)
                    end
                end

                local barraSlider, _, fijarVisual = crearBarraArrastrable({
                    ParentRef = fila,
                    Size = UDim2.new(1, -16, 0, 10),
                    Pos = UDim2.new(0, 8, 0, 38),
                    Min = minimo, Max = maximo, Val = valor,
                    Increment = incremento, Pasos = cfg.Pasos,
                    HandleDiameter = 22,
                    HitboxHeight = SatUI.Capabilities.IsTouch and 18 or 30,
                    PadHitboxX = SatUI.Capabilities.IsTouch and 0 or 10,
                    OnChange = procesarNuevoValor,
                    OnDrop = alSoltarBarra,
                })

                local PAD_S, GAP_S, ALTO_INPUT = 7, 10, 34
                local function reLayoutSlider()
                    if not (fila and fila.Parent) then return end
                    local e = Utils.UIScaleFactor(fila)
                    local hLbl = math.ceil(lblSlider.AbsoluteSize.Y / e)
                    if hLbl <= 0 then hLbl = lblSlider.TextSize + 4 end
                    local hTop = math.max(hLbl, ALTO_INPUT)
                    lblSlider.Position = UDim2.new(0, 8, 0, PAD_S + math.floor((hTop - hLbl) / 2))
                    inputValor.Position = UDim2.new(1, -(anchoCajaSlider + 6), 0, PAD_S + math.floor((hTop - ALTO_INPUT) / 2))
                    local yBarra = PAD_S + hTop + GAP_S
                    barraSlider.Position = UDim2.new(0, 8, 0, yBarra)
                    fila.Size = UDim2.new(1, 0, 0, yBarra + 10 + 14)
                end
                SatUI:RegisterConnection(lblSlider:GetPropertyChangedSignal("AbsoluteSize"):Connect(Utils.Defer(reLayoutSlider)))
                task.defer(reLayoutSlider)

                inputValor.FocusLost:Connect(function(enterPressed)
                    local texto = quitarSufijo(inputValor.Text):gsub("%s+", "")
                    local num   = tonumber(texto)
                    if not enterPressed and (num == nil or redondear(num) == valor) then
                        actualizarTextoVisible(valor)
                        return
                    end
                    if num then
                        num = redondear(num)
                        ultimoProcesado = num
                        valor = num
                        SatUI.Flags[flag] = num
                        actualizarTextoVisible(num)
                        fijarVisual(num)
                        Utils.FlashFeedback(inputValor, true, Theme.Input)
                        if cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "Slider", num)
                        end
                    else
                        actualizarTextoVisible(valor)
                        Utils.FlashFeedback(inputValor, false, Theme.Input)
                    end
                end)

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        if typeof(v) ~= "number" then
                            SatUI:_LogError("Slider.Set (non-numeric value)",
                                "flag '" .. tostring(flag) .. "' received " .. typeof(v) ..
                                " instead of number. Ignored.")
                            return
                        end
                        v = redondear(v)
                        ultimoProcesado = v
                        valor = v
                        SatUI.Flags[flag] = v
                        animarTextoVisible(v, false)
                        fijarVisual(v)
                        -- dispararCallback=true it uses Savemanager to the
                        -- restore a saved: without this the value
                        -- quedaba "cargado" but the efecto real (e.g..
                        -- redimensionar the window) never  aplicaba.
                        if dispararCallback and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control", v)
                        end
                    end,
                    Get = function() return valor end,
                }
                return {
                    Set = function(...)
                        SatUI.Elements[flag].Set(normalizarArgSet(...), true)
                    end,
                    Get = function() return valor end,
                }
            end

            -- 🎚️ RANGESLIDER — doble handle for elegir a rango Min–Max
            -- in a alone bar (e.g.. distancia 20-80, cooldown 5-15).
            -- Set/Get and Callback trabajan with {min=, max=} -- same
            -- style with nombres that the rest of the API public (Text=,
            -- Flag=, etc.), in time of a array posicional {to, b}.
            function Section:RangeSlider(cfg)
                cfg = cfg or {}
                validarCallback("RangeSlider", cfg)
                local flag      = cfg.Flag or cfg.Text or ("RangeSlider_" .. tostring(math.random(1e5, 1e6)))
                local minimo    = cfg.Min or 0
                local maximo    = cfg.Max or 100
                if minimo >= maximo then
                    advertirDev("RangeSlider", cfg.Text, "'Min' (" .. minimo .. ") es mayor o igual a 'Max' (" .. maximo .. "). Adjusted Max to Min + 1 to avoid breaking the bar.")
                    maximo = minimo + 1
                end
                local incremento = cfg.Increment or 1
                if incremento <= 0 then
                    advertirDev("RangeSlider", cfg.Text, "'Increment' (" .. tostring(cfg.Increment) .. ") must be greater than 0. Used 1.")
                    incremento = 1
                end
                do
                    local pasos = (maximo - minimo) / incremento
                    if math.abs(pasos - math.floor(pasos + 0.5)) > 1e-6 then
                        advertirDev("RangeSlider", cfg.Text, "'Increment' (" .. incremento .. ") no divide el rango " .. minimo .. "-" .. maximo .. ": the maximum cannot be reached (the last value is " .. (minimo + math.floor(pasos) * incremento) .. ").")
                    end
                end
                local sufijoCfg   = cfg.Suffix
                if cfg.Default == nil then
                    advertirDev("RangeSlider", cfg.Text, "has no 'Default'. Used the full range (" .. minimo .. "-" .. maximo .. ") por defecto.")
                end
                local defecto = cfg.Default or {}
                local valorMin = math.clamp(defecto.min or minimo, minimo, maximo)
                local valorMax = math.clamp(defecto.max or maximo, minimo, maximo)
                if valorMin > valorMax then
                    -- Default invertido (min > max):  intercambian in
                    -- time of break the bar -- same spirit that the
                    -- setting automatico of Min/Max of above.
                    valorMin, valorMax = valorMax, valorMin
                end
                --  saves a COPY in Flags (same reason that Dropdown
                -- Multi via clonarTabla): avoids that a script external that
                -- mute SatUI.Flags[flag] directly to by hand corrompa the
                -- state internal of the control without pass by Set().
                local function flagActual()
                    return {min = valorMin, max = valorMax}
                end
                SatUI.Flags[flag] = flagActual()

                local fila = Utils.Row(contenedor, 54, siguienteOrden(), Theme.Row)
                SatUI:Register(fila, "BackgroundColor3", "Row")
                Utils.Hover(fila, fila)
                registrarBuscable(fila, cfg.Text or "RangeSlider", cfg.VisibleSi)
                local lblSlider = Utils.Text({
                    ParentRef = fila, Text = cfg.Text or "RangeSlider",
                    Size = UDim2.new(1, SatUI._layoutCompacto and -124 or -170, 0, 18),
                    Pos = UDim2.new(0, 8, 0, 6),
                    Truncate = true,
                })
                agregarTooltipTexto(fila, cfg.Text or "RangeSlider", cfg.Tooltip, lblSlider, -118)

                -- Etiqueta of values in time of two Textbox editables:
                -- with doble handle, write to by hand a number and saber to
                -- which of the two applies is more confuso that useful -- the
                -- drag already covers the case of usage normal.  mantiene
                -- the same width/position that ocupaba the Textbox of the
                -- Slider simple for not break the layout of the row.
                local lblValores = Utils.Text({
                    ParentRef = fila,
                    Size = UDim2.new(0, 110, 0, 18),
                    Pos = UDim2.new(1, -116, 0, 6),
                    Alignment = Enum.TextXAlignment.Right,
                    Source = Enum.Font.GothamBold, Size = 13,
                    Color = Theme.Highlight,
                })
                SatUI:Register(lblValores, "TextColor3", "Highlight")

                local function redondear(v)
                    local factor = 1 / incremento
                    return math.clamp(
                        math.floor((v - minimo) * factor + 0.5) / factor + minimo,
                        minimo, maximo
                    )
                end

                local function actualizarTextoVisible()
                    lblValores.Text = tostring(valorMin) .. resolverSufijo(sufijoCfg, valorMin) .. " – " .. tostring(valorMax) .. resolverSufijo(sufijoCfg, valorMax)
                end
                actualizarTextoVisible()

                -- Same as that Slider: cache of it last ALREADY PROCESADO
                -- (post-redondeo) for not touch Flags/TextLabel/Callback
                -- in each pixel of drag if the value redondeado not
                -- change of true respecto to the last event.
                local ultimoMin, ultimoMax = valorMin, valorMax
                local callbackPendienteRango = false

                local function procesarNuevoRango(vMinCrudo, vMaxCrudo)
                    local vMin = redondear(vMinCrudo)
                    local vMax = redondear(vMaxCrudo)
                    if vMin > vMax then vMin, vMax = vMax, vMin end
                    if vMin == ultimoMin and vMax == ultimoMax then return end
                    ultimoMin, ultimoMax = vMin, vMax
                    valorMin, valorMax = vMin, vMax
                    SatUI.Flags[flag] = flagActual()
                    actualizarTextoVisible()
                    if cfg.Callback then
                        if cfg.SoloAlSoltar then
                            callbackPendienteRango = true -- see SoloAlSoltar in Slider
                        else
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control", flagActual())
                        end
                    end
                end

                local function alSoltarBarraRango()
                    if not (cfg.SoloAlSoltar and callbackPendienteRango) then return end
                    callbackPendienteRango = false
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "control", flagActual())
                    end
                end

                local _, fijarVisual = crearBarraArrastrableRango({
                    ParentRef = fila,
                    Size = UDim2.new(1, -16, 0, 10),
                    Pos = UDim2.new(0, 8, 0, 38),
                    HandleDiameter = 20,
                    HitboxHeight = SatUI.Capabilities.IsTouch and 18 or 22,
                    PadHitboxX = SatUI.Capabilities.IsTouch and 0 or 10,
                    Min = minimo, Max = maximo,
                    MinValue = valorMin, MaxValue = valorMax,
                    -- Same reason that in Slider: the bar visual 
                    -- moves pixel to pixel for that the drag  sienta
                    -- fluido; the redondeo/Flags/Callback (procesarNuevoRango)
                    -- only runs when the escalon realmente changes.
                    GetMin = function() return ultimoMin end,
                    GetMax = function() return ultimoMax end,
                    OnChange = procesarNuevoRango,
                    OnDrop = alSoltarBarraRango,
                })

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        if type(v) ~= "table" or v.min == nil or v.max == nil then
                            SatUI:_LogError("RangeSlider.Set (invalid value)",
                                "flag '" .. tostring(flag) .. "' expected {min=, max=} and received " .. typeof(v) .. ". Ignored.")
                            return
                        end
                        local vMin = redondear(math.clamp(v.min, minimo, maximo))
                        local vMax = redondear(math.clamp(v.max, minimo, maximo))
                        if vMin > vMax then vMin, vMax = vMax, vMin end
                        ultimoMin, ultimoMax = vMin, vMax
                        valorMin, valorMax = vMin, vMax
                        SatUI.Flags[flag] = flagActual()
                        actualizarTextoVisible()
                        fijarVisual(vMin, vMax)
                        -- dispararCallback=true it uses Savemanager to the
                        -- restore a saved -- same pattern that Slider.
                        if dispararCallback and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control", flagActual())
                        end
                    end,
                    Get = function() return flagActual() end,
                }
                return {
                    Set = function(...)
                        SatUI.Elements[flag].Set(normalizarArgSet(...), true)
                    end,
                    Get = function() return flagActual() end,
                }
            end

            -- 🏷️ TAGINPUT — list of strings libres as "chips"
            -- (e.g.. palabras key, nombres of jugador to ignorar).
            -- Val: ARRAY {"tag1","tag2"} -- not dict as Dropdown
            -- Multi, because here not there is options predefinidas against the
            -- that make lookup, and the orden of insercion importa for
            -- show the chips in the orden in that the user the cargo.
            function Section:TagInput(cfg)
                cfg = cfg or {}
                validarCallback("TagInput", cfg)
                local flag         = cfg.Flag or cfg.Text or ("TagInput_" .. tostring(math.random(1e5, 1e6)))
                local maxCaracteres = cfg.MaxChars or 200
                local maxTags       = cfg.MaxTags -- nil = ilimitado

                -- 'tags' is the list interna ordenada. 'tagsLower' is a
                -- set paralelo ONLY for dedupe O(1) -- never  exposes,
                -- never  saves (avoids the same riesgo of mutacion
                -- externa that 'selection' in Dropdown, see clonarTabla).
                local tags = {}
                local tagsLower = {}
                for _, t in ipairs(cfg.Default or {}) do
                    if type(t) == "string" then
                        local limpio = t:gsub("^%s+", ""):gsub("%s+$", "")
                        if limpio ~= "" and not tagsLower[limpio:lower()] then
                            table.insert(tags, limpio)
                            tagsLower[limpio:lower()] = true
                        end
                    end
                end
                local function flagActual()
                    -- Copy -- same reason that clonarTabla in Dropdown:
                    -- the array that  saves in Flags not can be the
                    -- same that muta the control by inside.
                    local copia = {}
                    for i, t in ipairs(tags) do copia[i] = t end
                    return copia
                end
                SatUI.Flags[flag] = flagActual()

                local fila = Utils.Row(contenedor, 66, siguienteOrden(), Theme.Row)
                SatUI:Register(fila, "BackgroundColor3", "Row")
                Utils.Hover(fila, fila)
                registrarBuscable(fila, cfg.Text or "TagInput", cfg.VisibleSi)
                local lblTitulo = Utils.Text({
                    ParentRef = fila, Text = cfg.Text or "TagInput",
                    Size = UDim2.new(1, -16, 0, 18),
                    Pos = UDim2.new(0, 8, 0, 6),
                    Truncate = true,
                })
                agregarTooltipTexto(fila, cfg.Text or "TagInput", cfg.Tooltip, lblTitulo)

                -- Container of chips: Uilistlayout horizontal with Wrap,
                -- same as that pediria any flujo of "burbujas" -- each
                -- chip is a Frame chico with its label + button ✕ own.
                local contenedorChips = Utils.Frame({
                    ParentRef = fila,
                    Size = UDim2.new(1, -16, 0, 0),
                    Pos = UDim2.new(0, 8, 0, 28),
                    Color = Theme.Input, Fade = 1, Radius = false,
                })
                local layoutChips = Instance.new("UIListLayout")
                layoutChips.FillDirection = Enum.FillDirection.Horizontal
                layoutChips.Wraps = true
                layoutChips.SortOrder = Enum.SortOrder.LayoutOrder
                layoutChips.Padding = UDim.new(0, 4)
                layoutChips.Parent = contenedorChips

                local caja = Instance.new("TextBox")
                caja.Size             = UDim2.new(1, -16, 0, 26)
                caja.Position         = UDim2.new(0, 8, 0, 32)
                caja.BackgroundColor3 = Theme.Input
                caja.PlaceholderText  = cfg.Placeholder or "Escribe y presiona Enter o toca afuera…"
                caja.Text             = ""
                caja.TextColor3       = Theme.Highlight
                caja.Font             = Enum.Font.Gotham
                caja.TextSize         = 12
                caja.ClearTextOnFocus = false
                caja.BorderSizePixel  = 0
                caja.Parent = fila
                Utils.Corner(caja, 4)
                SatUI:Register(caja, "BackgroundColor3", "Input")
                SatUI:Register(caja, "TextColor3", "Highlight")
                Utils.FocusRing(caja)

                caja:GetPropertyChangedSignal("Text"):Connect(function()
                    if #caja.Text > maxCaracteres then
                        caja.Text = caja.Text:sub(1, maxCaracteres)
                        Utils.FlashFeedback(caja, false, Theme.Input)
                    end
                end)

                local dibujarChips -- forward decl (chipEliminar the uses)
                -- Encoge the chip that exits and just after redibuja the list.
                local function animarSalidaChip(indice, alTerminar)
                    local chipSaliente = nil
                    for _, hijo in ipairs(contenedorChips:GetChildren()) do
                        if hijo:IsA("GuiObject") and hijo.LayoutOrder == indice then
                            chipSaliente = hijo
                            break
                        end
                    end
                    if not chipSaliente then return alTerminar() end
                    local escalaSalida = Instance.new("UIScale")
                    escalaSalida.Scale = 1
                    escalaSalida.Parent = chipSaliente
                    Utils.Tween(escalaSalida, {Scale = 0.01}, SatUI.Motion.Hover, SatUI.Motion.EaseOut2, Enum.EasingDirection.In)
                    task.delay(SatUI.Motion.Hover, alTerminar)
                end


                local function agregarUnTag(crudo)
                    local limpio = crudo:gsub("^%s+", ""):gsub("%s+$", "")
                    if limpio == "" then return false end
                    if tagsLower[limpio:lower()] then return false end -- dedupe silencioso
                    if maxTags and #tags >= maxTags then
                        Utils.FlashFeedback(caja, false, Theme.Input)
                        return false
                    end
                    table.insert(tags, limpio)
                    tagsLower[limpio:lower()] = true
                    return true
                end

                -- Input of text -> tags: separador is ONLY the coma
                -- (Enter end incluido) -- the space NOT separa, for
                -- that "farm pvp" tipeado of corrido siga being 1 tag.
                -- split(",") -> trim -> dedupe(lower) -> insert, and the
                -- fragmentos vacios post-trim ("farm,,pvp")  descartan
                -- without generar chip fantasma.
                local function procesarTextoCrudo(texto)
                    local huboCambio = false
                    for fragmento in (texto .. ","):gmatch("([^,]*),") do
                        if agregarUnTag(fragmento) then huboCambio = true end
                    end
                    return huboCambio
                end

                local function commitCaja()
                    if procesarTextoCrudo(caja.Text) then
                        SatUI.Flags[flag] = flagActual()
                        dibujarChips(#tags)
                        if cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control", flagActual())
                        end
                    end
                    caja.Text = ""
                end

                -- Enter fires FocusLost with enterPressed=true in
                -- Roblox -- a alone connection covers tipear+Enter And
                -- pegar+click-outside (the stuck with coma already arrives here
                -- as text crudo, without connection apart).
                caja.FocusLost:Connect(function(_enterPressed)
                    commitCaja()
                end)

                -- Backspace with box vacia = borrar the last chip. NOT
                -- is a event native of Textbox (FocusLost not it ve) --
                -- requiere Inputbegan global + chequear IsFocused(),
                -- registrado with RegisterConnection for that  limpie
                -- only to the destroy the window (same pattern that the rest
                -- of connections globals of the file, see EventManager).
                SatUI:RegisterConnection(UserInputService.InputBegan:Connect(function(input, procesado)
                    if procesado then return end
                    if input.KeyCode == Enum.KeyCode.Backspace
                       and caja:IsFocused() and caja.Text == "" and #tags > 0 then
                        local indiceUltimo = #tags
                        local eliminado = table.remove(tags)
                        tagsLower[eliminado:lower()] = nil
                        SatUI.Flags[flag] = flagActual()
                        animarSalidaChip(indiceUltimo, dibujarChips)
                        if cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control", flagActual())
                        end
                    end
                end))

                local function quitarTagPorIndice(i)
                    local eliminado = table.remove(tags, i)
                    if not eliminado then return end
                    tagsLower[eliminado:lower()] = nil
                    SatUI.Flags[flag] = flagActual()
                    animarSalidaChip(i, dibujarChips)
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "control", flagActual())
                    end
                end

                -- Redibuja ALL the chips from cero -- list tipica of
                -- few elementos (nombres, palabras key), not vale the
                -- pena a diff incremental for this.
                local function reLayoutChips()
                    if not (fila and fila.Parent) then return end
                    local e = Utils.UIScaleFactor(fila)
                    local altoChips = (#tags > 0) and math.ceil(layoutChips.AbsoluteContentSize.Y / e) or 0
                    contenedorChips.Size = UDim2.new(1, -16, 0, altoChips)
                    local yCaja = 28 + altoChips + (altoChips > 0 and 6 or 4)
                    caja.Position = UDim2.new(0, 8, 0, yCaja)
                    fila.Size = UDim2.new(1, 0, 0, yCaja + 26 + 8)
                end
                local reLayoutChipsDiferido = Utils.Defer(reLayoutChips)
                SatUI:RegisterConnection(layoutChips:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(reLayoutChipsDiferido))
                SatUI:RegisterConnection(fila:GetPropertyChangedSignal("AbsoluteSize"):Connect(reLayoutChipsDiferido))

                dibujarChips = function(nuevoIdx)
                    for _, hijo in ipairs(contenedorChips:GetChildren()) do
                        if not hijo:IsA("UIListLayout") and not hijo:IsA("UIPadding") then hijo:Destroy() end
                    end
                    for i, t in ipairs(tags) do
                        local okMedida, medida = pcall(function()
                            return TextService:GetTextSize(t, 12, Enum.Font.GothamBold, Vector2.new(1000, 24)).X
                        end)
                        local anchoTexto = okMedida and math.ceil(medida) or (#t * 7)
                        local chip = Utils.Frame({
                            ParentRef = contenedorChips,
                            Size = UDim2.new(0, anchoTexto + 10 + 24, 0, 24),
                            Color = Theme.Accent, Radius = 12, Order = i,
                        })
                        SatUI:Register(chip, "BackgroundColor3", "Accent")
                        if nuevoIdx and i == nuevoIdx then
                            -- Chip just agregado: enters with pop
                            local escalaChip = Instance.new("UIScale")
                            escalaChip.Scale = 0.6
                            escalaChip.Parent = chip
                            Utils.Tween(escalaChip, {Scale = 1}, SatUI.Motion.Expand, SatUI.Motion.EasePop, Enum.EasingDirection.Out)
                        end
                        Utils.Text({
                            ParentRef = chip, Text = t,
                            Size = UDim2.new(0, anchoTexto + 2, 1, 0),
                            Pos = UDim2.new(0, 10, 0, 0),
                            Size = 12, Source = Enum.Font.GothamBold,
                            Color = Color3.fromRGB(255, 255, 255),
                            Alignment = Enum.TextXAlignment.Left, Category = "titulo",
                        })
                        local btnX = Instance.new("TextButton")
                        btnX.BackgroundTransparency = 1
                        btnX.Text = "×"
                        btnX.Font = Enum.Font.GothamBold
                        btnX.TextSize = 16
                        btnX.TextColor3 = Color3.fromRGB(255, 255, 255)
                        btnX.AutoButtonColor = false
                        btnX.Size = UDim2.new(0, 22, 1, 0)
                        btnX.Position = UDim2.new(1, -24, 0, 0)
                        btnX.Parent = chip
                        btnX.MouseButton1Click:Connect(function()
                            quitarTagPorIndice(i)
                        end)
                    end
                    task.defer(reLayoutChips)
                end
                dibujarChips()

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        if type(v) ~= "table" then
                            SatUI:_LogError("TagInput.Set (invalid value)",
                                "flag '" .. tostring(flag) .. "' expected an array of strings and received " .. typeof(v) .. ". Ignored.")
                            return
                        end
                        tags = {}
                        tagsLower = {}
                        for _, t in ipairs(v) do
                            if type(t) == "string" then
                                local limpio = t:gsub("^%s+", ""):gsub("%s+$", "")
                                if limpio ~= "" and not tagsLower[limpio:lower()] then
                                    table.insert(tags, limpio)
                                    tagsLower[limpio:lower()] = true
                                end
                            end
                        end
                        SatUI.Flags[flag] = flagActual()
                        dibujarChips()
                        if dispararCallback and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control", flagActual())
                        end
                    end,
                    Get = function() return flagActual() end,
                }
                return {
                    Set = function(...)
                        SatUI.Elements[flag].Set(normalizarArgSet(...), true)
                    end,
                    Get = function() return flagActual() end,
                }
            end

            -- 🔢 NUMBERSTEPPER — field numeric with buttons −/+ to the
            -- lados. Precision exacta (as Input) more ayuda of buttons
            -- (as Slider) without necesitar drag. For values where
            -- the slider is impreciso: puertos, cantidades exactas, IDs.
            function Section:NumberStepper(cfg)
                cfg = cfg or {}
                validarCallback("NumberStepper", cfg)
                local flag = cfg.Flag or cfg.Text or ("NumberStepper_" .. tostring(math.random(1e5, 1e6)))

                local minimo = cfg.Min or 0
                local maximo = cfg.Max or 100
                if minimo >= maximo then
                    advertirDev("NumberStepper", cfg.Text, "'Min' (" .. minimo .. ") es mayor o igual a 'Max' (" .. maximo .. "). Adjusted Max to Min + 1.")
                    maximo = minimo + 1
                end
                local incremento = cfg.Increment or 1
                if incremento <= 0 then
                    advertirDev("NumberStepper", cfg.Text, "'Increment' (" .. tostring(cfg.Increment) .. ") must be greater than 0. Used 1.")
                    incremento = 1
                end
                local decimales = cfg.Decimales
                if decimales == nil then
                    -- Counts decimales of 'incremento' (e.g.. 0.1 -> 1, 0.25 -> 2)
                    local texto = tostring(incremento)
                    local punto = texto:find("%.")
                    decimales = punto and (#texto - punto) or 0
                elseif decimales < 0 then
                    advertirDev("NumberStepper", cfg.Text, "'Decimales' (" .. decimales .. ") cannot be negative. Used 0.")
                    decimales = 0
                end
                local prefijo = cfg.Prefijo or ""
                local sufijo  = cfg.Suffix or ""

                local function redondear(v)
                    -- Same pattern that Slider: factor inverso for
                    -- minimize error of point flotante with incrementos
                    -- not enteros.
                    local factor = 1 / incremento
                    return math.clamp(
                        math.floor((v - minimo) * factor + 0.5) / factor + minimo,
                        minimo, maximo
                    )
                end

                local valor
                if cfg.Default == nil then
                    valor = minimo
                elseif type(cfg.Default) ~= "number" then
                    advertirDev("NumberStepper", cfg.Text, "'Default' must be a number. Used 'Min' (" .. minimo .. ").")
                    valor = minimo
                else
                    local clampeado = math.clamp(cfg.Default, minimo, maximo)
                    local snapeado = redondear(clampeado)
                    if math.abs(snapeado - clampeado) > 1e-9 then
                        advertirDev("NumberStepper", cfg.Text,
                            "'Default' (" .. cfg.Default .. ") no esta alineado a 'Increment' (" .. incremento .. "). Adjusted to " .. snapeado .. ".")
                    end
                    valor = snapeado
                end
                SatUI.Flags[flag] = valor

                local function formatear(v)
                    local texto
                    if decimales > 0 then
                        texto = string.format("%." .. decimales .. "f", v)
                    else
                        texto = tostring(math.floor(v + 0.5))
                    end
                    return prefijo .. texto .. sufijo
                end

                -- Quita prefijo/sufijo without patrones Lua (same reason that
                -- Slider: avoids bugs with caracteres magicos as "%").
                local function quitarAfijos(texto)
                    if prefijo ~= "" and texto:sub(1, #prefijo) == prefijo then
                        texto = texto:sub(#prefijo + 1)
                    end
                    if sufijo ~= "" and texto:sub(-#sufijo) == sufijo then
                        texto = texto:sub(1, -#sufijo - 1)
                    end
                    return texto
                end

                local ALTO_FILA = 32
                local fila, lbl = crearCabecera(ALTO_FILA, cfg.Text or "NumberStepper", 1, -(SatUI._layoutCompacto and 140 or 176))
                agregarTooltipTexto(fila, cfg.Text or "NumberStepper", cfg.Tooltip, lbl)
                registrarBuscable(fila, cfg.Text or "NumberStepper", cfg.VisibleSi)

                -- Zona right: [ − ] [ box ] [ + ], 144px totales,
                -- anclada to 8px of the edge derecho of the row.
                local ANCHO_BOTON = SatUI._layoutCompacto and 30 or 36
                local ANCHO_CAJA  = SatUI._layoutCompacto and 56 or 80
                local GAP = 4
                local ALTO_CONTROL = 28
                local X0 = -(ANCHO_BOTON * 2 + ANCHO_CAJA + GAP * 2 + 8)

                local btnMenos = Utils.BaseButton({
                    ParentRef = fila, Color = Theme.Input, Fade = 0, Radius = 5,
                    Size = UDim2.new(0, ANCHO_BOTON, 0, ALTO_CONTROL),
                    Pos = UDim2.new(1, X0, 0.5, -ALTO_CONTROL/2),
                })
                SatUI:Register(btnMenos, "BackgroundColor3", "Input")
                Utils.Text({
                    ParentRef = btnMenos, Text = "−",
                    Size = UDim2.new(1, 0, 1, 0), Pos = UDim2.new(0, 0, 0, 0),
                    Alignment = Enum.TextXAlignment.Center,
                    Source = Enum.Font.GothamBold, Size = 20,
                })

                local caja = Instance.new("TextBox")
                caja.Size = UDim2.new(0, ANCHO_CAJA, 0, ALTO_CONTROL)
                caja.Position = UDim2.new(1, X0 + ANCHO_BOTON + GAP, 0.5, -ALTO_CONTROL/2)
                caja.BackgroundColor3 = Theme.Input
                caja.Text = formatear(valor)
                caja.TextColor3 = Theme.Highlight
                caja.Font = Enum.Font.GothamBold
                caja.TextSize = 12
                caja.TextXAlignment = Enum.TextXAlignment.Center
                caja.ClearTextOnFocus = false
                caja.BorderSizePixel = 0
                caja.Parent = fila
                Utils.Corner(caja, 5)
                SatUI:Register(caja, "BackgroundColor3", "Input")
                SatUI:Register(caja, "TextColor3", "Highlight")
                Utils.FocusRing(caja)

                local btnMas = Utils.BaseButton({
                    ParentRef = fila, Color = Theme.Input, Fade = 0, Radius = 5,
                    Size = UDim2.new(0, ANCHO_BOTON, 0, ALTO_CONTROL),
                    Pos = UDim2.new(1, X0 + ANCHO_BOTON + GAP + ANCHO_CAJA + GAP, 0.5, -ALTO_CONTROL/2),
                })
                SatUI:Register(btnMas, "BackgroundColor3", "Input")
                Utils.Text({
                    ParentRef = btnMas, Text = "+",
                    Size = UDim2.new(1, 0, 1, 0), Pos = UDim2.new(0, 0, 0, 0),
                    Alignment = Enum.TextXAlignment.Center,
                    Source = Enum.Font.GothamBold, Size = 20,
                })

                local function aplicarCambio(signo)
                    local nuevo = redondear(valor + signo * incremento)
                    if nuevo == valor then return end -- already this in Min/Max
                    valor = nuevo
                    SatUI.Flags[flag] = valor
                    caja.Text = formatear(valor)
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "control", valor)
                    end
                end

                -- Auto-repeat: click simple applies 1 paso; keep
                -- presionado repite after a delay initial of 0.4s, then
                -- each 0.1s. The guard 'idPresion' invalida loops viejos
                -- if the user suelta and returns to press fast --
                -- without this, two loops running to the time duplicarian the
                -- pasos. 'btn.Parent' in the condition of the while is the
                -- auto-stop if the window  destroys while 
                -- mantiene presionado.
                local idPresion = 0
                local function iniciarPresion(signo, btn)
                    idPresion = idPresion + 1
                    local miId = idPresion
                    aplicarCambio(signo)
                    task.spawn(function()
                        task.wait(0.4)
                        while idPresion == miId and btn.Parent do
                            aplicarCambio(signo)
                            task.wait(0.1)
                        end
                    end)
                end
                local function detenerPresion()
                    idPresion = idPresion + 1
                end

                SatUI:RegisterConnection(btnMenos.MouseButton1Down:Connect(function()
                    iniciarPresion(-1, btnMenos)
                end))
                SatUI:RegisterConnection(btnMenos.MouseButton1Up:Connect(detenerPresion))
                SatUI:RegisterConnection(btnMenos.MouseLeave:Connect(detenerPresion))

                SatUI:RegisterConnection(btnMas.MouseButton1Down:Connect(function()
                    iniciarPresion(1, btnMas)
                end))
                SatUI:RegisterConnection(btnMas.MouseButton1Up:Connect(detenerPresion))
                SatUI:RegisterConnection(btnMas.MouseLeave:Connect(detenerPresion))

                -- Write direct + Enter: same pattern that Slider/Input
                -- with Kind="number".  chequea enterPressed (same as that
                -- both) for not reprocesar if the user only toco the
                -- box by error and click-outside without write nothing --
                -- if not,  fires a flash of validacion without sense.
                -- If not parsea, revierte + flash red.
                caja.FocusLost:Connect(function(enterPressed)
                    local texto = quitarAfijos(caja.Text)
                    local num = tonumber(texto)
                    if not enterPressed and (num == nil or redondear(num) == valor) then
                        caja.Text = formatear(valor)
                        return
                    end
                    if not num then
                        caja.Text = formatear(valor)
                        Utils.FlashFeedback(caja, false, Theme.Input)
                        return
                    end
                    local nuevo = redondear(num)
                    valor = nuevo
                    SatUI.Flags[flag] = valor
                    caja.Text = formatear(valor)
                    Utils.FlashFeedback(caja, true, Theme.Input)
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "control", valor)
                    end
                end)

                -- Flechas above/below with foco in the box: atajo gratis
                -- of keyboard. If the engine not fires Inputbegan for
                -- flechas with a Textbox enfocado, this bloque
                -- simply not does nothing -- not afecta the rest of the
                -- control.
                SatUI:RegisterConnection(caja.InputBegan:Connect(function(input)
                    if not caja:IsFocused() then return end
                    if input.KeyCode == Enum.KeyCode.Up then
                        aplicarCambio(1)
                    elseif input.KeyCode == Enum.KeyCode.Down then
                        aplicarCambio(-1)
                    end
                end))

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        if type(v) ~= "number" then
                            SatUI:_LogError("NumberStepper.Set (non-numeric value)",
                                "flag '" .. tostring(flag) .. "' received " .. typeof(v) .. " instead of number. Ignored.")
                            return
                        end
                        valor = redondear(v)
                        SatUI.Flags[flag] = valor
                        caja.Text = formatear(valor)
                        if dispararCallback and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "control", valor)
                        end
                    end,
                    Get = function() return valor end,
                }
                return {
                    Set = function(...)
                        SatUI.Elements[flag].Set(normalizarArgSet(...), true)
                    end,
                    Get = function() return valor end,
                }
            end

            -- 📝 INPUT — cuadro of text for that the user escriba.
            function Section:Input(cfg)
                cfg = cfg or {}
                validarCallback("Input", cfg)
                local flag  = cfg.Flag or cfg.Text or ("Input_" .. tostring(math.random(1e5, 1e6)))
                local valor = cfg.Default or ""
                SatUI.Flags[flag] = valor

                local esArea = cfg.Kind == "textarea"
                local altoArea = math.clamp(cfg.Height or 100, 50, 400)
                local PAD_A, GAP_A = 9, 8
                local fila, lblInput
                if esArea then
                    fila, lblInput = crearCabecera(32, cfg.Text or "Input", nil, nil, "manual")
                    lblInput.AutomaticSize = Enum.AutomaticSize.Y
                    lblInput.Size = UDim2.new(1, -20, 0, 0)
                    lblInput.Position = UDim2.new(0, 10, 0, PAD_A)
                else
                    if SatUI._layoutCompacto then
                        fila, lblInput = crearCabecera(32, cfg.Text or "Input", 1, -104)
                    else
                        fila, lblInput = crearCabecera(32, cfg.Text or "Input", 0.45)
                    end
                end
                agregarTooltipTexto(fila, cfg.Text or "Input", cfg.Tooltip, lblInput)
                registrarBuscable(fila, cfg.Text or "Input", cfg.VisibleSi)

                local caja = Instance.new("TextBox")
                if SatUI._layoutCompacto then
                    caja.Size             = UDim2.new(0, 88, 0, 26)
                    caja.Position         = UDim2.new(1, -96, 0.5, -13)
                else
                    caja.Size             = UDim2.new(0.5, -12, 0, 26)
                    caja.Position         = UDim2.new(0.5, 0, 0.5, -13)
                end
                caja.BackgroundColor3 = Theme.Input
                caja.Text             = tostring(valor)
                caja.PlaceholderText  = cfg.Placeholder or ""
                caja.TextColor3       = Theme.Highlight
                caja.Font             = Enum.Font.Gotham
                caja.TextSize         = 13
                caja.ClearTextOnFocus = false
                caja.BorderSizePixel  = 0
                caja.Parent = fila
                Utils.Corner(caja, 4)
                SatUI:Register(caja, "BackgroundColor3", "Input")
                SatUI:Register(caja, "TextColor3", "Highlight")
                Utils.FocusRing(caja)

                if esArea then
                    caja.Size             = UDim2.new(1, -20, 0, altoArea)
                    caja.Position         = UDim2.new(0, 10, 0, PAD_A + 24 + GAP_A)
                    caja.MultiLine        = true
                    caja.TextWrapped      = true
                    caja.TextXAlignment   = Enum.TextXAlignment.Left
                    caja.TextYAlignment   = Enum.TextYAlignment.Top
                    caja.ClipsDescendants = true
                    local relleno = Instance.new("UIPadding")
                    relleno.PaddingLeft, relleno.PaddingRight = UDim.new(0, 8), UDim.new(0, 8)
                    relleno.PaddingTop, relleno.PaddingBottom = UDim.new(0, 6), UDim.new(0, 6)
                    relleno.Parent = caja
                end

                -- Limite of caracteres. Avoids that a text gigante
                -- stuck by the user (o stuck by error) rompa the
                -- calculo of size of the cuadro in executors of gama baja.
                local maxCaracteres = cfg.MaxChars or (esArea and 2000 or 200)

                -- Counter visible ("160/200") in the corner inferior
                -- right of the field, but ONLY when the text  acerca
                -- to the limite (>= 80%). Mostrarlo always (e.g.. "4/200" in
                -- a field where the user escribio "farm") is ruido
                -- visual permanente without aportar nothing -- the counter has
                -- more sense as AVISO ("te these by remain without
                -- space") that as display of state constante.
                -- cfg.HideCounter = true it desactiva of the everything, by
                -- if a field puntual not it needs nor as aviso.
                local umbralContador = math.floor(maxCaracteres * 0.8)
                local lblContador, pildoraContador, paddingCaja
                local COLOR_AVISO = Color3.fromRGB(215, 160, 50)
                local COLOR_LIMITE = Color3.fromRGB(190, 60, 60)
                if not cfg.HideCounter then
                    pildoraContador = Utils.Frame({
                        ParentRef = caja, Size = UDim2.new(0, 0, 0, 16),
                        Pos = esArea and UDim2.new(1, -6, 1, -6) or UDim2.new(1, -6, 0.5, 0),
                        Anchor = esArea and Vector2.new(1, 1) or Vector2.new(1, 0.5),
                        Color = COLOR_AVISO, Radius = 8,
                    })
                    pildoraContador.AutomaticSize = Enum.AutomaticSize.X
                    pildoraContador.Visible = false
                    pildoraContador.ZIndex = caja.ZIndex + 2
                    local rellenoPildora = Instance.new("UIPadding")
                    rellenoPildora.PaddingLeft, rellenoPildora.PaddingRight = UDim.new(0, 7), UDim.new(0, 7)
                    rellenoPildora.Parent = pildoraContador
                    lblContador = Utils.Text({
                        ParentRef = pildoraContador, Text = "",
                        Size = UDim2.new(0, 0, 1, 0), Pos = UDim2.new(0, 0, 0, 0),
                        Alignment = Enum.TextXAlignment.Center, Source = Enum.Font.GothamBold,
                        Size = 10, Color = Color3.fromRGB(255, 255, 255), Category = "titulo",
                    })
                    lblContador.AutomaticSize = Enum.AutomaticSize.X
                    lblContador.ZIndex = pildoraContador.ZIndex + 1
                    if not esArea then
                        paddingCaja = Instance.new("UIPadding")
                        paddingCaja.Parent = caja
                    end
                end

                local function actualizarContador()
                    if not lblContador then return end
                    local n = #caja.Text
                    local visible = n >= umbralContador
                    pildoraContador.Visible = visible
                    if visible then
                        lblContador.Text = n .. "/" .. maxCaracteres
                        pildoraContador.BackgroundColor3 = (n >= maxCaracteres) and COLOR_LIMITE or COLOR_AVISO
                    end
                    if paddingCaja then
                        paddingCaja.PaddingRight = UDim.new(0, visible and 58 or 0)
                    end
                end
                actualizarContador()

                caja:GetPropertyChangedSignal("Text"):Connect(function()
                    if #caja.Text > maxCaracteres then
                        caja.Text = caja.Text:sub(1, maxCaracteres)
                        Utils.FlashFeedback(caja, false, Theme.Input)
                    end
                    actualizarContador()
                end)

                caja.FocusLost:Connect(function(entrar)
                    local textoLimpio = caja.Text:gsub("^%s+", ""):gsub("%s+$", "")
                    local valorFinal = textoLimpio

                    -- Validacion optional (aditiva, not rompe the usage
                    -- normal of text libre if not  happens Kind). The two
                    -- casos soportados: "number" (with Min/Max clampeados
                    -- if  pasan, entrega a number real to the Callback) and
                    -- "pattern" (a pattern Lua that the text end must
                    -- matchear entero). If the validacion fails, 
                    -- restaura the last value VALIDO in time of leave
                    -- pass the text invalido -- consistent with as already
                    --  maneja a Hex invalido in Colorpicker.
                    if cfg.Kind == "number" then
                        local n = tonumber(textoLimpio)
                        if not n then
                            caja.Text = tostring(valor)
                            Utils.FlashFeedback(caja, false, Theme.Input)
                            return
                        end
                        if cfg.Min and n < cfg.Min then n = cfg.Min end
                        if cfg.Max and n > cfg.Max then n = cfg.Max end
                        valorFinal = n
                    elseif cfg.Kind == "pattern" and cfg.Regex then
                        --  ancla the pattern to the cadena complete
                        -- (^pattern$) for that "matchear in some point"
                        -- not cuente as valido -- e.g.. Regex = "%d+" not
                        -- should aceptar "12to3". If the own Regex already
                        -- brings ^/$ (it idiomatico for mucha gente), 
                        -- limpian before of anclar: in a pattern Lua, a
                        -- '^' outside of the first position NOT is ancla,
                        -- is literal -- pass Regex = "^%d+$" without this
                        -- cleanup terminaria in "^^%d+$$", that never
                        -- matchea nothing. With the cleanup, the pattern
                        -- works same as with o without anclas explicitas.
                        local patronLimpio = cfg.Regex:gsub("^%^", ""):gsub("%$$", "")
                        if not textoLimpio:match("^" .. patronLimpio .. "$") then
                            caja.Text = tostring(valor)
                            Utils.FlashFeedback(caja, false, Theme.Input)
                            return
                        end
                    end

                    local valorAntes = valor
                    valor = valorFinal
                    caja.Text = tostring(valorFinal)
                    SatUI.Flags[flag] = valor
                    -- Flash only if habia something that validar (Kind
                    -- definido) -- a Input of text libre without Kind not
                    -- "valida" nothing, thus that a flash green in each
                    -- Enter seria ruido without significado real.
                    if cfg.Kind == "number" or cfg.Kind == "pattern" then
                        Utils.FlashFeedback(caja, true, Theme.Input)
                    end
                    local cambioSinEnter = not entrar and SatUI.Capabilities.IsTouch and valorFinal ~= valorAntes
                    if (entrar or esArea or cambioSinEnter) and cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "Input", valor)
                    end
                end)

                if esArea then
                    local function reLayoutArea()
                        if not (fila and fila.Parent) then return end
                        local e = Utils.UIScaleFactor(fila)
                        local hLbl = math.ceil(lblInput.AbsoluteSize.Y / e)
                        if hLbl <= 0 then hLbl = lblInput.TextSize + 4 end
                        local yCaja = PAD_A + hLbl + GAP_A
                        caja.Position = UDim2.new(0, 10, 0, yCaja)
                        fila.Size = UDim2.new(1, 0, 0, yCaja + altoArea + PAD_A)
                    end
                    SatUI:RegisterConnection(lblInput:GetPropertyChangedSignal("AbsoluteSize"):Connect(Utils.Defer(reLayoutArea)))
                    task.defer(reLayoutArea)
                end

                local function fijar(v)
                    if type(v) ~= "string" and type(v) ~= "number" then
                        SatUI:_LogError("Input.Set (invalid value)",
                            "flag '" .. tostring(flag) .. "' received " .. typeof(v) ..
                            " instead of string/number. Ignored.")
                        return false
                    end
                    valor = v
                    caja.Text = tostring(v)
                    SatUI.Flags[flag] = v
                    return true
                end

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        if fijar(v) and dispararCallback and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "Input", v)
                        end
                    end,
                    Get = function() return valor end,
                }
                return {
                    Set = function(...)
                        local v = normalizarArgSet(...)
                        if fijar(v) and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "Input", v)
                        end
                    end,
                    Get = function() return valor end,
                }
            end

            -- 🔘 RADIO GROUP — alternativa to Dropdown when there is few
            -- options (2-4 is the case tipico): all remain visibles
            -- in a row horizontal, without desplegar nothing. Selection
            -- only, same as that a Dropdown without Multi.
            function Section:RadioGroup(cfg)
                cfg = cfg or {}
                validarCallback("RadioGroup", cfg)
                local flag     = cfg.Flag or cfg.Text or ("RadioGroup_" .. tostring(math.random(1e5, 1e6)))
                local opciones = cfg.Options or {}
                local opcionesVistas, opcionesUnicas = {}, {}
                for _, op in ipairs(opciones) do
                    if opcionesVistas[op] then
                        advertirDev("RadioGroup", cfg.Text, "duplicate option (ignored): " .. tostring(op))
                    else
                        opcionesVistas[op] = true
                        table.insert(opcionesUnicas, op)
                    end
                end
                opciones = opcionesUnicas
                local valor    = cfg.Default or opciones[1]
                SatUI.Flags[flag] = valor

                local PAD_V, GAP_TITULO, GAP_BOTONES = 9, 8, 10
                local fila, lbl = crearCabecera(60, cfg.Text or "RadioGroup", nil, nil, "manual")
                lbl.AutomaticSize = Enum.AutomaticSize.Y
                lbl.Size = UDim2.new(1, -20, 0, 0)
                lbl.Position = UDim2.new(0, 10, 0, PAD_V)
                agregarTooltipTexto(fila, cfg.Text or "RadioGroup", cfg.Tooltip, lbl)
                registrarBuscable(fila, cfg.Text or "RadioGroup", cfg.VisibleSi)

                local filaBotones = Utils.Frame({
                    ParentRef = fila, Size = UDim2.new(1, -20, 0, 32),
                    Pos = UDim2.new(0, 10, 0, PAD_V + 20 + GAP_TITULO), Fade = 1,
                })
                local lblRef
                local layoutBotones = Instance.new("UIListLayout")
                layoutBotones.FillDirection   = Enum.FillDirection.Horizontal
                layoutBotones.Padding         = UDim.new(0, GAP_BOTONES)
                layoutBotones.SortOrder       = Enum.SortOrder.LayoutOrder
                layoutBotones.Parent          = filaBotones

                local botonesOp = {}

                local function refrescarVisual()
                    for opcion, btn in pairs(botonesOp) do
                        local activo = (opcion == valor)
                        Utils.Tween(btn, {BackgroundColor3 = activo and Theme.Accent or Theme.Input}, SatUI.Motion.Hover)
                        local lblBtn = btn:FindFirstChildOfClass("TextLabel")
                        if lblBtn then lblBtn.TextColor3 = activo and Theme.Text or Theme.TextDark end
                    end
                end

                local function esOpcionValida(v)
                    for _, op in ipairs(opciones) do
                        if op == v then return true end
                    end
                    return false
                end

                local function elegir(opcion)
                    if opcion == valor then return end
                    if not esOpcionValida(opcion) then
                        SatUI:_LogError("RadioGroup.Set (invalid option)",
                            "flag '" .. tostring(flag) .. "' received " .. tostring(opcion) ..
                            ", which is not in the Options list. Ignored.")
                        return
                    end
                    valor = opcion
                    SatUI.Flags[flag] = valor
                    refrescarVisual()
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "RadioGroup", valor)
                    end
                end

                for i, opcion in ipairs(opciones) do
                    local activo = (opcion == valor)
                    local btn = Utils.BaseButton({
                        ParentRef = filaBotones,
                        Size = UDim2.new(1 / math.max(#opciones, 1), -math.floor(GAP_BOTONES * (math.max(#opciones, 1) - 1) / math.max(#opciones, 1) + 0.5), 1, 0),
                        Color = activo and Theme.Accent or Theme.Input,
                        Fade = 0, Radius = 6, Order = i,
                    })
                    -- obtenerColorBase compartido with the SatUI:Register
                    -- of below: same criterio of "which is the color
                    -- correct now" tanto for the theme as for the
                    -- hover -- avoids that Hover revierta to a color old
                    -- if 'value' change while the finger/cursor seguia
                    -- on top (see comment in Utils.Hover).
                    local function colorBaseBtn()
                        return (opcion == valor) and Theme.Accent or Theme.Input
                    end
                    -- Hitbox expanded (24px visual -> 38px efectivo).  creates
                    -- as CHILD of 'btn' (see Utils.ExpandedHitbox) for not
                    -- interferir with 'layoutBotones', the Uilistlayout
                    -- horizontal that organiza the buttons of option between if.
                    -- Padding conservador (7, not more): with 6px of gap between
                    -- options, already genera ~8px of solape with the vecino.
                    local hitboxBtn = Utils.ExpandedHitbox(btn, 7)
                    Utils.Hover(hitboxBtn, btn, nil, nil, colorBaseBtn)
                    SatUI:Register(btn, "BackgroundColor3", colorBaseBtn)
                    local lblBtn = Utils.Text({
                        ParentRef = btn, Text = tostring(opcion),
                        Size = UDim2.new(1, 0, 1, 0),
                        Alignment = Enum.TextXAlignment.Center,
                        Size = 13, Truncate = true,
                        Color = activo and Theme.Text or Theme.TextDark,
                    })
                    if not lblRef then lblRef = lblBtn end
                    SatUI:Register(lblBtn, "TextColor3", function()
                        return (opcion == valor) and Theme.Text or Theme.TextDark
                    end)
                    Utils.ReliableClick(hitboxBtn, function() elegir(opcion) end, btn)
                    botonesOp[opcion] = btn
                end

                local function reLayoutRadio()
                    if not (fila and fila.Parent) then return end
                    local e = Utils.UIScaleFactor(fila)
                    local hLbl = math.ceil(lbl.AbsoluteSize.Y / e)
                    if hLbl <= 0 then hLbl = lbl.TextSize + 4 end
                    local tamBtn = lblRef and lblRef.TextSize or 13
                    local hBtn = math.max(32, tamBtn + 18)
                    filaBotones.Position = UDim2.new(0, 10, 0, PAD_V + hLbl + GAP_TITULO)
                    filaBotones.Size = UDim2.new(1, -20, 0, hBtn)
                    fila.Size = UDim2.new(1, 0, 0, PAD_V + hLbl + GAP_TITULO + hBtn + PAD_V)
                end
                SatUI:RegisterConnection(lbl:GetPropertyChangedSignal("AbsoluteSize"):Connect(Utils.Defer(reLayoutRadio)))
                if lblRef then
                    SatUI:RegisterConnection(lblRef:GetPropertyChangedSignal("TextSize"):Connect(Utils.Defer(reLayoutRadio)))
                end
                task.defer(reLayoutRadio)

                local function fijar(v)
                    if not esOpcionValida(v) then
                        SatUI:_LogError("RadioGroup.Set (invalid option)",
                            "flag '" .. tostring(flag) .. "' received " .. tostring(v) ..
                            ", which is not in the Options list. Ignored.")
                        return
                    end
                    valor = v
                    refrescarVisual()
                    SatUI.Flags[flag] = v
                end

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        fijar(v)
                        if dispararCallback and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "RadioGroup", v)
                        end
                    end,
                    Get = function() return valor end,
                }
                return {
                    Set = function(...) elegir(normalizarArgSet(...)) end,
                    Get = function() return valor end,
                }
            end

            -- 📋 DROPDOWN — list desplegable of options (simple o Multi), with search box if there is more of 8.
            function Section:Dropdown(cfg)
                cfg = cfg or {}
                validarCallback("Dropdown", cfg)
                local flag     = cfg.Flag or cfg.Text or ("Dropdown_" .. tostring(math.random(1e5, 1e6)))
                local function normalizarEntradas(lista)
                    local nuevasOpciones, nuevaMeta, pendienteSep = {}, {}, false
                    local vistas = {}
                    local function esNueva(titulo)
                        if vistas[titulo] then
                            advertirDev("Dropdown", cfg.Text, "duplicate option (ignored): " .. tostring(titulo))
                            return false
                        end
                        vistas[titulo] = true
                        return true
                    end
                    for _, e in ipairs(lista or {}) do
                        if type(e) == "string" then
                            if esNueva(e) then
                                table.insert(nuevasOpciones, e)
                                if pendienteSep and #nuevasOpciones > 1 then nuevaMeta[e] = { sep = true } end
                                pendienteSep = false
                            end
                        elseif type(e) == "table" then
                            if e.Kind == "Divider" then
                                pendienteSep = true
                            elseif type(e.Title) == "string" and e.Title ~= "" and esNueva(e.Title) then
                                table.insert(nuevasOpciones, e.Title)
                                nuevaMeta[e.Title] = {
                                    Description = e.Description, Icon = e.Icon,
                                    Locked = e.Locked == true, LockedTitle = e.LockedTitle,
                                    -- Callback own of the option (optional):  calls
                                    -- after of the Callback general. See elegir().
                                    Callback = type(e.Callback) == "function" and e.Callback or nil,
                                    sep = pendienteSep and #nuevasOpciones > 1,
                                }
                                pendienteSep = false
                            end
                        end
                    end
                    return nuevasOpciones, nuevaMeta
                end
                local entradas = clonarTabla(cfg.Options or {})
                local opciones, meta = normalizarEntradas(entradas)
                local multi    = cfg.Multi or false
                local seleccion = {}
                if multi then
                    for _, v in ipairs(cfg.Default or {}) do seleccion[v] = true end
                elseif cfg.Default then
                    seleccion[cfg.Default] = true
                end
                --  saves a COPY in Flags, not the table 'selection' in if
                -- -- see 'clonarTabla' above, avoids that a script external
                -- that mute SatUI.Flags[flag] directly corrompa the
                -- state visual internal of the control.
                SatUI.Flags[flag] = multi and clonarTabla(seleccion) or cfg.Default

                local UMBRAL_BUSQUEDA = 8
                local conBusqueda     = #opciones > UMBRAL_BUSQUEDA
                local ALTO_FILA       = 32
                local ALTO_BUSQUEDA   = conBusqueda and 24 or 0

                local marco = Utils.Frame({
                    ParentRef = contenedor,
                    Size = UDim2.new(1, 0, 0, ALTO_FILA),
                    Color = Theme.Row, Order = siguienteOrden(), Truncate = true,
                })
                SatUI:Register(marco, "BackgroundColor3", "Row")
                registrarBuscable(marco, cfg.Text or "Dropdown", cfg.VisibleSi)

                local cabecera = Utils.BaseButton({ParentRef = marco, Size = UDim2.new(1, 0, 0, ALTO_FILA)})
                local flechaDropdown
                Utils.Hover(cabecera, marco, nil, nil, nil, function(entrando)
                    if not (SatUI.Options.MicroInteractions and flechaDropdown and flechaDropdown.Parent) then return end
                    Utils.Tween(flechaDropdown, {
                        ImageColor3 = entrando and Theme.Text:Lerp(Color3.new(1, 1, 1), SatUI.Motion.HoverIntensity) or Theme.Text
                    }, SatUI.Motion.Hover)
                end)
                local lbl = Utils.Text({
                    ParentRef = marco,
                    Size = UDim2.new(1, cfg.Tooltip and -52 or -30, 0, ALTO_FILA),
                    Truncate = true,
                })
                do
                    -- Icon own in time of text "▼" (same reason that
                    -- the demas reemplazos). Without Color explicito the
                    -- TextLabel original tomaba the theme "Text" via
                    -- Utils.Text --  preserva the same tinte here.
                    flechaDropdown = Instance.new("ImageLabel")
                    flechaDropdown.BackgroundTransparency = 1
                    flechaDropdown.Image = "rbxassetid://83472139709682"
                    flechaDropdown.ScaleType = Enum.ScaleType.Fit
                    flechaDropdown.Size = UDim2.new(0, 10, 0, 10)
                    flechaDropdown.AnchorPoint = Vector2.new(0.5, 0.5)
                    flechaDropdown.Position = UDim2.new(1, -12, 0.5, 0)
                    flechaDropdown.Parent = marco
                    SatUI:Register(flechaDropdown, "ImageColor3", "Text")
                end
                if cfg.Tooltip then agregarTooltip(marco, UDim2.new(1, -46, 0, 6), cfg.Tooltip) end

                local searchBox
                local function crearBuscador()
                    searchBox = Instance.new("TextBox")
                    searchBox.Size             = UDim2.new(1, -8, 0, ALTO_BUSQUEDA - 4)
                    searchBox.Position         = UDim2.new(0, 4, 0, ALTO_FILA + 2)
                    searchBox.BackgroundColor3 = Theme.Input
                    searchBox.Text             = ""
                    searchBox.PlaceholderText  = SatUI._estiloModerno and "Search..." or "🔍 Search..."
                    searchBox.TextColor3       = Theme.Text
                    searchBox.Font             = Enum.Font.Gotham
                    searchBox.TextSize         = 10
                    searchBox.BorderSizePixel  = 0
                    searchBox.ClearTextOnFocus = false
                    searchBox.Parent = marco
                    Utils.Corner(searchBox, 4)
                    SatUI:Register(searchBox, "BackgroundColor3", "Input")
                    SatUI:Register(searchBox, "TextColor3", "Text")
                    Utils.FocusRing(searchBox)
                end
                if conBusqueda then crearBuscador() end

                local listaOp = Utils.Frame({
                    ParentRef = marco,
                    Size = UDim2.new(1, 0, 0, #opciones * 32),
                    Pos = UDim2.new(0, 0, 0, ALTO_FILA + ALTO_BUSQUEDA),
                    Fade = 1,
                })
                local layoutOp = Instance.new("UIListLayout")
                layoutOp.Padding   = UDim.new(0, 4)
                layoutOp.SortOrder = Enum.SortOrder.LayoutOrder
                layoutOp.Parent    = listaOp

                -- Text when not there is selection: Placeholder if it gives the
                -- developer, "Ninguno" as always if not.
                local textoVacio = type(cfg.Placeholder) == "string" and cfg.Placeholder or "Ninguno"
                local function valorMostrado()
                    if multi then
                        local nombres = {}
                        for _, o in ipairs(opciones) do
                            if seleccion[o] then table.insert(nombres, o) end
                        end
                        return #nombres > 0 and table.concat(nombres, ", ") or textoVacio
                    end
                    for k, v in pairs(seleccion) do if v then return k end end
                    return textoVacio
                end
                local function actualizarLabel()
                    lbl.Text = (cfg.Text or "Dropdown") .. ": " .. valorMostrado()
                end
                actualizarLabel()

                local UMBRAL_VIRTUAL, FILAS_VISTA, STEP = 60, 6, 32
                local virtual = nil
                local botonesOp = {}
                local strokesOp = {}
                local function crearOpcion(opcion, indiceOp, onClick)
                    local info = meta[opcion]
                    local bloqueada = info ~= nil and info.Locked == true
                    local btn = Utils.BaseButton({
                        ParentRef = listaOp,
                        Size = UDim2.new(1, 0, 0, 28),
                        Color = seleccion[opcion] and Theme.Accent or Theme.Input,
                        Fade = bloqueada and 0.45 or 0, Order = indiceOp, Radius = 4,
                    })
                    SatUI:Register(btn, "BackgroundColor3", function()
                        return seleccion[opcion] and Theme.Accent or Theme.Input
                    end)
                    local textoTitulo = ((info and info.Icon) and (tostring(info.Icon) .. " ") or "") .. opcion
                    local textoDerecha = info and (bloqueada and ("🔒 " .. tostring(info.LockedTitle or "Bloqueado")) or info.Description)
                    if textoDerecha then
                        Utils.Text({
                            ParentRef = btn, Text = textoTitulo, Size = 12,
                            Size = UDim2.new(0.55, -12, 1, 0), Pos = UDim2.new(0, 12, 0, 0), Truncate = true,
                            TextFade = bloqueada and 0.45 or 0,
                        })
                        Utils.Text({
                            ParentRef = btn, Text = tostring(textoDerecha), Size = 10,
                            Size = UDim2.new(0.45, -10, 1, 0), Pos = UDim2.new(0.55, 0, 0, 0),
                            Alignment = Enum.TextXAlignment.Right, Truncate = true,
                            Color = Theme.TextDark, ThemeColor = "TextDark", TextFade = 0.1,
                        })
                    else
                        Utils.Text({
                            ParentRef = btn, Text = textoTitulo, Size = 12,
                            Size = UDim2.new(1, -20, 1, 0), Pos = UDim2.new(0, 12, 0, 0),
                        })
                    end
                    if info and info.sep then
                        local separador = Utils.Frame({
                            ParentRef = btn, Size = UDim2.new(1, -8, 0, 1),
                            Pos = UDim2.new(0, 4, 0, -2), Color = Theme.Border,
                            Fade = 0.3, Radius = false,
                        })
                        SatUI:Register(separador, "BackgroundColor3", "Border")
                    end
                    -- Hitbox expanded (22px visual -> 34px efectivo). Child
                    -- of 'btn', not hermano inside of 'listaOp' (that has its
                    -- own Uilistlayout vertical). Padding more chico that
                    -- in otros controls to purpose: 'listaOp' has only
                    -- 2px of gap between options, the more apretado of all the
                    -- library -- subir more the padding here generaria mucho
                    -- solape between options consecutivas.
                    local hitboxOp = Utils.ExpandedHitbox(btn, 2)
                    Utils.ReliableClick(hitboxOp, function()
                        if bloqueada then return end
                        onClick(opcion)
                    end, btn)
                    botonesOp[opcion] = btn

                    -- Stroke own for "first coincidencia to the buscar" --
                    -- separate of the color of background (that already indica "seleccionado")
                    -- for that both estados  puedan see to the time without
                    -- confundirse. Starts invisible.
                    strokesOp[opcion] = Utils.Stroke(btn, Theme.Highlight, 1.5, 1)
                    SatUI:Register(strokesOp[opcion], "Color", "Highlight")
                end

                local function refrescarVisual()
                    for opcion, btn in pairs(botonesOp) do
                        btn.BackgroundColor3 = seleccion[opcion] and Theme.Accent or Theme.Input
                    end
                    if virtual then virtual.pintar() end
                    actualizarLabel()
                end

                local function opcionesVisiblesActuales()
                    if virtual then return virtual.visibles() end
                    local n = 0
                    for _, btn in pairs(botonesOp) do if btn.Visible then n = n + 1 end end
                    return n
                end

                --  saves in a variable of closure for that the
                -- handler of Enter (more below) sepa which is "the first"
                -- without have that recalcularla from cero.
                local primeraCoincidencia = nil

                local function filtrarOpciones(texto)
                    texto = Utils.NormalizeSearch(texto)
                    if virtual then
                        virtual.filtrar(texto)
                        primeraCoincidencia = texto ~= "" and virtual.primera() or nil
                        return
                    end
                    for opcion, btn in pairs(botonesOp) do
                        btn.Visible = texto == "" or Utils.NormalizeSearch(opcion):find(texto, 1, true) ~= nil
                    end
                    listaOp.Size = UDim2.new(1, 0, 0, math.max(opcionesVisiblesActuales(), 1) * 32)

                    -- First coincidencia:  recorre 'options' (the
                    -- array in orden original) in time of 'botonesOp'
                    -- (table hash, without orden garantizado) for that
                    -- "first" sea consistent with it that the user
                    -- ve above of the list.
                    local anterior = primeraCoincidencia
                    primeraCoincidencia = nil
                    if texto ~= "" then
                        for _, opcion in ipairs(opciones) do
                            local btn = botonesOp[opcion]
                            if btn and btn.Visible then
                                primeraCoincidencia = opcion
                                break
                            end
                        end
                    end
                    if anterior ~= primeraCoincidencia then
                        if anterior and strokesOp[anterior] then
                            strokesOp[anterior].Transparency = 1
                        end
                        if primeraCoincidencia and strokesOp[primeraCoincidencia] then
                            strokesOp[primeraCoincidencia].Transparency = 0
                        end
                    end
                end

                local alternar
                local actualizarOpciones -- forward-declare,  define after of elegir()/obtenerValor()
                local function agregarOpcion(...)
                    local nueva = normalizarArgSet(...)
                    if type(nueva) ~= "string" or nueva == "" then return false end
                    for _, o in ipairs(opciones) do
                        if o == nueva then return false end
                    end
                    local copia = clonarTabla(entradas)
                    table.insert(copia, nueva)
                    actualizarOpciones(copia)
                    return true
                end

                local function eliminarOpcion(...)
                    local objetivo = normalizarArgSet(...)
                    local copia, encontrada = {}, false
                    for _, e in ipairs(entradas) do
                        local titulo = type(e) == "string" and e or (type(e) == "table" and e.Title or nil)
                        if titulo == objetivo then encontrada = true else table.insert(copia, e) end
                    end
                    if not encontrada then return false end
                    actualizarOpciones(copia)
                    return true
                end

                local function limpiarOpciones()
                    actualizarOpciones({})
                end

                local function elegir(opcion, sinAlternar)
                    if multi then
                        seleccion[opcion] = not seleccion[opcion] or nil
                    else
                        seleccion = {[opcion] = true}
                    end
                    SatUI.Flags[flag] = multi and clonarTabla(seleccion) or opcion
                    refrescarVisual()
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "Dropdown", multi and clonarTabla(seleccion) or opcion)
                    end
                    -- Callback own of the option elegida, if it brings:
                    -- receives (nombreDeLaOpcion, marcada). A error in the not
                    -- impide that the Dropdown  close.
                    local infoOpcion = meta[opcion]
                    if infoOpcion and infoOpcion.Callback then
                        ejecutarConFallback(infoOpcion.Callback, (cfg.Text or "Dropdown") .. " › " .. tostring(opcion), opcion, seleccion[opcion] == true)
                    end
                    if not multi and not sinAlternar then alternar() end
                end

                -- Validacion of Set publico: in mode simple, 'v' has that
                -- be a of the Options; in mode Multi, 'v' has that be
                -- a table (not valida each elemento individualmente, for
                -- not be demasiado estricto with listas armadas to by hand).
                -- Mode Dev: Set in Multi not filtra (to purpose: accepts listas
                -- armadas to by hand), but warns of two cosas that almost always
                -- are a error: pass a LIST in time of { Option = true } and
                -- nombrar options that not existen. Only advertirDev, not changes
                -- that  saves nor that  ejecuta.
                local function avisarSetMulti(v)
                    if not (SatUI.Options.DevMode == true or SatUI.DebugMode == true) then return end
                    local conocidas = {}
                    for _, o in ipairs(opciones) do conocidas[o] = true end
                    local desconocidas, esLista = {}, false
                    for k in pairs(v) do
                        if type(k) == "number" then esLista = true
                        elseif not conocidas[k] then table.insert(desconocidas, tostring(k)) end
                    end
                    if esLista then
                        advertirDev("Dropdown", cfg.Text, "Set en modo Multi espera una tabla { Option = true }, no una lista: una lista no selecciona nada.")
                    end
                    if #desconocidas > 0 then
                        table.sort(desconocidas)
                        advertirDev("Dropdown", cfg.Text, "Set in Multi mode received options that don't exist in Options (they are saved anyway): " .. table.concat(desconocidas, ", "))
                    end
                end
                local function esValorValidoDropdown(v)
                    if multi then
                        if type(v) ~= "table" then return false end
                        avisarSetMulti(v)
                        return true
                    end
                    for _, op in ipairs(opciones) do
                        if op == v then return true end
                    end
                    return false
                end

                -- Listas grandes: some few rows that  reciclan to the desplazar,
                -- in time of a button by option. cfg.Virtual = false it desactiva.
                local function crearVirtual()
                    local vista = Instance.new("ScrollingFrame")
                    vista.BackgroundTransparency = 1
                    vista.BorderSizePixel = 0
                    vista.ScrollBarThickness = 4
                    vista.ScrollingDirection = Enum.ScrollingDirection.Y
                    vista.Parent = marco

                    local lista, filas = {}, {}
                    local function pintar()
                        local paso = STEP * Utils.UIScaleFactor(vista)
                        local primera = math.clamp(math.floor(vista.CanvasPosition.Y / paso),
                            0, math.max(0, #lista - FILAS_VISTA))
                        for i, fila in ipairs(filas) do
                            local indice = primera + i
                            local opcion = lista[indice]
                            fila.opcion = opcion
                            fila.boton.Visible = opcion ~= nil
                            if opcion then
                                local info = meta[opcion]
                                local bloqueada = info ~= nil and info.Locked == true
                                fila.boton.Position = UDim2.new(0, 0, 0, (indice - 1) * STEP)
                                fila.boton.BackgroundColor3 = seleccion[opcion] and Theme.Accent or Theme.Input
                                fila.boton.BackgroundTransparency = bloqueada and 0.45 or 0
                                fila.titulo.Text = ((info and info.Icon) and (tostring(info.Icon) .. " ") or "") .. opcion
                                fila.detalle.Text = info and (bloqueada and ("🔒 " .. tostring(info.LockedTitle or "Bloqueado"))
                                    or tostring(info.Description or "")) or ""
                            end
                        end
                    end

                    for i = 1, FILAS_VISTA + 1 do
                        local fila = {}
                        fila.boton = Utils.BaseButton({
                            ParentRef = vista, Size = UDim2.new(1, -8, 0, 28),
                            Color = Theme.Input, Fade = 0, Radius = 4,
                        })
                        SatUI:Register(fila.boton, "BackgroundColor3", function()
                            return (fila.opcion and seleccion[fila.opcion]) and Theme.Accent or Theme.Input
                        end)
                        fila.titulo = Utils.Text({
                            ParentRef = fila.boton, Text = "", Size = 12, Truncate = true,
                            Size = UDim2.new(0.55, -12, 1, 0), Pos = UDim2.new(0, 12, 0, 0),
                        })
                        fila.detalle = Utils.Text({
                            ParentRef = fila.boton, Text = "", Size = 10, Truncate = true,
                            Size = UDim2.new(0.45, -10, 1, 0), Pos = UDim2.new(0.55, 0, 0, 0),
                            Alignment = Enum.TextXAlignment.Right,
                            Color = Theme.TextDark, ThemeColor = "TextDark",
                        })
                        Utils.ReliableClick(Utils.ExpandedHitbox(fila.boton, 2), function()
                            local opcion = fila.opcion
                            if not opcion or (meta[opcion] and meta[opcion].Locked) then return end
                            elegir(opcion)
                        end, fila.boton)
                        filas[i] = fila
                    end
                    vista:GetPropertyChangedSignal("CanvasPosition"):Connect(pintar)

                    local v = { pintar = pintar }
                    function v.visibles()
                        return math.min(#lista, FILAS_VISTA)
                    end
                    function v.primera()
                        return lista[1]
                    end
                    function v.filtrar(texto)
                        lista = {}
                        for _, opcion in ipairs(opciones) do
                            if texto == "" or Utils.NormalizeSearch(opcion):find(texto, 1, true) then
                                table.insert(lista, opcion)
                            end
                        end
                        vista.Position = UDim2.new(0, 0, 0, ALTO_FILA + ALTO_BUSQUEDA)
                        vista.Size = UDim2.new(1, 0, 0, math.max(v.visibles(), 1) * STEP)
                        vista.CanvasSize = UDim2.new(0, 0, 0, #lista * STEP)
                        vista.CanvasPosition = Vector2.new(0, 0)
                        pintar()
                    end
                    listaOp.Visible = false
                    v.filtrar("")
                    return v
                end

                if cfg.Virtual ~= false and #opciones > UMBRAL_VIRTUAL then
                    virtual = crearVirtual()
                else
                    for i, opcion in ipairs(opciones) do
                        crearOpcion(opcion, i, elegir)
                    end
                end

                alternar = hacerExpandible(marco, ALTO_FILA, function()
                    local n = (virtual or conBusqueda) and opcionesVisiblesActuales() or #opciones
                    return ALTO_FILA + ALTO_BUSQUEDA + math.max(n, 1) * 32 + 4
                end)


                Utils.ReliableClick(cabecera, function()
                    local abierto = alternar()
                    if conBusqueda then
                        searchBox.Visible = abierto
                        if abierto then
                            searchBox.Text = ""
                            filtrarOpciones("")
                            if not SatUI.Capabilities.IsTouch then searchBox:CaptureFocus() end
                        else
                            searchBox:ReleaseFocus()
                        end
                    end
                end)

                local function conectarBuscador()
                    searchBox:GetPropertyChangedSignal("Text"):Connect(function()
                        filtrarOpciones(searchBox.Text)
                        Utils.Tween(marco, {
                            Size = UDim2.new(1, 0, 0,
                                ALTO_FILA + ALTO_BUSQUEDA +
                                math.max(opcionesVisiblesActuales(), 1) * 32 + 4
                            )
                        }, 0.1)
                    end)

                    -- Enter in the search box selecciona the first
                    -- coincidencia visible (the same that  resalta with
                    -- the Stroke in filtrarOpciones). FocusLost brings a
                    -- booleano indicando if  cerro the foco by Enter
                    -- specifically (and not by click outside, Tab, etc.)
                    searchBox.FocusLost:Connect(function(conEnter)
                        if conEnter and primeraCoincidencia then
                            elegir(primeraCoincidencia)
                        end
                    end)
                end
                if conBusqueda then conectarBuscador() end

                -- Get() retorna the value seleccionado real, not the text of display
                local function obtenerValor()
                    if multi then return clonarTabla(seleccion) end
                    for k, v in pairs(seleccion) do if v then return k end end
                    return nil
                end

                -- Reconstruye the rows of options from a new list,
                -- without recrear the frame/cabecera/searchBox. Designed for
                -- casos as the listado of profiles of Savemanager, where
                -- the options cambian after of creado the Dropdown
                -- (save/remove a profile). Not fires Callback nor
                -- touches Flags directly -- only redibuja and, if the
                -- selection current already not exists, the cleans.
                actualizarOpciones = function(nuevasOpciones)
                    nuevasOpciones = nuevasOpciones or {}
                    entradas = clonarTabla(nuevasOpciones)
                    local normalizadas, nuevaMeta = normalizarEntradas(nuevasOpciones)
                    local usarVirtual = virtual ~= nil
                        or (cfg.Virtual ~= false and #normalizadas > UMBRAL_VIRTUAL)
                    local reconstruir = usarVirtual or next(nuevaMeta) ~= nil or next(meta) ~= nil

                    -- Reutiliza everything it that already exists under the same
                    -- text of option (botonesOp already this indexado by
                    -- option, not by position -- is the key natural
                    -- for this) and only destroys/creates it that change.
                    local nuevasComoSet = {}
                    if not reconstruir then
                        for _, o in ipairs(normalizadas) do nuevasComoSet[o] = true end
                    end

                    for opcionVieja, btn in pairs(botonesOp) do
                        if not nuevasComoSet[opcionVieja] then
                            btn:Destroy()
                            botonesOp[opcionVieja] = nil
                            strokesOp[opcionVieja] = nil
                        end
                    end

                    opciones = normalizadas
                    meta = nuevaMeta
                    primeraCoincidencia = nil

                    if multi then
                        local limpio = {}
                        for _, o in ipairs(opciones) do
                            if seleccion[o] then limpio[o] = true end
                        end
                        seleccion = limpio
                        SatUI.Flags[flag] = clonarTabla(seleccion)
                    else
                        local actual = obtenerValor()
                        local existe = false
                        for _, o in ipairs(opciones) do
                            if o == actual then existe = true; break end
                        end
                        if not existe then
                            seleccion = {}
                            SatUI.Flags[flag] = nil
                        end
                    end

                    -- Segunda pasada: creates ONLY the options that not
                    -- existian, and in any case reordena LayoutOrder
                    -- of all (existentes and new) for that the
                    -- Uilistlayout the muestre in the orden pedido -- a
                    -- botonn reutilizado can necesitar moverse of
                    -- position although not there is that recrearlo.
                    for i, opcion in ipairs(opciones) do
                        if botonesOp[opcion] then
                            botonesOp[opcion].LayoutOrder = i
                        elseif not usarVirtual then
                            crearOpcion(opcion, i, elegir)
                        end
                    end

                    conBusqueda = #opciones > UMBRAL_BUSQUEDA
                    ALTO_BUSQUEDA = conBusqueda and 24 or 0
                    if conBusqueda and not searchBox then
                        crearBuscador()
                        conectarBuscador()
                    end
                    if searchBox then searchBox.Visible = false end
                    listaOp.Position = UDim2.new(0, 0, 0, ALTO_FILA + ALTO_BUSQUEDA)
                    listaOp.Size = UDim2.new(1, 0, 0, math.max(#opciones, 1) * 32)
                    if usarVirtual then
                        if virtual then virtual.filtrar("") else virtual = crearVirtual() end
                    end
                    actualizarLabel()
                end

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        if not esValorValidoDropdown(v) then
                            SatUI:_LogError("Dropdown.Set (invalid value)",
                                "flag '" .. tostring(flag) .. "' received " .. typeof(v) ..
                                (multi and " (se esperaba una tabla, Multi=true)" or " (not in the Options list)") .. ". Ignored.")
                            return
                        end
                        --  clona 'v' to the adoptarlo: if not, 'selection' would remain
                        -- apuntando to the SAME table that to it paso quien llamo to
                        -- Set(), and if that table  still usando/mutando outside
                        -- (e.g.. Savemanager reusando the same object decodificado
                        -- of JSON), the control cambiaria only, without pass by
                        -- none of its propias functions.
                        if multi then seleccion = clonarTabla(v) else seleccion = {[v] = true} end
                        refrescarVisual()
                        SatUI.Flags[flag] = multi and clonarTabla(seleccion) or v
                        -- Same as that in the demas controls: Savemanager
                        -- needs to be able pedir that  dispare the
                        -- Callback to the restore a saved.
                        if dispararCallback and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "Dropdown", multi and clonarTabla(seleccion) or v)
                        end
                    end,
                    Get = obtenerValor,
                    UpdateOptions = actualizarOpciones,
                    AddOption = agregarOpcion,
                    RemoveOption = eliminarOpcion,
                    ClearOptions = limpiarOpciones,
                    -- Copy of the list current of options (the script not can
                    -- mutar the list interna of the control).
                    GetOptions = function() return clonarTabla(opciones) end,
                }
                return {
                    Set = function(...)
                        local v = normalizarArgSet(...)
                        if not esValorValidoDropdown(v) then
                            SatUI:_LogError("Dropdown.Set (invalid value)",
                                "flag '" .. tostring(flag) .. "' received " .. typeof(v) ..
                                (multi and " (se esperaba una tabla, Multi=true)" or " (not in the Options list)") .. ". Ignored.")
                            return
                        end
                        if multi then
                            seleccion = clonarTabla(v)
                            refrescarVisual()
                            SatUI.Flags[flag] = clonarTabla(seleccion)
                            if cfg.Callback then
                                ejecutarConFallback(cfg.Callback, cfg.Text or "Dropdown", clonarTabla(seleccion))
                            end
                        else
                            elegir(v, true)
                        end
                    end,
                    Get = obtenerValor,
                    -- New API aditiva: allows refrescar the options of a
                    -- Dropdown already creado (e.g.. re-listar profiles saved)
                    -- without recrear the control nor break Set/Get existentes.
                    UpdateOptions = actualizarOpciones,
                    AddOption = agregarOpcion,
                    RemoveOption = eliminarOpcion,
                    ClearOptions = limpiarOpciones,
                    -- Copy of the list current of options (the script not can
                    -- mutar the list interna of the control).
                    GetOptions = function() return clonarTabla(opciones) end,
                }
            end

            -- 🌈 COLOR PICKER — selector of color with barras deslizantes R/G/B.
            function Section:ColorPicker(cfg)
                cfg = cfg or {}
                validarCallback("ColorPicker", cfg)
                local flag        = cfg.Flag or cfg.Text or ("Color_" .. tostring(math.random(1e5, 1e6)))
                local colorActual = cfg.Default or Color3.fromRGB(255, 255, 255)
                SatUI.Flags[flag] = colorActual

                local ALTO_FILA = 32
                local marco = Utils.Frame({
                    ParentRef = contenedor,
                    Size = UDim2.new(1, 0, 0, ALTO_FILA),
                    Color = Theme.Row, Order = siguienteOrden(), Truncate = true,
                })
                SatUI:Register(marco, "BackgroundColor3", "Row")

                local cabecera = Utils.BaseButton({ParentRef = marco, Size = UDim2.new(1, 0, 0, ALTO_FILA)})
                local muestra
                Utils.Hover(cabecera, marco, nil, nil, nil, function(entrando)
                    if not (SatUI.Options.MicroInteractions and muestra and muestra.Parent) then return end
                    local trazoMuestra = muestra:FindFirstChildOfClass("UIStroke")
                    if not trazoMuestra then return end
                    Utils.Tween(trazoMuestra, {Color = entrando and Theme.Accent or Theme.Border}, SatUI.Motion.Hover)
                end)
                Utils.Text({
                    ParentRef = marco, Text = cfg.Text or "Color",
                    Size = UDim2.new(1, cfg.Tooltip and -68 or -46, 0, ALTO_FILA),
                    Truncate = true,
                })
                muestra = Utils.Frame({
                    ParentRef = marco, Size = UDim2.new(0, 30, 0, 16),
                    Pos = UDim2.new(1, -36, 0, 5),
                    Color = colorActual, Radius = 4,
                    Edge = true, ColorBorde = Theme.Border, EdgeFade = 0.3,
                    ThemeEdgeKey = "Border",
                })
                if cfg.Tooltip then agregarTooltip(marco, UDim2.new(1, -68, 0, 6), cfg.Tooltip) end
                registrarBuscable(marco, cfg.Text or "Color", cfg.VisibleSi)

                -- Style: "RGB" (3 sliders + hex + muestras, as always) o "2D"
                -- (cuadrado saturacion/value + bar of matiz, and also hex and
                -- muestras). Without 'Style'  uses SatUI.Options.ColorPickerEstiloPredeterminado.
                local estilo = cfg.Style or SatUI.Options.ColorPickerEstiloPredeterminado or "RGB"
                if estilo ~= "RGB" and estilo ~= "2D" then
                    advertirDev("ColorPicker", cfg.Text, "Style '" .. tostring(estilo) .. "' no reconocido (usa \"RGB\" o \"2D\"). Used \"RGB\".")
                    estilo = "RGB"
                end
                local usar2D = (estilo == "2D")
                -- Altos of the rows visibles of the panel + 4px between rows:
                --  RGB: muestras 22 + 3 canales of 22 + hex 22 = 110 + 4*4 = 126
                --  2D : muestras 22 + cuadrado 100 + matiz 14 + hex 22 = 158 + 3*4 = 170
                local ALTO_PANEL = usar2D and 170 or 126

                local panel = Utils.Frame({
                    ParentRef = marco, Size = UDim2.new(1, -16, 0, ALTO_PANEL),
                    Pos = UDim2.new(0, 8, 0, ALTO_FILA + 2), Fade = 1,
                })
                local layoutPanel = Instance.new("UIListLayout")
                layoutPanel.Padding   = UDim.new(0, 4)
                layoutPanel.SortOrder = Enum.SortOrder.LayoutOrder
                layoutPanel.Parent    = panel

                local r = colorActual.R * 255
                local g = colorActual.G * 255
                local b = colorActual.B * 255
                local fijarVisualR, fijarVisualG, fijarVisualB

                local hexBox = nil

                -- OPTIMIZACION (same as that the Slider): cachea the last
                -- color ALREADY PROCESADO. With a bar more ancha that 255px
                -- can haber several eventos of drag that redondeen
                -- to the same value entero of canal; only  recalcula
                -- Flags/shows/Callback when the color realmente changes.
                local ultimoColorProcesado = colorActual

                local function aHex(c)
                    return string.format("#%02X%02X%02X",
                        math.floor(c.R * 255 + 0.5),
                        math.floor(c.G * 255 + 0.5),
                        math.floor(c.B * 255 + 0.5))
                end

                local function actualizarColor()
                    local nuevoColor = Color3.fromRGB(
                        math.clamp(math.floor(r + 0.5), 0, 255),
                        math.clamp(math.floor(g + 0.5), 0, 255),
                        math.clamp(math.floor(b + 0.5), 0, 255)
                    )
                    if nuevoColor == ultimoColorProcesado then return end
                    ultimoColorProcesado = nuevoColor
                    colorActual = nuevoColor
                    muestra.BackgroundColor3 = colorActual
                    if hexBox then hexBox.Text = aHex(colorActual) end
                    SatUI.Flags[flag] = colorActual
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "ColorPicker", colorActual)
                    end
                end

                local function canalRGB(nombre, orden, getV, setV)
                    local filaMini = Utils.Frame({
                        ParentRef = panel, Size = UDim2.new(1, 0, 0, 22),
                        Order = orden, Fade = 1,
                    })
                    -- In style 2D the canales keep existiendo (otros caminos
                    -- as the muestras o the hex the actualizan), but not  ven.
                    if usar2D then filaMini.Visible = false end
                    Utils.Text({
                        ParentRef = filaMini, Text = nombre,
                        Size = UDim2.new(0, 14, 1, 0),
                        Source = Enum.Font.GothamBold, Size = 10,
                    })
                    local _, _, fv = crearBarraArrastrable({
                        ParentRef = filaMini,
                        Size = UDim2.new(1, -18, 0, 6),
                        Pos = UDim2.new(0, 18, 0.5, -3),
                        Min = 0, Max = 255, Val = getV(),
                        OnChange = function(v) setV(v); actualizarColor() end,
                    })
                    return fv
                end

                fijarVisualR = canalRGB("R", 1, function() return r end, function(v) r = v end)
                fijarVisualG = canalRGB("G", 2, function() return g end, function(v) g = v end)
                fijarVisualB = canalRGB("B", 3, function() return b end, function(v) b = v end)

                local picker2D = nil
                if usar2D then
                    picker2D = crearColorPicker2D({
                        ParentRef = panel, BoxHeight = 100, HueHeight = 14,
                        BoxOrder = 1, HueOrder = 2,
                    })
                    picker2D.sincronizarDeColor3(colorActual)
                    picker2D.conectarOnCambio(function(c)
                        r, g, b = c.R * 255, c.G * 255, c.B * 255
                        actualizarColor()
                    end)
                end

                -- Palette of swatches: colors common in a click, without
                -- have that write hex o mover 3 sliders for llegar
                -- to red/green/azul/white/black pure. Order 0 for
                -- remain BEFORE of the canales RGB (orden 1-3) and of the
                -- hex (orden 4) inside of the same Uilistlayout.
                local COLORES_COMUNES = {
                    Color3.fromRGB(255, 0, 0),     Color3.fromRGB(0, 255, 0),
                    Color3.fromRGB(0, 120, 255),   Color3.fromRGB(255, 255, 0),
                    Color3.fromRGB(255, 0, 255),   Color3.fromRGB(0, 255, 255),
                    Color3.fromRGB(255, 255, 255), Color3.fromRGB(20, 20, 20),
                }
                -- Palette = { Color3, ... } (until 12) replaces to the colors common.
                if type(cfg.Palette) == "table" then
                    local propia = {}
                    for _, c in ipairs(cfg.Palette) do
                        if typeof(c) == "Color3" and #propia < 12 then table.insert(propia, c) end
                    end
                    if #propia > 0 then COLORES_COMUNES = propia end
                end
                local filaSwatches = Utils.Frame({
                    ParentRef = panel, Size = UDim2.new(1, 0, 0, 22),
                    Order = 0, Fade = 1,
                })
                local layoutSwatches = Instance.new("UIListLayout")
                layoutSwatches.FillDirection   = Enum.FillDirection.Horizontal
                layoutSwatches.Padding         = UDim.new(0, 4)
                layoutSwatches.SortOrder       = Enum.SortOrder.LayoutOrder
                layoutSwatches.Parent          = filaSwatches
                for i, colorSwatch in ipairs(COLORES_COMUNES) do
                    local swatch = Utils.BaseButton({
                        ParentRef = filaSwatches, Size = UDim2.new(0, 20, 0, 20),
                        Color = colorSwatch, Fade = 0, Radius = 4,
                        Order = i,
                    })
                    local strokeSwatch = Utils.Stroke(swatch, Theme.Border, 1, 0.4)
                    SatUI:Register(strokeSwatch, "Color", "Border")
                    -- Hitbox expanded (20px visual -> 34px efectivo). Child
                    -- of 'swatch', not hermano inside of 'filaSwatches' (that
                    -- has its own Uilistlayout horizontal, with 4px of
                    -- gap between swatches -- padding conservador by the
                    -- same razon that in RadioGroup/tabs).
                    local hitboxSwatch = Utils.ExpandedHitbox(swatch, 7)
                    Utils.ReliableClick(hitboxSwatch, function()
                        -- Same pattern that intentarAplicarHex: 
                        -- actualizan r/g/b,  refresca the visual of
                        -- the 3 sliders, and just there  applies.
                        r, g, b = colorSwatch.R * 255, colorSwatch.G * 255, colorSwatch.B * 255
                        fijarVisualR(r); fijarVisualG(g); fijarVisualB(b)
                        actualizarColor()
                        if picker2D then picker2D.sincronizarDeColor3(colorActual) end
                    end, swatch)
                end

                -- Row of Hex: write a color valido (with o without '#',
                -- 3 o 6 digitos) updates the 3 sliders RGB of a time.
                --  valida to the perder the foco (FocusLost), not in each
                -- key, for not interrumpir while the user still
                -- this escribiendo a value to medio completar.
                local filaHex = Utils.Frame({
                    ParentRef = panel, Size = UDim2.new(1, 0, 0, 22),
                    Order = 4, Fade = 1,
                })
                Utils.Text({
                    ParentRef = filaHex, Text = "Hex",
                    Size = UDim2.new(0, 28, 1, 0),
                    Source = Enum.Font.GothamBold, Size = 10,
                })
                hexBox = Instance.new("TextBox")
                hexBox.Size = UDim2.new(1, -32, 1, 0)
                hexBox.Position = UDim2.new(0, 32, 0, 0)
                hexBox.BackgroundColor3 = Theme.Input
                hexBox.BorderSizePixel = 0
                hexBox.Font = Enum.Font.Code
                hexBox.TextSize = 12
                hexBox.TextColor3 = Theme.Text
                hexBox.PlaceholderText = "#RRGGBB"
                hexBox.ClearTextOnFocus = false
                hexBox.Text = aHex(colorActual)
                hexBox.Parent = filaHex
                Utils.Corner(hexBox, 4)
                SatUI:Register(hexBox, "BackgroundColor3", "Input")
                SatUI:Register(hexBox, "TextColor3", "Text")
                Utils.FocusRing(hexBox)

                local function intentarAplicarHex(texto)
                    local limpio = texto:gsub("^#", ""):gsub("%s", "")
                    if #limpio == 3 then
                        -- Shape corta #RGB -> #RRGGBB (each digito  duplica)
                        limpio = limpio:sub(1,1):rep(2) .. limpio:sub(2,2):rep(2) .. limpio:sub(3,3):rep(2)
                    end
                    if #limpio ~= 6 or limpio:match("%X") then
                        -- Invalido:  restaura the hex of the color current,
                        -- without touch Flags/Callback nor marcar error --
                        -- is a typo of the user while writes, not
                        -- a fails of the script.
                        hexBox.Text = aHex(colorActual)
                        Utils.FlashFeedback(hexBox, false, Theme.Input)
                        return
                    end
                    local rr = tonumber(limpio:sub(1,2), 16)
                    local gg = tonumber(limpio:sub(3,4), 16)
                    local bb = tonumber(limpio:sub(5,6), 16)
                    r, g, b = rr, gg, bb
                    fijarVisualR(r); fijarVisualG(g); fijarVisualB(b)
                    actualizarColor()
                    if picker2D then picker2D.sincronizarDeColor3(colorActual) end
                    Utils.FlashFeedback(hexBox, true, Theme.Input)
                end

                hexBox.FocusLost:Connect(function()
                    intentarAplicarHex(hexBox.Text)
                end)

                local alternar = hacerExpandible(marco, ALTO_FILA, function() return ALTO_FILA + ALTO_PANEL + 4 end)
                Utils.ReliableClick(cabecera, function() alternar() end)

                -- Function interna of Set (without callback, for Savemanager)
                local function fijarColor(v)
                    if typeof(v) ~= "Color3" then
                        SatUI:_LogError("ColorPicker.Set (valor no es Color3)",
                            "flag '" .. tostring(flag) .. "' received " .. typeof(v) ..
                            " instead of Color3. Ignored.")
                        return false
                    end
                    colorActual = v
                    ultimoColorProcesado = v
                    r = v.R * 255; g = v.G * 255; b = v.B * 255
                    muestra.BackgroundColor3 = v
                    if hexBox then hexBox.Text = aHex(v) end
                    SatUI.Flags[flag] = v
                    fijarVisualR(r); fijarVisualG(g); fijarVisualB(b)
                    if picker2D then picker2D.sincronizarDeColor3(v) end
                    return true
                end

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback)
                        if fijarColor(v) and dispararCallback and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "ColorPicker", v)
                        end
                    end,
                    Get = function() return colorActual end,
                }
                return {
                    -- Publico: updates visual And fires callback.
                    -- Not reusa actualizarColor() here -- fijarColor()
                    -- already leaves ultimoColorProcesado = v, thus that
                    -- actualizarColor() always veia "nuevoColor ==
                    -- ultimoColorProcesado" and cortaba before of llegar
                    -- to the Callback. This Set fires the Callback
                    -- directly, without pass by that cache (that this
                    -- pensada for the drag in alive, not for a
                    -- Set external puntual).
                    Set = function(...)
                        local v = normalizarArgSet(...)
                        if fijarColor(v) and cfg.Callback then
                            ejecutarConFallback(cfg.Callback, cfg.Text or "ColorPicker", v)
                        end
                    end,
                    Get = function() return colorActual end,
                }
            end

            -- ⌨️ KEYBIND — asigna a key as atajo;  adapta only to gamepad o button touch according to the dispositivo.
            -- With cfg.Withmodifiers = true (new), also registers
            -- if Ctrl/Shift/Alt estaban presionados to the capturar the
            -- key -- 'value' happens of be a Enum.Keycode released to a
            -- table {Keycode=, Ctrl=, Shift=, Alt=}. Without that option, the
            -- behavior is identico to the of always (Keycode released).
            function Section:Keybind(cfg)
                cfg = cfg or {}
                validarCallback("Keybind", cfg)
                local flag     = cfg.Flag or cfg.Text or ("Keybind_" .. tostring(math.random(1e5, 1e6)))
                local conMods  = cfg.WithModifiers or false
                -- Mode of the key:
                --  "Press"  (default): Callback(key) each time that  presiona.
                --  "Hold":  Callback(true) to the press and Callback(false) to the release.
                --  "Toggle": Callback(bool) alternando in each pulsacion. The key
                --  assigned still being the value of the Flag ( saves as
                --  always); the state on/off lives in the flag apart
                --  "<Flag>_state", that NOT  saves in profiles.
                local modo = cfg.Modo or "Press"
                if modo ~= "Press" and modo ~= "Hold" and modo ~= "Toggle" then
                    advertirDev("Keybind", cfg.Text, "Modo '" .. tostring(modo) .. "' no reconocido (usa \"Press\", \"Hold\" o \"Toggle\"). Used \"Press\".")
                    modo = "Press"
                end
                local estadoToggle = false
                local sostenida = false -- Hold: the key this presionada NOW
                local flagEstado = flag .. "_estado"
                local defecto  = cfg.Default or (conMods and {KeyCode = Enum.KeyCode.Unknown} or Enum.KeyCode.Unknown)
                -- If conMods this active but Default vino as a
                -- Enum.Keycode released (cfg.Default = Enum.Keycode.F, without
                -- envolver in table), the 'or' of above not it agarra
                -- because a EnumItem already is truthy.  normaliza here for
                -- that 'value' always sea of the type that conMods wait.
                if conMods and typeof(defecto) ~= "table" then
                    defecto = {KeyCode = defecto, Ctrl = false, Shift = false, Alt = false}
                end
                local valor    = defecto
                local esperando = false
                local capturaId = 0 -- token: a temporizador old not must cancelar a captures new
                local conexionCaptura = nil
                -- Blindaje of the listener persistente: when the user acaba of
                -- asignar a key new (inside of the same event Inputbegan that
                -- closes the captures), the listener persistente NOT must disparar the
                -- Callback for that same tecleo. This works because the listener
                -- persistente  conecta BEFORE that the connection of captures (FIFO of
                -- Roblox), thus that always ve 'esperando = true' still. But that
                -- dependencia of orden of connection is invisible: if a refactor
                -- futuro moviera the creacion of the listener persistente after of
                -- some :Connect of captures, the doble disparo would appear without aviso.
                -- This flag closes that agujero without depend of the orden.
                local _asignadaEnEsteFrame = false
                SatUI.Flags[flag] = valor
                if modo == "Toggle" then
                    _flagsNoPersistir[flagEstado] = true
                    SatUI.Flags[flagEstado] = false
                end

                --  anota in the log global of Keybinds (see
                -- '_keybindsRegistrados' above) for to be able detectar
                -- if in some moment other Keybind ends usando the
                -- same combinacion of key.
                local entryConflicto = { flag = flag, texto = cfg.Text or "Keybind" }
                entryConflicto.GetValor = function() return valor end
                table.insert(_keybindsRegistrados, entryConflicto)

                -- Text of a modificador+key: "Ctrl+Shift+F". If not
                -- there is modificadores activos, is identico to the mode simple.
                local function textoTecla(v)
                    if not conMods then
                        return (v == Enum.KeyCode.Unknown) and "Ninguna" or v.Name
                    end
                    -- Defensivo: if by some reason 'v' arrives as a
                    -- Enum.Keycode released in time of the table esperada
                    -- (Set() external, some other point of input), 
                    -- envuelve in time of intentar indexar .Keycode over
                    -- a EnumItem and break with error.
                    if typeof(v) ~= "table" then
                        v = {KeyCode = v, Ctrl = false, Shift = false, Alt = false}
                    end
                    if not v or v.KeyCode == Enum.KeyCode.Unknown then return "Ninguna" end
                    local partes = {}
                    if v.Ctrl then table.insert(partes, "Ctrl") end
                    if v.Shift then table.insert(partes, "Shift") end
                    if v.Alt then table.insert(partes, "Alt") end
                    table.insert(partes, v.KeyCode.Name)
                    return table.concat(partes, "+")
                end

                local sufijoModo = (modo ~= "Press") and ("  [" .. modo .. "]") or ""
                local fila, lblTeclaLabel = crearCabecera(32, (cfg.Text or "Key") .. sufijoModo, 1, -72)
                agregarTooltipTexto(fila, (cfg.Text or "Key") .. sufijoModo, cfg.Tooltip, lblTeclaLabel)
                registrarBuscable(fila, cfg.Text or "Key", cfg.VisibleSi)

                -- Without keyboard fisico/bluetooth (movil touch pure), esperar
                -- to that llegue a key not has sense: never goes to pass.
                -- If in change there is a GAMEPAD conectado (control Bluetooth),
                --  can capturar a button of the control — more fiel to it that
                -- the developer pidio (a key/button that dispare something)
                -- that forzar directly the mode "button of accion". Only
                -- if not there is NOR keyboard NOR gamepad, the button  convierte in
                -- accion directa (equivalente to "press" the key
                -- assigned with a tap).
                local sinTeclado = not SatUI.Capabilities.Keyboard
                local conGamepad = sinTeclado and (UserInputService.GamepadEnabled or SatUI.Capabilities.Gamepad)
                local soloAccionDirecta = sinTeclado and not conGamepad

                local btnTecla = Utils.BaseButton({
                    ParentRef = fila, Size = UDim2.new(0, 60, 0, 18),
                    Pos = UDim2.new(1, -66, 0.5, -9),
                    Color = Theme.Input, Fade = 0, Radius = 4,
                })
                SatUI:Register(btnTecla, "BackgroundColor3", "Input")
                Utils.Hover(btnTecla, btnTecla, 0.12)
                local lblTecla = Utils.Text({
                    ParentRef = btnTecla, Text = soloAccionDirecta and "▶ Usar" or textoTecla(valor),
                    Alignment = Enum.TextXAlignment.Center,
                    Color = Theme.Highlight, Size = 10,
                })
                SatUI:Register(lblTecla, "TextColor3", "Highlight")

                local function esTeclaValida(tecla)
                    if typeof(tecla) == "EnumItem" then return true end
                    if type(tecla) == "table" and typeof(tecla.KeyCode) == "EnumItem" then return true end
                    return false
                end

                local function dispararCallbackKeybind(arg)
                    if cfg.Callback then
                        ejecutarConFallback(cfg.Callback, cfg.Text or "Keybind", arg)
                    end
                end

                -- It that happens to the ACTIVAR the key (in the game o, in touch pure,
                -- with a tap), according to the mode.
                local function accionPresionar()
                    if modo == "Toggle" then
                        estadoToggle = not estadoToggle
                        SatUI.Flags[flagEstado] = estadoToggle
                        dispararCallbackKeybind(estadoToggle)
                    elseif modo == "Hold" then
                        sostenida = true
                        dispararCallbackKeybind(true)
                    else
                        dispararCallbackKeybind(valor)
                    end
                end

                -- Only Hold: to the release. If the key never llego to registrarse as
                -- presionada (p. e.g..  escribia in a Textbox) not manda a false
                -- released.
                local function accionSoltar()
                    if modo == "Hold" and sostenida then
                        sostenida = false
                        dispararCallbackKeybind(false)
                    end
                end

                -- Only in mode Toggle the control devuelto exposes the state on/off.
                local function agregarEstadoKeybind(objeto)
                    if modo == "Toggle" then
                        objeto.GetEstado = function() return estadoToggle end
                        objeto.SetEstado = function(...)
                            local v = normalizarArgSet(...)
                            if type(v) ~= "boolean" then
                                SatUI:_LogError("Keybind.SetEstado", "expected boolean, got " .. typeof(v))
                                return
                            end
                            estadoToggle = v
                            SatUI.Flags[flagEstado] = v
                            dispararCallbackKeybind(v)
                        end
                    end
                    return objeto
                end

                local function actualizarTecla(tecla, disparar)
                    if not esTeclaValida(tecla) then
                        SatUI:_LogError("Keybind.Set (invalid value)",
                            "flag '" .. tostring(flag) .. "' received " .. typeof(tecla) ..
                            " en vez de Enum.KeyCode" .. (conMods and " o tabla {KeyCode,...}" or "") .. ". Ignored.")
                        return
                    end
                    -- If  reasigna the key while was sostenida,  suelta primero.
                    accionSoltar()
                    valor = tecla
                    SatUI.Flags[flag] = tecla
                    if not soloAccionDirecta then lblTecla.Text = textoTecla(tecla) end
                    -- Only in mode Press the Callback receives the key. In Hold/Toggle the
                    -- Callback habla of STATE (bool): restore o asignar a key not
                    -- must llamarlo with a key.
                    if disparar and modo == "Press" then
                        dispararCallbackKeybind(tecla)
                    end
                end

                -- Listener persistente of the key assigned. 'Section:Keybind'
                -- fires the Callback ONLY when the user presiona the
                -- key assigned in the game, not when the asigna. The Callback
                -- tampoco  fires to the reasignar the key (although the new
                -- key coincida with the vieja). Thus a Callback type
                -- "toggle" not starts alternado barely  asigna the key,
                -- before of that the user the presione a time in the game.
                --
                -- Without this listener, press the key assigned in the game
                -- not toward absolutamente nothing -- the developer tenia that
                -- armar its own UserInputService.Inputbegan apart,
                -- comparando against SatUI.Flags[suFlag], if queria that the
                -- key realmente disparara something of shape repetida.
                --
                -- This listener remains alive while the window viva ( registers with
                -- RegisterConnection, thus the cleanup automatic it disconnects to the
                -- destroy the window o re-ejecutar the script), and fires the Callback
                -- each time that the user presiona the combination assigned.
                --
                -- Detalles importantes:
                --  * 'esperando' (during a captures new) bloquea this listener,
                --  for not disparar the Callback two times if the user presiona
                --  just the key that already was assigned while the reasigna.
                --  * '_asignadaEnEsteFrame' closes the same agujero without depend of the
                --  orden of connection between this listener and the of captures (see
                --  comment together to its declaracion, more above).
                --  * 'procesado'  respeta -- if the user is escribiendo in a
                --  Textbox (chat, a Input of the own interface, etc.), Roblox
                --  marks the input as procesado and NOT  fires the atajo.
                --  * In mode Withmodifiers,  exige match exact of Ctrl/Shift/Alt
                --  in the moment of the Inputbegan. In mode simple, the modificadores
                --  ignoran (a key "F" fires always, with o without Ctrl).
                local function crearListenerTeclaPersistente()
                    SatUI:RegisterConnection(
                        UserInputService.InputBegan:Connect(function(input, procesado)
                            if procesado then return end
                            if esperando then return end
                            if _asignadaEnEsteFrame then return end

                            local k, c, s, a = _descomponerTecla(valor)
                            if k == Enum.KeyCode.Unknown then return end
                            if input.KeyCode ~= k then return end

                            if conMods then
                                local ctrlAhora  = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
                                    or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
                                local shiftAhora = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
                                    or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
                                local altAhora   = UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt)
                                    or UserInputService:IsKeyDown(Enum.KeyCode.RightAlt)
                                if ctrlAhora ~= c or shiftAhora ~= s or altAhora ~= a then
                                    return
                                end
                            end

                            accionPresionar()
                        end)
                    )

                    -- Hold needs saber when  suelta the key. In Press and
                    -- Toggle not  registers this connection for not gastar listeners.
                    if modo == "Hold" then
                        SatUI:RegisterConnection(
                            UserInputService.InputEnded:Connect(function(input)
                                if not sostenida then return end
                                local k = _descomponerTecla(valor)
                                if input.KeyCode == k then accionSoltar() end
                            end)
                        )
                    end
                end

                if soloAccionDirecta then
                    -- Button of accion directa: each tap "presiona" the
                    -- key assigned (o the that there is by default), without
                    -- necesidad of capturar no input of keyboard.
                    local function destellarBoton()
                        Utils.Tween(btnTecla, {BackgroundColor3 = Theme.Accent}, SatUI.Motion.FlashIn)
                        task.delay(0.12, function()
                            if btnTecla and btnTecla.Parent then
                                Utils.Tween(btnTecla, {BackgroundColor3 = Theme.Input}, SatUI.Motion.Expand)
                            end
                        end)
                    end

                    if modo == "Hold" then
                        -- In touch pure "keep" = keep the finger over the button:
                        -- Callback(true) to the touch and Callback(false) to the release.
                        local function esToque(input)
                            return input.UserInputType == Enum.UserInputType.Touch
                                or input.UserInputType == Enum.UserInputType.MouseButton1
                        end
                        SatUI:RegisterConnection(btnTecla.InputBegan:Connect(function(input)
                            if not esToque(input) then return end
                            Utils.Tween(btnTecla, {BackgroundColor3 = Theme.Accent}, SatUI.Motion.FlashIn)
                            accionPresionar()
                        end))
                        SatUI:RegisterConnection(btnTecla.InputEnded:Connect(function(input)
                            if not esToque(input) then return end
                            Utils.Tween(btnTecla, {BackgroundColor3 = Theme.Input}, SatUI.Motion.Expand)
                            accionSoltar()
                        end))
                    else
                        Utils.ReliableClick(btnTecla, function()
                            destellarBoton()
                            accionPresionar()
                        end)
                    end

                    -- Keep presionado: in touch pure not  can escuchar
                    -- a key of keyboard, but IF  can rotar between a
                    -- set short of keys common for that the key assigned
                    --  can change without depend of a keyboard fisico.
                    local teclasComunesTactil = {
                        Enum.KeyCode.E, Enum.KeyCode.F, Enum.KeyCode.Q,
                        Enum.KeyCode.R, Enum.KeyCode.T, Enum.KeyCode.G,
                    }
                    local conexionLongPress
                    local okLP, resultLP = pcall(function()
                        if modo == "Hold" then return nil end -- keep = accion, not rotar key
                        return UserInputService.TouchLongPress:Connect(function(touchPositions, state)
                            if state ~= Enum.UserInputState.Begin then return end
                            local pos = touchPositions[1]
                            if not pos then return end
                            local absPos, absSize = btnTecla.AbsolutePosition, btnTecla.AbsoluteSize
                            if pos.X < absPos.X or pos.X > absPos.X + absSize.X
                                or pos.Y < absPos.Y or pos.Y > absPos.Y + absSize.Y then
                                return
                            end
                            local idxActual = table.find(teclasComunesTactil, valor)
                            local siguiente = teclasComunesTactil[(idxActual or 0) % #teclasComunesTactil + 1]
                            -- If conMods this active, 'value' is a
                            -- table {Keycode,...} -- table.find never
                            -- the goes to matchear against the list of
                            -- Enum.Keycode sueltos (starts always
                            -- from the primero, it which is aceptable),
                            -- but the siguiente value asignado must
                            -- keep the SAME type that 'value' already
                            -- has, for not mezclar table/EnumItem
                            -- between a asignacion and the siguiente.
                            local nuevoValor = conMods
                                and {KeyCode = siguiente, Ctrl = false, Shift = false, Alt = false}
                                or siguiente
                            _revisarConflictoKeybind(entryConflicto, nuevoValor)
                            actualizarTecla(nuevoValor, false)
                            pcall(function()
                                SatUI:Notify({ Title = "⌨️ Key asignada", Text = tostring(siguiente.Name), Duration = 1.5 })
                            end)
                        end)
                    end)
                    if okLP and resultLP then
                        conexionLongPress = resultLP
                        SatUI:RegisterConnection(conexionLongPress)
                    end
                    -- If TouchLongPress not this disponible in this
                    -- ejecutor, the button still funcionando same as for
                    -- "press" the key assigned (MouseButton1Click
                    -- of above) -- only  pierde the posibilidad of
                    -- rotar between keys common with a tap largo.

                    SatUI.Elements[flag] = {
                        Set = function(v, dispararCallback) actualizarTecla(v, dispararCallback or false) end,
                        Get = function() return valor end,
                    }
                    return agregarEstadoKeybind({
                        Set = function(...) actualizarTecla(normalizarArgSet(...), true) end,
                        Get = function() return valor end,
                    })
                end

                if conGamepad then
                    -- Captures a button of gamepad (ButtonA, DPadUp, etc.)
                    -- in time of a key of keyboard. Same logic of
                    -- "esperando" that the mode keyboard, only that escucha
                    -- any UserInputType that empiece with "Gamepad".
                    Utils.ReliableClick(btnTecla, function()
                        if esperando then return end
                        esperando = true
                        capturaId = capturaId + 1
                        local miCaptura = capturaId
                        lblTecla.Text = "..."
                        btnTecla.BackgroundColor3 = Theme.Accent

                        conexionCaptura = UserInputService.InputBegan:Connect(function(input, procesado)
                            if procesado or not esperando then return end
                            if input.UserInputType.Name:sub(1, 7) == "Gamepad"
                            and input.KeyCode ~= Enum.KeyCode.Unknown then
                                esperando = false
                                btnTecla.BackgroundColor3 = Theme.Input
                                if conexionCaptura then
                                    conexionCaptura:Disconnect()
                                    conexionCaptura = nil
                                end
                                _revisarConflictoKeybind(entryConflicto, input.KeyCode)
                                _asignadaEnEsteFrame = true
                                task.defer(function() _asignadaEnEsteFrame = false end)
                                actualizarTecla(input.KeyCode, false)
                            end
                        end)
                        SatUI:RegisterConnection(conexionCaptura)

                        task.delay(5, function()
                            if esperando and capturaId == miCaptura then
                                esperando = false
                                lblTecla.Text = textoTecla(valor)
                                btnTecla.BackgroundColor3 = Theme.Input
                                if conexionCaptura then
                                    conexionCaptura:Disconnect()
                                    conexionCaptura = nil
                                end
                            end
                        end)
                    end)

                    crearListenerTeclaPersistente()

                    SatUI.Elements[flag] = {
                        Set = function(v, dispararCallback) actualizarTecla(v, dispararCallback or false) end,
                        Get = function() return valor end,
                    }
                    return agregarEstadoKeybind({
                        Set = function(...) actualizarTecla(normalizarArgSet(...), true) end,
                        Get = function() return valor end,
                    })
                end


                Utils.ReliableClick(btnTecla, function()
                    if esperando then return end
                    esperando = true
                    capturaId = capturaId + 1
                    local miCaptura = capturaId
                    lblTecla.Text = "..."
                    btnTecla.BackgroundColor3 = Theme.Accent

                    conexionCaptura = UserInputService.InputBegan:Connect(function(input, procesado)
                        if procesado or not esperando then return end
                        if input.UserInputType == Enum.UserInputType.Keyboard
                        and input.KeyCode ~= Enum.KeyCode.Unknown then
                            -- In mode Withmodifiers, a key that IS
                            -- in if same a modificador (Ctrl/Shift/Alt
                            -- solos) not counts as the key main --
                            --  still esperando to that llegue the key
                            -- real while those modificadores keep
                            -- presionados.
                            local esSoloModificador = conMods and (
                                input.KeyCode == Enum.KeyCode.LeftControl or input.KeyCode == Enum.KeyCode.RightControl or
                                input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift or
                                input.KeyCode == Enum.KeyCode.LeftAlt or input.KeyCode == Enum.KeyCode.RightAlt
                            )
                            if esSoloModificador then return end

                            esperando = false
                            btnTecla.BackgroundColor3 = Theme.Input
                            if conexionCaptura then
                                conexionCaptura:Disconnect()
                                conexionCaptura = nil
                            end

                            local nuevoValor
                            if conMods then
                                nuevoValor = {
                                    KeyCode = input.KeyCode,
                                    Ctrl  = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl),
                                    Shift = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift),
                                    Alt   = UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt) or UserInputService:IsKeyDown(Enum.KeyCode.RightAlt),
                                }
                            else
                                nuevoValor = input.KeyCode
                            end
                            _revisarConflictoKeybind(entryConflicto, nuevoValor)
                            _asignadaEnEsteFrame = true
                            task.defer(function() _asignadaEnEsteFrame = false end)
                            actualizarTecla(nuevoValor, false)
                        end
                    end)
                    SatUI:RegisterConnection(conexionCaptura)

                    task.delay(5, function()
                        if esperando and capturaId == miCaptura then
                            esperando = false
                            lblTecla.Text = textoTecla(valor)
                            btnTecla.BackgroundColor3 = Theme.Input
                            if conexionCaptura then
                                conexionCaptura:Disconnect()
                                conexionCaptura = nil
                            end
                        end
                    end)
                end)

                crearListenerTeclaPersistente()

                SatUI.Elements[flag] = {
                    Set = function(v, dispararCallback) actualizarTecla(v, dispararCallback or false) end,
                    Get = function() return valor end,
                }
                return agregarEstadoKeybind({
                    Set = function(...) actualizarTecla(normalizarArgSet(...), true) end,
                    Get = function() return valor end,
                })
            end

            local TIPOS_SCHEMA = CONTROLES.Esquema

            function Section:Build(lista)
                local resultado = {}
                if type(lista) ~= "table" then
                    advertirDev("Build", nil, "se esperaba una lista de controles.")
                    return resultado
                end
                for i, def in ipairs(lista) do
                    if type(def) ~= "table" then
                        advertirDev("Build", nil, "the position " .. i .. " no es una tabla.")
                    else
                        local cfgControl = clonarTabla(def)
                        local nombreControl = cfgControl.Control
                        cfgControl.Control = nil
                        if nombreControl == nil and TIPOS_SCHEMA[cfgControl.Kind] then
                            nombreControl = cfgControl.Kind
                            cfgControl.Kind = nil
                        end
                        if not (nombreControl and TIPOS_SCHEMA[nombreControl] and type(Section[nombreControl]) == "function") then
                            advertirDev("Build", def.Text, "unknown type at position " .. i .. ": " .. tostring(nombreControl))
                        else
                            local elemento = Section[nombreControl](Section, cfgControl)
                            resultado[i] = elemento
                            if cfgControl.Flag ~= nil then resultado[cfgControl.Flag] = elemento end
                        end
                    end
                end
                return resultado
            end

            for _, nombreControl in ipairs(CONTROLES.Bloqueables) do
                Utils.WrapLockableControl(Section, contenedor, nombreControl)
            end

            for _, nombreControl in ipairs(CONTROLES.InMini) do
                Utils.WrapVisibleInMini(Section, contenedor, nombreControl)
            end

            if SatUI._layoutCompacto and cfg.VisibleInMini == false then
                registrarVisibilidadCondicional(marco, function() return not SatUI._modoMini end)
            end

            return Section
        end

        -- Input of the tab: only fade (without Uiscale: escalar the button
        -- re-mediria its textos truncables in each frame and can desplazar
        -- to the tabs vecinas inside of the Uilistlayout).
        if ventanaRevelada then
            Utils.MergeInput(botonLat, SatUI.Motion.Expand, true)
            Utils.MergeInput(botonHoriz, SatUI.Motion.Expand, true)
        end
        return Tab
    end

    -- ── TAB BUILTIN ────────────────────────────────────
    -- Cinco modules: System, Appearance, Configuration, Profiles e History.
    -- By default the tab the brings all. BuiltinTab = { Modulos = {...} }
    -- elige which; AddBuiltinModule(tab, name) coloca one in any
    -- tab, in any moment. A module only  creates a time by window.
    local NOMBRE_GUARDADO_UI_PREINSTALADA = "preinstalada"
    local ORDEN_MODULOS_PREINSTALADOS = { "System", "Appearance", "Configuracion", "Profiles", "Historial", "Support" }
    local constructoresPreinstalados = {}
    local modulosPreinstaladosCreados = {}

    -- ── Module: Support ──
    constructoresPreinstalados.Support = function(destino)
        if config.Support == false then return end
        local sec = destino:CreateSection("Support")
        local estado = sec:Paragraph({ Title = "Estado", Content = SatUI:ReportState() })
        sec:Button({ Text = "Reportar un problema", Callback = function() SatUI:ReportIssue("Error") end })
        sec:Button({ Text = "Enviar una sugerencia", Callback = function() SatUI:ReportIssue("Sugerencia") end })
        sec:Button({ Text = "Ver mis reportes", Callback = function() SatUI:MyReports() end })
        sec:Button({ Text = "How it works and what is sent", Callback = function() SatUI:SupportInfo() end })
        SatUI:RegisterThread(task.spawn(function()
            while estado.Inst and estado.Inst.Parent do
                estado.Set(SatUI:ReportState())
                task.wait(1)
            end
        end))
    end

    -- ── Module: System ──
    constructoresPreinstalados.System = function(destino)
        local iconosPropios = SatUI.Options.CustomIcons == true
        -- ── Section: Information ────────────────────────────────
        local secInfo = destino:CreateSection(iconosPropios and "@info System" or "System")

        -- Estados (performance, salud, functions soportadas): in the style
        -- clasico llevan a emoji of color as always; in the modern, a
        -- point "●" and the value entero pintado of the color of the state, without
        -- emojis (that cambian of shape according to the ejecutor).
        local moderno = SatUI._estiloModerno == true
        local CLAVE_TEMA_ESTADO = { ok = "Achieved", aviso = "Notice", critico = "Danger" }
        local COLOR_ESTADO = setmetatable({
            espera = Color3.fromRGB(150, 154, 163),
        }, { __index = function(_, nivel)
            local clave = CLAVE_TEMA_ESTADO[nivel]
            return clave and Theme[clave] or nil
        end })
        local EMOJI_ESTADO = { ok = "🟢", aviso = "🟡", critico = "🔴", espera = "⚪" }

        secInfo:Label({ Text = "Executor", Flag = "sys_exec", Val = detectarEjecutor(),
            Tooltip = "Name of the detected executor. 'Unknown' usually means an uncommon executor or Roblox Studio." })
        secInfo:Label({ Text = "SatUI Version",  Flag = "sys_version", Val = SatUI.Version })
        secInfo:Label({ Text = "Creado por",      Flag = "sys_creditos", Val = "@alanbeikersFFXD" })
        secInfo:Label({
            Text = "Rendimiento", Flag = "sys_rendimiento", Val = "–",
            Tooltip = "FPS, frame time and general status. Green = 50 FPS or more, yellow = 30 or more, red = less than 30.",
        })
        secInfo:Label({
            Text = moderno and "Salud de la interfaz" or "💚 Salud de la interfaz",
            Flag = "sys_health",
            Val = moderno and "● Calculando..." or "🟢 Calculando...",
            Tooltip = "Evalua objetos de la UI, conexiones registradas y FPS. Green = bien, Yellow = atencion, Red = problema.",
        })

        -- Memory: NOT all the executors exponen Stats correctly
        -- (some the bloquean, otros devuelven 0 always).  prueba
        -- a time with pcall; if fails o gives 0, directly not  creates
        -- the label -- mejor omitirlo that show a dato falso.
        local statsOk, statsService = pcall(function() return game:GetService("Stats") end)
        local lblMemoria
        if statsOk and statsService then
            local okMem, memInicial = pcall(function()
                return statsService:GetTotalMemoryUsageMb()
            end)
            if okMem and type(memInicial) == "number" and memInicial > 0 then
                -- "~" and the aclaracion in the Tooltip dejan claro that is
                -- a aproximado of the proceso complete of the cliente (not
                -- only of this script), not a medicion exacta.
                lblMemoria = secInfo:Label({
                    Text = "Memoria (aprox.)", Flag = "sys_memoria", Val = "–",
                    Tooltip = "Uso de memoria aproximado de todo el cliente de Roblox, no solo de este script. Puede variar segun el ejecutor. «Lua» es el heap de los scripts: si crece sin parar, algo se acumula.",
                })
            end
        end

        -- Counter of FPS via RunService.Heartbeat, registrado with
        -- RegisterConnection same as that any other connection -- 
        -- cleans only together with the rest of the window.
        local ultimo, frames = os.clock(), 0
        local inicioSalud = os.clock()
        -- Baseline of objetos/connections tomado 5s after of open
        -- the window (a time that all the tabs, buttons, tooltips,
        -- etc. already terminaron of be created). Comparar CRECIMIENTO from
        -- there is mucho more fiable that a number absoluto: a UI with
        -- many tabs starts with cientos of connections without that that
        -- sea a problem; it that if delata a fuga is that that
        -- number siga subiendo with the time without reason.
        local baseline = nil
        local ultimoViewport = nil
        SatUI:RegisterConnection(RunService.Heartbeat:Connect(function()
            frames = frames + 1
            local ahora = os.clock()
            if ahora - ultimo >= 1 then
                local intervalo = ahora - ultimo

                -- Reference of salud: ALWAYS to the 5s, mire o not the tab.
                -- (If dependiera of that the tab this open,  tomaria the
                -- first time that the abras -- quiza minutos after -- and not
                -- detectaria the crecimiento from the inicio.)
                if not baseline and (ahora - inicioSalud) >= 5 then
                    local instanciaActiva = _G.SatUI_ActiveInstance
                    baseline = {
                        objetos = _contadorInstanciasUI,
                        conexiones = (instanciaActiva and instanciaActiva.Connections and #instanciaActiva.Connections) or 0,
                    }
                end

                -- If nadie it this viendo (other tab open, o the window
                -- hides/minimizada) not  writes no label nor  consulta
                -- the memory. The counter of frames still running (is almost
                -- gratis) and  reinicia, thus the FPS of the first lectura to the
                -- return is correct.
                if not (ventanaAbierta and destino.Page2.Visible) then
                    frames, ultimo = 0, ahora
                    return
                end

                local fps = math.round(frames / intervalo)
                local frameTimeMs = math.round((intervalo / frames) * 1000 * 10) / 10

                local elemRend = SatUI.Elements["sys_rendimiento"]
                if elemRend then
                    local nivelFps = (fps >= 50 and "ok") or (fps >= 30 and "aviso") or "critico"
                    if moderno then
                        elemRend.Set("● " .. fps .. " FPS · " .. frameTimeMs .. " ms")
                        elemRend.SetColor(COLOR_ESTADO[nivelFps])
                    else
                        elemRend.Set(fps .. " FPS · " .. frameTimeMs .. " ms · " .. EMOJI_ESTADO[nivelFps])
                    end
                end

                local elemVp = SatUI.Elements["diag_viewport"]
                if elemVp then
                    local vp = SatUI.Capabilities.ViewportSize
                    local textoVp = math.floor(vp.X) .. " x " .. math.floor(vp.Y)
                    if textoVp ~= ultimoViewport then
                        ultimoViewport = textoVp
                        elemVp.Set(textoVp)
                    end
                end

                if lblMemoria then
                    local okMem, memMb = pcall(function()
                        return statsService:GetTotalMemoryUsageMb()
                    end)
                    local elemMem = SatUI.Elements["sys_memoria"]
                    if okMem and elemMem then
                        local okLuaMem, kbLuaMem = pcall(collectgarbage, "count")
                        local sufijoLua = (okLuaMem and type(kbLuaMem) == "number")
                            and (" · Lua " .. string.format("%.1f", kbLuaMem / 1024) .. " MB") or ""
                        elemMem.Set("~" .. math.round(memMb) .. " MB" .. sufijoLua)
                    end
                end

                -- Indicador of salud: CRECIMIENTO of objetos/connections
                -- from the baseline (not the value absoluto, that varia
                -- mucho according to cuantos tabs/buttons has each UI) +
                -- the FPS that already  calculo above.
                local elemSalud = SatUI.Elements["sys_health"]
                if elemSalud then
                    --  reads the counter of instances in time real,
                    -- without recorrer the arbol of the GUI.
                    local objCount = _contadorInstanciasUI

                    local conexiones = 0
                    local instancia = _G.SatUI_ActiveInstance
                    if instancia and instancia.Connections then
                        conexiones = #instancia.Connections
                    end

                    if not baseline and (ahora - inicioSalud) >= 5 then
                        baseline = { objetos = objCount, conexiones = conexiones }
                    end

                    local problemas = {}
                    local nivel = "ok"

                    if not baseline then
                        nivel = "espera"
                    else
                        local crecObj = objCount - baseline.objetos
                        local crecCon = conexiones - baseline.conexiones

                        if crecObj > 1500 then
                            nivel = "critico"
                            table.insert(problemas, "+" .. crecObj .. " objetos desde el inicio")
                        elseif crecObj > 600 then
                            nivel = "aviso"
                        end

                        if crecCon > 100 then
                            nivel = "critico"
                            table.insert(problemas, "+" .. crecCon .. " conexiones desde el inicio")
                        elseif crecCon > 50 and nivel == "ok" then
                            nivel = "aviso"
                        end
                    end

                    if fps < 20 then
                        nivel = "critico"
                        table.insert(problemas, "FPS " .. fps)
                    elseif fps < 30 and nivel == "ok" then
                        nivel = "aviso"
                    end

                    local nombreEstado = (nivel == "espera" and "Calculando...")
                        or (nivel == "ok" and "Excelente") or (nivel == "aviso" and "Attention") or "Critical"
                    local texto = (moderno and "●" or EMOJI_ESTADO[nivel]) .. " " .. nombreEstado
                    if #problemas > 0 then
                        texto = texto .. " (" .. table.concat(problemas, ", ") .. ")"
                    end
                    elemSalud.Set(texto)
                    if moderno then elemSalud.SetColor(COLOR_ESTADO[nivel]) end
                end

                frames, ultimo = 0, ahora
            end
        end))

        -- ── Section: Diagnostic of the environment ─────────────────────
        -- A alone section that agrupa: where runs, that soporta and that
        -- advertencias there is.  recalcula in each CreateWindow (not each
        -- frame): the environment not changes in caliente salvo the viewport,
        -- and that already it maneja the listener in alive of Capabilities.
        local secDiag = secInfo

        local C = SatUI.Capabilities

        -- Environment: descripcion corta and legible.  arma with the
        -- piezas disponibles for that  lea as a alone frase.
        local function descripcionEntorno()
            local partes = { C.Kind }
            if C.Platform then table.insert(partes, C:NombrePlataforma()) end
            local input
            if C.IsTouchOnly then input = "Touch only"
            elseif C.HasMouse and C.Keyboard then input = "Mouse + Keyboard"
            elseif C.HasTouch then input = "Touch + Other"
            elseif C.Gamepad then input = "Gamepad"
            else input = "Sin input detectado" end
            table.insert(partes, input)
            return table.concat(partes, " · ")
        end

        secDiag:Label({
            Text = "Environment",
            Flag  = "diag_entorno",
            Val = descripcionEntorno(),
            Tooltip = "Detected device kind, system platform and main input method. If the classification is wrong, you can force it with SatUI:ForceType().",
        })

        secDiag:Label({
            Text = "Viewport",
            Flag  = "diag_viewport",
            Val = (function()
                local v = C.ViewportSize
                return math.floor(v.X) .. " x " .. math.floor(v.Y)
            end)(),
            Tooltip = "Current logical camera resolution. Updates live if you rotate the screen or resize the window.",
        })

        -- Conteo of features soportadas with flag light
        local totalFeatures, soportadasFeatures = 0, 0
        local listaAdvertencias = {}
        for _, f in ipairs(SatUI.Features) do
            totalFeatures = totalFeatures + 1
            local r = SatUI:VerifySupport(f.nombre)
            if r.ok then
                soportadasFeatures = soportadasFeatures + 1
            elseif f.nivel ~= "requerido" then
                table.insert(listaAdvertencias, {
                    nivel = f.nivel, nombre = f.nombre, mensaje = r.mensaje or "",
                })
            end
        end

        local nivelFeatures
        if soportadasFeatures == totalFeatures then nivelFeatures = "ok"
        elseif soportadasFeatures >= totalFeatures - 2 then nivelFeatures = "aviso"
        else nivelFeatures = "critico" end

        local lblFeatures = secDiag:Label({
            Text = "Funciones soportadas",
            Flag  = "diag_features",
            Val = soportadasFeatures .. "/" .. totalFeatures .. " " .. (moderno and "●" or EMOJI_ESTADO[nivelFeatures]),
            Tooltip = "How many optional SatUI features are available in this environment. The ones that aren't are listed as warnings below.",
        })
        if moderno and lblFeatures and lblFeatures.SetColor then lblFeatures.SetColor(COLOR_ESTADO[nivelFeatures]) end

        -- Warnings: ONLY  crean if there is something that avisar. If everything
        -- is well, the section ends in the label of above and not
        -- adds ruido.
        --
        -- Uses Paragraph, not Label: Label reserva a columna fixed of
        -- 120px for the value and trunca with "..." if not enters -- designed
        -- for values cortos that cambian in alive (FPS, ping), not for
        -- oraciones descriptivas as these ("The GUI can be
        -- detectada by anti-cheats."). Paragraph not trunca, ajusta the
        -- text to several lines and ocupa the width complete of the row.
        if #listaAdvertencias > 0 then
            secDiag:Divider({ Text = "⚠️ Warnings del sistema" })
            for _, adv in ipairs(listaAdvertencias) do
                local ico = (adv.nivel == "recomendado") and "🔴" or "🟡"
                secDiag:Paragraph({
                    Title    = ico .. " " .. adv.nombre .. " (" .. adv.nivel .. ")",
                    Content = adv.mensaje,
                })
            end
        end

        -- Button of diagnostic complete (to console, not to portapapeles
        -- -- setclipboard can not existir in this environment, and for
        -- that justamente sirve this panel).
        secDiag:Button({
            Text = "🩺 Print full diagnostic to console",
            Tooltip = "Dumps all environment and capability info to the console (F9). Useful for reporting bugs.",
            Callback = function()
                SatUI:Profiler()
                local d = SatUI:FullDiagnostic()
                print(("[SatUI] Environment: %s · %s"):format(d.Kind, d.Platform))
                print(("[SatUI] Executor: %s · Viewport: %dx%d"):format(
                    d.Executor, math.floor(d.Viewport.X), math.floor(d.Viewport.Y)))
                print(("[SatUI] Features: %d/%d soportadas"):format(d.FeaturesOk, d.FeaturesTotal))
                if d.Forced then
                    print(("[SatUI] Kind forzado manualmente: %s"):format(d.Forced))
                end
                for _, adv in ipairs(d.Warnings) do
                    print(("[SatUI]   %s %s — %s"):format(
                        adv.nivel == "recomendado" and "🔴" or "🟡", adv.nombre, adv.mensaje))
                end
            end,
        })

        local tiposForzables = { "Auto", "PC", "Mobile", "Tablet", "Console" }
        local forzadoActual = _G.SatUI_ForcedKind or "Auto"
        if not table.find(tiposForzables, forzadoActual) then forzadoActual = "Auto" end
        secDiag:Dropdown({
            Text    = "🖥️ Forzar tipo de dispositivo",
            Flag     = "diag_forzar_tipo",
            Options = tiposForzables,
            Default  = forzadoActual,
            Tooltip  = "Use it only if the interface misdetected your device (for example, a tablet classified as mobile). 'Auto' reverts to automatic detection.",
            Callback = function(v)
                if v == "Auto" then SatUI:ReleaseForced() else SatUI:ForceType(v) end
            end,
        })
        SatUI:MarkAsUI("diag_forzar_tipo")

        local DESCRIPCION_ATAJO = {
            Hide = "ocultar / mostrar toda la interfaz", Reset = "resetear los valores del script",
            ReRun = "volver a ejecutar el script", Cerrar = "cerrar la interfaz",
        }
        local lineasAtajos = ""
        for _, accion in ipairs({ "Hide", "Reset", "ReRun", "Cerrar" }) do
            local combinacion = Window._atajosTexto and Window._atajosTexto[accion]
            if combinacion then lineasAtajos = lineasAtajos .. "\n" .. combinacion .. " — " .. DESCRIPCION_ATAJO[accion] end
        end
        secInfo:Paragraph({
            Title    = "⌨️ Quick keys",
            Content = (typeof(teclaUI) == "EnumItem" and teclaUI.Name or tostring(teclaUI)) .. " — minimizar / restaurar\n"
                     .. "Minimize button (—) — collapses the window\n"
                     .. "Close button (✕) — destroys the GUI"
                     .. lineasAtajos,
        })
    end

    -- ── Module: Appearance ──
    constructoresPreinstalados.Appearance = function(destino)
        local iconosPropios = SatUI.Options.CustomIcons == true
        -- ── Section: Appearance ─────────────────────────────────
        local secAp = destino:CreateSection(iconosPropios and "@apariencia Appearance" or "Appearance")

        -- Selector of theme unique.
        local nombresTemas = {}
        for nombre in pairs(SatUI.ThemeManager.Themes) do
            table.insert(nombresTemas, nombre)
        end
        table.sort(nombresTemas)

        secAp:Dropdown({
            Text    = "🎨 Appearance",
            Flag     = "sys_tema",
            Options = nombresTemas,
            Default  = Themes.Default,
            Tooltip  = "Cambia el color y el brillo de toda la interfaz. 'White' usa fondo claro con texto oscuro; los demas usan fondo oscuro con texto claro.",
            Callback = function(v)
                SatUI.ThemeManager:ApplyTheme(v)
                SatUI:Notify({ Title = "Tema", Text = "'" .. v .. "' aplicado", Duration = 2 })
            end,
        })

        -- Style visual:  applies to the return to create the window.
        local nombresEstilo = { clasico = "Classic", moderno = "Moderno", premium = "Premium" }
        secAp:Dropdown({
            Text    = "✨ Style visual",
            Flag     = "sys_estilo",
            NoSave = true,
            Options = { "Del script", "Classic", "Moderno", "Premium" },
            Default  = nombresEstilo[SatUI:GetSavedStyle() or ""] or "Del script",
            Callback = function(v)
                local nuevo = ({ ["Classic"] = "clasico", ["Moderno"] = "moderno", ["Premium"] = "premium" })[v]
                if nuevo == SatUI:GetSavedStyle() then return end
                SatUI:SetVisualStyle(nuevo)
                if type(config.OnReRun) ~= "function" then
                    SatUI:Notify({ Title = "Style guardado", Text = "It will show the next time you run the script.", Duration = 5 })
                    return
                end
                SatUI:Confirm({
                    Title = "Aplicar estilo",
                    Content = "The interface will be recreated. Turn off any active features first.",
                    CancelButton = { Text = "After" },
                    AcceptButton = { Text = "Aplicar", Callback = function()
                        task.defer(config.OnReRun, Window)
                    end },
                })
            end,
        })

        -- Orientation of tabs
        secAp:Dropdown({
            Text    = "📐 Tab orientation",
            Flag     = "sys_orientacion",
            Options = { "vertical", "horizontal" },
            Default  = modoHorizontal and "horizontal" or "vertical",
            Tooltip  = "Lateral o barra superior",
            Callback = function(v) Window:ChangeOrientation(v) end,
        })

        -- Scale manual of the interface ( combina with the auto-setting
        -- by resolution of screen that already runs in second flat)
        secAp:Slider({
            Text      = "📏 Interface size",
            Flag       = "sys_escala",
            Min        = 70,
            Max        = 130,
            Increment = 5,
            Suffix     = "%",
            Default    = ESCALA_INTERFAZ_INICIAL,
            Tooltip    = "Adjusts the overall interface size (window, buttons, spacing), in addition to automatic adjustment based on your screen resolution",
            Callback   = function(v)
                escalaManual = v / 100
                recalcularEscala()
            end,
        })

        -- NEW: width and height ajustables by separate. To difference of the
        -- slider of above (that agranda EVERYTHING proporcionalmente), these
        -- two cambian the SHAPE of the window: more ancha without be more
        -- alta, o more alta without be more ancha.
        secAp:Slider({
            Text      = "↔️ Width de la ventana",
            Flag       = "sys_ancho",
            Min        = 70,
            Max        = 130,
            Increment = 5,
            Suffix     = "%",
            Default    = 100,
            Tooltip    = "Makes the window wider or narrower, without changing its height",
            Callback   = function(v)
                factorAncho = v / 100
                actualizarTamanoVentana()
                recalcularEscala()
            end,
        })

        secAp:Slider({
            Text      = "↕️ Height de la ventana",
            Flag       = "sys_alto",
            Min        = 70,
            Max        = 130,
            Increment = 5,
            Suffix     = "%",
            Default    = 100,
            Tooltip    = "Makes the window taller or shorter, without changing its width",
            Callback   = function(v)
                factorAlto = v / 100
                actualizarTamanoVentana()
                recalcularEscala()
            end,
        })

        -- Scale of text (unificada: before habia a slider separate
        -- for "size of text of tabs" and other for "size of
        -- text general" --  fusionan in one only, already that in the
        -- practica the user the moves always juntos).
        secAp:Slider({
            Text      = "🔡 Text size",
            Flag       = "sys_escala_texto",
            Min        = 80,
            Max        = 150,
            Increment = 5,
            Suffix     = "%",
            Default    = ESCALA_TEXTO_INICIAL,
            Tooltip    = "Enlarges or shrinks the text of tabs, toggles, checkboxes, sliders, titles and the rest of the interface, without changing the button size",
            Callback   = function(v)
                aplicarEscalaTexto("tabs", v / 100)
                aplicarEscalaTexto("general", v / 100)
            end,
        })

        secAp:Slider({
            Text      = "💧 Fade de la ventana",
            Flag       = "sys_transparencia",
            Min        = 0,
            Max        = 60,
            Increment = 5,
            Suffix     = "%",
            Default    = math.floor((tonumber(config.Fade) or 0) * 100 + 0.5),
            Tooltip    = "Makes the background, title bar and sidebar translucent. Control rows stay opaque so they read well (with SatUI.Options.ControlsTransparency = true the rows and slider bars also lighten, more subtly).",
            Callback   = function(v) aplicarTransparenciaVentana(v / 100) end,
        })

        -- Pos of the window: recordarla between ejecuciones and return to the centro.
        if fsDisponible() then
            secAp:Toggle({
                Text    = "📍 Remember position",
                Flag     = "sys_recordar_pos",
                Default  = guardarPosActual,
                Tooltip  = "Remembers where you left the window the next time you run this script. Off, always opens in the center.",
                Callback = function(v) guardarPosActual = (v == true) end,
            })
        end
        secAp:Button({
            Text    = "🎯 Reset position",
            Tooltip  = "Devuelve la ventana al centro de la pantalla",
            Callback = function()
                Window:ResetPosition()
                SatUI:Notify({ Title = "Position", Text = "Window centrada", Duration = 2 })
            end,
        })

        -- Edge of the window: estilos with gradient and animation, with the colors
        -- of the interface (o the that elijas).
        local bordeUI = { estilo = "Normal", animar = true, grosor = 2,
            c1 = Theme.Accent, c2 = Theme.AccentLight }
        do
            local spec = especBordeInicial
            local colorSpec = spec
            if type(spec) == "table" and spec[1] == nil then
                colorSpec = spec.Color
                if spec.Thickness2 then bordeUI.grosor = math.clamp(math.floor(tonumber(spec.Thickness2) or 2), 1, 6) end
                if spec.Animate ~= nil then bordeUI.animar = (spec.Animate == true) end
            end
            if colorSpec == nil or colorSpec == false or colorSpec == "ninguno" then
                bordeUI.estilo = "Normal"
            elseif colorSpec == "tema" then bordeUI.estilo = "Tema"
            elseif colorSpec == "acento" then bordeUI.estilo = "Accent"
            elseif colorSpec == "rainbow" then bordeUI.estilo = "Rainbow"
            else
                bordeUI.estilo = "Personalizado"
                if typeof(colorSpec) == "Color3" then
                    bordeUI.c1 = colorSpec
                elseif type(colorSpec) == "table" then
                    if typeof(colorSpec[1]) == "Color3" then bordeUI.c1 = colorSpec[1] end
                    if typeof(colorSpec[2]) == "Color3" then bordeUI.c2 = colorSpec[2] end
                end
            end
        end
        local function aplicarBordeDesdeUI()
            local colorSpec
            if bordeUI.estilo == "Tema" then colorSpec = "tema"
            elseif bordeUI.estilo == "Accent" then colorSpec = "acento"
            elseif bordeUI.estilo == "Rainbow" then colorSpec = "rainbow"
            elseif bordeUI.estilo == "Personalizado" then colorSpec = { bordeUI.c1, bordeUI.c2 } end
            if colorSpec == nil then
                Window:SetBorder(nil)
            else
                Window:SetBorder({ Color = colorSpec, Thickness2 = bordeUI.grosor, Animate = bordeUI.animar })
            end
        end

        secAp:Dropdown({
            Text    = "🌈 Edge de la ventana",
            Flag     = "sys_borde_estilo",
            Options = { "Normal", "Tema", "Accent", "Rainbow", "Personalizado" },
            Default  = bordeUI.estilo,
            Tooltip  = "Normal: the usual edge. Theme: gradient with the interface's colors. Accent: a single color. Rainbow: animated. Custom: uses the two colors below.",
            Callback = function(v) bordeUI.estilo = v; aplicarBordeDesdeUI() end,
        })
        secAp:Toggle({
            Text    = "✨ Animate el borde",
            Flag     = "sys_borde_animar",
            Default  = bordeUI.animar,
            Tooltip  = "Hace girar el degradado del borde. En un color liso no se nota.",
            Callback = function(v) bordeUI.animar = (v == true); aplicarBordeDesdeUI() end,
        })
        secAp:Slider({
            Text      = "Thickness2 del borde",
            Flag       = "sys_borde_grosor",
            Min = 1, Max = 6, Increment = 1, Suffix = " px",
            Default    = bordeUI.grosor,
            Callback   = function(v) bordeUI.grosor = v; aplicarBordeDesdeUI() end,
        })
        secAp:ColorPicker({
            Text    = "Edge: color 1",
            Flag     = "sys_borde_c1",
            Default  = bordeUI.c1,
            Tooltip  = "Solo con el estilo Personalizado",
            Callback = function(c) bordeUI.c1 = c; aplicarBordeDesdeUI() end,
        })
        secAp:ColorPicker({
            Text    = "Edge: color 2",
            Flag     = "sys_borde_c2",
            Default  = bordeUI.c2,
            Tooltip  = "Solo con el estilo Personalizado",
            Callback = function(c) bordeUI.c2 = c; aplicarBordeDesdeUI() end,
        })

        -- All the settings of this section are of THE INTERFACE, not of the
        -- script/game that the uses: remain outside of the system of
        -- PROFILES by complete and viven in its own saved
        -- (see section "Configuration" more below -> Save/Load/
        -- Delete of Builtin).
        SatUI:MarkAsUI({
            "sys_tema", "sys_orientacion", "sys_escala",
            "sys_ancho", "sys_alto", "sys_escala_texto", "sys_transparencia", "sys_recordar_pos",
            "sys_borde_estilo", "sys_borde_animar", "sys_borde_grosor",
            "sys_borde_c1", "sys_borde_c2",
        })
    end

    -- ── Module: Configuration ──
    constructoresPreinstalados.Configuracion = function(destino)
        local iconosPropios = SatUI.Options.CustomIcons == true
        -- ── Section: Configuration ──────────────────────────────
        -- The 3 buttons of here ONLY afectan the settings of THIS
        -- tab (theme, orientacion, scale, width/height, size of
        -- text) -- use SM:SaveUI/LoadUI/DeleteUI, that operan
        -- only over flags marcados with MarkAsUI. Never
        -- tocan nor leen the profiles of script (those are the section
        -- "Profiles of script" of more below, with its own Save/
        -- Load/Delete, completely separate of this).
        local secCfg = destino:CreateSection(iconosPropios and "@configuration Interface configuration" or "Interface configuration")
        local NOMBRE_GUARDADO_UI = NOMBRE_GUARDADO_UI_PREINSTALADA

        secCfg:Button({
            Text    = "💾 Save",
            Tooltip  = "Saves ONLY this tab's settings (theme, sizes, orientation)",
            Async    = true,
            Callback = function()
                SatUI.SaveManager:SaveUI(NOMBRE_GUARDADO_UI)
            end,
        })

        secCfg:Button({
            Text    = "📂 Load",
            Tooltip  = "Loads this tab's saved settings",
            Async    = true,
            Callback = function()
                SatUI.SaveManager:LoadUI(NOMBRE_GUARDADO_UI)
            end,
        })

        secCfg:Button({
            Text    = "🗑️ Delete",
            Tooltip  = "Deletes this tab's save (does not affect script profiles)",
            Async    = true,
            Callback = function()
                local ok = SatUI.SaveManager:DeleteUI(NOMBRE_GUARDADO_UI)
                SatUI:Notify({
                    Title = "Preinstalada",
                    Text  = ok and "Guardado eliminado" or "There was nothing saved",
                    Duration = 3,
                })
            end,
        })
    end

    -- ── Module: Profiles ──
    constructoresPreinstalados.Profiles = function(destino)
        local iconosPropios = SatUI.Options.CustomIcons == true
        -- ── Section: Profiles of script ─────────────────────────
        -- System COMPLETELY INDEPENDIENTE of the of above. Uses
        -- SM:Save/Load/List/Delete (without sufijo "UI"), that
        -- operan over ALL the flags of the script that uses SatUI
        -- (Toggles, Sliders, Dropdowns, etc. that the developer cree
        -- in its own tabs) EXCEPTO the marcados with MarkAsUI
        -- -- is decir, never incluyen nor sobreescriben nothing of the
        -- section "Configuration" of above. Appears automatically
        -- in any script that use SatUI, without that the developer
        -- has that write code for tenerlo.
        local secPerfiles = destino:CreateSection(iconosPropios and "@perfiles Profiles de script" or "Profiles de script")
        local perfilSeleccionadoUI = nil

        local dropdownPerfilesUI = secPerfiles:Dropdown({
            Text    = "Profile",
            Flag     = "sys_perfil_elegido",
            Options = SatUI.SaveManager:List(),
            Tooltip  = "Saved script configurations (not this tab's)",
            Callback = function(v) perfilSeleccionadoUI = v end,
        })
        SatUI:MarkAsUI("sys_perfil_elegido") -- the SELECTION in if is a setting of interface, not a value of profile

        secPerfiles:Button({
            Text    = iconosPropios and "Refrescar lista" or "🔄 Refrescar lista",
            Icon    = iconosPropios and "@refrescar" or nil,
            Tooltip  = "Vuelve a leer los perfiles guardados en disco",
            Callback = function()
                dropdownPerfilesUI.UpdateOptions(SatUI.SaveManager:List())
            end,
        })

        secPerfiles:Button({
            Text    = iconosPropios and "Load perfil seleccionado" or "📂 Load perfil seleccionado",
            Icon    = iconosPropios and "@cargar" or nil,
            Async    = true,
            Callback = function()
                if not perfilSeleccionadoUI then
                    SatUI:Notify({ Title = "Profiles", Text = "Selecciona un perfil primero", Duration = 3 })
                    return
                end
                SatUI.SaveManager:ChangeProfile(Window, perfilSeleccionadoUI)
            end,
        })

        secPerfiles:Input({
            Text       = "DisplayName para guardar",
            Flag        = "sys_nombre_nuevo_perfil",
            Placeholder = "ej: farm, pvp, raids...",
            Tooltip     = "DisplayName del perfil a crear o sobreescribir",
        })
        SatUI:MarkAsUI("sys_nombre_nuevo_perfil") -- text of gestion of profiles, not config of game

        secPerfiles:Button({
            Text    = iconosPropios and "Save como nuevo perfil" or "💾 Save como nuevo perfil",
            Icon    = iconosPropios and "@guardar" or nil,
            Async    = true,
            Callback = function()
                local nombreNuevo = SatUI:GetFlag("sys_nombre_nuevo_perfil")
                if not nombreNuevo or nombreNuevo == "" then
                    SatUI:Notify({ Title = "Profiles", Text = "Escribe un nombre arriba primero", Duration = 3 })
                    return
                end
                SatUI.SaveManager:ChangeProfile(Window, nombreNuevo)
                dropdownPerfilesUI.UpdateOptions(SatUI.SaveManager:List())
            end,
        })

        secPerfiles:Button({
            Text    = iconosPropios and "Delete perfil seleccionado" or "🗑️ Delete perfil seleccionado",
            Icon    = iconosPropios and "@eliminar" or nil,
            Async    = true,
            Callback = function()
                if not perfilSeleccionadoUI then
                    SatUI:Notify({ Title = "Profiles", Text = "Selecciona un perfil primero", Duration = 3 })
                    return
                end
                local ok = SatUI.SaveManager:Delete(perfilSeleccionadoUI)
                SatUI:Notify({
                    Title = "Profiles",
                    Text  = ok and ("'" .. perfilSeleccionadoUI .. "' eliminado") or "No se pudo eliminar",
                    Duration = 3,
                })
                if ok then
                    perfilSeleccionadoUI = nil
                    dropdownPerfilesUI.UpdateOptions(SatUI.SaveManager:List())
                end
            end,
        })

        local function refrescarListaPerfiles()
            dropdownPerfilesUI.UpdateOptions(SatUI.SaveManager:List())
        end

        secPerfiles:Input({
            Text         = "Text del perfil (exportar / importar)",
            Flag          = "sys_perfil_texto",
            Kind          = "textarea",
            Height          = 90,
            MaxChars = 60000,
            Placeholder   = "The exported profile appears here. Paste one to import it...",
            Tooltip       = "Export writes the selected profile's content here. To import, paste the text here",
        })
        SatUI:MarkAsUI("sys_perfil_texto")

        local grupoPerfilesA = secPerfiles:Group()
        grupoPerfilesA:Button({
            Text    = iconosPropios and "Duplicate" or "📑 Duplicate",
            Icon    = iconosPropios and "@duplicar" or nil,
            Tooltip  = "Copia el perfil seleccionado con el nombre escrito arriba",
            Callback = function()
                local nombreNuevo = SatUI:GetFlag("sys_nombre_nuevo_perfil")
                if not perfilSeleccionadoUI or not nombreNuevo or nombreNuevo == "" then
                    SatUI:Notify({ Title = "Profiles", Text = "Selecciona un perfil y escribe el nombre nuevo", Duration = 3 })
                    return
                end
                local ok, motivo = SatUI.SaveManager:Duplicate(perfilSeleccionadoUI, nombreNuevo)
                SatUI:Notify({ Title = ok and "📑 Profile duplicado" or "Profiles", Text = ok and nombreNuevo or tostring(motivo), Duration = 3 })
                if ok then refrescarListaPerfiles() end
            end,
        })
        grupoPerfilesA:Button({
            Text    = iconosPropios and "Rename" or "✏️ Rename",
            Icon    = iconosPropios and "@renombrar" or nil,
            Tooltip  = "Cambia el nombre del perfil seleccionado al escrito arriba",
            Callback = function()
                local nombreNuevo = SatUI:GetFlag("sys_nombre_nuevo_perfil")
                if not perfilSeleccionadoUI or not nombreNuevo or nombreNuevo == "" then
                    SatUI:Notify({ Title = "Profiles", Text = "Selecciona un perfil y escribe el nombre nuevo", Duration = 3 })
                    return
                end
                local ok, motivo = SatUI.SaveManager:Rename(perfilSeleccionadoUI, nombreNuevo)
                SatUI:Notify({ Title = ok and "✏️ Profile renombrado" or "Profiles", Text = ok and (motivo or nombreNuevo) or tostring(motivo), Duration = 3 })
                if ok then
                    perfilSeleccionadoUI = nil
                    refrescarListaPerfiles()
                end
            end,
        })

        local grupoPerfilesB = secPerfiles:Group()
        grupoPerfilesB:Button({
            Text    = iconosPropios and "Export" or "📤 Export",
            Icon    = iconosPropios and "@exportar" or nil,
            Tooltip  = "Escribe el perfil seleccionado en la caja de arriba y lo copia al portapapeles si el ejecutor lo permite",
            Callback = function()
                if not perfilSeleccionadoUI then
                    SatUI:Notify({ Title = "Profiles", Text = "Selecciona un perfil primero", Duration = 3 })
                    return
                end
                local texto, copiado = SatUI.SaveManager:Export(perfilSeleccionadoUI)
                if not texto then
                    SatUI:Notify({ Title = "Profiles", Text = tostring(copiado), Duration = 3 })
                    return
                end
                SatUI.Elements["sys_perfil_texto"].Set(texto, false)
                SatUI:Notify({
                    Title = "📤 Profile exportado",
                    Text  = copiado and "Copied al portapapeles" or "Copia el texto de la caja",
                    Duration = 3,
                })
            end,
        })
        grupoPerfilesB:Button({
            Text    = iconosPropios and "Import" or "📥 Import",
            Icon    = iconosPropios and "@importar" or nil,
            Tooltip  = "Crea un perfil nuevo con el nombre escrito arriba a partir del texto de la caja",
            Callback = function()
                local nombreNuevo = SatUI:GetFlag("sys_nombre_nuevo_perfil")
                if not nombreNuevo or nombreNuevo == "" then
                    SatUI:Notify({ Title = "Profiles", Text = "Escribe el nombre del perfil nuevo", Duration = 3 })
                    return
                end
                local ok, motivo = SatUI.SaveManager:Import(nombreNuevo, SatUI:GetFlag("sys_perfil_texto"))
                SatUI:Notify({ Title = ok and "📥 Profile importado" or "Profiles", Text = ok and nombreNuevo or tostring(motivo), Duration = 3 })
                if ok then refrescarListaPerfiles() end
            end,
        })

        secPerfiles:Paragraph({
            Title    = "Exclusivo del script",
            Content = "This system saves and loads the script's configuration using SatUI (sliders, toggles, dropdowns, etc.). It is unrelated to the 'Configuration' section above, which is specific to this tab.",
        })
    end

    -- ── Module: History ──
    constructoresPreinstalados.Historial = function(destino)
        local iconosPropios = SatUI.Options.CustomIcons == true
        -- ── Section: Shortcuts ─────────────────────────────────────
        local secHist = destino:CreateSection(iconosPropios and "@historial Historial de cambios" or "Historial de cambios")
        local lblHistorial = secHist:Label({
            Text   = "Cambios registrados",
            Flag    = "sys_historial_estado",
            Val   = "Nada que deshacer",
            Tooltip = "Changes to the script's controls are logged (not this tab's)",
        })
        local grupoHistorial = secHist:Group()
        grupoHistorial:Button({
            Text    = "↩️ Undo",
            Callback = function()
                local ok, entrada = SatUI:Undo()
                SatUI:Notify({
                    Title = ok and "↩️ Deshecho" or "Historial",
                    Text  = ok and SatUI:DescribeChange(entrada) or "No hay nada que deshacer",
                    Duration = 2,
                })
            end,
        })
        grupoHistorial:Button({
            Text    = "↪️ Redo",
            Callback = function()
                local ok, entrada = SatUI:Redo()
                SatUI:Notify({
                    Title = ok and "↪️ Rehecho" or "Historial",
                    Text  = ok and SatUI:DescribeChange(entrada) or "No hay nada que rehacer",
                    Duration = 2,
                })
            end,
        })
        SatUI:RegisterConnection(SatUI.Events.HistoryChanged:Connect(function(nDeshacer, nRehacer)
            local texto = (nDeshacer == 0 and nRehacer == 0) and "Nada que deshacer"
                or (nDeshacer .. " para deshacer · " .. nRehacer .. " para rehacer")
            pcall(function() lblHistorial.Set(texto) end)
        end))
    end

    local function crearModuloPreinstalado(nombre, destino)
        modulosPreinstaladosCreados[nombre] = destino
        constructoresPreinstalados[nombre](destino)
        if nombre == "System" then Window._pestanaSistema = destino end
    end

    function Window:AddBuiltinModule(destino, nombre)
        if type(destino) ~= "table" or type(destino.CreateSection) ~= "function" then
            advertirDev("AddBuiltinModule", tostring(nombre), "the first argument must be a tab (what CreateTab returns).")
            return nil
        end
        if not constructoresPreinstalados[nombre] then
            advertirDev("AddBuiltinModule", tostring(nombre), "unknown module. Valid: " .. table.concat(ORDEN_MODULOS_PREINSTALADOS, ", "))
            return nil
        end
        if modulosPreinstaladosCreados[nombre] then
            advertirDev("AddBuiltinModule", tostring(nombre), "was already created in another tab; a module is not created twice.")
            return nil
        end
        crearModuloPreinstalado(nombre, destino)
        task.defer(function()
            pcall(SatUI.SaveManager.LoadUI, SatUI.SaveManager, NOMBRE_GUARDADO_UI_PREINSTALADA)
        end)
        return destino
    end

    function Window:AddBuiltinTab(cfg)
        cfg = cfg or {}
        local seleccion = {}
        if cfg.Modulos ~= nil and cfg.Excluir ~= nil
            and (SatUI.Options.DevMode == true or SatUI.DebugMode == true) then
            advertirDev("AddBuiltinTab", "Excluir", "se ignora porque Modulos ya define la lista.")
        end
        if cfg.Modulos ~= nil then
            if type(cfg.Modulos) ~= "table" then
                advertirDev("AddBuiltinTab", "Modulos", "debe ser una lista, por ejemplo { \"System\", \"Profiles\" }.")
                return nil
            end
            for _, nombre in ipairs(cfg.Modulos) do
                if not constructoresPreinstalados[nombre] then
                    advertirDev("AddBuiltinTab", tostring(nombre), "unknown module. Valid: " .. table.concat(ORDEN_MODULOS_PREINSTALADOS, ", "))
                elseif modulosPreinstaladosCreados[nombre] then
                    advertirDev("AddBuiltinTab", tostring(nombre), "was already created in another tab; a module is not created twice.")
                else
                    seleccion[nombre] = true
                end
            end
        elseif cfg.Excluir ~= nil then
            if type(cfg.Excluir) ~= "table" then
                advertirDev("AddBuiltinTab", "Excluir", "debe ser una lista, por ejemplo { \"Historial\" }.")
                return nil
            end
            local excluidos = {}
            for _, nombre in ipairs(cfg.Excluir) do
                if not constructoresPreinstalados[nombre] then
                    advertirDev("AddBuiltinTab", tostring(nombre), "unknown module. Valid: " .. table.concat(ORDEN_MODULOS_PREINSTALADOS, ", "))
                else
                    excluidos[nombre] = true
                end
            end
            for _, nombre in ipairs(ORDEN_MODULOS_PREINSTALADOS) do
                if not excluidos[nombre] and not modulosPreinstaladosCreados[nombre] then seleccion[nombre] = true end
            end
        else
            for _, nombre in ipairs(ORDEN_MODULOS_PREINSTALADOS) do
                if not modulosPreinstaladosCreados[nombre] then seleccion[nombre] = true end
            end
        end

        local pendientes = {}
        for _, nombre in ipairs(ORDEN_MODULOS_PREINSTALADOS) do
            if seleccion[nombre] then pendientes[#pendientes + 1] = nombre end
        end
        if #pendientes == 0 then return nil end

        local iconosPropios = SatUI.Options.CustomIcons == true
        -- The name goes without emoji: the icon already  shows apart.
        local sysTab = self:CreateTab(cfg.DisplayName or "Preinstalada", iconosPropios and "@preinstalada" or "🔧")
        sysTab._esPreinstalada = true
        for _, nombre in ipairs(pendientes) do crearModuloPreinstalado(nombre, sysTab) end
        return sysTab
    end

    -- Atajo for change theme from outside
    function Window:ChangeTheme(nombre)
        if type(nombre) ~= "string" or SatUI.ThemeManager.Themes[nombre] == nil then
            advertirDev("ChangeTheme", tostring(nombre), "unknown theme: no change was applied.")
            return
        end
        SatUI.ThemeManager:ApplyTheme(nombre)
        SatUI:Notify({ Title = "🎨 Tema", Text = "'" .. nombre .. "' aplicado", Duration = 2 })
    end

    -- Save ref to the main for acceso external (optional)
    Window._main = Ventana_main

    -- The tab Builtin comes ALWAYS incluida by default.
    -- For quitarla (not recomendado) there is that pass explicitamente
    -- BuiltinTab = false to the create the window.
    crearPreinstaladaSegunConfig = function()
        if config.BuiltinTab == false then return nil end
        local cfg2 = type(config.BuiltinTab) == "table"
            and config.BuiltinTab or {}
        return Window:AddBuiltinTab(cfg2)
    end
    if not modoMini then crearPreinstaladaSegunConfig() end

    -- ── AUTO-SAVED NATIVE ─────────────────────────────────────
    -- By default the persistencia this ALWAYS active (not there is that
    -- configurar nothing): to the mover a slider o activar a toggle, the
    -- library it saves alone in second flat, and the proxima time that
    --  ejecute the script, each control returns to its ultima position
    -- automatically.  can desactivar with AutoSave = false.
    local nombreConfig = config.ConfigName or "autosave"
    Window.ConfigName = nombreConfig

    -- OJO:  reads 'Window.ConfigName' (the field, not the upvalue
    -- 'nombreConfig' of above) to purpose -- thus, if something changes that
    -- field after of create the window (e.g.. SM:ChangeProfile, see more
    -- below in Savemanager), these two functions automatically
    -- empiezan to save/load under the name new without have that
    -- recrear the window.
    function Window:SaveConfiguration()
        return SatUI.SaveManager:Save(Window.ConfigName)
    end
    controlGuardadoMini = function() return Window:SaveConfiguration() end

    function Window:LoadConfiguration()
        return SatUI.SaveManager:Load(Window.ConfigName)
    end

    if config.AutoLoad == true or (config.AutoLoad == nil and modoMini) then
        task.defer(function()
            if main and main.Parent then pcall(Window.LoadConfiguration, Window) end
        end)
    end

    if config.AutoSave ~= false and fsDisponible() then
        -- This window remains as "the active" for that the proxy of
        -- SatUI.Flags sepa to where save when the user tap
        -- any control.
        ventanaActivaGuardado = Window

        -- Load silenciosa e inmediata to the iniciar (silenciosa in the
        -- sense of "without bloquear nor pedir confirmacion" -- IF warns
        -- with a notification breve if encuentra a saved previo,
        -- for that the user sepa that its settings volvieron).
        -- task.defer runs barely ends this frame, already with all
        -- the controls creados and listos for recibir the Set().
        --
        --  cargan the TWO sistemas of saved by separate: the
        -- profile of script active (LoadSilent, carpeta of
        -- profiles) and the settings of the tab Builtin
        -- (LoadUI, carpeta separada). Before only  cargaba the
        -- primero -- the theme, the scale and the width/height saved
        -- in Builtin never  restauraban solos to the reabrir the
        -- script, habia that entrar and touch "Load" to by hand.
        task.defer(function()
            local ok, err = pcall(function() SatUI.SaveManager:LoadSilent(Window.ConfigName) end)
            if not ok then SatUI:_LogError("AutoCarga", err) end

            local okUI, errUI = pcall(function() SatUI.SaveManager:LoadUI("preinstalada") end)
            if not okUI then SatUI:_LogError("AutoCarga (Preinstalada)", errUI) end
        end)

        -- Backup: save also to the close the window, by if the
        -- ciclo periodico of below (each 10s) not llego to correr before
        -- of that the game  close of golpe. Also apaga the loop
        -- compartido -- without this seguiria running indefinidamente
        -- in the background after destroy the window (RegisterThread cleans
        -- the thread, but the 'while' needs its own condition of
        -- salida for not remain esperando a task.wait that never more
        -- goes to make nothing useful).
        local cicloPropio = SatUI._cicloGuardado
        sg.Destroying:Connect(function()
            -- If already there is other window, this not touches nor its ciclo nor its file.
            if cicloPropio ~= SatUI._cicloGuardado then return end
            loopAutoguardadoActivo = false
            local ok, err = pcall(function() SatUI.SaveManager:SaveSilent(Window.ConfigName) end)
            if not ok then SatUI:_LogError("AutoGuardado (cierre)", err) end
        end)

        -- The unique ciclo periodico of autosave is iniciarLoopAutoguardado()
        -- (definido above, together to marcarCambioPendiente): revisa each
        -- 10s if hubo changes and saves only then. Replaces to the
        -- saved incondicional previous of 60s, that escribia the
        -- file although nothing hubiera cambiado.
        iniciarLoopAutoguardado()
    end

    --  complete here (and not before) because the object Window just
    -- termino of construirse in this point. The log in if
    -- (Connections/Threads/Drawings/Insts) already existia from the
    -- inicio of the function -- this only adds the reference for
    -- that CreateWindowSafe can detectar conflictos.
    if _G.SatUI_ActiveInstance then
        _G.SatUI_ActiveInstance.Window = Window
    end

    local okSoporte, errSoporte = pcall(function() SatUI:_InitSupport(config) end)
    if not okSoporte then SatUI:_LogError("Support", errSoporte) end

    return Window
    end)

    if not ok then
        warn("[SatUI] Critical error creating the window:", resultado)
        pcall(function()
            SatUI:Notify({
                Title = "⚠️ SatUI",
                Text  = "No se pudo crear la interfaz. Revisa la consola.",
                Duration = 6,
            })
        end)
        -- Object "fantasma": any method llamado over the (CreateTab,
        -- CreateSection, Toggle, etc.) not does nothing and not revienta the script
        -- that it this usando (e.g.. a ESP that still running its logic
        -- although the UI not  there is podido dibujar).
        local fantasma = {}
        local function noOperacion() return fantasma end
        setmetatable(fantasma, { __index = function() return noOperacion end })
        return fantasma
    end

    return resultado
end

-- ══════════════════════════════════════════════════════════════
--  CreateWindowSafe( config )
-- ══════════════════════════════════════════════════════════════
-- Same as that CreateWindow, but if already there is other window of SatUI
-- open (of other script cargado in the same sesion of the ejecutor),
-- pregunta before of reemplazarla in time of pisarla in silencio.
--
-- To difference of CreateWindow (that always cleans everything without avisar,
-- designed for when the SAME script  re-ejecuta), this variante
-- is for when  cargan two scripts DIFFERENT and not queres perder
-- the that already was running without querer.
--
-- Parametros: the same table that CreateWindow.
-- Retorna: the window creada, o nil if the user elige "Not".
function SatUI:CreateWindowSafe(config)
    config = normalizarConfigVentana(config or {})
    local nombreConfig  = config.ConfigName or "autosave"
    -- A flag by script (not one global): thus the preferencia of a
    -- script not pisa the of other.  saves inside of the own
    -- ConfigName of the script that the frame (see more below), thus that
    -- has that cargarse BEFORE of decidir if show the modal --
    -- CreateWindow normally restaura the flags with task.defer
    -- (a frame after), but here it necesitamos already, in this same
    -- line, for to be able saltarnos the modal if corresponde.
    local flagRecordar = "AutoReemplazar_" .. (config.ScriptId ~= nil and tostring(config.ScriptId) or config.Title or "default")
    pcall(function() SatUI.SaveManager:LoadSilent(nombreConfig, true) end)

    if SatUI.Flags[flagRecordar] == true then
        local activa = _G.SatUI_ActiveInstance
        if activa and activa.Window and activa.Window.Destroy then
            pcall(function() activa.Window:Destroy() end)
        end
        return SatUI:CreateWindow(config)
    end

    local instanciaActiva = _G.SatUI_ActiveInstance
    local ventanaActual   = instanciaActiva and instanciaActiva.Window

    -- Without conflicto: not there is window previa viva, create direct.
    -- (CreateWindow already  encarga of leave Window/Title in the
    -- log for the proxima comparacion.)
    if not (ventanaActual and ventanaActual._main and ventanaActual._main.Parent) then
        return SatUI:CreateWindow(config)
    end

    -- There is conflicto:  pregunta with SatUI:Dialog (same modal, same edge and
    -- mismos buttons that the rest of the dialogos). Before this dialogo  armaba
    -- apart with Utils.BaseButton WITHOUT indicar 'Fade' -- and BaseButton is
    -- transparente by default --, thus that the buttons If/Not and the casilla
    -- "Not return to preguntar" quedaban invisibles (only  veian its textos).
    local tituloActual    = instanciaActiva.Title or "Interfaz actual"
    local tituloNuevo     = config.Title or "Untitled script"
    local subtituloNuevo  = config.Subtitle or "Unknown"

    -- Pausa sincronica: the script ENTRANTE  detiene here until that the
    -- user elija, for that not siga creando tabs o buttons over a
    -- window that still not exists.
    local eventoPausa = Instance.new("BindableEvent")
    local respuestaAceptada, decisionTomada, recordarMarcado = false, false, false
    local function decidir(acepta, recordar)
        if decisionTomada then return end
        decisionTomada = true
        respuestaAceptada = acepta
        recordarMarcado = (recordar == true)
        eventoPausa:Fire()
    end

    local modal = SatUI:Dialog({
        Kind = "warning",
        Title = "Nuevo script detectado",
        Content = string.format(
            "A new script was detected: \"%s\" (%s)\nDo you want to run it? This will close the current interface \"%s\".",
            tituloNuevo, subtituloNuevo, tituloActual
        ),
        Width = 340,
        Checkbox = { Text = "No volver a preguntar por este script" },
        Buttons = {
            { Text = "No", Variant = "neutral", Callback = function(marcada) decidir(false, marcada) end },
            { Text = "Yes, replace", Variant = "primary", Callback = function(marcada) decidir(true, marcada) end },
        },
    })
    if not modal then
        eventoPausa:Destroy()
        return nil -- not there is where show the modal: not  replaces nothing
    end
    -- If the modal  closes by other via (p. e.g..  destroys the window), counts
    -- as "Not". 'defer': to the pulsar a button, Confirm closes the modal BEFORE of
    -- llamar to the Callback; the defer leaves that that Callback decida primero.
    modal.Backdrop.Destroying:Connect(function()
        task.defer(function() decidir(false, false) end)
    end)

    eventoPausa.Event:Wait()
    eventoPausa:Destroy()

    if not respuestaAceptada then
        return nil
    end

    pcall(function() ventanaActual:Destroy() end)
    local nuevaVentana = SatUI:CreateWindow(config)

    if recordarMarcado then
        -- Just now, with the window new already creada, the proxy of
        -- Flags saves against the ConfigName of THIS script (that
        -- CreateWindow acaba of leave as the active for saved)
        -- and not against the of the window that  acaba of close.
        SatUI.Flags[flagRecordar] = true
        pcall(function() nuevaVentana:SaveConfiguration() end)
    end

    pcall(function()
        SatUI:Notify({
            Title = "✅ Script changed",
            Text  = "Now running: " .. tituloNuevo,
            Duration = 3,
        })
    end)

    return nuevaVentana
end


-- ══════════════════════════════════════════════════════════════
--  SAVE MANAGER
-- ══════════════════════════════════════════════════════════════
SatUI.SaveManager = {}
local SM = SatUI.SaveManager
SM.Folder = "SatUI/Config"
-- Folder separada for the saved exclusivo of the tab
-- "Builtin" (theme, search box, etc.) -- see SM:SaveUI/LoadUI
-- more below. Distinta of SM.Folder to purpose: are two sistemas of
-- files independientes, not  listan nor  pisan between if.
SM.UIFolder = "SatUI/Config/_ui"

function SM:Configure(carpeta, carpetaUI)
    self.Folder = carpeta or self.Folder
    self.UIFolder = carpetaUI or self.UIFolder
end

local function asegurarCarpeta()
    if not (fsDisponible() and type(isfolder) == "function" and type(makefolder) == "function") then return end
    local ruta = ""
    for parte in SM.Folder:gmatch("[^/]+") do
        ruta = ruta == "" and parte or (ruta .. "/" .. parte)
        if not isfolder(ruta) then pcall(makefolder, ruta) end
    end
end

local function asegurarCarpetaUI()
    if not (fsDisponible() and type(isfolder) == "function" and type(makefolder) == "function") then return end
    local ruta = ""
    for parte in SM.UIFolder:gmatch("[^/]+") do
        ruta = ruta == "" and parte or (ruta .. "/" .. parte)
        if not isfolder(ruta) then pcall(makefolder, ruta) end
    end
end

local function nombrePerfilValido(nombre)
    if type(nombre) ~= "string" then return false end
    local limpio = nombre:match("^%s*(.-)%s*$")
    if limpio == "" or #limpio > 60 or limpio:find('[/\\:*?"<>|%c]') then return false end
    return true, limpio
end

local function nombreGuardadoValido(contexto, nombre, conDefecto)
    if nombre == nil and conDefecto then nombre = "default" end
    local valido, limpio = nombrePerfilValido(nombre)
    if not valido then
        SatUI:_LogError(contexto, "Invalid save name: " .. tostring(nombre))
        return nil
    end
    return limpio
end

function SM:Save(nombre)
    -- If a callback asks save while  restaura, the file would remain to
    -- medias.  leaves pendiente and it writes the autosave to the finish.
    if _cargandoDesdeArchivo then
        hayCambiosSinGuardar = true
        return true
    end
    nombre = nombreGuardadoValido("SaveManager:Save", nombre, true)
    if not nombre then return false end
    if not fsDisponible() then
        SatUI:Notify({Title = "SaveManager", Text = "Executor sin soporte de archivos.", Duration = 4})
        return false
    end
    asegurarCarpeta()
    local ruta = SM.Folder .. "/" .. nombre .. ".json"
    -- Everything the trabajo (empaquetar Color3 to {R,G,B}, codificar, write)
    -- runs inside of the same pcall.
    local huboCambios = true
    local ok, err = pcall(function()
        local datos = empaquetarFlagsParaGuardar(_flagsReales)
        local json = HttpService:JSONEncode(datos)

        -- Verificacion manual: before of sobreescribir,  compara
        -- against it that already there is in disco (if exists). This is it that
        -- allows that the button "Save" funcione also as a
        -- "estoy to the dia?" -- if nothing change from the last saved
        -- (automatico o manual), not does missing touch the file, and the
        -- user  entera of that its configuration already was
        -- actualizada in time of see always the same mensaje generico.
        if type(isfile) == "function" and isfile(ruta) then
            local okLeer, jsonExistente = pcall(readfile, ruta)
            if okLeer and jsonExistente == json then
                huboCambios = false
            end
        end

        if huboCambios then
            writefile(ruta, json)
        end
    end)
    if ok then
        if huboCambios then
            SatUI:Notify({Title = "Configuration saved", Text = nombre .. ".json", Duration = 3})
        else
            SatUI:Notify({Title = "✅ Already up to date", Text = nombre .. ".json sin cambios pendientes", Duration = 3})
        end
    else
        SatUI:_LogError("SaveManager:Save", err)
        SatUI:Notify({Title = "❌ No se pudo guardar", Text = tostring(err):sub(1, 100), Duration = 5})
    end
    return ok
end

-- Same as that Save, but without notification visual. The uses the
-- autosave native for not llenar the screen of avisos each time
-- that the user moves a slider. If fails, same as remains registrado in
-- the log internal (SatUI:GetErrors()) although not  notifique.
function SM:SaveSilent(nombre)
    -- If a callback asks save while  restaura, the file would remain to
    -- medias.  leaves pendiente and it writes the autosave to the finish.
    if _cargandoDesdeArchivo then
        hayCambiosSinGuardar = true
        return true
    end
    nombre = nombreGuardadoValido("SaveManager:SaveSilent", nombre, true)
    if not nombre then return false end
    if not SatUI.Capabilities.Files then
        avisarCapacidadFaltante("archivos", "⚠️ Sin acceso a archivos",
            "Your executor does not support saving configurations. Settings will be lost on close.")
        return false
    end
    asegurarCarpeta()
    local ok, err = pcall(function()
        local datos = empaquetarFlagsParaGuardar(_flagsReales)
        local json = HttpService:JSONEncode(datos)
        local ruta = SM.Folder .. "/" .. nombre .. ".json"
        if type(isfile) == "function" and isfile(ruta) then
            local okLeer, previo = pcall(readfile, ruta)
            if okLeer and previo == json then
                SatUI._ultimoAutoguardado = os.time()
                return
            end
            -- Copy of the version previous, by if the new exits mal.
            if okLeer then pcall(writefile, ruta .. ".respaldo", previo) end
        end
        writefile(ruta, json)
        --  comprueba it escrito before of darlo by saved.
        if type(readfile) == "function" then
            assert(readfile(ruta) == json, "the file did not end up as expected")
        end
        SatUI._ultimoAutoguardado = os.time()
    end)
    if not ok then SatUI:_LogError("SaveManager:SaveSilent", err) end
    return ok
end

local function conservarCopiaCorrupta(ruta, contenido, nombre)
    pcall(writefile, ruta .. ".corrupto", contenido)
    pcall(function()
        SatUI:Notify({
            Title = "⚠️ Damaged profile",
            Text = "No se pudo leer '" .. tostring(nombre) .. "'. A copy was saved as .corrupt",
            Duration = 6,
        })
    end)
end

local function cargarDesdeArchivo(carpeta, nombre, opciones)
    nombre = nombreGuardadoValido("SaveManager:" .. opciones.contexto, nombre, true)
    if not nombre then return false end
    local ruta = carpeta .. "/" .. nombre .. ".json"
    if not (fsDisponible() and type(isfile) == "function" and isfile(ruta)) then return false end

    local contexto = "SaveManager:" .. opciones.contexto
    local okLeer, contenido = pcall(readfile, ruta)
    if not okLeer then
        SatUI:_LogError(contexto .. " (leer archivo)", contenido)
        return false
    end
    local okDecode, datos = pcall(function() return HttpService:JSONDecode(contenido) end)
    if not okDecode then
        SatUI:_LogError(contexto .. " (decodificar JSON)", datos)
        conservarCopiaCorrupta(ruta, contenido, nombre)
        return false
    end
    datos = prepararDatosCargados(datos)

    local fallidos = 0
    _cargandoDesdeArchivo = true
    local okBucle, errBucle = pcall(function()
        for flag, valorCrudo in pairs(datos) do
            -- In mode UI only  restauran flags marcados as of UI: a .json of
            -- that carpeta manipulado to by hand not must write flags of profile.
            if not opciones.soloUI or (_flagsUI[flag] and SatUI.Elements[flag] ~= nil) then
                local valor = desempaquetarValorCargado(valorCrudo)
                SatUI.Flags[flag] = valor
                if SatUI.Elements[flag] then
                    -- The 'true' asks to the control that dispare its Callback besides of
                    -- update the value visual (sliders of size, scale, etc.).
                    local okSet, errSet = pcall(SatUI.Elements[flag].Set, valor, true)
                    if not okSet then
                        fallidos = fallidos + 1
                        SatUI:_LogError(contexto .. " (flag '" .. tostring(flag) .. "')", errSet)
                    end
                end
            end
        end
    end)
    --  resetea ALWAYS, incluso if something revento inside of the loop: of it
    -- contrario the guard would remain in 'true' and no change posterior volveria
    -- to marcarse for autosave.
    _cargandoDesdeArchivo = false
    if not okBucle then
        SatUI:_LogError(contexto .. " (bucle de restauracion)", errBucle)
    end
    _revisarConflictosAlCargar()
    SatUI:ClearHistory()
    if fallidos > 0 then
        SatUI:Notify({
            Title = "⚠️ Error al cargar",
            Text = (fallidos == 1 and "1 control no se pudo restaurar" or (fallidos .. " controles no se pudieron restaurar")) .. " (ver consola)",
            Duration = 5,
        })
    end
    if not opciones.silencioso then
        SatUI:Notify({ Title = opciones.titulo, Text = nombre .. ".json", Duration = 3 })
    end
    return true
end

function SM:Load(nombre)
    return cargarDesdeArchivo(SM.Folder, nombre, { contexto = "Load", titulo = "Configuration loaded" })
end

-- Changes the "profile" (file of configuration) active of a window:
-- saves the profile current under its name old, redirige
-- SaveConfiguration/LoadConfiguration and the autosave native
-- to the name new, and load that file if already exists.
--
--  SatUI.Savemanager:ChangeProfile(Window, "Farm")
--  SatUI.Savemanager:ChangeProfile(Window, "PvP")
--
-- Nota: the infraestructura of files multiples ALREADY existia (Save/
-- Load always aceptaron a 'name' -- podias make this to by hand
-- llamando SM:Save("Farm") and SM:Load("PvP") vos same). This is
-- only the method of conveniencia that besides updates
-- 'Window.ConfigName' for that the autosave and SaveConfiguration/
-- LoadConfiguration also apunten to the profile new.
function SM:ChangeProfile(ventana, nombre)
    if type(ventana) ~= "table" or type(nombre) ~= "string" or nombre == "" then
        SatUI:_LogError("SaveManager:ChangeProfile", "Se esperaba (Window, nombre) validos")
        return false
    end
    nombre = nombreGuardadoValido("SaveManager:ChangeProfile", nombre)
    if not nombre then return false end

    if ventana.ConfigName then
        if not SM:SaveSilent(ventana.ConfigName) and SatUI.Capabilities.Files then
            SatUI:Notify({ Title = "Profile sin guardar", Text = "Could not save the latest changes to " .. ventana.ConfigName .. ".", Kind = "Warning", Duration = 6 })
        end
    end

    ventana.ConfigName = nombre

    local existiaPerfil = SM:Load(nombre)
    if not existiaPerfil then
        -- Not is a error: is normal the first time that  uses a
        -- profile new.  warns same as for that quede claro that not
        -- cargo settings viejos (and not that fallo silenciosamente).
        SatUI:Notify({Title = "Profile nuevo", Text = "'" .. nombre .. "' no tenia guardado previo", Duration = 3})
    end
    return true
end

-- Same as that Load, but without notification visual (for the load
-- automatica to the iniciar the script).
function SM:LoadSilent(nombre, sinNotificar)
    return cargarDesdeArchivo(SM.Folder, nombre, { contexto = "LoadSilent", titulo = "Configuration loaded", silencioso = sinNotificar })
end

function SM:List()
    if not (fsDisponible() and type(listfiles) == "function") then return {} end
    local resultado = {}
    local ok, archivos = pcall(listfiles, SM.Folder)
    if ok then
        for _, ruta in ipairs(archivos) do
            local nombre = ruta:match("([^/\\]+)%.json$")
            if nombre then table.insert(resultado, nombre) end
        end
    end
    return resultado
end

-- Elimina a file of profile saved. Not touches SatUI.Flags nor the
-- window current: only borra the .json in disco. If the profile borrado
-- is the that the window has active (window.ConfigName), the
-- caller is responsable of decidir that make after (e.g.: change to
-- "default").
function SM:Delete(nombre)
    nombre = nombreGuardadoValido("SaveManager:Delete", nombre)
    if not nombre then return false end
    if not (fsDisponible() and type(isfile) == "function" and type(delfile) == "function") then
        return false
    end
    local ruta = SM.Folder .. "/" .. nombre .. ".json"
    if not isfile(ruta) then
        return false
    end
    local ok, err = pcall(delfile, ruta)
    if not ok then
        SatUI:_LogError("SaveManager:Delete (delfile)", err)
        return false
    end
    return true
end

-- ══════════════════════════════════════════════════════════════
--  SAVED EXCLUSIVO OF THE TAB "BUILTIN"
-- ══════════════════════════════════════════════════════════════
-- System INDEPENDIENTE of the saved of profiles of above. Only
-- incluye the Flags marcados with SatUI:MarkAsUI(flag) -- theme,
-- state of the search box, any other setting own of the interface.
-- Lives in its own carpeta (SM.UIFolder) for that never  mezcle,
-- liste o sobreescriba together with the profiles of script (SM:Save/
-- Load/List/Delete of above, that to its time already excluyen these
-- flags automatically -- see 'soloUI' in empaquetarFlagsParaGuardar).

function SM:Duplicate(origen, destino)
    local okO, nombreO = nombrePerfilValido(origen)
    local okD, nombreD = nombrePerfilValido(destino)
    if not (okO and okD) then return false, "Invalid profile name" end
    if not (fsDisponible() and type(isfile) == "function") then return false, "Executor sin soporte de archivos" end
    asegurarCarpeta()
    local rutaO = SM.Folder .. "/" .. nombreO .. ".json"
    local rutaD = SM.Folder .. "/" .. nombreD .. ".json"
    if not isfile(rutaO) then return false, "No existe el perfil de origen" end
    if isfile(rutaD) then return false, "Ya existe un perfil con ese nombre" end
    local ok, err = pcall(function() writefile(rutaD, readfile(rutaO)) end)
    if not ok then
        SatUI:_LogError("SaveManager:Duplicate", err)
        return false, "No se pudo copiar el perfil"
    end
    return true
end

function SM:Rename(origen, destino)
    local ok, motivo = SM:Duplicate(origen, destino)
    if not ok then return false, motivo end
    local _, nombreO = nombrePerfilValido(origen)
    if not SM:Delete(nombreO) then return true, "Copied, pero no se pudo borrar el original" end
    return true
end

function SM:Export(nombre)
    local okN, nombreLimpio = nombrePerfilValido(nombre)
    if not okN then return nil, "Invalid profile name" end
    if not (fsDisponible() and type(isfile) == "function") then return nil, "Executor sin soporte de archivos" end
    local ruta = SM.Folder .. "/" .. nombreLimpio .. ".json"
    if not isfile(ruta) then return nil, "No existe el perfil" end
    local okL, texto = pcall(readfile, ruta)
    if not okL then return nil, "No se pudo leer el perfil" end
    local copiado = false
    if SatUI._copiarPortapapeles then
        copiado = (pcall(SatUI._copiarPortapapeles, texto))
    end
    return texto, copiado
end

function SM:Import(nombre, texto, sobreescribir)
    local okN, nombreLimpio = nombrePerfilValido(nombre)
    if not okN then return false, "Invalid profile name" end
    if type(texto) ~= "string" or texto:match("^%s*$") then return false, "No hay texto para importar" end
    if #texto > 200000 then return false, "El texto es demasiado grande" end
    if not (fsDisponible() and type(isfile) == "function") then return false, "Executor sin soporte de archivos" end
    local okJ, datos = pcall(function() return HttpService:JSONDecode(texto) end)
    if not okJ or type(datos) ~= "table" then return false, "The text is not a valid profile" end
    asegurarCarpeta()
    local ruta = SM.Folder .. "/" .. nombreLimpio .. ".json"
    if isfile(ruta) and not sobreescribir then return false, "Ya existe un perfil con ese nombre" end
    local ok, err = pcall(writefile, ruta, texto)
    if not ok then
        SatUI:_LogError("SaveManager:Import", err)
        return false, "No se pudo guardar el perfil"
    end
    return true
end

function SM:SaveUI(nombre)
    nombre = nombreGuardadoValido("SaveManager:SaveUI", nombre, true)
    if not nombre then return false end
    if not fsDisponible() then
        SatUI:Notify({Title = "SaveManager", Text = "Executor sin soporte de archivos.", Duration = 4})
        return false
    end
    asegurarCarpetaUI()
    local ruta = SM.UIFolder .. "/" .. nombre .. ".json"
    local huboCambios = true
    local ok, err = pcall(function()
        local datos = empaquetarFlagsParaGuardar(_flagsReales, true)
        local json = HttpService:JSONEncode(datos)

        -- Same verificacion manual that SM:Save: if the file already
        -- has exactly these values, not  reescribe, and 
        -- notifica that already was to the dia in time of "saved" generico.
        if type(isfile) == "function" and isfile(ruta) then
            local okLeer, jsonExistente = pcall(readfile, ruta)
            if okLeer and jsonExistente == json then
                huboCambios = false
            end
        end

        if huboCambios then
            writefile(ruta, json)
        end
    end)
    if ok then
        if huboCambios then
            SatUI:Notify({Title = "Preinstalada guardada", Text = nombre .. ".json", Duration = 3})
        else
            SatUI:Notify({Title = "✅ Already up to date", Text = nombre .. ".json sin cambios pendientes", Duration = 3})
        end
    else
        SatUI:_LogError("SaveManager:SaveUI", err)
        SatUI:Notify({Title = "❌ No se pudo guardar", Text = tostring(err):sub(1, 100), Duration = 5})
    end
    return ok
end

function SM:LoadUI(nombre)
    return cargarDesdeArchivo(SM.UIFolder, nombre, { contexto = "LoadUI", titulo = "Preinstalada cargada", soloUI = true })
end

-- List the .json saved of the tab Builtin (same logic
-- that SM:List, but apuntando to SM.UIFolder).
function SM:ListUI()
    if not (fsDisponible() and type(listfiles) == "function") then return {} end
    local resultado = {}
    local ok, archivos = pcall(listfiles, SM.UIFolder)
    if ok then
        for _, ruta in ipairs(archivos) do
            local nombre = ruta:match("([^/\\]+)%.json$")
            if nombre then table.insert(resultado, nombre) end
        end
    end
    return resultado
end

-- Elimina a saved of Builtin. Same logic defensiva that
-- SM:Delete, apuntando to SM.UIFolder.
function SM:DeleteUI(nombre)
    nombre = nombreGuardadoValido("SaveManager:DeleteUI", nombre)
    if not nombre then return false end
    if not (fsDisponible() and type(isfile) == "function" and type(delfile) == "function") then
        return false
    end
    local ruta = SM.UIFolder .. "/" .. nombre .. ".json"
    if not isfile(ruta) then
        return false
    end
    local ok, err = pcall(delfile, ruta)
    if not ok then
        SatUI:_LogError("SaveManager:DeleteUI (delfile)", err)
        return false
    end
    return true
end


-- ══════════════════════════════════════════════════════════════
--  THEME MANAGER
-- ══════════════════════════════════════════════════════════════
SatUI.ThemeManager = {}
local TM = SatUI.ThemeManager
TM.Themes = Themes.List

local transparenciaBaseBorde = setmetatable({}, {__mode = "k"})

-- Luminancia relativa and contrast (WCAG) between two colors.
local function luminanciaRelativa(color)
    local function canal(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * canal(color.R) + 0.7152 * canal(color.G) + 0.0722 * canal(color.B)
end
local function contrasteColores(a, b)
    local la, lb = luminanciaRelativa(a), luminanciaRelativa(b)
    if la < lb then la, lb = lb, la end
    return (la + 0.05) / (lb + 0.05)
end

-- Palette complete to partir of a color base (the accent). The fondos toman the
-- tono of the color with poca saturacion; the text exits of the luminancia.
local function derivarTema(base, claro)
    local tono, saturacion = base:ToHSV()
    local tinte = math.clamp(saturacion, 0.12, 0.35) * (claro and 0.2 or 0.45)
    local function fondo(valor, factor) return Color3.fromHSV(tono, tinte * (factor or 1), valor) end
    local blanco, negro = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
    if claro then
        return {
            Accent = base, AccentLight = base:Lerp(blanco, 0.3), Highlight = base:Lerp(negro, 0.45),
            Background = fondo(0.86), BackgroundDark = fondo(0.78), BackgroundLight = fondo(0.94),
            Panel = fondo(0.99, 0.5), LightPanel = fondo(0.94), Row = fondo(0.91), Input = fondo(0.87),
            Border = fondo(0.78), Off = Color3.fromRGB(180, 180, 180),
            Text = Color3.fromRGB(25, 25, 30), TextDark = Color3.fromRGB(20, 20, 20),
        }
    end
    return {
        Accent = base, AccentLight = base:Lerp(blanco, 0.3), Highlight = base:Lerp(blanco, 0.6),
        Background = fondo(0.21), BackgroundDark = fondo(0.14), BackgroundLight = fondo(0.26),
        Panel = fondo(0.09), LightPanel = fondo(0.13), Row = fondo(0.14), Input = fondo(0.07),
        Border = fondo(0.05, 0.5), Off = Color3.fromRGB(60, 60, 60),
        Text = Color3.fromRGB(240, 240, 240), TextDark = Color3.fromRGB(230, 230, 230),
    }
end

function TM:ApplyTheme(nombreOTabla)
    local tabla = nombreOTabla
    if type(nombreOTabla) == "string" then
        tabla = self.Themes[nombreOTabla]
    elseif typeof(nombreOTabla) == "Color3" then
        tabla = derivarTema(nombreOTabla, false)  -- a Color3: theme oscuro derivado of that accent
    elseif type(nombreOTabla) == "table" and typeof(nombreOTabla.Base) == "Color3" then
        tabla = derivarTema(nombreOTabla.Base, nombreOTabla.Light == true)  -- { Base = Color3, Light = true }
    end
    if type(tabla) ~= "table" then
        advertirDev("ApplyTheme", tostring(nombreOTabla), "unknown theme: no change was applied.")
        return
    end
    for clave, valor in pairs(tabla) do Theme[clave] = valor end
    local fondoTema = tabla.Background
    local temaClaro = typeof(fondoTema) == "Color3" and (0.299 * fondoTema.R + 0.587 * fondoTema.G + 0.114 * fondoTema.B) >= 0.5
    local neutros = temaClaro and Themes.SemanticLight or Themes.SemanticDark
    for _, clave in ipairs({ "Achieved", "Notice", "Danger", "Info" }) do
        if tabla[clave] == nil then Theme[clave] = neutros[clave] end
    end

    -- Transicion suave of colors: only if the window already is visible (to the
    -- armarse, o to the restore the theme saved under the splash,  applies
    -- direct) and only for it that  ve: it that this inside of a tab
    -- hides  asigna direct (not vale the pena animate cientos of
    -- instances that nadie this viendo).
    local animar = SatUI._ventanaRevelada == true
    local paginasOcultas = {}
    if animar then
        local activa = _G.SatUI_ActiveInstance
        local ventana = activa and activa.Window
        if ventana and ventana.Tabs then
            for _, tab in ipairs(ventana.Tabs) do
                if tab.Page2 and not tab.Page2.Visible then
                    table.insert(paginasOcultas, tab.Page2)
                end
            end
        end
    end
    local function estaEnPaginaOculta(instancia)
        for _, pagina in ipairs(paginasOcultas) do
            if instancia:IsDescendantOf(pagina) then return true end
        end
        return false
    end

    -- SatUI.Options.AutoContrast: the text that not arrives to 4.5:1 with the
    -- fondos of the theme happens to white o black (the that more contrast gives).
    if SatUI.Options.AutoContrast == true then
        local fondos = {}
        for _, clave in ipairs({ "Panel", "Row", "Background" }) do
            if typeof(Theme[clave]) == "Color3" then fondos[#fondos + 1] = Theme[clave] end
        end
        local function peorContraste(color)
            local peor = math.huge
            for _, fondoTema in ipairs(fondos) do peor = math.min(peor, contrasteColores(color, fondoTema)) end
            return peor
        end
        local blanco, negro = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
        for _, clave in ipairs({ "Text", "TextDark" }) do
            local color = Theme[clave]
            if typeof(color) == "Color3" and #fondos > 0 and peorContraste(color) < 4.5 then
                Theme[clave] = peorContraste(blanco) >= peorContraste(negro) and blanco or negro
            end
        end
    end

    for _, entrada in ipairs(registroTema) do
        if entrada.instancia and entrada.instancia.Parent then
            local nuevoValor
            if type(entrada.claveTema) == "function" then
                local ok, resultado = pcall(entrada.claveTema)
                if ok then nuevoValor = resultado end
            else
                nuevoValor = Theme[entrada.claveTema]
            end
            if nuevoValor ~= nil then
                intentarSilencioso(
                    "ThemeManager: aplicar " .. tostring(entrada.propiedad),
                    function()
                        local instancia, propiedad = entrada.instancia, entrada.propiedad
                        if animar and typeof(nuevoValor) == "Color3"
                        and typeof(instancia[propiedad]) == "Color3"
                        and not estaEnPaginaOculta(instancia) then
                            Utils.Tween(instancia, {[propiedad] = nuevoValor}, SatUI.Motion.Page,
                                SatUI.Motion.EaseSmooth, Enum.EasingDirection.InOut)
                        else
                            instancia[propiedad] = nuevoValor
                        end
                    end
                )
            end
        end
    end

    local bordeAdaptativo = SatUI.Options.BordeAdaptativo == true
    if bordeAdaptativo or next(transparenciaBaseBorde) ~= nil then
        local fondo = Theme.Background
        local oscuro = true
        if typeof(fondo) == "Color3" then
            oscuro = (0.299 * fondo.R + 0.587 * fondo.G + 0.114 * fondo.B) < 0.5
        end
        for _, entrada in ipairs(registroTema) do
            local trazo = entrada.instancia
            if entrada.claveTema == "Border" and trazo and trazo.Parent and trazo:IsA("UIStroke") then
                local base = transparenciaBaseBorde[trazo]
                if not bordeAdaptativo then
                    if base then
                        trazo.Transparency = base
                        transparenciaBaseBorde[trazo] = nil
                    end
                elseif base or trazo.Transparency < 0.99 then
                    base = base or trazo.Transparency
                    transparenciaBaseBorde[trazo] = base
                    trazo.Transparency = oscuro and (base + (1 - base) * 0.3) or (base * 0.6)
                end
            end
        end
    end

    -- Sincronizar the selector of temas of the bar side in ALL the
    -- windows that it tengan, without import from where  aplico the theme.
    local nombreAplicado = type(nombreOTabla) == "string" and nombreOTabla or nil
    for ventana in pairs(_ventanasConSelectorTemas) do
        if ventana._SincronizarSelectorTemas then
            pcall(ventana._SincronizarSelectorTemas, nombreAplicado)
        end
    end

    SatUI.Events.ThemeChanged:Fire(nombreAplicado)
end

function TM:AddTheme(nombre, tabla)
    if type(nombre) == "string" and type(tabla) == "table" then
        self.Themes[nombre] = tabla
    end
end

function TM:SaveCurrentTheme()
    if not fsDisponible() then return false end
    asegurarCarpeta()
    local ok, json = pcall(function()
        -- Saves the colors more importantes of the theme current
        local datos = {}
        for clave, valor in pairs(Theme) do
            datos[clave] = {valor.R, valor.G, valor.B}
        end
        return HttpService:JSONEncode(datos)
    end)
    if not ok then return false end
    return pcall(writefile, SM.Folder .. "/tema.json", json)
end


-- ══════════════════════════════════════════════════════════════
--  DATA OWN — a only file in time of one by each cosa
-- ══════════════════════════════════════════════════════════════
;(function()
    local ARCHIVO = "SatUI_data.json"
    local memoria, migrado = {}, false

    local function cargar()
        local ok, datos = pcall(function() return HttpService:JSONDecode(readfile(ARCHIVO)) end)
        if ok and type(datos) == "table" then memoria = datos end
        return memoria
    end
    local function escribir()
        return (pcall(function() writefile(ARCHIVO, HttpService:JSONEncode(memoria)) end))
    end
    -- Happens the files sueltos of versiones anteriores and the borra.
    local function migrar()
        if migrado then return end
        migrado = true
        if type(isfile) ~= "function" or type(delfile) ~= "function" then return end
        cargar()
        local viejos = {
            estilo = "SatUI_style.txt", reportes = "SatUI_reports.json",
            soporte_visto = "SatUI_support_visto.txt",
            ultimo_error = "SatUI_last_error.txt", ultimo_sugerencia = "SatUI_last_sugerencia.txt",
            avisado_error = "SatUI_notified_error.txt", avisado_sugerencia = "SatUI_notified_sugerencia.txt",
        }
        viejos["aviso_" .. game.PlaceId] = "SatUI_notice_" .. game.PlaceId .. ".txt"
        local hallados = {}
        for clave, archivo in pairs(viejos) do
            local ok, valor = pcall(function() return isfile(archivo) and readfile(archivo) or nil end)
            if ok and valor then
                if memoria[clave] == nil then memoria[clave] = valor end
                table.insert(hallados, archivo)
            end
        end
        -- Only  borran if the file new quedo escrito.
        if #hallados > 0 and escribir() then
            for _, archivo in ipairs(hallados) do pcall(delfile, archivo) end
        end
        -- This already not it uses none version.
        pcall(function()
            if isfile("SatUI_last_reporte.txt") then delfile("SatUI_last_reporte.txt") end
        end)
    end

    function SatUI:_ReadData(clave)
        migrar()
        return cargar()[clave]
    end
    function SatUI:_SaveData(clave, valor)
        migrar()
        cargar()[clave] = tostring(valor)
        escribir()
    end
end)()

-- ══════════════════════════════════════════════════════════════
--  SOPORTE — aviso of posible desactualizacion, reportes and respuestas
-- ══════════════════════════════════════════════════════════════
-- Goes inside of a function own for not gastar registros locales of the
-- bloque main of the library.
;(function()
    local WAIT = 1800 -- 30 min, by separate for errors and sugerencias
    local MAXIMO = 2500
    local DURA_TICKET = 60 * 60 * 24 * 30
    local ARCHIVO_TICKETS = "reportes"
    local TLDS = { "com", "net", "org", "gg", "io", "xyz", "ly", "me", "co", "app", "dev", "link" }
    local NOMBRE_ESTADO = {
        pendiente = "Pending review", aceptado = "Aceptado",
        pospuesto = "Pospuesto", rechazado = "Rechazado", resuelto = "Resuelto",
    }
    local enviando, vigilando, nombreJuego = false, nil, nil
    local borradores, ultimos, programados, tickets = {}, {}, {}, nil

    local function leer(clave)
        return SatUI:_ReadData(clave)
    end
    local function escribir(clave, valor)
        SatUI:_SaveData(clave, valor)
    end
    local function avisar(titulo, texto, tipo, alTocar)
        SatUI:Notify({ Title = titulo, Text = texto, Kind = tipo, Duration = alTocar and 12 or 6, AlClick = alTocar })
    end

    -- ── Wait between envios ──
    local function categoria(tipo)
        return tipo == "Sugerencia" and "sugerencia" or "error"
    end
    local function ultimoEnvio(cat)
        return math.max(tonumber(leer("ultimo_" .. cat)) or 0, ultimos[cat] or 0)
    end
    local function segundosRestantes(cat)
        return math.max(0, ultimoEnvio(cat) + WAIT - os.time())
    end
    local function reloj(segundos)
        return ("%02d:%02d"):format(math.floor(segundos / 60), segundos % 60)
    end
    -- Warns a alone time, when ends the wait of a envio previous.
    local function programarDisponible(cat)
        local ultimo = ultimoEnvio(cat)
        local marca = "avisado_" .. cat
        if ultimo <= 0 or tonumber(leer(marca)) == ultimo then return end
        if programados[cat] then pcall(task.cancel, programados[cat]) end
        programados[cat] = task.delay(segundosRestantes(cat) + 1, function()
            programados[cat] = nil
            escribir(marca, ultimo)
            local tipo = cat == "sugerencia" and "Sugerencia" or "Error"
            avisar("Ya puedes enviar otra vez",
                (cat == "sugerencia" and "Sugerencias" or "Reportes de error") .. " disponibles. Toca para escribir.",
                nil, function() SatUI:ReportIssue(tipo) end)
        end)
        SatUI:RegisterThread(programados[cat])
    end
    local function marcarEnvio(cat)
        ultimos[cat] = os.time()
        escribir("ultimo_" .. cat, ultimos[cat])
        programarDisponible(cat)
    end

    -- ── Envio and consulta ──
    local function funcionPedir()
        return (syn and syn.request) or (http and http.request) or http_request or request
    end
    local function direccion()
        local url = (SatUI._soporte and SatUI._soporte.Url) or SatUI.ReportsUrl
        if type(url) ~= "string" or url == "" then return nil end
        return (url:gsub("/+$", ""))
    end
    local function pedirJson(opciones)
        local pedir = funcionPedir()
        if not pedir then return nil, "Tu ejecutor no permite enviar." end
        local ok, res = pcall(pedir, opciones)
        if not ok or type(res) ~= "table" then return nil, "There was no connection to the server." end
        local okJson, datos = pcall(HttpService.JSONDecode, HttpService, res.Body)
        datos = okJson and type(datos) == "table" and datos or {}
        if res.StatusCode == 200 then return datos end
        return nil, datos.msg or ("Code " .. tostring(res.StatusCode))
    end

    -- ── Mis reportes (saved in this dispositivo) ──
    local function cargarTickets()
        if tickets then return tickets end
        local ok, lista = pcall(HttpService.JSONDecode, HttpService, leer(ARCHIVO_TICKETS) or "[]")
        tickets = {}
        if ok and type(lista) == "table" then
            for _, t in ipairs(lista) do
                if type(t) == "table" and os.time() - (t.fecha or 0) < DURA_TICKET then table.insert(tickets, t) end
            end
        end
        return tickets
    end
    local function guardarTickets()
        local ok, json = pcall(HttpService.JSONEncode, HttpService, tickets)
        if ok then escribir(ARCHIVO_TICKETS, json) end
    end
    local function abiertos()
        local lista = {}
        for _, t in ipairs(cargarTickets()) do
            if t.estado ~= "resuelto" and t.estado ~= "rechazado" then table.insert(lista, t) end
        end
        return lista
    end
    local function consultarEstados()
        local base, pendientes = direccion(), abiertos()
        if not base or #pendientes == 0 then return end
        local cambio = false
        -- Of 5 in 5, for that no reporte abierto  quede without consultar.
        for inicio = 1, #pendientes, 5 do
            local ids = {}
            for i = inicio, math.min(inicio + 4, #pendientes) do table.insert(ids, pendientes[i].id) end
            local datos = pedirJson({ Url = base .. "/estado?ids=" .. table.concat(ids, ","), Method = "GET" })
            if datos and type(datos.estados) == "table" then
                for i = inicio, math.min(inicio + 4, #pendientes) do
                    local t = pendientes[i]
                    local nuevo = datos.estados[t.id]
                    if NOMBRE_ESTADO[nuevo] and nuevo ~= "pendiente" and nuevo ~= t.estado then
                        t.estado, cambio = nuevo, true
                        avisar("Respuesta a tu reporte", ("«%s»: %s."):format(t.titulo, NOMBRE_ESTADO[nuevo]),
                            nuevo == "rechazado" and "Warning" or "Success", function() SatUI:MyReports() end)
                    end
                end
            end
        end
        if cambio then guardarTickets() end
    end
    -- Every 30 s during the 10 minutos siguientes to a envio; after each 2 min.
    local function vigilar(reiniciar)
        if vigilando and coroutine.status(vigilando) ~= "dead" then
            if not reiniciar then return end
            pcall(task.cancel, vigilando)
        end
        if #abiertos() == 0 then return end
        vigilando = task.spawn(function()
            task.wait(10)
            while #abiertos() > 0 do
                local ok, err = pcall(consultarEstados)
                if not ok then SatUI:_LogError("Support.consulta", err) end
                local reciente = false
                for _, t in ipairs(abiertos()) do
                    if t.estado == "pendiente" and os.time() - (t.fecha or 0) < 600 then reciente = true end
                end
                task.wait(reciente and 30 or 120)
            end
        end)
        SatUI:RegisterThread(vigilando)
    end

    local function resumenTickets(cuantos)
        local lista, lineas = cargarTickets(), {}
        for i = #lista, math.max(1, #lista - cuantos + 1), -1 do
            table.insert(lineas, "• " .. lista[i].titulo .. " — " .. (NOMBRE_ESTADO[lista[i].estado] or "Pendiente"))
        end
        return #lineas > 0 and table.concat(lineas, "\n") or "There isn't one yet."
    end

    function SatUI:MyReports()
        task.spawn(function()
            pcall(consultarEstados)
            self:Confirm({
                Title = "Mis reportes", Content = resumenTickets(5), Width = 420,
                AcceptButton = { Text = "Cerrar" },
            })
        end)
    end

    function SatUI:ReportState()
        local function linea(nombre, cat)
            local faltan = segundosRestantes(cat)
            return nombre .. ": " .. (faltan > 0 and ("disponible en " .. reloj(faltan)) or "disponible")
        end
        return linea("Errores", "error") .. "\n" .. linea("Sugerencias", "sugerencia")
            .. "\n\nMis reportes:\n" .. resumenTickets(3)
    end

    -- Explicacion complete, in paginas cortas for that entren in the movil.
    function SatUI:SupportInfo(alTerminar)
        local paginas = {
            { "What it's for", "To tell the creator about a bug, a game update, or an idea.\n\nYou'll see if it was accepted, postponed, rejected or resolved. It's not a chat and doesn't promise a timeframe." },
            { "What is shared", "Your title and explanation, the script and its versions, the game, your executor and device, and interface failures.\n\nYour username, passwords and files stay with you." },
            { "Tu tranquilidad", "Nothing is sent until you tap Send.\n\nYour connection becomes an anonymous code to prevent abuse. The creator sees part of it and can block it for 30 days." },
            { "How to send", "In detail. No links or personal data, up to 2500 characters.\n\nOne error report and one suggestion every 30 min (per network), with a daily cap. You don't need to wait for a reply to send another." },
        }
        local function mostrar(i)
            local ultima = i == #paginas
            self:Confirm({
                Title = ("%s (%d/%d)"):format(paginas[i][1], i, #paginas),
                Content = paginas[i][2],
                Width = 420,
                CancelButton = { Text = "Cerrar", Callback = alTerminar },
                AcceptButton = { Text = ultima and "Entendido" or "Siguiente", Callback = function()
                    if not ultima then mostrar(i + 1) elseif alTerminar then alTerminar() end
                end },
            })
        end
        mostrar(1)
    end

    local function recortar(texto)
        return (tostring(texto or ""):match("^%s*(.-)%s*$"))
    end
    local function contieneEnlace(texto)
        local t = texto:lower()
        if t:find("http", 1, true) or t:find("://", 1, true) or t:find("www.", 1, true) then return true end
        for _, tld in ipairs(TLDS) do
            if t:find("[%w%-]%." .. tld .. "%f[%W]") then return true end
        end
        return false
    end
    local function validador(minimo, maximo)
        return function(texto)
            local limpio = recortar(texto)
            local largo = utf8.len(limpio) or #limpio
            if largo < minimo then return false, "Escribe al menos " .. minimo .. " caracteres." end
            if largo > maximo then return false, "Maximum " .. maximo .. " caracteres." end
            if contieneEnlace(limpio) then return false, "No se permiten enlaces." end
            return true
        end
    end

    local function enviar(tipo, titulo, texto)
        local cat = categoria(tipo)
        local base = direccion()
        if not base or enviando or segundosRestantes(cat) > 0 then return end
        enviando = true
        avisar("Enviando…", "Espera unos segundos.")
        task.spawn(function()
            local ok, datos, motivo = pcall(function()
                local errores, lineas = SatUI:GetErrors(), {}
                for i = math.max(1, #errores - 4), #errores do
                    local e = errores[i]
                    table.insert(lineas, tostring(e.Context) .. ": " .. tostring(e.Message))
                end
                if not nombreJuego then
                    local okJuego, info = pcall(function()
                        return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
                    end)
                    nombreJuego = okJuego and info and info.Name or nil
                end
                local cfg = SatUI._soporte or {}
                local probada = cfg.PlaceVersion
                if type(probada) == "table" then probada = probada[game.PlaceId] end
                return pedirJson({
                    Url = base .. "/", Method = "POST",
                    Headers = { ["Content-Type"] = "application/json" },
                    Body = HttpService:JSONEncode({
                        tipo = tipo, titulo = titulo, mensaje = texto,
                        script = tostring(cfg.DisplayName or "Sin nombre"),
                        versionScript = tostring(cfg.Version or "No indicada"),
                        versionUI = SatUI.Version, ejecutor = detectarEjecutor(),
                        plataforma = SatUI.Capabilities:NombrePlataforma(),
                        juego = nombreJuego or "No disponible",
                        placeId = game.PlaceId, versionJuego = game.PlaceVersion, versionProbada = probada,
                        diagnostico = #lineas > 0 and table.concat(lineas, "\n") or "Sin errores registrados",
                    }),
                })
            end)
            enviando = false
            if ok and datos then
                borradores[cat] = nil
                marcarEnvio(cat)
                if type(datos.id) == "string" then
                    local lista = cargarTickets()
                    table.insert(lista, { id = datos.id, titulo = titulo, estado = "pendiente", fecha = os.time() })
                    while #lista > 10 do table.remove(lista, 1) end
                    guardarTickets()
                    vigilar(true)
                end
                avisar("Report enviado", "It arrived successfully. Thank you!", "Success")
            else
                local razon = tostring(ok and motivo or datos)
                -- The servidor manda: if already habia a envio,  shows the wait.
                if razon:find("esperar 30", 1, true) then marcarEnvio(cat) end
                avisar("Not sent", razon .. " Your text stays saved as long as you don't close the script.", "Error")
            end
        end)
    end

    -- Window emergente in two pasos: title and explicacion.
    function SatUI:ReportIssue(tipo)
        tipo = tipo or "Error"
        local cat = categoria(tipo)
        if not direccion() then
            return avisar("Reportes no disponibles", "The creator hasn't set up submissions yet.", "Warning")
        end
        if enviando then return avisar("Un momento", "Your previous report is being sent.") end
        local faltan = segundosRestantes(cat)
        if faltan > 0 then
            return avisar("Espera un poco", "Disponible en " .. reloj(faltan) .. ".", "Warning")
        end
        local b = borradores[cat] or { titulo = "", texto = "" }
        borradores[cat] = b
        local nombre = tipo == "Sugerencia" and "Sugerencia" or "Report"

        local pasoTexto, pasoTitulo
        local function botones(campo, siguiente, textoSiguiente, atras)
            return {
                { Text = atras and "Back" or "Cancelar", Cancelar = true, Callback = function(_, v)
                    b[campo] = v or ""
                    if atras then atras() end
                end },
                { Text = "What is sent?", Cancelar = true, Callback = function(_, v)
                    b[campo] = v or ""
                    self:SupportInfo(function() self:ReportIssue(tipo) end)
                end },
                { Text = textoSiguiente, Variant = "primary", Callback = function(_, v)
                    b[campo] = v
                    siguiente()
                end },
            }
        end
        pasoTitulo = function()
            self:Confirm({
                Title = nombre .. " (1/2): title",
                Content = "Summarize it briefly.",
                Width = 420,
                Input = { Default = b.titulo, Placeholder = tipo == "Sugerencia" and "E.g.: Button to save combos" or "Ej.: El dash no funciona", Validate = validador(5, 60) },
                Buttons = botones("titulo", pasoTexto, "Siguiente"),
            })
        end
        pasoTexto = function()
            self:Confirm({
                Title = nombre .. " (2/2): explain it",
                Content = tipo == "Sugerencia"
                    and "What do you want, where would it go and what would it be used for?"
                    or "What were you doing, what did you touch, what happened and what did you expect?",
                Width = 420,
                Input = { Area = true, Counter = MAXIMO, Default = b.texto, Placeholder = "Describe it in as much detail as you can", Validate = validador(10, MAXIMO) },
                Buttons = botones("texto", function()
                    enviar(tipo, recortar(b.titulo), recortar(b.texto))
                end, "Enviar", pasoTitulo),
            })
        end
        pasoTitulo()
    end

    -- PlaceVersion can be a number o a table { [PlaceId] = version }.
    function SatUI:_InitSupport(config)
        if config.Support == false then
            self._soporte = nil
            return
        end
        local cfg = {}
        if type(config.Support) == "table" then
            for k, v in pairs(config.Support) do cfg[k] = v end
        end
        cfg.DisplayName = cfg.DisplayName or config.Title
        -- Without Version explicita  busca a type "v1.2" in the title o subtitulo.
        if not cfg.Version then
            local texto = tostring(config.Title or "") .. " " .. tostring(config.Subtitle or "")
            cfg.Version = texto:match("%f[%a][vV]%s?(%d+[%.%d]*)")
        end
        self._soporte = cfg

        if direccion() then
            programarDisponible("error")
            programarDisponible("sugerencia")
            vigilar()
            -- Presentacion of the function: a alone time by dispositivo.
            if not leer("soporte_visto") then
                self:RegisterThread(task.delay(3, function()
                    escribir("soporte_visto", 1)
                    avisar("Nuevo: Support", "Report bugs or send ideas. Tap to find out how.", nil, function()
                        SatUI:SupportInfo(function() SatUI:ReportIssue("Error") end)
                    end)
                end))
            end
        end

        local probada = cfg.PlaceVersion
        if type(probada) == "table" then probada = probada[game.PlaceId] end
        local actual = game.PlaceVersion
        if type(probada) ~= "number" or actual <= 0 or actual <= probada then return end

        if type(cfg.AlActualizarse) == "function" then
            task.spawn(cfg.AlActualizarse, actual, probada)
        end
        self:RegisterThread(task.delay(1.5, function()
            avisar("Posiblemente desactualizado",
                ("The game changed (version %d, tested on %d). If something breaks, please report it."):format(actual, probada))
            -- The window emergente exits a alone time by each version new.
            local marca = "aviso_" .. game.PlaceId
            if tonumber(leer(marca)) == actual then return end
            escribir(marca, actual)
            self:Confirm({
                Title = "Posiblemente desactualizado",
                Content = "The game was updated. The script may keep working. Do you want to notify the creator?",
                CancelButton = { Text = "Ahora no" },
                AcceptButton = { Text = "Avisar", Callback = function()
                    self:ReportIssue("The game was updated")
                end },
            })
        end))
    end
end)()

-- ══════════════════════════════════════════════════════════════
--  STYLE VISUAL elegido by the user
-- ══════════════════════════════════════════════════════════════
function SatUI:GetSavedStyle()
    if self._estiloGuardado == nil then
        local ok, v = pcall(function() return self:_ReadData("estilo") end)
        self._estiloGuardado = ok and (v == "clasico" or v == "moderno" or v == "premium") and v or false
    end
    return self._estiloGuardado or nil
end

-- "clasico", "modern", "premium" o nil (the that pida each script).
function SatUI:SetVisualStyle(estilo)
    if estilo ~= "clasico" and estilo ~= "moderno" and estilo ~= "premium" then estilo = nil end
    self._estiloGuardado = estilo or false
    pcall(function() self:_SaveData("estilo", estilo or "") end)
end

-- ══════════════════════════════════════════════════════════════
--  CREACION FAST — a interface complete to partir of a list
-- ══════════════════════════════════════════════════════════════
--  local Window = SatUI:CreateQuick({ Title = "Mi script" }, {
--  { "Main",
--  { "Toggle", "Auto bloqueo", function(v) end },
--  { "Slider", "Speed", 16, 100, 16, function(v) end },
--  { "List",  "Mode", { "To", "B" }, function(v) end },
--  { "Text",  "DisplayName", function(v) end },
--  { "Button",  "Reiniciar", function() end },
--  },
--  })
--  The Flag of each control is "Tab_Name".
function SatUI:CreateQuick(config, pestanas)
    local copia = {}
    for k, v in pairs(config or {}) do copia[k] = v end
    -- As  conoce all the definicion, can return to be created alone.
    copia.OnReRun = copia.OnReRun or function() SatUI:CreateQuick(config, pestanas) end
    local Window = self:CreateWindow(copia)
    if not Window then return nil end
    for _, definicion in ipairs(pestanas or {}) do
        local nombrePestana = tostring(definicion[1])
        local Section = Window:CreateTab(nombrePestana):CreateSection(nombrePestana)
        for i = 2, #definicion do
            local c = definicion[i]
            local tipo, texto = c[1], tostring(c[2])
            local flag = nombrePestana .. "_" .. texto
            local ok, err = pcall(function()
                if tipo == "Toggle" then
                    Section:Toggle({ Text = texto, Flag = flag, Callback = c[3] })
                elseif tipo == "Slider" then
                    Section:Slider({ Text = texto, Flag = flag, Min = c[3], Max = c[4], Default = c[5], Callback = c[6] })
                elseif tipo == "List" then
                    Section:Dropdown({ Text = texto, Flag = flag, Options = c[3], Callback = c[4] })
                elseif tipo == "Text" then
                    Section:Input({ Text = texto, Flag = flag, Placeholder = "Type here", Callback = c[3] })
                elseif tipo == "Button" then
                    Section:Button({ Text = texto, Callback = c[3] })
                elseif tipo == "Checkbox" then
                    Section:Checkbox({ Text = texto, Flag = flag, Callback = c[3] })
                elseif tipo == "Options" then
                    Section:RadioGroup({ Text = texto, Flag = flag, Options = c[3], Callback = c[4] })
                elseif tipo == "Numero" then
                    Section:NumberStepper({ Text = texto, Flag = flag, Min = c[3], Max = c[4], Default = c[5], Callback = c[6] })
                elseif tipo == "Color" then
                    Section:ColorPicker({ Text = texto, Flag = flag, Default = c[3], Callback = c[4] })
                elseif tipo == "Key" then
                    Section:Keybind({ Text = texto, Flag = flag, Default = c[3], Callback = c[4] })
                elseif tipo == "Progress" then
                    Section:Progress({ Text = texto, Flag = flag, Default = c[3] })
                elseif tipo == "Info" then
                    Section:Paragraph({ Title = texto, Content = c[3] })
                elseif tipo == "Separador" then
                    Section:Divider({ Text = texto })
                else
                    error("tipo desconocido: " .. tostring(tipo))
                end
            end)
            if not ok then SatUI:_LogError("CreateQuick (" .. flag .. ")", err) end
        end
    end
    return Window
end

-- ══════════════════════════════════════════════════════════════
--  RESCATE — the same soporte aislado, activado from the library
-- ══════════════════════════════════════════════════════════════
;(function()
    local ENVIRONMENT = (type(getgenv) == "function" and getgenv()) or _G
    -- DisplayName with the that THIS copy appears in the console (changes according to as  cargue).
    local okFuente, fuente = pcall(function() return debug.info(1, "s") end)
    local modulo, pedido = nil, false
    local crearOriginal = SatUI.CreateWindow

    local function preparar(config)
        if pedido then return end
        pedido = true
        task.spawn(function()
            local ok, r = pcall(function()
                return ENVIRONMENT.SatUI_Rescue or loadstring(game:HttpGet(SatUI.RescueUrl))()
            end)
            if not ok or type(r) ~= "table" then return end
            modulo = r
            if r.registrarFuente and okFuente then r.registrarFuente(fuente) end
            if r.Datos.Script == "Sin nombre" then
                r.Datos.Script = tostring(config.Title or "Sin nombre")
                r.Datos.Version = tostring(type(config.Support) == "table" and config.Support.Version or "No indicada")
            end
            r.Datos.SatUI = SatUI.Version
            r.vigilar()
        end)
    end

    function SatUI:CreateWindow(config, ...)
        local activo = (type(config) ~= "table" or config.Support ~= false) and SatUI.RescueUrl ~= ""
        if activo then preparar(type(config) == "table" and config or {}) end
        local r = table.pack(xpcall(crearOriginal, debug.traceback, self, config, ...))
        if not r[1] then
            if activo then
                task.spawn(function()
                    local limite = os.clock() + 15
                    while not modulo and os.clock() < limite do task.wait(0.2) end
                    if modulo then modulo.avisar("al crear la ventana", r[2]) end
                end)
            end
            error(r[2], 0)
        end
        return table.unpack(r, 2, r.n)
    end
end)()

-- ══════════════════════════════════════════════════════════════
--  FIN OF THE LIBRARY —  returns the table for usage external
-- ══════════════════════════════════════════════════════════════
-- Usage from tu script:
--  local SatUI = loadstring(game:HttpGet("https://raw.githubusercontent.com/s4tr1x/SatUI/refs/heads/main/SatUI.lua"))()
--  local Window = SatUI:CreateWindow({ Title = "Mi Script" })
--  local Tab = Window:CreateTab("Main", "🏠")
--  local Section = Tab:CreateSection("Options")
--  Section:Toggle({ Text = "Mi Toggle", Callback = function(v) end })
--
-- AUTO-CLEANUP (avoids duplicados to the re-ejecutar the script):
-- SatUI:CreateWindow() already cleans automatically EVERYTHING it that there is
-- quedado of a execution previous. For that also limpie the
-- recursos of TU script (e.g.. a ESP with RenderStepped, Drawing, etc.),
-- registralos thus barely the crees:
--  SatUI:RegisterConnection(RunService.RenderStepped:Connect(miLoop))
--  SatUI:RegisterThread(task.spawn(miFuncion))
--  SatUI:RegisterDrawing(Drawing.new("Line"))
--  SatUI:RegisterInstance(algunaInstanciaSuelta)
return SatUI
