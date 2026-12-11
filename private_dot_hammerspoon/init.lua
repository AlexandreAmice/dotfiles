hs.autoLaunch(true)

-- Use familiar Ctrl shortcuts in GUI apps; terminals keep their native input.
local terminalApps = {
    ["com.mitchellh.ghostty"] = true,
    ["com.apple.Terminal"] = true,
    ["com.googlecode.iterm2"] = true,
    ["net.kovidgoyal.kitty"] = true,
    ["org.alacritty"] = true,
    ["com.github.wez.wezterm"] = true,
    ["dev.warp.Warp-Stable"] = true,
    ["co.zeit.hyper"] = true,
}
-- VS Code owns its Ctrl bindings so terminalFocus can preserve shell input.
local nativeShortcutApps = { ["com.microsoft.VSCode"] = true }
local commandKeys = {
    a = true, b = true, c = true, d = true, f = true, g = true,
    i = true, k = true, l = true, n = true, o = true, p = true,
    q = true, r = true, s = true, t = true, u = true, v = true,
    w = true, x = true, z = true,
    ["0"] = true, ["1"] = true, ["2"] = true, ["3"] = true,
    ["4"] = true, ["5"] = true, ["6"] = true, ["7"] = true,
    ["8"] = true, ["9"] = true, ["-"] = true, ["="] = true,
    ["/"] = true,
}
-- Common shifted actions: redo, reopen tab, new window, save as, find, etc.
local shiftedCommandKeys = {
    f = true, g = true, n = true, o = true, p = true, r = true,
    s = true, t = true, v = true, w = true, z = true, ["="] = true,
}
local navigationKeys = {
    left = {key = "left", modifier = "alt"},
    right = {key = "right", modifier = "alt"},
    delete = {key = "delete", modifier = "alt"},
    forwarddelete = {key = "forwarddelete", modifier = "alt"},
    home = {key = "up", modifier = "cmd"},
    ["end"] = {key = "down", modifier = "cmd"},
}
local heldShortcuts = {}
local finderTabs = {
    h = {"tab", {ctrl = true, shift = true}}, k = {"tab", {ctrl = true, shift = true}},
    j = {"tab", {ctrl = true}}, l = {"tab", {ctrl = true}},
    q = {"w", {cmd = true}},
}
local slackTabs = {
    h = {"pageup", {ctrl = true}}, k = {"pageup", {ctrl = true}},
    j = {"pagedown", {ctrl = true}}, l = {"pagedown", {ctrl = true}},
}
local slackConversations = {
    h = {"up", {alt = true}}, k = {"up", {alt = true}},
    j = {"down", {alt = true}}, l = {"down", {alt = true}},
}
local optionShortcuts = {
    ["com.apple.finder"] = finderTabs,
    ["com.tinyspeck.slackmacgap"] = slackTabs,
}
local shortcutEventTag = 0x4354524c
local keyEvent = hs.eventtap.event

local function sendShortcut(event, shortcut)
    if shortcut.native then
        -- Navigation has no AeroSpace conflict. Keep the physical event in
        -- the normal input stream so macOS can maintain hold-to-repeat.
        event:setKeyCode(shortcut.code):setFlags(shortcut.flags)
        return false
    end
    -- Posting to the app avoids AeroSpace intercepting Cmd+S/F/T/W and digits.
    event:copy():setKeyCode(shortcut.code):setFlags(shortcut.flags)
        :setProperty(keyEvent.properties.eventSourceUserData, shortcutEventTag)
        :post(shortcut.app)
    return true
end

appShortcuts = hs.eventtap.new({keyEvent.types.keyDown, keyEvent.types.keyUp}, function(event)
    if event:getProperty(keyEvent.properties.eventSourceUserData) == shortcutEventTag then
        return false
    end

    local code = event:getKeyCode()
    local held = heldShortcuts[code]
    if held then
        -- Keep repeats and key-up paired with the original mapping even if
        -- Ctrl is released first. Posted shortcuts also retain their app.
        if event:getType() == keyEvent.types.keyUp then
            heldShortcuts[code] = nil
        end
        return sendShortcut(event, held)
    end
    if event:getType() ~= keyEvent.types.keyDown then
        return false
    end

    local flags = event:getFlags()
    if flags.cmd or (not flags.ctrl and not flags.alt) or (flags.ctrl and flags.alt) then
        return false
    end
    local key = hs.keycodes.map[code]
    local navigation = navigationKeys[key]
    if flags.fn and not navigation then
        return false
    end

    local app = hs.application.frontmostApplication()
    if not app then
        return false
    end
    local bundleID = app:bundleID()
    local bindings = flags.alt and optionShortcuts[bundleID]
        or (flags.ctrl and bundleID == "com.tinyspeck.slackmacgap" and slackConversations)
    local binding = not flags.shift and bindings and bindings[key]
    if binding then
        local shortcut = {app = app, code = hs.keycodes.map[binding[1]], flags = binding[2]}
        heldShortcuts[code] = shortcut
        return sendShortcut(event, shortcut)
    end
    if flags.alt then return false end
    if bundleID == "com.mitchellh.ghostty" and not flags.shift and
        (key == "left" or key == "right") then
        -- Ghostty already sends Meta-B/F for Option+Arrow. Route Ctrl+Arrow
        -- through that working binding even in windows with an older config.
        local shortcut = {app = app, code = code, flags = {alt = true}, native = true}
        heldShortcuts[code] = shortcut
        return sendShortcut(event, shortcut)
    end
    if terminalApps[bundleID] or nativeShortcutApps[bundleID] then
        return false
    end

    local targetFlags = {shift = flags.shift or nil}
    local targetKey = key
    if navigation then
        targetKey = navigation.key
        targetFlags[navigation.modifier] = true
    elseif key == "y" and not flags.shift then
        targetKey = "z"
        targetFlags.cmd, targetFlags.shift = true, true
    elseif (flags.shift and shiftedCommandKeys[key]) or (not flags.shift and commandKeys[key]) then
        targetFlags.cmd = true
    else
        return false
    end

    local shortcut = {app = app, code = hs.keycodes.map[targetKey], flags = targetFlags,
        native = navigation ~= nil}
    heldShortcuts[code] = shortcut
    return sendShortcut(event, shortcut)
end):start()

