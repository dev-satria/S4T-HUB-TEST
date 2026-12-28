--!strict
--[[
    S4T HUB — Roblox UI Library
    Creator: S4TR1X
    Version: 1.0.0
    Description: Modern, modular, mobile-friendly UI library for Roblox.
    
    API Example:
        local Library = loadstring(game:HttpGet("RAW_URL"))()
        local Window = Library:CreateWindow({ Title = "S4T HUB", Subtitle = "Created by S4TR1X" })
        local Tab = Window:AddTab("Main", "home")
        local Section = Tab:AddSection("General")
        Section:AddButton({ Text = "Click", Callback = function() print("Hi") end })
]]

--=====================================================================
-- SERVICES
--=====================================================================
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

--=====================================================================
-- GUARD: Single instance
--=====================================================================
if _G.__S4T_HUB_LOADED then
    warn("[S4T HUB] Library already loaded. Returning existing instance.")
    return _G.__S4T_HUB_LOADED
end

--=====================================================================
-- CONSTANTS & UTILITIES
--=====================================================================
local S4T = {}
S4T.__index = S4T

local VERSION = "1.0.0"
S4T.Version = VERSION

local FONT = Enum.Font.Gotham
local FONT_BOLD = Enum.Font.GothamBold
local FONT_MED = Enum.Font.GothamMedium

local function isFiniteNumber(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        warn("[S4T HUB] Error: " .. tostring(err))
    end
    return ok, err
end

local function tween(obj, time, props, style, direction)
    if not obj or not obj.Parent then return nil end
    local info = TweenInfo.new(
        time or 0.2,
        style or Enum.EasingStyle.Quad,
        direction or Enum.EasingDirection.Out
    )
    local t = TweenService:Create(obj, info, props)
    t:Play()
    return t
end

local function new(className, props, children)
    local inst = Instance.new(className)
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then inst[k] = v end
        end
    end
    if children then
        for _, c in ipairs(children) do
            if c then c.Parent = inst end
        end
    end
    if props and props.Parent then inst.Parent = props.Parent end
    return inst
end

local function corner(radius)
    return new("UICorner", { CornerRadius = UDim.new(0, radius or 8) })
end

local function stroke(color, thickness, transparency)
    return new("UIStroke", {
        Color = color or Color3.fromRGB(255,255,255),
        Thickness = thickness or 1,
        Transparency = transparency or 0.85,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    })
end

local function padding(l, r, t, b)
    return new("UIPadding", {
        PaddingLeft = UDim.new(0, l or 0),
        PaddingRight = UDim.new(0, r or 0),
        PaddingTop = UDim.new(0, t or 0),
        PaddingBottom = UDim.new(0, b or 0),
    })
end

local function listLayout(padding_, dir, align)
    return new("UIListLayout", {
        Padding = UDim.new(0, padding_ or 6),
        FillDirection = dir or Enum.FillDirection.Vertical,
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
    })
end

--=====================================================================
-- THEME SYSTEM
--=====================================================================
local Themes = {
    Dark = {
        Background      = Color3.fromRGB(16, 17, 22),   -- #101116
        Secondary       = Color3.fromRGB(24, 26, 34),   -- #181A22
        Element         = Color3.fromRGB(32, 35, 45),   -- #20232D
        ElementHover    = Color3.fromRGB(42, 46, 58),
        Accent          = Color3.fromRGB(124, 92, 255), -- #7C5CFF
        Text            = Color3.fromRGB(255, 255, 255),
        SecondaryText   = Color3.fromRGB(160, 163, 177),
        Stroke          = Color3.fromRGB(255, 255, 255),
        StrokeTransparency = 0.88,
        Shadow          = Color3.fromRGB(0, 0, 0),
    },
    Light = {
        Background      = Color3.fromRGB(245, 246, 250),
        Secondary       = Color3.fromRGB(255, 255, 255),
        Element         = Color3.fromRGB(232, 234, 240),
        ElementHover    = Color3.fromRGB(220, 222, 230),
        Accent          = Color3.fromRGB(108, 77, 255),
        Text            = Color3.fromRGB(20, 22, 30),
        SecondaryText   = Color3.fromRGB(100, 104, 118),
        Stroke          = Color3.fromRGB(0, 0, 0),
        StrokeTransparency = 0.85,
        Shadow          = Color3.fromRGB(0, 0, 0),
    },
}

local CurrentThemeName = "Dark"
local Theme = Themes.Dark

-- Registry of themed UI objects
local ThemeRegistry = setmetatable({}, { __mode = "k" })

local function registerTheme(obj, role)
    if not obj then return end
    local list = ThemeRegistry[obj]
    if not list then list = {}; ThemeRegistry[obj] = list end
    table.insert(list, role)
    role.apply(Theme)
end

local function applyThemeToAll()
    for obj, list in pairs(ThemeRegistry) do
        if typeof(obj) == "Instance" and obj.Parent then
            for _, role in ipairs(list) do
                safe(role.apply, Theme)
            end
        else
            ThemeRegistry[obj] = nil
        end
    end
end

-- Theme helpers to bind properties
local function bindBg(obj, key)
    registerTheme(obj, { apply = function(t) obj.BackgroundColor3 = t[key or "Element"] end })
end
local function bindText(obj, key)
    registerTheme(obj, { apply = function(t) obj.TextColor3 = t[key or "Text"] end })
end
local function bindStroke(obj, key, transpKey)
    registerTheme(obj, { apply = function(t)
        obj.Color = t[key or "Stroke"]
        obj.Transparency = t[transpKey or "StrokeTransparency"] or 0.85
    end })
end

--=====================================================================
-- ROOT GUI
--=====================================================================
local Root = new("ScreenGui", {
    Name = "S4THub",
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    IgnoreGuiInset = true,
    DisplayOrder = 999,
})

local ok, err = pcall(function()
    Root.Parent = (gethui and gethui()) or CoreGui or PlayerGui
end)
if not ok then
    Root.Parent = PlayerGui
end

--=====================================================================
-- LIBRARY ROOT
--=====================================================================
local Flags = {}
local ConfigStore = {}
local NotifyQueue = {}
local OpenWindows = {}
local CurrentWindow = nil

--=====================================================================
-- NOTIFICATION SYSTEM
--=====================================================================
local NotificationHolder = new("Frame", {
    Name = "Notifications",
    BackgroundTransparency = 1,
    AnchorPoint = Vector2.new(1, 1),
    Position = UDim2.new(1, -16, 1, -16),
    Size = UDim2.new(0, 320, 1, -32),
    Parent = Root,
})
local NotifLayout = listLayout(8, Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Right)
NotifLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
NotifLayout.Parent = NotificationHolder

local function makeNotification(opts)
    opts = opts or {}
    local title = opts.Title or "Notification"
    local desc = opts.Description or ""
    local duration = opts.Duration or 4
    local icon = opts.Icon or "info"

    local frame = new("Frame", {
        Size = UDim2.new(0, 320, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Secondary,
        BackgroundTransparency = 0.05,
        Parent = NotificationHolder,
    })
    corner(12).Parent = frame
    local st = stroke(Theme.Accent, 1, 0.6)
    st.Parent = frame
    bindStroke(st, "Accent", nil)
    -- override stroke transparency
    registerTheme(st, { apply = function(t) st.Color = t.Accent; st.Transparency = 0.6 end })

    new("UISizeConstraint", { MaxSize = Vector2.new(320, 200), Parent = frame })
    padding(14, 14, 12, 12).Parent = frame

    local titleLbl = new("TextLabel", {
        Text = title, Font = FONT_BOLD, TextSize = 15,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -28, 0, 20),
        Parent = frame,
    })
    bindText(titleLbl, "Text")

    local closeBtn = new("TextButton", {
        Text = "×", Font = FONT_BOLD, TextSize = 20,
        TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
        Size = UDim2.new(0, 24, 0, 24), Position = UDim2.new(1, -24, 0, -4),
        Parent = frame,
    })
    bindText(closeBtn, "SecondaryText")

    local descLbl = new("TextLabel", {
        Text = desc, Font = FONT, TextSize = 13,
        TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Position = UDim2.new(0, 0, 0, 24),
        Parent = frame,
    })
    bindText(descLbl, "SecondaryText")

    -- Actions
    if opts.Actions and #opts.Actions > 0 then
        local actionRow = new("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 32),
            Position = UDim2.new(0, 0, 1, 8),
            Parent = frame,
        })
        listLayout(8, Enum.FillDirection.Horizontal).Parent = actionRow
        for _, act in ipairs(opts.Actions) do
            local b = new("TextButton", {
                Text = act.Text or "Action",
                Font = FONT_MED, TextSize = 13,
                TextColor3 = Theme.Text,
                BackgroundColor3 = Theme.Element,
                Size = UDim2.new(0, 90, 0, 30),
                AutoButtonColor = false,
                Parent = actionRow,
            })
            corner(8).Parent = b
            bindBg(b, "Element")
            bindText(b, "Text")
            b.MouseEnter:Connect(function() tween(b, 0.15, { BackgroundColor3 = Theme.ElementHover }) end)
            b.MouseLeave:Connect(function() tween(b, 0.15, { BackgroundColor3 = Theme.Element }) end)
            b.MouseButton1Click:Connect(function()
                if act.Callback then safe(act.Callback) end
                tween(frame, 0.2, { BackgroundTransparency = 1, Position = frame.Position + UDim2.new(0, 40, 0, 0) })
                task.delay(0.2, function() frame:Destroy() end)
            end)
        end
        actionRow.Size = UDim2.new(1, 0, 0, 32)
        titleLbl.Size = UDim2.new(1, -30, 0, 20)
    end

    -- Entrance
    frame.Position = UDim2.new(0, 60, 0, 0)
    tween(frame, 0.28, { Position = UDim2.new(0, 0, 0, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

    local function dismiss()
        local cur = frame.Position
        tween(frame, 0.2, { Position = cur + UDim2.new(0, 60, 0, 0), BackgroundTransparency = 1 })
        task.delay(0.22, function()
            if frame and frame.Parent then frame:Destroy() end
        end)
    end

    closeBtn.MouseButton1Click:Connect(dismiss)
    if duration > 0 then
        task.delay(duration, dismiss)
    end

    return frame
end

function S4T:Notify(opts)
    opts = opts or {}
    if type(opts) == "string" then opts = { Title = "S4T HUB", Description = opts } end
    return makeNotification(opts)
end
S4T.Toast = function(self, text, duration) return self:Notify({ Description = text, Duration = duration or 3 }) end

function S4T:Alert(opts)
    opts = opts or {}
    opts.Title = opts.Title or "Alert"
    opts.Duration = opts.Duration or 0
    return makeNotification(opts)
end

function S4T:Confirm(opts)
    opts = opts or {}
    opts.Title = opts.Title or "Confirm"
    opts.Duration = 0
    local frame = makeNotification({
        Title = opts.Title,
        Description = opts.Description or "Are you sure?",
        Duration = 0,
        Actions = {
            { Text = "Cancel", Callback = function()
                if opts.OnCancel then safe(opts.OnCancel) end
            end },
            { Text = "Confirm", Callback = function()
                if opts.OnConfirm then safe(opts.OnConfirm) end
            end },
        }
    })
    return frame
end

--=====================================================================
-- THEME API
--=====================================================================
function S4T:SetTheme(name)
    if type(name) ~= "string" or not Themes[name] then
        warn("[S4T HUB] Unknown theme: " .. tostring(name))
        return false
    end
    CurrentThemeName = name
    Theme = Themes[name]
    applyThemeToAll()
    return true
end

function S4T:ToggleTheme()
    self:SetTheme(CurrentThemeName == "Dark" and "Light" or "Dark")
end

function S4T:SetAccent(color)
    if typeof(color) ~= "Color3" then
        warn("[S4T HUB] SetAccent expects Color3")
        return false
    end
    Theme.Accent = color
    applyThemeToAll()
    return true
end

function S4T:RegisterTheme(name, tbl)
    if type(name) ~= "string" or type(tbl) ~= "table" then return false end
    -- Fill missing with Dark defaults
    for k, v in pairs(Themes.Dark) do
        if tbl[k] == nil then tbl[k] = v end
    end
    Themes[name] = tbl
    return true
end

function S4T:GetTheme()
    return Theme, CurrentThemeName
end

--=====================================================================
-- CONFIG SYSTEM
--=====================================================================
-- Storage via Attributes on the Root (works without filesystem, persists per session via Player attributes)
local CONFIG_ATTR_PREFIX = "S4T_CFG_"

local function getConfigKey(name)
    return CONFIG_ATTR_PREFIX .. tostring(name)
end

function S4T:SaveConfig(name)
    name = tostring(name or "default")
    local payload = { flags = {}, theme = CurrentThemeName }
    for k, v in pairs(Flags) do
        if typeof(v) == "Color3" then
            payload.flags[k] = { type = "Color3", r = v.R, g = v.G, b = v.B }
        elseif typeof(v) == "boolean" or typeof(v) == "number" or typeof(v) == "string" then
            payload.flags[k] = v
        elseif typeof(v) == "table" then
            payload.flags[k] = v -- shallow copy for multi-dropdown
        end
    end
    local ok, encoded = pcall(function() return HttpService:JSONEncode(payload) end)
    if not ok then
        warn("[S4T HUB] SaveConfig: encode failed: " .. tostring(encoded))
        return false
    end
    pcall(function()
        LocalPlayer:SetAttribute(getConfigKey(name), encoded)
    end)
    ConfigStore[name] = payload
    return true
end

function S4T:LoadConfig(name)
    name = tostring(name or "default")
    local payload
    local ok = pcall(function()
        local raw = LocalPlayer:GetAttribute(getConfigKey(name))
        if raw then
            payload = HttpService:JSONDecode(raw)
        end
    end)
    if not payload then payload = ConfigStore[name] end
    if not payload then
        warn("[S4T HUB] LoadConfig: config '" .. name .. "' not found.")
        return false
    end
    -- Re-apply flags
    for flag, value in pairs(payload.flags or {}) do
        local encodedValue = value
        if type(value) == "table" and value.type == "Color3" then
            encodedValue = Color3.new(value.r, value.g, value.b)
        end
        Flags[flag] = encodedValue
        if self._flagCallbacks and self._flagCallbacks[flag] then
            safe(self._flagCallbacks[flag], encodedValue)
        end
    end
    if payload.theme then self:SetTheme(payload.theme) end
    ConfigStore[name] = payload
    return true
end

function S4T:GetConfig(name)
    name = tostring(name or "default")
    return ConfigStore[name]
end

function S4T:SetConfig(name, data)
    if type(name) ~= "string" or type(data) ~= "table" then return false end
    ConfigStore[name] = data
    return true
end

function S4T:SetFlag(flag, value)
    Flags[flag] = value
    if self._flagCallbacks and self._flagCallbacks[flag] then
        safe(self._flagCallbacks[flag], value)
    end
end

function S4T:GetFlag(flag)
    return Flags[flag]
end

--=====================================================================
-- WINDOW SYSTEM
--=====================================================================
local Window = {}
Window.__index = Window

local function makeMinimizeCloseButtons(parent, windowRef)
    local btns = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 60, 0, 30),
        Position = UDim2.new(1, -70, 0, 12),
        Parent = parent,
    })
    listLayout(6, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Right).Parent = btns

    local function makeBtn(txt, cb)
        local b = new("TextButton", {
            Text = txt, Font = FONT_BOLD, TextSize = 16,
            TextColor3 = Theme.SecondaryText,
            BackgroundColor3 = Theme.Element,
            Size = UDim2.new(0, 26, 0, 26),
            AutoButtonColor = false,
            Parent = btns,
        })
        corner(8).Parent = b
        bindBg(b, "Element")
        bindText(b, "SecondaryText")
        b.MouseEnter:Connect(function() tween(b, 0.15, { BackgroundColor3 = Theme.ElementHover }) end)
        b.MouseLeave:Connect(function() tween(b, 0.15, { BackgroundColor3 = Theme.Element }) end)
        b.MouseButton1Click:Connect(function() if cb then safe(cb) end end)
        return b
    end
    makeBtn("–", function() windowRef:_minimize() end)
    makeBtn("×", function() windowRef:Close() end)
    return btns
