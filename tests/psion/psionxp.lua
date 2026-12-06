-- MAME autoboot script for the mame-psionxp suite (tests/run_tests.sh):
-- types $PSION_KEYS into the Organiser's keyboard buffer, one key at a
-- time whenever the buffer is empty, and prints the display's two lines
-- at each '|' in it, once $PSION_WAIT frames (50 a second) have passed
-- since the last key; then exits.  In $PSION_KEYS a newline is EXE (13)
-- and '~' is MODE (2); other characters are their ASCII codes.
--
-- The keys go straight into the operating system's type-ahead buffer,
-- KBT_BUFF ($20B0, 16 bytes) with the offset of the oldest key in
-- KBB_BACK ($73) and their count in KBB_NKYS ($74), as section 7.3.4 of
-- the Technical Reference Manual (https://www.jaapsch.net/psion/tech07.htm)
-- shows a program doing; the display is read from the operating
-- system's copy of it, DPT_TLIN ($2070) and DPT_BLIN ($2080), 16
-- characters each (section 8.2.2).
local keys = os.getenv("PSION_KEYS") or ""
local wait = tonumber(os.getenv("PSION_WAIT") or "150")
local mem = manager.machine.devices[":maincpu"].spaces["program"]
local frame, k, last = 0, 1, 100

local function screen()
    for _, base in ipairs({0x2070, 0x2080}) do
        local s = ""
        for a = base, base + 15 do
            local c = mem:read_u8(a)
            if c < 32 or c > 126 then c = 63 end   -- '?'
            s = s .. string.char(c)
        end
        print((s:gsub("%s+$", "")))
    end
end

sub = emu.add_machine_frame_notifier(function()
    frame = frame + 1
    if frame < 100 then return end                 -- start-up: copyright, menu
    if k > #keys then
        manager.machine:exit()
        return
    end
    local c = keys:byte(k)
    if c == 124 then                               -- '|'
        if frame - last >= wait then
            screen()
            k = k + 1
        end
        return
    end
    local n = mem:read_u8(0x74)
    if n == 0 and frame - last >= 5 then
        if c == 10 then c = 13 elseif c == 126 then c = 2 end
        mem:write_u8(0x20B0 + ((mem:read_u8(0x73) + n) & 15), c)
        mem:write_u8(0x74, n + 1)
        k = k + 1
        last = frame
    end
end)
