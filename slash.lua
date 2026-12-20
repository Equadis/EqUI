--[[ Equadis' Classic Overhaul :: slash commands

  /eq, generated from the same option index the panel is generated from.

  Nothing here contains behaviour that is not reachable from the panel, and
  nothing in the panel is unreachable from here. That is the point of generating
  both from one table: Equadis' Threat Meter's predecessor had roughly a hundred
  lines of near-identical `elseif strlower(cmd) ==` blocks that had to be kept in
  step by hand, and were not.

  Grammar:

    /eq                          open the panel
    /eq help                     every option in every scope
    /eq <global option> [value]  e.g. scale 120, locked
    /eq bar <id> <key> [value]   e.g. bar resource h 20
    /eq <module> <key> [value]   e.g. power ticker nofull
    /eq profile use|new|copy|delete <name>
    /eq restack | test | reset [all]
]]--

local OB = EqUI

--[[ **Every line this file writes says which part of the addon it came from.**

     One prefix, one colour, and the name after it -- so a message about the
     chat scan says so, rather than leaving the reader to work out which of
     eleven things is talking. See OB.Print. ]]--
local function Say(msg) OB.Print(msg, "Commands") end

local function p(msg) OB.Raw(msg) end

--[[ Sub-commands a later file adds, keyed by the word that invokes them:

       OB.commands.example = { help = "...", Run = function(args) ... end }

     The dispatcher below is an if-chain fixed at load time, and TOC order means
     anything that wants a command of its own loads after it. Rather than reach
     back and edit the chain -- which is exactly the hand-maintained drift this
     file exists to avoid -- a later file registers here and both the dispatch
     and the generated help pick it up. Phase 4's meters join the same way.

     The reserved words are matched first, so nothing appended later can shadow
     `help` or `reset`. ]]--
OB.commands = {}

local BLUE = "|cff69ccf0"
local WHITE = "|cffffffff"
local GREY = "|cffcccccc"
local GREEN = "|cffabd473"

-- ---------------------------------------------------------------------------
-- reporting
-- ---------------------------------------------------------------------------

--[[ Report a value, or flip it when no value was given.

     Flipping only makes sense for a boolean; for anything else "no value" is a
     query, which is what makes `/eq scale` a safe thing to type. ]]--
local function handleOption(w, label, args)
    if args == "" then
        if w.kind == "boolean" then
            OB.ApplyOption(w, not OB.ReadOption(w))
        end
        Say(label .. ": |cffffddcc" .. OB.DescribeOption(w))
        return
    end

    local err = OB.ParseOption(w, args)
    if err then
        Say("|cffff5511" .. err)
    else
        Say(label .. ": |cffffddcc" .. OB.DescribeOption(w))
    end
end

--[[ Option keys are camelCase (hideOOC, fontSize, textMode) but nobody types
     shift at a slash prompt, so a lookup falls back to a case-insensitive scan.
     Reserved words are matched lower-cased; option keys never are. ]]--
local function findOption(index, name)
    if not index or not name or name == "" then return nil end
    if index[name] then return index[name] end

    local wanted = string.lower(name)
    for key, w in pairs(index) do
        if string.lower(key) == wanted then return w end
    end

    return nil
end

local function listOptions(index, prefix)
    local keys = {}
    for key in pairs(index) do table.insert(keys, key) end
    table.sort(keys)

    for i = 1, table.getn(keys) do
        local w = index[keys[i]]
        p("  " .. BLUE .. prefix .. keys[i] .. WHITE .. " "
                .. OB.DescribeOption(w) .. " " .. GREY .. "- " .. w.caption)
    end
end