end

function S4T:CreateWindow(opts)
    opts = opts or {}
    local title = opts.Title or "S4T HUB"
    local subtitle = opts.Subtitle or "Created by S4TR1X"
    local width = isFiniteNumber(opts.Width) and opts.Width or 560
    local height = isFiniteNumber(opts.Height) and opts.Height or 400

    -- Mobile scaling
    local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1920, 1080)
    local isMobile = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
    local scale = 1
    if viewport.X < 700 then scale = math.clamp(viewport.X / 700, 0.65, 1) end
    width = math.floor(width * scale)
    height = math.floor(height * scale)

    local win = setmetatable({
        _connections = {},
        _tabs = {},
        _currentTab = nil,
        _minimized = false,
        _props = { Title = title, Subtitle = subtitle, Width = width, Height = height },
        _isMobile = isMobile,
    }, Window)

    local main = new("Frame", {
        Name = "MainWindow",
        Size = UDim2.new(0, width, 0, height),
        Position = UDim2.new(0.5, -width/2, 0.5, -height/2),
        BackgroundColor3 = Theme.Background,
        BorderSizePixel = 0,
        Parent = Root,
        Active = true,
        Draggable = true,
    })
    win._main = main
    corner(16).Parent = main
    bindBg(main, "Background")
    local mainStroke = stroke(Theme.Stroke, 1, Theme.StrokeTransparency)
    mainStroke.Parent = main
    bindStroke(mainStroke)

    -- Subtle gradient overlay (liquid glass flavor)
    local grad = new("UIGradient", {
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(255,255,255)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(255,255,255)),
        }),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.5, 0.96),
            NumberSequenceKeypoint.new(1, 1),
        }),
        Rotation = 135,
        Parent = main,
    })

    -- Header
    local header = new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, 56),
        BackgroundTransparency = 1,
        Parent = main,
    })
    win._header = header
    padding(16, 16, 0, 0).Parent = header

    local iconFrame = new("Frame", {
        Name = "Icon", Size = UDim2.new(0, 30, 0, 30),
        Position = UDim2.new(0, 0, 0, 13),
        BackgroundColor3 = Theme.Accent, BackgroundTransparency = 0.15,
        Parent = header,
    })
    corner(9).Parent = iconFrame
    bindBg(iconFrame, "Accent")

    local iconGlyph = new("TextLabel", {
        Text = opts.Icon or "S", Font = FONT_BOLD, TextSize = 16,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0),
        Parent = iconFrame,
    })
    bindText(iconGlyph, "Text")

    local titleLbl = new("TextLabel", {
        Text = title, Font = FONT_BOLD, TextSize = 16,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -110, 0, 20),
        Position = UDim2.new(0, 40, 0, 10),
        Parent = header,
    })
    bindText(titleLbl, "Text")

    local subLbl = new("TextLabel", {
        Text = subtitle, Font = FONT, TextSize = 12,
        TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -110, 0, 16),
        Position = UDim2.new(0, 40, 0, 30),
        Parent = header,
    })
    bindText(subLbl, "SecondaryText")

    makeMinimizeCloseButtons(header, win)

    -- Body: sidebar (tabs) + content
    local body = new("Frame", {
        Name = "Body", Size = UDim2.new(1, 0, 1, -56),
        Position = UDim2.new(0, 0, 0, 56),
        BackgroundTransparency = 1,
        Parent = main,
    })

    -- Sidebar
    local sidebar = new("Frame", {
        Name = "Sidebar",
        Size = UDim2.new(0, 160, 1, -16),
        Position = UDim2.new(0, 8, 0, 8),
        BackgroundColor3 = Theme.Secondary, BackgroundTransparency = 0.3,
        Parent = body,
    })
    corner(12).Parent = sidebar
    bindBg(sidebar, "Secondary")
    padding(8, 8, 8, 8).Parent = sidebar
    local sideLayout = listLayout(4, Enum.FillDirection.Vertical).Parent = sidebar

    -- Tab separator
    local separator = new("Frame", {
        Name = "Sep",
        Size = UDim2.new(0, 1, 1, -16),
        Position = UDim2.new(0, 176, 0, 8),
        BackgroundColor3 = Theme.Stroke, BackgroundTransparency = 0.9,
        Parent = body,
    })
    bindBg(separator, "Stroke")

    -- Content area
    local content = new("Frame", {
        Name = "Content",
        Size = UDim2.new(1, -190, 1, -16),
        Position = UDim2.new(0, 182, 0, 8),
        BackgroundTransparency = 1,
        Parent = body,
    })
    win._content = content

    -- Draggable via header only on touch (mobile) — default draggable is fine but let's refine
    if isMobile then
        main.Draggable = false
        local dragging, startPos, startInput
        win._connections[#win._connections+1] = header.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging = true
                startPos = main.Position
                startInput = input
                input.Changed:Connect(function() end)
            end
        end)
        win._connections[#win._connections+1] = UserInputService.InputChanged:Connect(function(input)
            if dragging and input == startInput then
                local delta = input.Position - (startInput.Position - startInput.Delta)
                main.Position = startPos + UDim2.new(0, input.Delta.X, 0, input.Delta.Y)
            end
        end)
        win._connections[#win._connections+1] = UserInputService.InputEnded:Connect(function(input)
            if input == startInput then dragging = false end
        end)
    end

    -- Opening animation
    main.Size = UDim2.new(0, width, 0, 0)
    tween(main, 0.28, { Size = UDim2.new(0, width, 0, height) }, Enum.EasingStyle.Quint)

    OpenWindows[#OpenWindows+1] = win
    CurrentWindow = win
    return win
end

function Window:_minimize()
    if self._minimized then return end
    self._minimized = true
    local main = self._main
    tween(main, 0.25, { Size = UDim2.new(0, main.AbsoluteSize.X, 0, 56) }, Enum.EasingStyle.Quint)
    self:_showMinimizedBar()
end

function Window:_restore()
    if not self._minimized then return end
    self._minimized = false
    local main = self._main
    local w = self._props.Width
    local h = self._props.Height
    tween(main, 0.25, { Size = UDim2.new(0, w, 0, h) }, Enum.EasingStyle.Quint)
    if self._minBar then
        self._minBar:Destroy()
        self._minBar = nil
    end
end

function Window:_showMinimizedBar()
    if self._minBar and self._minBar.Parent then return end
    local bar = new("TextButton", {
        Text = "", Size = UDim2.new(0, 44, 0, 44),
        Position = UDim2.new(0, 16, 0, 16),
        BackgroundColor3 = Theme.Accent, AutoButtonColor = false,
        Parent = Root,
    })
    corner(12).Parent = bar
    bindBg(bar, "Accent")
    new("TextLabel", {
        Text = "S", Font = FONT_BOLD, TextSize = 18,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0), Parent = bar,
    })
    bar.MouseButton1Click:Connect(function() self:_restore() end)
    self._minBar = bar