-- Keep the keyboard layout intact while making left-handed Ctrl+click act
-- like Cmd+click in the two apps that use it for links and navigation.
local commandClickApps = {
    ["com.google.Chrome"] = true,
    ["com.microsoft.VSCode"] = true,
}
local mouseTypes = keyEvent.types
local mouseButtonNumber = keyEvent.properties.mouseEventButtonNumber
local commandClickHeld = false
local mouseUp = {
    [mouseTypes.leftMouseUp] = true,
    [mouseTypes.rightMouseUp] = true,
}
local mouseDrag = {
    [mouseTypes.leftMouseDragged] = true,
    [mouseTypes.rightMouseDragged] = true,
}

local function commandMouseEvent(event, kind)
    local flags = event:getFlags()
    flags.ctrl = nil
    flags.cmd = true
    event:setType(mouseTypes[kind]):setProperty(mouseButtonNumber, 0):setFlags(flags)
end

appCommandClicks = hs.eventtap.new({
    mouseTypes.leftMouseDown, mouseTypes.leftMouseUp, mouseTypes.leftMouseDragged,
    mouseTypes.rightMouseDown, mouseTypes.rightMouseUp, mouseTypes.rightMouseDragged,
}, function(event)
    local eventType = event:getType()
    local leftButton = event:getProperty(mouseButtonNumber) == 0
    if not leftButton then
        return false -- A physical right-click keeps its context menu.
    end

    if eventType == mouseTypes.leftMouseDown or eventType == mouseTypes.rightMouseDown then
        commandClickHeld = false
        local flags = event:getFlags()
        if not flags.ctrl or flags.cmd then
            return false
        end
        local element = hs.axuielement.systemElementAtPosition(event:location())
        local app = element and hs.application.applicationForPID(element:pid())
        if not app or not commandClickApps[app:bundleID()] then
            return false
        end
        commandClickHeld = true
        commandMouseEvent(event, "leftMouseDown")
    elseif mouseDrag[eventType] and commandClickHeld then
        commandMouseEvent(event, "leftMouseDragged")
    elseif mouseUp[eventType] and commandClickHeld then
        commandClickHeld = false
        commandMouseEvent(event, "leftMouseUp")
    end
    return false
end):start()

-- Translate Ctrl+vertical scrolling into Ghostty's font-size shortcuts.
-- Ghostty does not provide a mouse-wheel keybind for this action.
local scroll = hs.eventtap.event
local properties = scroll.properties
local accumulated = 0
local lastDirection = 0
local lastEventTime = 0

ghosttyZoomOnScroll = hs.eventtap.new({scroll.types.scrollWheel}, function(event)
    local app = hs.application.frontmostApplication()
    if not app or app:bundleID() ~= "com.mitchellh.ghostty" or not event:getFlags().ctrl then
        return false
    end

    -- Trackpad momentum should not continue zooming after the gesture ends.
    if event:getProperty(properties.scrollWheelEventMomentumPhase) ~= 0 then
        return true
    end

    local continuous = event:getProperty(properties.scrollWheelEventIsContinuous) ~= 0
    local deltaProperty = continuous and properties.scrollWheelEventPointDeltaAxis1
        or properties.scrollWheelEventDeltaAxis1
    local delta = event:getProperty(deltaProperty)
    if delta == 0 then
        return true
    end

    local direction = delta > 0 and 1 or -1
    if continuous then
        local now = hs.timer.secondsSinceEpoch()
        if direction ~= lastDirection or now - lastEventTime > 0.4 then
            accumulated = 0
        end
        accumulated = accumulated + math.abs(delta)
        lastDirection = direction
        lastEventTime = now
        if accumulated < 40 then
            return true
        end
        accumulated = accumulated - 40
    end

    return true, scroll.newKeyEventSequence({"cmd"}, direction > 0 and "=" or "-")
end):start()

require("sketchybar")
hs.shutdownCallback = require("workspace-session")