local function showHelp()
    --[[ **The version, first line, every time.**

         It was only ever printed by the self test, which meant the one question
         that has to be answerable before any other -- "which build am I looking
         at" -- could not be answered from inside the game. Two sessions were
         spent on a tab that was present in the code and absent on screen, and
         neither could settle it. ]]--
    p(GREEN .. OB.addonName .. WHITE .. " " .. (OB.version or "?")
            .. " commands:")
    p("  " .. BLUE .. "/eq" .. WHITE .. " / " .. BLUE .. "/eco" .. WHITE
            .. " - open the settings panel")
    p("  " .. BLUE .. "/eq test" .. WHITE .. " - start or stop the preview")
    p("  " .. BLUE .. "/eq restack" .. WHITE
            .. " - re-stack the occupied bars top to bottom")
    p("  " .. BLUE .. "/eq profile use|new|copy|delete <name>" .. WHITE)
    p("  " .. BLUE .. "/eq setup" .. WHITE
            .. " - the first-run walkthrough, again")
    p("  " .. BLUE .. "/eq profile export" .. WHITE
            .. " - every setting as one code to share")
    p("  " .. BLUE .. "/eq profile import" .. WHITE
            .. " - paste somebody else's")
    p("  " .. BLUE .. "/eq reset" .. WHITE .. " / " .. BLUE .. "reset all" .. WHITE
            .. " - this profile, or every profile")
    p("  " .. BLUE .. "/eq frames move|reset" .. WHITE
            .. " - drag the unit frames, or put them back")
    p("  " .. BLUE .. "/eq cmd" .. WHITE
            .. " - chat commands you can bind to anything in Key Bindings")

    -- listed from the registry, so a command added by a later file appears here
    -- without this function being touched
    local extra = {}
    for name in pairs(OB.commands) do table.insert(extra, name) end
    table.sort(extra)

    for i = 1, table.getn(extra) do
        local command = OB.commands[extra[i]]
        p("  " .. BLUE .. "/eq " .. extra[i] .. WHITE .. " - " .. (command.help or ""))
    end

    p(GREEN .. "Bars:" .. WHITE .. " " .. BLUE .. "/eq bar <id> <key> <value>")

    -- only the bars this class has: offering geometry for a rectangle that will
    -- never be drawn is just a way to waste somebody's afternoon
    local bars = OB.BarsForClass()
    local ids = {}
    for i = 1, table.getn(bars) do
        local id = bars[i]
        if OB.bound[id] then
            table.insert(ids, id)
        else
            table.insert(ids, id .. "=empty")
        end
    end
    p("  " .. GREY .. table.concat(ids, "  "))
    listOptions(OB.optionIndex.slot, "bar <id> ")

    p(GREEN .. "General:" .. WHITE .. " " .. BLUE .. "/eq <option> <value>")
    listOptions(OB.optionIndex.global, "")

    for i = 1, table.getn(OB.moduleOrder) do
        local id = OB.moduleOrder[i]
        local index = OB.optionIndex.modules[id]
        if index and OB.ClassAllows(OB.modules[id]) then
            p(GREEN .. OB.modules[id].name .. ":" .. WHITE .. " "
                    .. BLUE .. "/eq " .. id .. " <option> <value>")
            listOptions(index, id .. " ")
        end
    end
end

-- ---------------------------------------------------------------------------
-- sub-commands
-- ---------------------------------------------------------------------------

local function cmdBar(args)
    local _, _, barId, key, value = string.find(args, "^(%S+)%s+(%S+)%s*(.*)$")

    if not barId then
        Say("usage: /eq bar <id> <key> [value]")
        return
    end

    if not OB.profile.slots[barId] then
        Say("no bar named '" .. barId .. "'. Try: "
                .. table.concat(OB.barOrder, ", "))
        return
    end

    local w = findOption(OB.optionIndex.slot, key)
    if not w then
        Say("no bar setting named '" .. key .. "'.")
        return
    end

    --[[ Bar rows read through OB.panel.bar, which is also what the panel's
         selector drives. Pointing it at the named bar is what lets one set of
         row descriptors serve both. ]]--
    local previous = OB.panel.bar
    OB.panel.bar = barId
    handleOption(w, barId .. " " .. key, value or "")
    OB.panel.bar = previous
    OB.RefreshPanel()
