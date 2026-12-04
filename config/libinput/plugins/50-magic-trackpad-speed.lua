-- niri applies one touchpad config to every touchpad. Lowering the reported
-- resolution makes libinput treat each unit as more millimeters, so only this
-- device moves faster. Scrolling and gestures speed up by the same factor.
local SPEED = 2.0
local APPLE = 0x004c
local MAGIC_TRACKPAD_2 = { [0x0265] = true, [0x0324] = true }

libinput:register({ 1 })

libinput:connect("new-evdev-device", function(device)
    local info = device:info()
    if info.vid ~= APPLE or not MAGIC_TRACKPAD_2[info.pid] then
        return
    end

    local absinfos = device:absinfos()
    for _, usage in ipairs({ evdev.ABS_X, evdev.ABS_Y, evdev.ABS_MT_POSITION_X, evdev.ABS_MT_POSITION_Y }) do
        local abs = absinfos[usage]
        if abs and abs.resolution > 0 then
            local resolution = math.max(1, math.floor(abs.resolution / SPEED + 0.5))
            device:set_absinfo(usage, { resolution = resolution })
            libinput:log_info(string.format("%s: axis %d resolution %d -> %d",
                device:name(), usage, abs.resolution, resolution))
        end
    end
end)
