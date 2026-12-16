-- Freeze the last interactive layout before lock, sleep, or logout.
local bundleID = "bobko.aerospace"
local helper = os.getenv("HOME") .. "/.local/libexec/aerospace/workspace-session"
local worker, retry, serverPID
local session = hs.caffeinate.sessionProperties() or {}
local locked = session.CGSSessionScreenIsLocked == true
local sleeping, shuttingDown = false, false
local resumePending = locked
local logger = hs.logger.new("workspace-session")

local function stopWorker()
    local stopped = worker
    if retry then retry:stop() end
    retry = nil
    worker, serverPID = nil, nil
    if stopped then stopped:terminate() end
end

local function launchWorker(pid, resume)
    local task
    local function completed(code, _, stderr)
        if worker ~= task then return end
        worker = nil
        if code ~= 0 then logger.e(stderr) end
        retry = hs.timer.doAfter(5, function()
            retry = nil
            local app = hs.application.get(bundleID)
            if app and app:pid() == pid then
                launchWorker(pid, resume)
            else
                serverPID = nil
            end
        end)
    end
    local args = {
        "PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", helper,
        tostring(hs.processInfo.processID), tostring(pid),
    }
    if resume then args[#args + 1] = "--resume" end
    task = hs.task.new("/usr/bin/env", completed, args)
    worker = task
    if not task or not task:start() then
        completed(1, nil, "Could not start the AeroSpace snapshot worker")
    end
end

local function startWorker(app)
    local pid = app:pid()
    if not (shuttingDown or locked or sleeping) and pid ~= serverPID and hs.fs.attributes(helper) then
        stopWorker()
        serverPID = pid
        launchWorker(pid, resumePending)
        resumePending = false
    end
end

local apps = hs.application.watcher
local appWatcher = apps.new(function(_, event, app)
    if not app then return end
    if event == apps.terminated and app:pid() == serverPID then
        stopWorker()
    elseif event == apps.launched and app:bundleID() == bundleID then
        startWorker(app)
    end
end):start()

local power = hs.caffeinate.watcher
local powerWatcher = power.new(function(event)
    if event == power.systemWillPowerOff then
        shuttingDown = true
        stopWorker()
        return
    elseif event == power.screensDidLock then
        locked = true
    elseif event == power.systemWillSleep then
        sleeping = true
    elseif event == power.screensDidUnlock then
        locked = false
    elseif event == power.systemDidWake then
        sleeping = false
    else
        return
    end
    if locked or sleeping then
        resumePending = true
        stopWorker()
    else
        local app = hs.application.get(bundleID)
        if app then startWorker(app) end
    end
end):start()

local app = hs.application.get(bundleID)
if app then startWorker(app) end

return function()
    appWatcher:stop()
    powerWatcher:stop()
    stopWorker()
end