end

--[[ `/eq assign <slot> <module>` lived here. It set which module drew in which
     slot, and it went with the rest of the assignment layer -- a bar and its
     module are one thing now, so there is nothing left to assign. ]]--

local function cmdProfile(args)
    local _, _, action, name = string.find(args, "^(%S*)%s*(.*)$")
    action = string.lower(action or "")

    if action == "" or action == "list" then
        local names = OB.ProfileNames()
        Say("profiles: " .. table.concat(names, ", "))
        Say("this character uses '" .. OB.profileName .. "'.")
        return
    end

    --[==[ Both take no name, so they are answered before the check below.
         A code is not a profile name and asking for one would be asking the
         reader to invent something the command does not use. ]==]
    if action == "export" or action == "code" then
        OB.ShowProfileCode()
        return
    end

    if action == "import" then
        --[[ A code pasted on the command line works, but a six hundred
             character slash command is not how anybody will do this, so an
             empty `import` opens the box rather than complaining. ]]--
        if name and name ~= "" then
            OB.ImportProfileCode(name)
        else
            OB.ShowProfileImport()
        end
        return
    end

    if name == "" then
        Say("usage: /eq profile " .. action .. " <name>")
        return
    end

    if action == "use" then OB.SetProfile(name)
    elseif action == "new" then OB.NewProfile(name)
    elseif action == "copy" then OB.CopyProfile(name)
    elseif action == "delete" then OB.DeleteProfile(name)
    else Say("usage: /eq profile use|new|copy|delete <name>, "
            .. "or export|import") end

    OB.RefreshPanel()
end

-- ---------------------------------------------------------------------------
-- dispatch
-- ---------------------------------------------------------------------------

--[[ **`/eq` and `/eco` are the names this addon goes by.**

     Everything else is history kept working. The addon was Equadis' OmniBars
     and is Equadis' Classic Overhaul, so `/eqob`, `/ob` and `/omnibars` still
     answer -- nobody should have to relearn a slash command because a title
     changed. That is a reason to keep them registered, not a reason to keep
     saying them: every message, every help line and every page of the
     documentation says `/eq`.

     `/eco` was missing from this list entirely until somebody typed it.

     Short before long, because the short ones are what get used. `/eq`, `/ob`
     and `/co` are two characters and will collide with something eventually --
     the client resolves a collision by taking whichever addon registered last,
     so if one stops working that is why, and the longer names are the ones
     that will not. ]]--
SLASH_EQUADISOMNIBARS1 = "/eq"
SLASH_EQUADISOMNIBARS2 = "/eco"
SLASH_EQUADISOMNIBARS3 = "/eqob"
SLASH_EQUADISOMNIBARS4 = "/ob"
SLASH_EQUADISOMNIBARS5 = "/omnibars"
SLASH_EQUADISOMNIBARS6 = "/co"
SLASH_EQUADISOMNIBARS7 = "/eqco"
SLASH_EQUADISOMNIBARS8 = "/equadis"
SLASH_EQUADISOMNIBARS9 = "/classicoverhaul"

--[[ **`/tt` as a command of its own**, because that is the name everybody knows
     it by. Prat shipped it and a decade of muscle memory types `/tt name` --
     `/eq tt` works too and nobody will ever use it.

     Registered separately rather than as another alias for the panel, since it
     takes an argument that has nothing to do with settings. ]]--
SLASH_EQUADISOVERHAULTELL1 = "/tt"
SLASH_EQUADISOVERHAULTELL2 = "/tellt"

SLASH_EQUADISOVERHAULCHATSCAN1 = "/chatscan"

SLASH_EQUADISOVERHAULEDIT1 = "/eqedit"
SLASH_EQUADISOVERHAULEDIT2 = "/editmode"