end

function Window:Close()
    local main = self._main
    local h = main.AbsoluteSize.Y
    tween(main, 0.22, { Size = UDim2.new(0, main.AbsoluteSize.X, 0, 0) }, Enum.EasingStyle.Quint)
    task.delay(0.25, function()
        for _, c in ipairs(self._connections) do
            pcall(function() c:Disconnect() end)
        end
        if self._minBar then self._minBar:Destroy() end
        if main and main.Parent then main:Destroy() end
        for i, w in ipairs(OpenWindows) do
            if w == self then table.remove(OpenWindows, i); break end
        end
        if CurrentWindow == self then
            CurrentWindow = OpenWindows[#OpenWindows]
        end
    end)
end

function Window:SetVisible(state)
    if self._main then
        self._main.Visible = state and true or false
    end
end

--=====================================================================
-- TAB SYSTEM
--=====================================================================
local Tab = {}
Tab.__index = Tab

function Window:AddTab(name, icon)
    local tab = setmetatable({
        _name = name or "Tab",
        _icon = icon or "•",
        _sections = {},
        _window = self,
        _connections = {},
    }, Tab)

    local btn = new("TextButton", {
        Text = "",
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = Theme.Element, BackgroundTransparency = 1,
        AutoButtonColor = false,
        Parent = self._sidebar,
    })
    corner(8).Parent = btn
    padding(8, 8, 0, 0).Parent = btn

    local iconLbl = new("TextLabel", {
        Text = tab._icon, Font = FONT_BOLD, TextSize = 14,
        TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
        Size = UDim2.new(0, 22, 1, 0), Position = UDim2.new(0, 0, 0, 0),
        Parent = btn,
    })
    bindText(iconLbl, "SecondaryText")

    local nameLbl = new("TextLabel", {
        Text = tab._name, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -26, 1, 0), Position = UDim2.new(0, 26, 0, 0),
        Parent = btn,
    })
    bindText(nameLbl, "SecondaryText")

    tab._btn = btn
    tab._iconLbl = iconLbl
    tab._nameLbl = nameLbl

    -- Active state visuals
    local activeStroke = stroke(Theme.Accent, 1, 0.4)
    activeStroke.Parent = btn
    activeStroke.Enabled = false
    bindStroke(activeStroke, "Accent", nil)
    registerTheme(activeStroke, { apply = function(t) activeStroke.Color = t.Accent; activeStroke.Transparency = 0.4 end })
    tab._activeStroke = activeStroke

    btn.MouseEnter:Connect(function()
        if self._currentTab ~= tab then
            tween(btn, 0.15, { BackgroundTransparency = 0.6 })
        end
    end)
    btn.MouseLeave:Connect(function()
        if self._currentTab ~= tab then
            tween(btn, 0.15, { BackgroundTransparency = 1 })
        end
    end)
    btn.MouseButton1Click:Connect(function() self:SelectTab(tab) end)

    -- Tab content frame
    local contentFrame = new("Frame", {
        Name = "Tab_" .. tab._name,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Visible = false,
        Parent = self._content,
    })
    tab._content = contentFrame

    -- Scrolling frame
    local scroll = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = Theme.Accent,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Parent = contentFrame,
    })
    padding(4, 8, 4, 8).Parent = scroll
    listLayout(10, Enum.FillDirection.Vertical).Parent = scroll

    tab._scroll = scroll

    self._tabs[#self._tabs+1] = tab
    table.insert(self._sidebar:GetChildren(), btn) -- ordering handled by layout

    -- Auto-select first
    if not self._currentTab then
        self:SelectTab(tab)
    end
    return tab
end

function Window:SelectTab(tab)
    if not tab then return end
    if self._currentTab == tab then return end
    -- Deselect previous
    if self._currentTab then
        local prev = self._currentTab
        tween(prev._btn, 0.15, { BackgroundTransparency = 1 })
        prev._activeStroke.Enabled = false
        prev._iconLbl.TextColor3 = Theme.SecondaryText
        prev._nameLbl.TextColor3 = Theme.SecondaryText
        prev._content.Visible = false
    end
    self._currentTab = tab
    tween(tab._btn, 0.15, { BackgroundTransparency = 0.4 })
    tab._activeStroke.Enabled = true
    tab._iconLbl.TextColor3 = Theme.Accent
    tab._nameLbl.TextColor3 = Theme.Text
    tab._content.Visible = true

    -- Animate content
    tab._content.Position = UDim2.new(0, 10, 0, 0)
    tween(tab._content, 0.2, { Position = UDim2.new(0, 0, 0, 0) }, Enum.EasingStyle.Quad)
end

function Window:GetCurrentTab() return self._currentTab end

--=====================================================================
-- SECTION
--=====================================================================
local Section = {}
Section.__index = Section

function Tab:AddSection(title)
    local sec = setmetatable({
        _title = title or "Section",
        _tab = self,
        _items = {},
    }, Section)

    local outer = new("Frame", {
        Name = "Section_" .. sec._title,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Secondary, BackgroundTransparency = 0.4,
        Parent = self._scroll,
    })
    corner(10).Parent = outer
    padding(10, 10, 8, 10).Parent = outer
    local secLayout = listLayout(8, Enum.FillDirection.Vertical).Parent = outer

    local headerRow = new("Frame", {
        Size = UDim2.new(1, 0, 0, 18),
        BackgroundTransparency = 1,
        Parent = outer,
    })
    local headerLbl = new("TextLabel", {
        Text = sec._title, Font = FONT_BOLD, TextSize = 12,
        TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 1, 0), Parent = headerRow,
    })
    bindText(headerLbl, "SecondaryText")

    local divider = new("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Theme.Stroke, BackgroundTransparency = 0.9,
        Parent = outer,
    })
    bindBg(divider, "Stroke")

    sec._outer = outer
    sec._container = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Parent = outer,
    })
    listLayout(8, Enum.FillDirection.Vertical).Parent = sec._container

    return sec
