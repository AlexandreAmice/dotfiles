-- Run from the repository root with: luajit tests/validate-hammerspoon.lua
-- Exercise routing without posting keys to real apps or touching the clipboard.
local callback
local mouseCallback
local frontApp
local pointerApp
local appEvent, powerEvent
local appWatcherStopped, powerWatcherStopped = false, false
local sessionApp, sessionTasks = nil, {}
local restart, workerError
local posted = {}
local codes = {}
for i, key in ipairs({
    "a", "b", "c", "d", "f", "g", "h", "i", "k", "l", "n", "o", "p",
    "q", "r", "s", "t", "u", "v", "w", "x", "y", "z", "0", "1", "2",
    "3", "4", "5", "6", "7", "8", "9", "-", "=", "/", "left", "right",
    "delete", "forwarddelete", "home", "end", "up", "down", "tab", "j", "pageup", "pagedown",
}) do
    codes[key], codes[i] = i, key
end
local function copy(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end
local function app(id)
    return {bundleID = function() return id end}
end
local function aeroSpace(pid)
    return {bundleID = function() return "bobko.aerospace" end, pid = function() return pid end}
end
local gui = app("com.apple.TextEdit")
frontApp = gui
pointerApp = gui
hs = {
    fs = {attributes = function(path)
        if path:match("/workspace%-session$") then return {} end
    end},
    autoLaunch = function() end,
    application = {
        frontmostApplication = function() return frontApp end,
        applicationForPID = function() return pointerApp end,
        get = function() return sessionApp end,
        watcher = {
            launched = 1, terminated = 2,
            new = function(fn)
                appEvent = fn
                return {
                    start = function(self) return self end,
                    stop = function() appWatcherStopped = true end,
                }
            end,
        },
    },
    caffeinate = {sessionProperties = function() return {} end, watcher = {
        systemWillPowerOff = 1, screensDidLock = 2, screensDidUnlock = 3,
        systemWillSleep = 4, systemDidWake = 5,
        new = function(fn)
            powerEvent = fn
            return {
                start = function(self) return self end,
                stop = function() powerWatcherStopped = true end,
            }
        end,
    }},
    processInfo = {processID = 23},
    task = {new = function(command, completion, args)
        assert(command == "/usr/bin/env")
        assert(tonumber(args[3]) == hs.processInfo.processID)
        return {
            complete = completion,
            start = function(self)
                self.pid = tonumber(args[4])
                self.resume = args[5]
                sessionTasks[#sessionTasks + 1] = self
                return self
            end,
            terminate = function(self) self.terminated = true end,
        }
    end},
    timer = {doAfter = function(_, callback)
        restart = {fire = callback, stop = function(self) self.stopped = true end}
        return restart
    end},
    logger = {new = function() return {e = function(message) workerError = message end} end},
    axuielement = {systemElementAtPosition = function()
        return pointerApp and {pid = function() return 1 end}
    end},
    keycodes = {map = codes},
    eventtap = {
        event = {types = {keyDown = 10, keyUp = 11, scrollWheel = 22,
            leftMouseDown = 1, leftMouseUp = 2, leftMouseDragged = 3,
            rightMouseDown = 4, rightMouseUp = 5, rightMouseDragged = 6},
            properties = {eventSourceUserData = 42, keyboardEventAutorepeat = 43,
                mouseEventButtonNumber = 44}},
        new = function(types, fn)
            if types[1] == 10 then callback = fn end
            if types[1] == 1 then mouseCallback = fn end
            return {start = function(self) return self end}
        end,
    },
}
local function event(key, flags, kind)
    local e = {code = codes[key], flags = copy(flags), kind = kind or 10, properties = {}}
    function e:getKeyCode() return self.code end
    function e:getFlags() return copy(self.flags) end
    function e:getType() return self.kind end
    function e:setType(kind) self.kind = kind; return self end
    function e:location() return {x = 20, y = 30} end
    function e:getProperty(property) return self.properties[property] or 0 end
    function e:setKeyCode(code) self.code = code; return self end
    function e:setFlags(mods) self.flags = copy(mods); return self end
    function e:setProperty(property, value) self.properties[property] = value; return self end
    function e:copy()
        local cloned = event(codes[self.code], self.flags, self.kind)
        cloned.properties = copy(self.properties)
        return cloned
    end
    function e:post(target)
        assert(target, "shortcut must be sent directly to an app, not globally")
        posted[#posted + 1] = {app = target, event = self}
        assert(callback(self) == false, "synthetic event must not be remapped again")
        return self
    end
    return e
end
package.path = "private_dot_hammerspoon/?.lua;" .. package.path
sessionApp = aeroSpace(101)
assert(loadfile("private_dot_hammerspoon/init.lua"))()
local appEvents = hs.application.watcher
appEvent(nil, appEvents.launched, sessionApp)
assert(#sessionTasks == 1 and sessionTasks[1].pid == 101)
sessionTasks[1].complete(1, "", "snapshot failed")
assert(workerError == "snapshot failed")
assert(#sessionTasks == 1)
restart.fire()
assert(#sessionTasks == 2 and sessionTasks[2].pid == 101)
appEvent(nil, appEvents.terminated, sessionApp)
assert(sessionTasks[2].terminated)
sessionApp = aeroSpace(102)
appEvent(nil, appEvents.launched, sessionApp)
assert(#sessionTasks == 3 and sessionTasks[3].pid == 102)
local power = hs.caffeinate.watcher
powerEvent(power.screensDidLock)
assert(sessionTasks[3].terminated)
powerEvent(power.systemWillSleep)
powerEvent(power.systemDidWake)
appEvent(nil, appEvents.launched, sessionApp)
assert(#sessionTasks == 3, "a locked wake must preserve the saved layout")
powerEvent(power.screensDidUnlock)
powerEvent(power.screensDidUnlock)
assert(#sessionTasks == 4 and sessionTasks[4].resume == "--resume")
powerEvent(power.systemWillSleep)
powerEvent(power.systemDidWake)
assert(sessionTasks[4].terminated and #sessionTasks == 5 and sessionTasks[5].resume == "--resume")
sessionTasks[5].complete(1, "", "")
powerEvent(hs.caffeinate.watcher.systemWillPowerOff)
assert(restart.stopped, "shutdown must cancel scheduled worker retries")
appEvent(nil, appEvents.launched, aeroSpace(103))
assert(#sessionTasks == 5, "shutdown must prevent workers from restarting")
hs.shutdownCallback()
assert(appWatcherStopped and powerWatcherStopped)
print("AeroSpace snapshot worker stops on logout and shutdown")

local function chord(key, flags, targetKey, targetFlags, native)
    posted = {}
    local down = event(key, flags)
    assert(callback(down) == not native)
    -- Users can release Ctrl before the letter; key-up must still match.
    local up = event(key, {}, 11)
    assert(callback(up) == not native)
    local delivered = posted
    if native then
        assert(#posted == 0, "navigation must keep native repeat, without posting replacement events")
        delivered = {{app = frontApp, event = down}, {app = frontApp, event = up}}
    end
    assert(#delivered == 2)
    for i, entry in ipairs(delivered) do
        assert(entry.app == frontApp)
        assert(entry.event.code == codes[targetKey])
        assert(entry.event.kind == (i == 1 and 10 or 11))
        for _, mod in ipairs({"ctrl", "cmd", "alt", "shift", "fn"}) do
            assert(not not entry.event.flags[mod] == not not targetFlags[mod], key .. ": " .. mod)
        end
    end
end
for key in ("a b c d f g i k l n o p q r s t u v w x z 0 1 2 3 4 5 6 7 8 9 - = /"):gmatch("%S+") do
    chord(key, {ctrl = true}, key, {cmd = true})
end
chord("y", {ctrl = true}, "z", {cmd = true, shift = true})
for key in ("f g n o p r s t v w z ="):gmatch("%S+") do
    chord(key, {ctrl = true, shift = true}, key, {cmd = true, shift = true})
end
for _, shifted in ipairs({false, true}) do
    for _, key in ipairs({"left", "right", "delete", "forwarddelete"}) do
        chord(key, {ctrl = true, shift = shifted, fn = true}, key, {alt = true, shift = shifted}, true)
    end
    chord("home", {ctrl = true, shift = shifted}, "up", {cmd = true, shift = shifted}, true)
    chord("end", {ctrl = true, shift = shifted}, "down", {cmd = true, shift = shifted}, true)
end
local function unchanged(key, flags)
    posted = {}
    assert(callback(event(key, flags)) == false)
    assert(callback(event(key, {}, 11)) == false)
    assert(#posted == 0)
end
for _, flags in ipairs({{}, {cmd = true}, {ctrl = true, cmd = true},
    {ctrl = true, alt = true}, {ctrl = true, fn = true}}) do
    unchanged("s", flags)
end
unchanged("h", {ctrl = true})
unchanged("tab", {ctrl = true})
unchanged("a", {ctrl = true, shift = true})
for _, key in ipairs({"h", "j", "k", "l"}) do
    local previous = key == "h" or key == "k"
    frontApp = app("com.apple.finder")
    chord(key, {alt = true}, "tab", {ctrl = true, shift = previous})
    frontApp = app("com.tinyspeck.slackmacgap")
    chord(key, {alt = true}, previous and "pageup" or "pagedown", {ctrl = true})
    chord(key, {ctrl = true}, previous and "up" or "down", {alt = true})
    unchanged(key, {cmd = true, alt = true})
    unchanged(key, {ctrl = true, alt = true})
    unchanged(key, {alt = true, shift = true})
    frontApp = app("com.google.Chrome")
    unchanged(key, {alt = true})
end
unchanged("q", {alt = true})
frontApp = app("com.apple.finder")
chord("q", {alt = true}, "w", {cmd = true})
frontApp = app("com.mitchellh.ghostty")
chord("left", {ctrl = true}, "left", {alt = true}, true)
chord("right", {ctrl = true}, "right", {alt = true}, true)
for _, key in ipairs({"a", "c", "v", "x", "z", "y", "s", "delete"}) do
    unchanged(key, {ctrl = true})
end
unchanged("left", {ctrl = true, shift = true})
for _, id in ipairs({"com.apple.Terminal", "com.googlecode.iterm2",
    "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "dev.warp.Warp-Stable", "co.zeit.hyper", "com.microsoft.VSCode"}) do
    frontApp = app(id)
    for _, key in ipairs({"a", "c", "v", "x", "z", "y", "s", "left", "delete"}) do
        unchanged(key, {ctrl = true})
    end
end
frontApp = nil
unchanged("c", {ctrl = true})
frontApp = gui
posted = {}
-- Repeated physical Backspace events must propagate, retaining repeat flags.
for i = 0, 4 do
    local e = event("delete", {ctrl = true})
        :setProperty(hs.eventtap.event.properties.keyboardEventAutorepeat, i == 0 and 0 or 1)
    assert(callback(e) == false)
    assert(e.flags.alt and not e.flags.ctrl)
    assert(e:getProperty(hs.eventtap.event.properties.keyboardEventAutorepeat) == (i == 0 and 0 or 1))
    assert(#posted == 0)
end
assert(callback(event("delete", {}, 11)) == false)
unchanged("delete", {})
posted = {}
assert(callback(event("t", {ctrl = true})))
frontApp = app("com.apple.Terminal")
assert(callback(event("t", {ctrl = true}))) -- repeat after focus change
assert(callback(event("t", {}, 11)))
assert(#posted == 3)
for _, entry in ipairs(posted) do assert(entry.app == gui) end
unchanged("t", {ctrl = true}) -- key-up cleared the previous route

local mouseTypes = hs.eventtap.event.types
local buttonNumber = hs.eventtap.event.properties.mouseEventButtonNumber
local function mouse(kind, flags, button)
    return event("a", flags, kind):setProperty(buttonNumber, button)
end
local function mouseFlags(actual, expected)
    for _, mod in ipairs({"ctrl", "cmd", "alt", "shift", "fn"}) do
        assert(not not actual[mod] == not not expected[mod], "mouse modifier " .. mod)
    end
end
local function commandClick(appId, downKind, upKind, button)
    pointerApp = app(appId)
    frontApp = gui -- App targeting follows the pointer, even before activation.
    local down = mouse(downKind, {ctrl = true, shift = true}, button)
    assert(mouseCallback(down) == false)
    assert(down:getType() == mouseTypes.leftMouseDown)
    assert(down:getProperty(buttonNumber) == 0)
    mouseFlags(down:getFlags(), {cmd = true, shift = true})
    pointerApp = gui -- The rest of the gesture stays paired with its press.
    local drag = mouse(mouseTypes.leftMouseDragged, {}, 0)
    assert(mouseCallback(drag) == false)
    assert(drag:getType() == mouseTypes.leftMouseDragged)
    mouseFlags(drag:getFlags(), {cmd = true})
    local up = mouse(upKind, {}, button)
    assert(mouseCallback(up) == false)
    assert(up:getType() == mouseTypes.leftMouseUp)
    mouseFlags(up:getFlags(), {cmd = true})
    local extraUp = mouse(mouseTypes.leftMouseUp, {}, 0)
    assert(mouseCallback(extraUp) == false)
    mouseFlags(extraUp:getFlags(), {})
end
commandClick("com.google.Chrome", mouseTypes.leftMouseDown, mouseTypes.leftMouseUp, 0)
commandClick("com.microsoft.VSCode", mouseTypes.rightMouseDown, mouseTypes.rightMouseUp, 0)
pointerApp = gui
for _, flags in ipairs({{}, {ctrl = true, cmd = true}}) do
    local down = mouse(mouseTypes.leftMouseDown, flags, 0)
    assert(mouseCallback(down) == false)
    mouseFlags(down:getFlags(), flags)
end
local unrelated = mouse(mouseTypes.leftMouseDown, {ctrl = true}, 0)
assert(mouseCallback(unrelated) == false)
mouseFlags(unrelated:getFlags(), {ctrl = true})
pointerApp = app("com.google.Chrome")
local right = mouse(mouseTypes.rightMouseDown, {ctrl = true}, 1)
assert(mouseCallback(right) == false)
assert(right:getType() == mouseTypes.rightMouseDown)
mouseFlags(right:getFlags(), {ctrl = true})
print("Hammerspoon shortcut and mouse routing passed")

local updateSlack, slackStatus, barArgs
local function axElement(attributes)
    return {attributeValue = function(_, attribute)
        if attribute == "AXStatusLabel" then return slackStatus end
        return attributes[attribute]
    end}
end
local slackTile = axElement({AXTitle = "Slack"})
local dockList = axElement({AXRole = "AXList", AXChildren = {slackTile}})
local dockRoot = axElement({AXChildren = {dockList}})
hs.fs.attributes = function() return {} end
hs.application.get = function() return {} end
hs.axuielement.applicationElement = function() return dockRoot end
hs.task = {new = function(_, _, args)
    return {start = function() barArgs = args end}
end}
hs.timer = {doEvery = function(_, update) updateSlack = update end}
dofile("private_dot_hammerspoon/sketchybar.lua")
assert(barArgs[4] == "drawing=off")
slackStatus = "3 unread"
updateSlack()
assert(barArgs[3] == "label= 3" and barArgs[4] == "drawing=on")
slackStatus = "unread"
updateSlack()
assert(barArgs[3] == "label=" and barArgs[4] == "drawing=on")
print("SketchyBar Slack badge states passed")