SlashCmdList["EQUADISOVERHAULEDIT"] = function(msg)
    if type(OB.ToggleEditMode) ~= "function" then
        Say("edit mode is not loaded.")
        return
    end

    OB.ToggleEditMode()
end

SLASH_EQUADISOVERHAULADDONS1 = "/addons"
SLASH_EQUADISOVERHAULADDONS2 = "/addon"
SLASH_EQUADISOVERHAULADDONS3 = "/eqaddons"

SlashCmdList["EQUADISOVERHAULADDONS"] = function(msg)
    if type(OB.ToggleAddOnList) ~= "function" then
        Say("the addon list is not loaded.")
        return
    end

    OB.ToggleAddOnList()
end

-- Item Database shortcuts. /atlas intentionally opens ECO's unified database
-- rather than a second standalone Atlas window: Atlas-CFM and AtlasLoot are
-- bundled data/providers inside Classic Overhaul now.
SLASH_EQUADISOVERHAULDATABASE1 = "/db"
SLASH_EQUADISOVERHAULDATABASE2 = "/database"
SLASH_EQUADISOVERHAULDATABASE3 = "/eqdb"
SLASH_EQUADISOVERHAULDATABASE4 = "/atlas"

SlashCmdList["EQUADISOVERHAULDATABASE"] = function(msg)
    if not OB.profile then
        Say("still loading -- try again in a moment.")
        return
    end

    local database = (EqDB and EqDB.Module())
    if not database then
        Say("Item Database is not loaded.")
        return
    end

    database:OpenBrowser()
end

SlashCmdList["EQUADISOVERHAULTELL"] = function(msg)
    if not OB.profile then return end
    OB.modules.chat:TellTarget(msg)
end

--[==[ **`/addfriend`, which the client calls `/friend` and never mentions.**

     1.12 has the command and no way to find out it has it: it is absent from
     the social panel, absent from the help, and the panel's own Add Friend
     button opens a box you type into. Somebody who wants to add the person they
     are standing next to has to know a word nobody told them.

     Named for what it does rather than for what it is called, because that is
     the word people reach for. The client's `/friend` still works and this does
     not touch it. ]==]
SLASH_EQUADISOVERHAULADDFRIEND1 = "/addfriend"
SLASH_EQUADISOVERHAULADDFRIEND2 = "/eqfriend"

--[[ Whoever on the list answers to this name, whatever case it was typed in.
     Answered with the *stored* spelling, so the reply says the name the way the
     list has it rather than the way it was typed. ]]--
function OB.FriendNamed(name)
    if type(name) ~= "string" or name == "" then return nil end
    if type(GetNumFriends) ~= "function" then return nil end
    if type(GetFriendInfo) ~= "function" then return nil end

    local wanted = string.lower(name)

    for i = 1, (GetNumFriends() or 0) do
        local who = GetFriendInfo(i)
        if who and string.lower(who) == wanted then return who end
    end

    return nil
end