end

--=====================================================================
-- COMPONENT: BUTTON
--=====================================================================
function Section:AddButton(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Button")
    local cb = opts.Callback or function() end
    local flag = opts.Flag

    local btn = new("TextButton", {
        Text = text, Font = FONT_MED, TextSize = 14,
        TextColor3 = Theme.Text,
        BackgroundColor3 = Theme.Element,
        Size = UDim2.new(1, 0, 0, 38),
        AutoButtonColor = false,
        Parent = self._container,
    })
    corner(8).Parent = btn
    bindBg(btn, "Element")
    bindText(btn, "Text")

    -- Ripple effect
    local rippleHolder = new("Frame", {
        Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
        ClipsDescendants = true, Parent = btn,
    })
    corner(8).Parent = rippleHolder

    btn.MouseButton1Click:Connect(function()
        local ripple = new("Frame", {
            Size = UDim2.new(0, 0, 0, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            BackgroundColor3 = Theme.Accent,
            BackgroundTransparency = 0.5,
            Parent = rippleHolder,
        })
        corner(100).Parent = ripple
        tween(ripple, 0.35, { Size = UDim2.new(0, btn.AbsoluteSize.X*1.6, 0, btn.AbsoluteSize.X*1.6), BackgroundTransparency = 1 })
        task.delay(0.35, function() ripple:Destroy() end)

        if cb then safe(cb) end
    end)
    btn.MouseEnter:Connect(function() tween(btn, 0.15, { BackgroundColor3 = Theme.ElementHover }) end)
    btn.MouseLeave:Connect(function() tween(btn, 0.15, { BackgroundColor3 = Theme.Element }) end)

    if flag then S4T:SetFlag(flag, false) end
    return btn
end

--=====================================================================
-- COMPONENT: TOGGLE
--=====================================================================
local Toggle = {}
Toggle.__index = Toggle

local function makeToggleLike(section, opts, isSwitch)
    opts = opts or {}
    local text = tostring(opts.Text or "Toggle")
    local default = opts.Default == true
    local cb = opts.Callback or function() end
    local flag = opts.Flag
    local state = default

    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundTransparency = 1,
        Parent = section._container,
    })

    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -60, 1, 0), Parent = row,
    })
    bindText(label, "Text")

    local track
    if isSwitch then
        track = new("TextButton", {
            Text = "", Size = UDim2.new(0, 44, 0, 22),
            Position = UDim2.new(1, -44, 0.5, -11),
            BackgroundColor3 = Theme.Element,
            AutoButtonColor = false, Parent = row,
        })
        corner(11).Parent = track
        bindBg(track, "Element")
    else
        track = new("TextButton", {
            Text = "", Size = UDim2.new(0, 40, 0, 22),
            Position = UDim2.new(1, -40, 0.5, -11),
            BackgroundColor3 = Theme.Element,
            AutoButtonColor = false, Parent = row,
        })
        corner(11).Parent = track
        bindBg(track, "Element")
    end

    local knob = new("Frame", {
        Size = UDim2.new(0, 18, 0, 18),
        Position = UDim2.new(0, 2, 0.5, -9),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        Parent = track,
    })
    corner(9).Parent = knob

    local function apply(animate)
        local targetPos = state and UDim2.new(1, -20, 0.5, -9) or UDim2.new(0, 2, 0.5, -9)
        local targetTrackColor = state and Theme.Accent or Theme.Element
        if animate then
            tween(knob, 0.18, { Position = targetPos }, Enum.EasingStyle.Quad)
            tween(track, 0.18, { BackgroundColor3 = targetTrackColor }, Enum.EasingStyle.Quad)
        else
            knob.Position = targetPos
            track.BackgroundColor3 = targetTrackColor
        end
    end

    local function toggle(value)
        if value == nil then state = not state else state = value end
        apply(true)
        if flag then Flags[flag] = state end
        if cb then safe(cb, state) end
    end

    track.MouseButton1Click:Connect(function() toggle() end)
    track.MouseEnter:Connect(function()
        if not state then tween(track, 0.15, { BackgroundColor3 = Theme.ElementHover }) end
    end)
    track.MouseLeave:Connect(function()
        if not state then tween(track, 0.15, { BackgroundColor3 = Theme.Element }) end
    end)

    -- Set default without firing callback
    apply(false)
    if flag then Flags[flag] = state end

    local obj = setmetatable({
        _state = state,
        _set = toggle,
        _flag = flag,
    }, Toggle)
    obj.Set = function(self, v) toggle(v) end
    obj.Get = function() return state end
    return obj
end

function Section:AddToggle(opts) return makeToggleLike(self, opts, false) end
function Section:AddSwitch(opts) return makeToggleLike(self, opts, true) end

--=====================================================================
-- COMPONENT: CHECKBOX
--=====================================================================
function Section:AddCheckbox(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Checkbox")
    local default = opts.Default == true
    local cb = opts.Callback or function() end
    local flag = opts.Flag
    local state = default

    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1, Parent = self._container,
    })

    local box = new("TextButton", {
        Text = "", Size = UDim2.new(0, 20, 0, 20),
        Position = UDim2.new(0, 0, 0.5, -10),
        BackgroundColor3 = Theme.Element, AutoButtonColor = false,
        Parent = row,
    })
    corner(5).Parent = box
    bindBg(box, "Element")

    local check = new("TextLabel", {
        Text = "✓", Font = FONT_BOLD, TextSize = 14,
        TextColor3 = Theme.Accent, BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0), Parent = box,
        TextTransparency = state and 0 or 1,
    })

    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -30, 1, 0), Position = UDim2.new(0, 28, 0, 0),
        Parent = row,
    })
    bindText(label, "Text")

    local function set(v)
        if v == nil then state = not state else state = v end
        tween(check, 0.15, { TextTransparency = state and 0 or 1 })
        tween(box, 0.15, { BackgroundColor3 = state and Theme.Accent or Theme.Element })
        if flag then Flags[flag] = state end
        if cb then safe(cb, state) end
    end

    box.MouseButton1Click:Connect(function() set() end)
    if state then box.BackgroundColor3 = Theme.Accent end
    if flag then Flags[flag] = state end

    return { Set = function(_, v) set(v) end, Get = function() return state end }
end

--=====================================================================
-- COMPONENT: RADIO
--=====================================================================
function Section:AddRadio(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Option")
    local default = opts.Default == true
    local cb = opts.Callback or function() end
    local flag = opts.Flag
    local state = default

    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 28),
        BackgroundTransparency = 1, Parent = self._container,
    })
    local circle = new("TextButton", {
        Text = "", Size = UDim2.new(0, 18, 0, 18),
        Position = UDim2.new(0, 0, 0.5, -9),
        BackgroundColor3 = Theme.Element, AutoButtonColor = false,
        Parent = row,
    })
    corner(9).Parent = circle
    bindBg(circle, "Element")

    local dot = new("Frame", {
        Size = UDim2.new(0, 8, 0, 8),
        Position = UDim2.new(0.5, -4, 0.5, -4),
        BackgroundColor3 = Theme.Accent, BackgroundTransparency = state and 0 or 1,
        Parent = circle,
    })
    corner(4).Parent = dot

    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -26, 1, 0), Position = UDim2.new(0, 26, 0, 0),
        Parent = row,
    })
    bindText(label, "Text")

    local function set(v)
        state = v == true
        tween(dot, 0.15, { BackgroundTransparency = state and 0 or 1 })
        if flag then Flags[flag] = state end
        if cb then safe(cb, state) end
    end

    circle.MouseButton1Click:Connect(function() set(true) end)
    if flag then Flags[flag] = state end

    return { Set = function(_, v) set(v) end, Get = function() return state end }
end