--[==[ **Adding one, and saying what happened.**

     `AddFriend` is silent in both directions: it says nothing when it works and
     nothing when the name is already on the list. The second is the one worth
     answering -- typing it twice looks exactly like typing it once and having
     it fail, so somebody types it a third time.

     **A bare command means the target**, which is the case this gets typed in:
     somebody helpful in a group, already selected. Only a player, because
     `AddFriend` on a mob's name writes a friend who can never come online. ]==]
function OB.AddFriendByName(msg)
    local name = OB.Trim(msg)

    if name == "" then
        if type(UnitExists) == "function" and UnitExists("target")
                and type(UnitIsPlayer) == "function" and UnitIsPlayer("target")
                and type(UnitName) == "function" then
            name = UnitName("target") or ""
        end
    end

    if name == "" then
        Say("who? -- /addfriend <name>, or target somebody and type it bare.")
        return false
    end

    local already = OB.FriendNamed(name)

    if already then
        Say(already .. " is already on your friends list.")
        return false
    end

    if type(AddFriend) ~= "function" then
        Say("this client has no friends list to add to.")
        return false
    end

    AddFriend(name)
    Say("added " .. name .. " to your friends list.")
    return true
end

SlashCmdList["EQUADISOVERHAULADDFRIEND"] = function(msg)
    OB.AddFriendByName(msg)
end

SlashCmdList["EQUADISOVERHAULCHATSCAN"] = function(msg)
    if not OB.profile then
        Say("still loading -- try again in a moment.")
        return
    end

    local roster = OB.modules and OB.modules.roster
    if not roster then
        Say("ChatScan is not loaded.")
        return
    end

    msg = string.gsub(msg or "", "^%s*(.-)%s*$", "%1")
    local word = string.lower(msg)

    local function tell(line) OB.Raw("   " .. line) end

    --[==[ **Three shapes, and the bare command is the first of them.**

         `/chatscan` starts the whole sweep, `/chatscan stop` ends it, and
         `/chatscan 34` or `/chatscan 50-60` scan a level or a range. That is
         the set asked for, and `start` is gone from all of them: the word
         said nothing the command did not already say. A class name still
         works in the same place a level does, and `help` says all this. ]==]
    if word == "help" or word == "?" then
        local what = "progressively scans the /who list and puts what it learns"
                .. " -- level, class, guild -- against the names in your chat."
        OB.Print(what, "ChatScan")

        tell("|cffffd100/chatscan|r  everybody, level by level")
        tell("|cffffd100/chatscan 34|r  one level")
        tell("|cffffd100/chatscan 50-60|r  a range of levels")
        tell("|cffffd100/chatscan mage|r  one class, in bands of ten")
        tell("|cffffd100/chatscan stop|r  stop the one that is running")
        return
    end

    if word == "stop" then
        if not roster:Sweeping() then
            OB.Print("nothing is running.", "ChatScan")
            return
        end

        roster:SetScanning(false)
        return
    end

    --[[ The old spelling, quietly: `/chatscan start 34` is `/chatscan 34`. ]]--
    local _, _, after = string.find(word, "^start%s*(.*)$")
    if after then word = after end

    --[[ One scan at a time. The queue is one list and a second start would
         throw away whatever the first had left to do, silently. ]]--
    if roster:Sweeping() then
        OB.Print("a scan is already running -- '/chatscan stop' first.",
                "ChatScan")
        return
    end

    if word == "" then
        roster:SetScanning(true)
        return
    end

    --[[ **A range before a single level**, because `50-60` also matches the
         number pattern at its first character and would otherwise be read as
         level fifty with some rubbish after it. ]]--
    local _, _, low, high = string.find(word, "^(%d+)%s*%-%s*(%d+)$")

    if low then
        local queued = roster:StartRangeScan(low, high)

        if queued == 0 then
            OB.Print("levels run from 1 to 60.", "ChatScan")
            return
        end

        roster:BeginQueuedScan("levels " .. low .. "-" .. high)
        return
    end

    local level = tonumber(word)

    if level then
        if level < 1 or level > 60 or level ~= math.floor(level) then
            OB.Print("levels run from 1 to 60.", "ChatScan")
            return
        end

        roster:SetScanning(true, level)
        return
    end

    --[[ Anything that is not a number is a class name, which is the only other
         thing this takes -- so an unknown word is answered as an unknown class
         rather than as a syntax error, because that is what it almost always
         is. ]]--
    local class = roster:ClassNamed(word)

    if not class then
        local unknown = "'" .. msg .. "' is not a level or a class -- "
                .. "'/chatscan help' lists what this takes."
        OB.Print(unknown, "ChatScan")
        return
    end

    roster:StartClassScan(class)
    roster:BeginQueuedScan(class .. "s")
end

SlashCmdList["EQUADISOMNIBARS"] = function(msg)
    if not OB.profile then
        Say("still loading -- try again in a moment.")
        return
    end

    local _, _, raw, args = string.find(msg or "", "^%s*(%S*)%s*(.*)$")
    raw = raw or ""
    args = args or ""

    -- reserved words match case-insensitively; option keys keep their case and
    -- go through findOption, which does its own fallback
    local cmd = string.lower(raw)

    if cmd == "" or cmd == "config" or cmd == "options" then
        OB.TogglePanel()
        return
    end

    if cmd == "setup" then OB.ShowSetup() return end

    if cmd == "help" then showHelp() return end

    if cmd == "test" then
        OB.ToggleTestMode()
        if OB.testMode then
            Say("preview running.")
        else
            Say("preview stopped.")
        end
        return
    end

    --[[ What the unit frames actually measure. A screenshot shows the result;
         this shows the numbers behind it, which is what says whether the bar
         moved or the border did. ]]--
    --[==[ **`/eq bars` used to be unreachable, and nothing could have said so.**

         Its whole block had been pasted *inside* this one: `if cmd == "frames"`
         opened, and the next thing after its guard was `if cmd == "bars"`, with
         the two `end`s at the bottom closing them in the wrong order. Perfectly
         valid Lua -- the braces balance -- and perfectly dead, because reaching
         the inner test required `cmd` to be both words at once.

         `/eq frames` still worked, which is why it went unnoticed: it fell past
         the bars block to its own report at the bottom. Only the second command
         was lost. ]==]
--[==[ **One block per word, because the second one is dead.**

     `frames` and `bars` each had two: a report block here and a drag-mode block
     several hundred lines below. The dispatcher is a chain of `if cmd == "..."`
     that **returns**, so the first one wins and the second could never run --
     which means *moving the action bars and the unit frames could not be asked
     for at all*, and `/eq bars reset` quietly printed a report instead of
     resetting anything.

     Third time this shape has been found. `/eq bars` was once pasted inside
     `if cmd == "frames"` and could never be typed; a second `mapdebug` was
     written an hour ago and was dead before it was saved. The suite now refuses
     two blocks claiming one word, which is the check that would have caught all
     three.

     Merged rather than renamed: `/eq frames` has meant "tell me about the
     frames" for long enough to leave alone, and the mode is what wants a word of
     its own. ]==]
    if cmd == "frames" then
        local frames = OB.modules.unitframes
        local what = string.lower(args or "")

        if not frames then
            Say("the unit frames module is not loaded.")
            return
        end

        if what == "reset" then
            frames:ResetPositions()
            return
        end

        if what == "move" then
            frames:SetDragMode(not frames:DragMode())
            return
        end

        Say("'/eq frames move' to drag them, '/eq frames reset' to put them back.")
        return
    end


    --[[ What each bar was asked for, what shape that works out to, and where
         the buttons actually went -- which is three different things that a
         screenshot of a wrong-looking bar cannot tell apart. ]]--
    if cmd == "bars" then
        local bars = OB.modules.actionbars
        local what = string.lower(args or "")

        if not bars then
            Say("the action bars module is not loaded.")
            return
        end

        if what == "reset" then
            bars:ResetPositions()
            return
        end

        if what == "move" then
            bars:SetDragMode(not bars:DragMode())
            return
        end

        Say("'/eq bars move' to drag them, '/eq bars reset' to put them back.")
        return
    end

    --[==[ **`coorddebug`, not `mapdebug`.** This shipped as a second
         `mapdebug` block, and the one three hundred lines above it answers that
         word first -- so this was unreachable from the moment it was written.
         Exactly the `/eq bars` fault, which was a block pasted inside another
         `if` and could never be typed either. The suite types every word now and
         **refuses two blocks claiming the same one**, which is what would have
         caught this before it was written. ]==]
    --[==[ **`/eq buffs move` and `/eq buffs reset`.**

         The Buff Frames page had a Position section holding exactly these two,
         and it is gone: unlocking is what edit mode is, one gesture for every
         frame in the addon rather than a button per module. The reset had
         nowhere else to live and is the only way back from a layout somebody has
         dragged off the screen, so it comes here -- where `/eq bars reset` and
         `/eq frames reset` already are. ]==]
    if cmd == "buffs" then
        local buffs = OB.modules and OB.modules.buffframes
        local what = string.lower(args or "")

        if not buffs then
            Say("the buff frames module is not loaded.")
            return
        end

        if what == "reset" then
            buffs:ResetPositions()
            return
        end

        if what == "move" then
            buffs:SetDragMode(not buffs:DragMode())
            return
        end

        Say("'/eq buffs move' to drag them, '/eq buffs reset' to put them back.")
        return
    end

    if cmd == "restack" then
        OB.RestackBars()
        OB.Refresh(true)
        OB.RefreshPanel()
        Say("slots restacked -- this moves them for every character on the '"
                .. OB.profileName .. "' profile.")
        return
    end

    if cmd == "reset" then
        if string.lower(args) == "all" then
            StaticPopup_Show("EQOB_RESET_ALL")
        else
            StaticPopup_Show("EQOB_RESET_PROFILE")
        end
        return
    end

    --[[ What the addon knows about other players, which is not a setting and so
         is not reached by either reset. `report` because a store that grows
         quietly should be countable, and `forget` because it is the only way
         back. ]]--
    if cmd == "roster" then
        if string.lower(args) == "forget" then
            OB.ForgetRoster()
        else
            OB.PrintRosterReport()
        end
        return
    end

    --[[ **Marking something to sell this once**, which is a different act from
         deciding you never want it again -- that one is a setting and lives on
         the panel.

         A command rather than a control because the panel is not what is in
         front of you at a vendor, and because this is an action rather than a
         preference. It stops being true when the merchant window closes. ]]--
    if cmd == "sell" then
        local m = OB.modules.qol

        if args == "" then
            local sold = m:SellJunk()
            Say(sold > 0 and ("sold " .. sold .. ".")
                    or "nothing to sell -- open a vendor first.")
        elseif m:MarkForSale(args) then
            Say("'" .. args .. "' will be sold at this vendor. "
                    .. "Type '/eq sell' to do it now.")
        end
        return
    end

    --[[ The never-keep list, from the keyboard. The panel holds the same string
         in a field; this is for adding the thing you are looking at without
         opening anything. ]]--
    if cmd == "trash" then
        local list = OB.TrashList()

        if args == "" then
            Say(list == "" and "nothing is on your never-keep list."
                    or ("never keeping: " .. list))
            return
        end

        --[[ Appended rather than replacing, because somebody typing
             `/eq trash Broken Fang` means "and this one too". Replacing a list
             of things to destroy on the strength of one word would be a poor
             way to find out otherwise. ]]--
        if list == "" then
            EqUIDB.trash = args
        else
            EqUIDB.trash = list .. ", " .. args
        end

        OB.RefreshPanel()
        Say("'" .. args .. "' added. Anything on this list is destroyed "
                .. "when it arrives -- '/eq trash' shows the whole list.")
        return
    end

    --[[ Trash mode. A command rather than a panel control because it is a mode
         you turn on for ten seconds with your bags open, and the panel would be
         covering the bags. ]]--
    if cmd == "select" then
        local m = OB.modules.qol
        local what = string.lower(args)

        if what == "none" then
            m:ClearSelection()
            Say("selection cleared.")
            return
        end

        if what == "trash" then
            local items = m:SelectedItems()
            local count = table.getn(items)

            if count == 0 then
                Say("nothing selected. '/eq select' then click items.")
                return
            end

            --[[ Said before the dialog, because the dialog cannot hold a list
                 and the list is the part worth reading twice. ]]--
            local valuable = m:ValuableInSelection()

            if table.getn(valuable) > 0 then
                Say("about to destroy " .. count .. " items, including: "
                        .. table.concat(valuable, ", ") .. ".")
            end

            StaticPopup_Show("EQOB_TRASH_SELECTED")
            return
        end

        if what == "sell" then
            local sold = m:SellSelected()
            Say(sold > 0 and ("sold " .. sold .. ".")
                    or "nothing sold -- open a vendor first.")
            return
        end

        m:SetSelectMode(not m:SelectMode())

        if m:SelectMode() then
            Say("trash mode on -- click items in your bags to choose them, "
                    .. "then '/eq select trash' or '/eq select sell'.")
        else
            Say("trash mode off.")
        end
        return
    end

    --[[ Bind mode, which is a mode rather than a setting: you turn it on, do a
         thing with the mouse and keyboard, and turn it off. The panel could not
         host it if it wanted to -- the first thing it does is close the panel. ]]--
    if cmd == "bind" then
        local m = OB.modules.actionbars
        m:SetBindMode(not m:BindMode())
        return
    end

    --[[ Moving the bars is `/eq bars move` now, handled with the report above.
         It lived here as a second `if cmd == "bars"` and was unreachable. ]]--

    --[[ What the chat commands are. A fixed list now rather than one somebody
         edits, so this reports rather than manages. ]]--
    if cmd == "cmd" or cmd == "commands" then
        OB.PrintCommands()
        return
    end

    --[[ The same for the player and target frames: `/eq frames move`, handled
         with the report above. Separate from `bars` because they are separate
         frames with separate saved positions, and one command that moved both
         would be a mode nobody could aim. ]]--

    --[[ What each chat window is actually holding, and the way back if the
         removal memory has learned something wrong. Both exist because chat
         settings coming back changed after a reload is not something reading the
         code has been able to settle. ]]--
    if cmd == "chat" then
        --[[ Finding a line that has scrolled away. Results print into chat,
             which reads better than scrolling a window to a hit -- and is the
             reason the search box Prat anchors to every frame is not here. ]]--
        local _, _, verb, rest = string.find(args, "^(%S*)%s*(.*)$")

        if string.lower(verb or "") == "find" then
            OB.modules.chat:Find(rest)
            return
        end

        if string.lower(args) == "forget" then
            local db = EqUIDB.chatRemovals or {}
            db[OB.CharacterKey()] = {}
            OB.chatRemovals = db[OB.CharacterKey()]

            Say("forgot which channels you had taken out of which window.")
        else
            Say("'/eq chat find <word>' or '/eq chat forget'.")
        end
        return
    end

    --[[ Whisper whoever you are looking at. Prat's `/tt`, and one of the
         most-used things it ships -- which is a fair summary of how much of a
         chat addon is small. ]]--
    if cmd == "tt" then
        OB.modules.chat:TellTarget(args)
        return
    end

    if cmd == "bar" then cmdBar(args) return end
    if cmd == "profile" then cmdProfile(args) return end

    -- a registered command beats a module id, because a command word is the more
    -- specific claim on the line
    local command = OB.commands[cmd]
    if command then command.Run(args) return end

    -- a module id claims the rest of the line
    if OB.optionIndex.modules[cmd] then
        local _, _, key, value = string.find(args, "^(%S*)%s*(.*)$")
        local w = findOption(OB.optionIndex.modules[cmd], key)

        if not w then
            Say("no '" .. cmd .. "' setting named '" .. tostring(key)
                    .. "'. Type " .. BLUE .. "/eq help" .. WHITE .. " for a list.")
            return
        end

        handleOption(w, cmd .. " " .. key, value or "")
        return
    end

    local w = findOption(OB.optionIndex.global, raw)
    if not w then
        Say("unknown option |cffff5511" .. raw .. WHITE .. ". Type "
                .. BLUE .. "/eq help" .. WHITE .. " for a list.")
        return
    end

    handleOption(w, w.caption, args)
end