--=====================================================================
-- COMPONENT: LABEL / PARAGRAPH
--=====================================================================
function Section:AddLabel(opts)
    opts = opts or {}
    local lbl = new("TextLabel", {
        Text = tostring(opts.Text or "Label"),
        Font = FONT_MED, TextSize = opts.Size or 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 20),
        Parent = self._container,
    })
    bindText(lbl, "Text")
    return lbl
end

function Section:AddParagraph(opts)
    opts = opts or {}
    local lbl = new("TextLabel", {
        Text = tostring(opts.Text or "Paragraph"),
        Font = FONT, TextSize = opts.Size or 12,
        TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Parent = self._container,
    })
    bindText(lbl, "SecondaryText")
    return lbl
end

--=====================================================================
-- COMPONENT: DIVIDER
--=====================================================================
function Section:AddDivider()
    local d = new("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Theme.Stroke, BackgroundTransparency = 0.9,
        Parent = self._container,
    })
    bindBg(d, "Stroke")
    return d
end

--=====================================================================
-- COMPONENT: BADGE
--=====================================================================
function Section:AddBadge(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "NEW")
    local color = opts.Color or Theme.Accent
    local holder = new("Frame", {
        Size = UDim2.new(0, 0, 0, 22),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = color, BackgroundTransparency = 0.15,
        Parent = self._container,
    })
    corner(6).Parent = holder
    padding(8, 8, 0, 0).Parent = holder

    local lbl = new("TextLabel", {
        Text = text, Font = FONT_BOLD, TextSize = 11,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X,
        Parent = holder,
    })
    return holder
end

--=====================================================================
-- COMPONENT: STATUS INDICATOR
--=====================================================================
function Section:AddStatus(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Status")
    local color = opts.Color or Color3.fromRGB(80, 220, 100)
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1, Parent = self._container,
    })
    local dot = new("Frame", {
        Size = UDim2.new(0, 10, 0, 10),
        Position = UDim2.new(0, 4, 0.5, -5),
        BackgroundColor3 = color, Parent = row,
    })
    corner(5).Parent = dot
    local lbl = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 12,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -20, 1, 0), Position = UDim2.new(0, 18, 0, 0),
        Parent = row,
    })
    bindText(lbl, "Text")
    return dot
end

--=====================================================================
-- COMPONENT: INPUT (TextBox)
--=====================================================================
function Section:AddInput(opts)
    opts = opts or {}
    local placeholder = tostring(opts.Placeholder or opts.Text or "Enter text...")
    local default = tostring(opts.Default or "")
    local cb = opts.Callback or function() end
    local flag = opts.Flag

    local box = new("TextBox", {
        Text = default, PlaceholderText = placeholder,
        Font = FONT, TextSize = 13,
        TextColor3 = Theme.Text, PlaceholderColor3 = Theme.SecondaryText,
        BackgroundColor3 = Theme.Element,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 36),
        Parent = self._container,
    })
    corner(8).Parent = box
    padding(10, 10, 0, 0).Parent = box
    bindBg(box, "Element")
    bindText(box, "Text")

    box.FocusLost:Connect(function(enter)
        if flag then Flags[flag] = box.Text end
        safe(cb, box.Text, enter)
    end)
    if flag then Flags[flag] = default end
    return box
end

function Section:AddTextbox(opts) return self:AddInput(opts) end

function Section:AddSearch(opts)
    opts = opts or {}
    local box = self:AddInput({
        Placeholder = opts.Placeholder or "Search...",
        Default = opts.Default,
        Callback = opts.Callback,
        Flag = opts.Flag,
    })
    return box
end

--=====================================================================
-- COMPONENT: SLIDER
--=====================================================================
function Section:AddSlider(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Slider")
    local min = isFiniteNumber(opts.Min) and opts.Min or 0
    local max = isFiniteNumber(opts.Max) and opts.Max or 100
    if max <= min then max = min + 1 end
    local default = isFiniteNumber(opts.Default) and opts.Default or min
    default = math.clamp(default, min, max)
    local cb = opts.Callback or function() end
    local flag = opts.Flag
    local value = default
    local step = opts.Step or 1

    local holder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 52),
        BackgroundTransparency = 1, Parent = self._container,
    })

    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -60, 0, 18), Parent = holder,
    })
    bindText(label, "Text")

    local valueLbl = new("TextLabel", {
        Text = tostring(value), Font = FONT_BOLD, TextSize = 12,
        TextColor3 = Theme.Accent, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Right,
        Size = UDim2.new(0, 50, 0, 18), Position = UDim2.new(1, -50, 0, 0),
        Parent = holder,
    })
    registerTheme(valueLbl, { apply = function(t) valueLbl.TextColor3 = t.Accent end })

    local track = new("TextButton", {
        Text = "", Size = UDim2.new(1, 0, 0, 6),
        Position = UDim2.new(0, 0, 0, 28),
        BackgroundColor3 = Theme.Element, AutoButtonColor = false,
        Parent = holder,
    })
    corner(3).Parent = track
    bindBg(track, "Element")

    local fill = new("Frame", {
        Size = UDim2.new((value - min) / (max - min), 0, 1, 0),
        BackgroundColor3 = Theme.Accent, Parent = track,
    })
    corner(3).Parent = fill
    registerTheme(fill, { apply = function(t) fill.BackgroundColor3 = t.Accent end })

    local knob = new("Frame", {
        Size = UDim2.new(0, 14, 0, 14),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new((value - min) / (max - min), 0, 0.5, 0),
        BackgroundColor3 = Color3.fromRGB(255,255,255),
        Parent = track,
    })
    corner(7).Parent = knob

    local function setFromInput(x)
        local absX = track.AbsolutePosition.X
        local absW = track.AbsoluteSize.X
        if absW <= 0 then return end
        local alpha = math.clamp((x - absX) / absW, 0, 1)
        local raw = min + (max - min) * alpha
        raw = min + math.floor((raw - min) / step + 0.5) * step
        raw = math.clamp(raw, min, max)
        if raw ~= value then
            value = raw
            valueLbl.Text = tostring(math.floor(value * 100) / 100)
            local rel = (value - min) / (max - min)
            fill.Size = UDim2.new(rel, 0, 1, 0)
            knob.Position = UDim2.new(rel, 0, 0.5, 0)
            if flag then Flags[flag] = value end
            safe(cb, value)
        end
    end

    local sliding = false
    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            sliding = true
            setFromInput(input.Position.X)
        end
    end)
    local moveConn = UserInputService.InputChanged:Connect(function(input)
        if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            setFromInput(input.Position.X)
        end
    end)
    local endConn = UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            sliding = false
        end
    end)
    holder.Destroying:Connect(function()
        moveConn:Disconnect()
        endConn:Disconnect()
    end)

    valueLbl.Text = tostring(value)
    if flag then Flags[flag] = value end
    return {
        Set = function(_, v)
            if isFiniteNumber(v) then
                value = math.clamp(v, min, max)
                valueLbl.Text = tostring(value)
                local rel = (value - min) / (max - min)
                fill.Size = UDim2.new(rel, 0, 1, 0)
                knob.Position = UDim2.new(rel, 0, 0.5, 0)
                if flag then Flags[flag] = value end
            end
        end,
        Get = function() return value end,
    }
end

--=====================================================================
-- COMPONENT: STEPPER
--=====================================================================
function Section:AddStepper(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Stepper")
    local min = isFiniteNumber(opts.Min) and opts.Min or 0
    local max = isFiniteNumber(opts.Max) and opts.Max or 100
    local value = isFiniteNumber(opts.Default) and opts.Default or min
    local step = opts.Step or 1
    local cb = opts.Callback or function() end
    local flag = opts.Flag

    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundTransparency = 1, Parent = self._container,
    })
    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -100, 1, 0), Parent = row,
    })
    bindText(label, "Text")

    local minus = new("TextButton", {
        Text = "−", Font = FONT_BOLD, TextSize = 16,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
        Size = UDim2.new(0, 26, 0, 26),
        Position = UDim2.new(1, -84, 0.5, -13),
        AutoButtonColor = false, Parent = row,
    })
    corner(6).Parent = minus
    bindBg(minus, "Element")
    bindText(minus, "Text")

    local valLbl = new("TextLabel", {
        Text = tostring(value), Font = FONT_BOLD, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        Size = UDim2.new(0, 28, 1, 0), Position = UDim2.new(1, -56, 0, 0),
        Parent = row,
    })
    bindText(valLbl, "Text")

    local plus = new("TextButton", {
        Text = "+", Font = FONT_BOLD, TextSize = 16,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
        Size = UDim2.new(0, 26, 0, 26),
        Position = UDim2.new(1, -26, 0.5, -13),
        AutoButtonColor = false, Parent = row,
    })
    corner(6).Parent = plus
    bindBg(plus, "Element")
    bindText(plus, "Text")

    local function update(v)
        value = math.clamp(v, min, max)
        valLbl.Text = tostring(value)
        if flag then Flags[flag] = value end
        safe(cb, value)
    end
    minus.MouseButton1Click:Connect(function() update(value - step) end)
    plus.MouseButton1Click:Connect(function() update(value + step) end)

    if flag then Flags[flag] = value end
    return { Set = function(_, v) update(v) end, Get = function() return value end }
end

--=====================================================================
-- COMPONENT: DROPDOWN (single)
--=====================================================================
function Section:AddDropdown(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Dropdown")
    local options = opts.Options or {}
    local default = opts.Default or (options[1])
    local cb = opts.Callback or function() end
    local flag = opts.Flag
    local value = default

    local holder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundTransparency = 1, Parent = self._container,
    })

    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 16), Parent = holder,
    })
    bindText(label, "Text")

    local current = new("TextButton", {
        Text = tostring(value or ""), Font = FONT, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 20),
        Position = UDim2.new(0, 0, 0, 18),
        AutoButtonColor = false, Parent = holder,
    })
    corner(6).Parent = current
    padding(8, 8, 0, 0).Parent = current
    bindBg(current, "Element")
    bindText(current, "Text")

    local listHolder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        Position = UDim2.new(0, 0, 0, 42),
        BackgroundColor3 = Theme.Secondary,
        BackgroundTransparency = 0.0,
        Visible = false,
        ClipsDescendants = true,
        ZIndex = 5,
        Parent = holder,
    })
    corner(8).Parent = listHolder
    listLayout(2, Enum.FillDirection.Vertical).Parent = listHolder
    padding(4, 4, 4, 4).Parent = listHolder
    bindBg(listHolder, "Secondary")

    local open = false
    local function build()
        for _, c in ipairs(listHolder:GetChildren()) do
            if c:IsA("TextButton") then c:Destroy() end
        end
        for _, opt in ipairs(options) do
            local b = new("TextButton", {
                Text = tostring(opt), Font = FONT, TextSize = 13,
                TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
                Size = UDim2.new(1, 0, 0, 28),
                AutoButtonColor = false, Parent = listHolder,
            })
            corner(6).Parent = b
            bindBg(b, "Element")
            bindText(b, "Text")
            b.MouseButton1Click:Connect(function()
                value = opt
                current.Text = tostring(opt)
                if flag then Flags[flag] = opt end
                safe(cb, opt)
                open = false
                tween(listHolder, 0.15, { Size = UDim2.new(1, 0, 0, 0) })
                task.delay(0.15, function() listHolder.Visible = false end)
            end)
        end
    end
    build()

    current.MouseButton1Click:Connect(function()
        open = not open
        if open then
            local count = #options
            listHolder.Visible = true
            tween(listHolder, 0.18, { Size = UDim2.new(1, 0, 0, math.min(count, 6) * 30 + 12) }, Enum.EasingStyle.Quad)
        else
            tween(listHolder, 0.15, { Size = UDim2.new(1, 0, 0, 0) })
            task.delay(0.15, function() listHolder.Visible = false end)
        end
    end)

    if flag then Flags[flag] = value end
    return {
        Set = function(_, v)
            for _, opt in ipairs(options) do
                if opt == v then
                    value = v; current.Text = tostring(v)
                    if flag then Flags[flag] = v end
                    break
                end
            end
        end,
        Get = function() return value end,
    }
end

--=====================================================================
-- COMPONENT: MULTI DROPDOWN
--=====================================================================
function Section:AddMultiDropdown(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Multi Dropdown")
    local options = opts.Options or {}
    local default = opts.Default or {}
    local cb = opts.Callback or function() end
    local flag = opts.Flag
    local selected = {}
    for _, d in ipairs(default) do selected[d] = true end

    local holder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        BackgroundTransparency = 1, Parent = self._container,
    })
    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 16), Parent = holder,
    })
    bindText(label, "Text")

    local function countSelected()
        local n = 0
        for _ in pairs(selected) do n = n + 1 end
        return n
    end

    local current = new("TextButton", {
        Text = countSelected() .. " selected",
        Font = FONT, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 20),
        Position = UDim2.new(0, 0, 0, 18),
        AutoButtonColor = false, Parent = holder,
    })
    corner(6).Parent = current
    padding(8, 8, 0, 0).Parent = current
    bindBg(current, "Element")
    bindText(current, "Text")

    local listHolder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        Position = UDim2.new(0, 0, 0, 42),
        BackgroundColor3 = Theme.Secondary,
        BackgroundTransparency = 0.0,
        Visible = false,
        ClipsDescendants = true,
        ZIndex = 5,
        Parent = holder,
    })
    corner(8).Parent = listHolder
    listLayout(2, Enum.FillDirection.Vertical).Parent = listHolder
    padding(4, 4, 4, 4).Parent = listHolder
    bindBg(listHolder, "Secondary")

    local open = false
    local function build()
        for _, c in ipairs(listHolder:GetChildren()) do
            if c:IsA("TextButton") then c:Destroy() end
        end
        for _, opt in ipairs(options) do
            local b = new("TextButton", {
                Text = (selected[opt] and "✓ " or "   ") .. tostring(opt),
                Font = FONT, TextSize = 13,
                TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
                Size = UDim2.new(1, 0, 0, 28),
                AutoButtonColor = false, Parent = listHolder,
            })
            corner(6).Parent = b
            bindBg(b, "Element")
            bindText(b, "Text")
            b.MouseButton1Click:Connect(function()
                selected[opt] = not selected[opt] or nil
                b.Text = (selected[opt] and "✓ " or "   ") .. tostring(opt)
                current.Text = countSelected() .. " selected"
                local arr = {}
                for k in pairs(selected) do table.insert(arr, k) end
                if flag then Flags[flag] = arr end
                safe(cb, arr)
            end)
        end
    end
    build()

    current.MouseButton1Click:Connect(function()
        open = not open
        if open then
            local count = #options
            listHolder.Visible = true
            tween(listHolder, 0.18, { Size = UDim2.new(1, 0, 0, math.min(count, 6) * 30 + 12) }, Enum.EasingStyle.Quad)
        else
            tween(listHolder, 0.15, { Size = UDim2.new(1, 0, 0, 0) })
            task.delay(0.15, function() listHolder.Visible = false end)
        end
    end)

    if flag then
        local arr = {}
        for k in pairs(selected) do table.insert(arr, k) end
        Flags[flag] = arr
    end
    return { Get = function() local arr = {}; for k in pairs(selected) do table.insert(arr, k) end; return arr end }
end

--=====================================================================
-- COMPONENT: KEYBIND
--=====================================================================
function Section:AddKeybind(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Keybind")
    local default = opts.Default or Enum.KeyCode.F
    local cb = opts.Callback or function() end
    local flag = opts.Flag
    local key = default

    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundTransparency = 1, Parent = self._container,
    })
    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -120, 1, 0), Parent = row,
    })
    bindText(label, "Text")

    local keyBtn = new("TextButton", {
        Text = key.Name, Font = FONT_BOLD, TextSize = 12,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
        Size = UDim2.new(0, 100, 0, 28),
        Position = UDim2.new(1, -100, 0.5, -14),
        AutoButtonColor = false, Parent = row,
    })
    corner(6).Parent = keyBtn
    bindBg(keyBtn, "Element")
    bindText(keyBtn, "Text")

    local listening = false
    keyBtn.MouseButton1Click:Connect(function()
        listening = not listening
        keyBtn.Text = listening and "Press a key..." or key.Name
    end)

    local inputConn = UserInputService.InputBegan:Connect(function(input, gp)
        if gp then return end
        if listening and input.UserInputType == Enum.UserInputType.Keyboard then
            key = input.KeyCode
            keyBtn.Text = key.Name
            listening = false
            if flag then Flags[flag] = key.Name end
            safe(cb, key)
        elseif not listening and input.KeyCode == key then
            safe(cb, key)
        end
    end)
    row.Destroying:Connect(function() inputConn:Disconnect() end)

    if flag then Flags[flag] = key.Name end
    return { Get = function() return key end }
end

--=====================================================================
-- COMPONENT: COLOR PICKER (simplified HSV grid)
--=====================================================================
function Section:AddColorPicker(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Color")
    local default = opts.Default or Theme.Accent
    local cb = opts.Callback or function() end
    local flag = opts.Flag
    local color = default

    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundTransparency = 1, Parent = self._container,
    })
    local label = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -80, 1, 0), Parent = row,
    })
    bindText(label, "Text")

    local preview = new("TextButton", {
        Text = "", Size = UDim2.new(0, 60, 0, 24),
        Position = UDim2.new(1, -60, 0.5, -12),
        BackgroundColor3 = color,
        AutoButtonColor = false, Parent = row,
    })
    corner(6).Parent = preview
    local st = stroke(Color3.fromRGB(255,255,255), 1, 0.7)
    st.Parent = preview

    local picker = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundColor3 = Theme.Secondary,
        BackgroundTransparency = 0,
        ClipsDescendants = true,
        Visible = false,
        Parent = self._container,
    })
    corner(10).Parent = picker
    padding(10, 10, 10, 10).Parent = picker
    local pickerLayout = listLayout(8, Enum.FillDirection.Vertical).Parent = picker

    local satGrid = new("Frame", {
        Size = UDim2.new(1, 0, 0, 80),
        BackgroundColor3 = color, Parent = picker,
    })
    corner(6).Parent = satGrid
    new("UIGradient", {
        Color = ColorSequence.new(Color3.fromRGB(255,255,255), color),
        Parent = satGrid,
    })
    local satCursor = new("Frame", {
        Size = UDim2.new(0, 10, 0, 10),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        BackgroundColor3 = Color3.new(1,1,1), Parent = satGrid,
    })
    corner(5).Parent = satCursor

    local brightSlider = new("TextButton", {
        Text = "", Size = UDim2.new(1, 0, 0, 12),
        BackgroundColor3 = Color3.new(0.5,0.5,0.5), AutoButtonColor = false,
        Parent = picker,
    })
    corner(6).Parent = brightSlider
    new("UIGradient", {
        Color = ColorSequence.new(Color3.new(0,0,0), Color3.new(1,1,1)),
        Parent = brightSlider,
    })
    local brightKnob = new("Frame", {
        Size = UDim2.new(0, 10, 0, 14),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        BackgroundColor3 = Color3.new(1,1,1), Parent = brightSlider,
    })
    corner(5).Parent = brightKnob

    local function update(newColor)
        color = newColor
        preview.BackgroundColor3 = color
        satGrid.BackgroundColor3 = color
        if flag then Flags[flag] = color end
        safe(cb, color)
    end

    local satDrag, brightDrag = false, false

    local function satFromX(x, y)
        local p = satGrid.AbsolutePosition
        local s = satGrid.AbsoluteSize
        local a = math.clamp((x - p.X) / s.X, 0, 1)
        local b = math.clamp((y - p.Y) / s.Y, 0, 1)
        local baseH = 0.5
        local h, sat, val = color:ToHSV()
        update(Color3.fromHSV(h, a, 1 - b))
        satCursor.Position = UDim2.new(a, 0, b, 0)
    end

    satGrid.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            satDrag = true; satFromX(input.Position.X, input.Position.Y)
        end
    end)
    local moveConn = UserInputService.InputChanged:Connect(function(input)
        if satDrag and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            satFromX(input.Position.X, input.Position.Y)
        elseif brightDrag then
            local p = brightSlider.AbsolutePosition
            local s = brightSlider.AbsoluteSize
            local a = math.clamp((input.Position.X - p.X) / s.X, 0, 1)
            local h, sat, _ = color:ToHSV()
            update(Color3.fromHSV(h, sat, a))
            brightKnob.Position = UDim2.new(a, 0, 0.5, 0)
        end
    end)
    local endConn = UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            satDrag = false; brightDrag = false
        end
    end)
    picker.Destroying:Connect(function() moveConn:Disconnect(); endConn:Disconnect() end)

    brightSlider.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            brightDrag = true
            local a = math.clamp((input.Position.X - brightSlider.AbsolutePosition.X) / brightSlider.AbsoluteSize.X, 0, 1)
            local h, sat, _ = color:ToHSV()
            update(Color3.fromHSV(h, sat, a))
            brightKnob.Position = UDim2.new(a, 0, 0.5, 0)
        end
    end)

    local opened = false
    preview.MouseButton1Click:Connect(function()
        opened = not opened
        picker.Visible = opened
        tween(picker, 0.2, { Size = opened and UDim2.new(1, 0, 0, 150) or UDim2.new(1, 0, 0, 0) }, Enum.EasingStyle.Quad)
    end)

    if flag then Flags[flag] = color end
    return { Set = function(_, c) if typeof(c) == "Color3" then update(c) end end, Get = function() return color end }
end

--=====================================================================
-- COMPONENT: PROGRESS BAR
--=====================================================================
function Section:AddProgressBar(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Progress")
    local value = isFiniteNumber(opts.Default) and opts.Default or 0

    local holder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 44),
        BackgroundTransparency = 1, Parent = self._container,
    })
    local lbl = new("TextLabel", {
        Text = text, Font = FONT_MED, TextSize = 12,
        TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 16), Parent = holder,
    })
    bindText(lbl, "SecondaryText")
    local valLbl = new("TextLabel", {
        Text = tostring(value) .. "%", Font = FONT_BOLD, TextSize = 12,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Right,
        Size = UDim2.new(1, 0, 0, 16), Parent = holder,
    })
    bindText(valLbl, "Text")

    local track = new("Frame", {
        Size = UDim2.new(1, 0, 0, 8),
        Position = UDim2.new(0, 0, 0, 22),
        BackgroundColor3 = Theme.Element, Parent = holder,
    })
    corner(4).Parent = track
    bindBg(track, "Element")

    local fill = new("Frame", {
        Size = UDim2.new(math.clamp(value/100, 0, 1), 0, 1, 0),
        BackgroundColor3 = Theme.Accent, Parent = track,
    })
    corner(4).Parent = fill
    registerTheme(fill, { apply = function(t) fill.BackgroundColor3 = t.Accent end })

    return {
        Set = function(_, v)
            value = math.clamp(v, 0, 100)
            valLbl.Text = tostring(value) .. "%"
            tween(fill, 0.25, { Size = UDim2.new(value/100, 0, 1, 0) })
        end,
    }
end

--=====================================================================
-- COMPONENT: LOADING INDICATOR
--=====================================================================
function Section:AddLoading(opts)
    opts = opts or {}
    local holder = new("Frame", {
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1, Parent = self._container,
    })
    local lbl = new("TextLabel", {
        Text = opts.Text or "Loading...",
        Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -30, 1, 0), Parent = holder,
    })
    bindText(lbl, "Text")

    local spinner = new("Frame", {
        Size = UDim2.new(0, 16, 0, 16),
        Position = UDim2.new(1, -16, 0.5, -8),
        BackgroundTransparency = 1,
        Parent = holder,
    })
    local spin = new("ImageLabel", {
        Image = "rbxasset://textures/ui/Lottie/Loading.png",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0),
        ImageColor3 = Theme.Accent,
        Parent = spinner,
    })
    registerTheme(spin, { apply = function(t) spin.ImageColor3 = t.Accent end })

    local runConn = RunService.RenderStepped:Connect(function(dt)
        if spinner.Parent then
            spin.Rotation = (spin.Rotation + dt * 360) % 360
        else
            runConn:Disconnect()
        end
    end)
    holder.Destroying:Connect(function() runConn:Disconnect() end)
    return holder
end

--=====================================================================
-- COMPONENT: IMAGE / AVATAR
--=====================================================================
function Section:AddImage(opts)
    opts = opts or {}
    local img = new("ImageLabel", {
        Image = opts.Image or "rbxassetid://0",
        Size = UDim2.new(0, opts.Width or 80, 0, opts.Height or 80),
        BackgroundTransparency = 1,
        Parent = self._container,
    })
    corner(8).Parent = img
    return img
end

function Section:AddAvatar(opts)
    opts = opts or {}
    local userId = opts.UserId or LocalPlayer.UserId
    local size = opts.Size or 48
    local holder = new("Frame", {
        Size = UDim2.new(0, size, 0, size),
        BackgroundColor3 = Theme.Element,
        Parent = self._container,
    })
    corner(size/2).Parent = holder
    bindBg(holder, "Element")
    local img = new("ImageLabel", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Image = "",
        Parent = holder,
    })
    corner(size/2).Parent = img
    task.spawn(function()
        local ok, content = pcall(function()
            return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
        end)
        if ok and content then img.Image = content end
    end)
    return holder
end

--=====================================================================
-- COMPONENT: IMAGE BUTTON / ICON BUTTON
--=====================================================================
function Section:AddIconButton(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "•")
    local cb = opts.Callback or function() end
    local b = new("TextButton", {
        Text = text, Font = FONT_BOLD, TextSize = opts.TextSize or 16,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
        Size = UDim2.new(0, opts.Size or 36, 0, opts.Size or 36),
        AutoButtonColor = false, Parent = self._container,
    })
    corner(8).Parent = b
    bindBg(b, "Element")
    bindText(b, "Text")
    b.MouseButton1Click:Connect(function() safe(cb) end)
    return b
end

function Section:AddImageButton(opts)
    opts = opts or {}
    local cb = opts.Callback or function() end
    local b = new("ImageButton", {
        Image = opts.Image or "rbxassetid://0",
        Size = UDim2.new(0, opts.Width or 80, 0, opts.Height or 80),
        BackgroundColor3 = Theme.Element,
        AutoButtonColor = false,
        Parent = self._container,
    })
    corner(8).Parent = b
    bindBg(b, "Element")
    b.MouseButton1Click:Connect(function() safe(cb) end)
    return b
end

--=====================================================================
-- COMPONENT: CONFIRM / ACTION BUTTON
--=====================================================================
function Section:AddConfirmButton(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Confirm")
    local cb = opts.Callback or function() end
    local b = new("TextButton", {
        Text = text, Font = FONT_BOLD, TextSize = 14,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Accent,
        Size = UDim2.new(1, 0, 0, 38),
        AutoButtonColor = false, Parent = self._container,
    })
    corner(8).Parent = b
    registerTheme(b, { apply = function(t) b.BackgroundColor3 = t.Accent; b.TextColor3 = t.Text end })
    b.MouseButton1Click:Connect(function()
        S4T:Confirm({
            Title = "Confirm",
            Description = "Are you sure?",
            OnConfirm = function() safe(cb) end,
        })
    end)
    return b
end

function Section:AddActionButton(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Action")
    local cb = opts.Callback or function() end
    local color = opts.Color or Theme.Accent
    local b = new("TextButton", {
        Text = text, Font = FONT_MED, TextSize = 14,
        TextColor3 = Theme.Text, BackgroundColor3 = color,
        Size = UDim2.new(1, 0, 0, 36),
        AutoButtonColor = false, Parent = self._container,
    })
    corner(8).Parent = b
    bindText(b, "Text")
    b.MouseButton1Click:Connect(function() safe(cb) end)
    return b
end

--=====================================================================
-- COMPONENT: COPY / URL BUTTON
--=====================================================================
function Section:AddCopyButton(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Copy")
    local value = tostring(opts.Value or "")
    local b = new("TextButton", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
        Size = UDim2.new(0, 100, 0, 32),
        AutoButtonColor = false, Parent = self._container,
    })
    corner(8).Parent = b
    bindBg(b, "Element")
    bindText(b, "Text")
    b.MouseButton1Click:Connect(function()
        if setclipboard then
            pcall(setclipboard, value)
            S4T:Toast("Copied: " .. value, 2)
        else
            warn("[S4T HUB] setclipboard not available")
        end
    end)
    return b
end

function Section:AddURLButton(opts)
    opts = opts or {}
    local text = tostring(opts.Text or "Open")
    local url = tostring(opts.URL or "https://example.com")
    local b = new("TextButton", {
        Text = text, Font = FONT_MED, TextSize = 13,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Element,
        Size = UDim2.new(0, 120, 0, 32),
        AutoButtonColor = false, Parent = self._container,
    })
    corner(8).Parent = b
    bindBg(b, "Element")
    bindText(b, "Text")
    b.MouseButton1Click:Connect(function()
        if setclipboard then
            pcall(setclipboard, url)
            S4T:Toast("URL copied: " .. url, 3)
        else
            warn("[S4T HUB] Cannot open URL: setclipboard unavailable")
        end
    end)
    return b
end

--=====================================================================
-- COMPONENT: CONSOLE / COMMAND BAR / CODE VIEWER
--=====================================================================
function Section:AddConsole(opts)
    opts = opts or {}
    local lines = {}
    local frame = new("Frame", {
        Size = UDim2.new(1, 0, 0, opts.Height or 160),
        BackgroundColor3 = Color3.fromRGB(10, 10, 12),
        Parent = self._container,
    })
    corner(8).Parent = frame
    padding(8, 8, 8, 8).Parent = frame
    local scroll = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 3,
        Parent = frame,
    })
    listLayout(2, Enum.FillDirection.Vertical).Parent = scroll

    local function addLine(txt, color)
        table.insert(lines, txt)
        if #lines > 200 then table.remove(lines, 1) end
        local lbl = new("TextLabel", {
            Text = txt, Font = Enum.Font.Code, TextSize = 12,
            TextColor3 = color or Color3.fromRGB(200, 200, 210),
            BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            Parent = scroll,
        })
    end
    return {
        Print = function(_, txt) addLine(tostring(txt)) end,
        Warn = function(_, txt) addLine(tostring(txt), Color3.fromRGB(255, 180, 80)) end,
        Error = function(_, txt) addLine(tostring(txt), Color3.fromRGB(255, 90, 90)) end,
        _frame = frame,
    }
end

function Section:AddCommandBar(opts)
    opts = opts or {}
    local frame = new("Frame", {
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundColor3 = Theme.Element,
        Parent = self._container,
    })
    corner(8).Parent = frame
    padding(8, 8, 0, 0).Parent = frame
    bindBg(frame, "Element")
    local box = new("TextBox", {
        Text = "", PlaceholderText = opts.Placeholder or "Enter command...",
        Font = Enum.Font.Code, TextSize = 13,
        TextColor3 = Theme.Text, PlaceholderColor3 = Theme.SecondaryText,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -70, 1, 0),
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = frame,
    })
    bindText(box, "Text")
    local run = new("TextButton", {
        Text = "Run", Font = FONT_BOLD, TextSize = 12,
        TextColor3 = Theme.Text, BackgroundColor3 = Theme.Accent,
        Size = UDim2.new(0, 60, 0, 26),
        Position = UDim2.new(1, -60, 0.5, -13),
        AutoButtonColor = false, Parent = frame,
    })
    corner(6).Parent = run
    bindText(run, "Text")
    registerTheme(run, { apply = function(t) run.BackgroundColor3 = t.Accent end })
    run.MouseButton1Click:Connect(function()
        local cmd = box.Text
        if opts.OnExecute then safe(opts.OnExecute, cmd) end
        box.Text = ""
    end)
    return box
end

function Section:AddCodeViewer(opts)
    opts = opts or {}
    local code = tostring(opts.Code or "-- empty")
    local frame = new("Frame", {
        Size = UDim2.new(1, 0, 0, opts.Height or 160),
        BackgroundColor3 = Color3.fromRGB(13, 14, 18),
        Parent = self._container,
    })
    corner(8).Parent = frame
    padding(10, 10, 10, 10).Parent = frame
    local scroll = new("ScrollingFrame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 3,
        Parent = frame,
    })
    local lbl = new("TextLabel", {
        Text = code, Font = Enum.Font.Code, TextSize = 12,
        TextColor3 = Color3.fromRGB(200, 210, 230),
        BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Parent = scroll,
    })
    return frame
end

--=====================================================================
-- COMPONENT: TABLE / CARD / GRID / LIST
--=====================================================================
function Section:AddTable(opts)
    opts = opts or {}
    local headers = opts.Headers or {}
    local rows = opts.Rows or {}
    local frame = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Element,
        BackgroundTransparency = 0.5,
        Parent = self._container,
    })
    corner(8).Parent = frame
    padding(6, 6, 6, 6).Parent = frame
    listLayout(2, Enum.FillDirection.Vertical).Parent = frame

    if #headers > 0 then
        local headerRow = new("Frame", {
            Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, Parent = frame,
        })
        local hLayout = new("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Parent = headerRow,
        })
        for i, h in ipairs(headers) do
            local cell = new("TextLabel", {
                Text = tostring(h), Font = FONT_BOLD, TextSize = 12,
                TextColor3 = Theme.Accent, BackgroundTransparency = 1,
                Size = UDim2.new(1/#headers, 0, 1, 0),
                LayoutOrder = i, Parent = headerRow,
            })
            registerTheme(cell, { apply = function(t) cell.TextColor3 = t.Accent end })
        end
    end
    for _, row in ipairs(rows) do
        local rowFrame = new("Frame", {
            Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, Parent = frame,
        })
        new("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            SortOrder = Enum.SortOrder.LayoutOrder, Parent = rowFrame,
        })
        for i, cellVal in ipairs(row) do
            local cell = new("TextLabel", {
                Text = tostring(cellVal), Font = FONT, TextSize = 12,
                TextColor3 = Theme.Text, BackgroundTransparency = 1,
                Size = UDim2.new(1/#row, 0, 1, 0),
                LayoutOrder = i, Parent = rowFrame,
            })
            bindText(cell, "Text")
        end
    end
    return frame
end

function Section:AddCard(opts)
    opts = opts or {}
    local frame = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Element,
        Parent = self._container,
    })
    corner(10).Parent = frame
    padding(10, 10, 10, 10).Parent = frame
    listLayout(6, Enum.FillDirection.Vertical).Parent = frame
    bindBg(frame, "Element")
    if opts.Title then
        local t = new("TextLabel", {
            Text = tostring(opts.Title), Font = FONT_BOLD, TextSize = 14,
            TextColor3 = Theme.Text, BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            Size = UDim2.new(1, 0, 0, 20), Parent = frame,
        })
        bindText(t, "Text")
    end
    if opts.Description then
        local d = new("TextLabel", {
            Text = tostring(opts.Description), Font = FONT, TextSize = 12,
            TextColor3 = Theme.SecondaryText, BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y, Parent = frame,
        })
        bindText(d, "SecondaryText")
    end
    return frame
end

function Section:AddList(opts)
    opts = opts or {}
    local items = opts.Items or {}
    local frame = new("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, Parent = self._container,
    })
    listLayout(4, Enum.FillDirection.Vertical).Parent = frame
    for _, item in ipairs(items) do
        local row = new("Frame", {
            Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, Parent = frame,
        })
        local lbl = new("TextLabel", {
            Text = "•  " .. tostring(item), Font = FONT, TextSize = 13,
            TextColor3 = Theme.Text, BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            Size = UDim2.new(1, 0, 1, 0), Parent = row,
        })
        bindText(lbl, "Text")
    end
    return frame
end

--=====================================================================
-- ROOT LIBRARY METATABLE
--=====================================================================
local Library = setmetatable(S4T, {
    __index = function(_, k)
        return S4T[k]
    end
})

-- Store flag callbacks for LoadConfig re-apply
S4T._flagCallbacks = {}

--=====================================================================
-- CLEANUP ON UNLOAD
--=====================================================================
function S4T:Destroy()
    for _, w in ipairs(OpenWindows) do
        if w._main and w._main.Parent then w._main:Destroy() end
    end
    if Root and Root.Parent then Root:Destroy() end
    _G.__S4T_HUB_LOADED = nil
end

-- Expose utility for direct use
Library.Util = { new = new, corner = corner, stroke = stroke, tween = tween, safe = safe }

_G.__S4T_HUB_LOADED = Library
return Library