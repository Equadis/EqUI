--[[ Equadis' Classic Overhaul :: casts

  **Who is casting what, in a client that will not say.**

  1.12 has no `UnitCastingInfo` and no `UnitChannelInfo`. They arrive in 2.0. So
  every vanilla addon that draws a cast bar for anything other than the player
  has built this layer for itself, and ShaguPlates' `libcast` is the one this
  follows.

  Two halves, and they are not equally good.

  **The player's own casts are exact.** `SPELLCAST_START` hands over the spell
  name and the cast time in milliseconds, from the client, before anything is
  drawn. Nothing here is inferred.

  **Everything else is read out of the combat log**, which announces that a cast
  has begun and says nothing whatever about how long it will take. That number
  has to come from somewhere, and where it comes from is the one real design
  decision in this file.

  ShaguPlates ships a database: every spell in the game with its cast time,
  thousands of lines, one per locale. It works and it is a lot of data to carry
  and keep current.

  **This learns instead.** Every spell the player casts teaches the table its
  exact duration -- for free, from the client, with no guessing -- and mobs cast
  a great many of the same spells that players do. Fireball is Fireball. What is
  not known yet is drawn as a bar with no fill and the spell's name on it, which
  is still the useful half of a cast bar: *what* is being cast matters more than
  how far through it is.

  Keyed by unit **name**, not by unit token, which is what makes it work at all:
  a nameplate has a name and no token, so every plate can have a cast bar rather
  than only the target.
]]--

local OB = EqUI

-- ---------------------------------------------------------------------------
-- what is being cast
-- ---------------------------------------------------------------------------

--[[ In flight right now, keyed by caster name. Not saved: a cast lasts three
     seconds and nothing about it survives a reload worth keeping. ]]--
OB.casting = {}

--[[ **How long a spell takes**, learned rather than shipped. Saved, because a
     cast time is a fact about the world that does not change -- the same
     argument the roster and the price table are stored on. ]]--
function OB.CastTime(spell)
    if not spell then return nil end
    return OB.castTimes and OB.castTimes[spell]
end

function OB.LearnCastTime(spell, milliseconds, measured)
    if not spell or not milliseconds or milliseconds <= 0 then return end
    if not OB.castTimes then return end

    --[[ A *measured* time -- the cast ending seen from outside, with latency in
         it -- only fills a gap. It never replaces a number the client gave, or
         one wrong measurement would stretch every later bar. ]]--
    if measured and OB.castTimes[spell] then return end

    --[[ **The longest seen wins**, which is the opposite of the levels rule and
         right for the opposite reason. A cast time shortens with haste and with
         talents and lengthens with nothing, so the largest number seen is the
         base -- and a bar drawn from a hasted duration finishes early on
         somebody who is not hasted, which reads as the spell being interrupted. ]]--
    local known = OB.castTimes[spell]
    if known and known >= milliseconds then return end

    OB.castTimes[spell] = milliseconds
end

--[[ Somebody has started casting.

     `duration` is given for the player, because the client provides it, and nil
     for everybody else, because the combat log does not. A nil duration is not a
     failure -- it is a bar that shows the spell's name and no progress, which is
     the honest drawing of "this is being cast and I do not know for how long". ]]--
function OB.StartCast(name, spell, duration, channel, instantish)
    if not name or not spell then return false end

    if duration then OB.LearnCastTime(spell, duration) end

    OB.casting[name] = {
        spell = spell,
        start = GetTime(),
        duration = duration or OB.CastTime(spell),
        channel = channel and true or nil,
        learned = (not duration) and OB.CastTime(spell) and true or nil,
        instantish = instantish and true or nil,
    }

    return true
end

--[==[ **A cast can be filed under more than one key, and ending it ends all of
     them.**

     A cast learned from `UNIT_CASTEVENT` is filed under the caster's GUID, which
     is the only thing that tells two Defias Bandits apart -- and under the
     caster's name as well, because everything that reads this from before that
     event existed asks by name and should keep working.

     One record under two keys rather than two records: two would drift the
     moment one of them was stopped and the other was not, which is a bar that
     ends on one frame and not on another. ]==]
function OB.StopCast(key)
    if not key then return end

    local cast = OB.casting[key]

    if cast and cast.keys then
        for i = 1, table.getn(cast.keys) do
            if OB.casting[cast.keys[i]] == cast then OB.casting[cast.keys[i]] = nil end
        end
    end

    OB.casting[key] = nil
end

--[==[ **A cast whose caster is known exactly.**

     The GUID is the identity; the name is an alias so the name-based readers
     that predate this keep answering. `UnitName` on a GUID works because a GUID
     *is* a unit token on this client -- the same fact the nameplates use to
     resolve which mob a plate belongs to. ]==]
function OB.StartCastFor(guid, spell, duration, channel)
    if not guid or not spell then return false end
    if not OB.StartCast(guid, spell, duration, channel) then return false end

    local cast = OB.casting[guid]
    cast.keys = { guid }

    local name
    if type(UnitName) == "function" then
        local ok, resolved = pcall(UnitName, guid)
        if ok then name = resolved end
    end

    if name and name ~= "" and name ~= "Unknown" then
        OB.casting[name] = cast
        table.insert(cast.keys, name)
    end

    return true
end

--[[ **What to draw, or nothing.**

     Returns the spell, how far through it is as a fraction, and whether it is a
     channel. The fraction is nil when the duration is not known -- which the
     caller must handle rather than treat as zero, because a bar sitting at empty
     for three seconds looks like a bug and an unfilled bar with a name on it
     looks like what it is.

     **Expiry happens here rather than on a timer.** A cast that ran out is
     forgotten the next time anybody asks about it, which costs nothing and means
     there is no sweep to schedule and nothing to leak if a caster dies mid-cast
     and never sends another line. ]]--
function OB.CastInfo(name)
    if not name then return nil end

    local cast = OB.casting[name]
    if not cast then return nil end

    --[==[ **A dead caster is not casting.** A cast filed under a GUID is asked
         of the unit itself, so the one thing the combat log may never say -- a
         mob dying mid-cast, out of sight or by DoT -- is answered by the client.
         Only a token that resolves is trusted; an unresolvable one says nothing
         either way. ]==]
    if type(name) == "string" and string.sub(name, 1, 2) == "0x"
            and type(UnitExists) == "function" then
        local ok, exists = pcall(UnitExists, name)
        if ok and not exists then
            OB.StopCast(name)
            return nil
        end

        if ok and exists and type(UnitIsDead) == "function" then
            local dead = UnitIsDead(name)
            if dead then
                OB.StopCast(name)
                return nil
            end
        end
    end

    local elapsed = GetTime() - cast.start

    --[[ Unknown duration: kept for a few seconds and then dropped, because
         nothing will ever come along to end it. Five is longer than almost any
         vanilla cast; an "begins to perform" is an ability, which is nearly
         always instant, so it is held for under two. ]]--
    local limit = cast.duration and (cast.duration / 1000)
            or (cast.instantish and 1.5 or 5)

    --[[ Through `StopCast` rather than by clearing the one key that was asked
         about, or a cast filed under a GUID *and* a name expires for whichever
         of the two happened to be read first and lingers under the other. ]]--
    if elapsed >= limit then
        OB.StopCast(name)
        return nil
    end

    if not cast.duration then
        return cast.spell, nil, cast.channel, nil
    end

    local fraction = elapsed / (cast.duration / 1000)

    --[[ A channel empties rather than fills. It is the same number read the
         other way round, and getting it backwards is the sort of thing nobody
         notices until they watch a Drain Life. ]]--
    if cast.channel then fraction = 1 - fraction end

    if fraction < 0 then fraction = 0 end
    if fraction > 1 then fraction = 1 end

    --[==[ **How long is left, which is the question the fraction cannot answer.**

         A bar three-quarters along says the same thing whether the last quarter
         is a tenth of a second or two seconds, and those are different
         decisions -- interrupt now, or step out of it. So the seconds are
         returned beside the fraction rather than derived from it by every
         caller, which would have each of them recomputing `cast.duration`.

         Fourth, so nothing that already asks for three values changes. ]==]
    local remaining = (cast.duration / 1000) - elapsed
    if remaining < 0 then remaining = 0 end

    return cast.spell, fraction, cast.channel, remaining
end

--[==[ **The key a unit's cast is filed under, the most exact one there is.**

     A GUID where the client gives one -- it tells two mobs of one name apart,
     which a name never can -- and the name otherwise. Returned with whether it is
     exact, so a caller can refuse to guess from a shared name when it is not. ]==]
function OB.CastKey(unit)
    if not unit or type(UnitExists) ~= "function" then return nil, false end

    local ok, exists, guid = pcall(UnitExists, unit)
    if not ok or not exists then return nil, false end

    if type(guid) == "string" and guid ~= "" then return guid, true end

    if type(UnitGUID) == "function" then
        local ok2, g = pcall(UnitGUID, unit)
        if ok2 and type(g) == "string" and g ~= "" then return g, true end
    end

    local name = UnitName and UnitName(unit) or nil
    if name == "Unknown" then name = nil end
    return name, false
end

--[==[ **An icon for a spell name, which 1.12 does not hand over.**

     `SPELLCAST_START` gives a name and a duration and nothing else. Every addon
     that shows a cast icon therefore builds the name-to-picture map itself, and
     the usual way is to ship a table of every spell in the game -- which is a
     large file that is wrong the day a server adds something.

     Two sources are already here instead, and between them they cover most of
     what anybody looks at.

     **Your own spellbook is exact and free.** Everything you cast is in it, with
     its real icon, in the client's own locale. Built once and rebuilt when the
     book changes, because walking it on every cast is a loop over two hundred
     entries for a picture that has not moved.

     **The aura cache covers a good deal of the rest.** `OB.auraIcons` is filled
     as debuffs are seen on units, and a great many of the things worth watching
     a mob cast are things that then land as a debuff you have seen before.

     Anything else gets no icon, and the bar simply has none. A wrong icon is
     worse than no icon: it is a spell you would swear you recognised. ]==]
local spellIcons = nil

--[==[ **Which build of the map an answer came from.**

     A cast bar caches the icon it looked up, because the answer cannot change
     while one spell is being cast and the lookup walks a table. Keyed on the
     spell name alone, a *failed* lookup is cached just as firmly as a successful
     one -- and the map is empty until `SPELLS_CHANGED` arrives after login. Cast
     anything in that window and it has no icon for the rest of the session.

     So the generation goes up whenever the map is rebuilt, and a cache is only
     good for the generation it was taken in. ]==]
OB.spellIconGeneration = 0

--[[ Dropped, so the next lookup rebuilds. The generation is bumped by the
     rebuild itself, which is what stops a cast bar trusting an icon -- or a
     failed lookup -- from the map that has just been thrown away. ]]--
function OB.ForgetSpellIcons()
    spellIcons = nil
end

function OB.RebuildSpellIcons()
    spellIcons = {}
    OB.spellIconGeneration = (OB.spellIconGeneration or 0) + 1

    if type(GetSpellName) ~= "function" then return spellIcons end
    if type(GetSpellTexture) ~= "function" then return spellIcons end

    --[==[ **Both books, not just your own.**

         A hunter's pet and a warlock's minion cast things constantly, and every
         one of those bars came up bare because the walk only ever read
         `BOOKTYPE_SPELL`. The pet book is the same two calls with a different
         argument, and it is the single largest set of spells this addon was
         choosing not to look at. ]==]
    local books = { BOOKTYPE_SPELL or "spell" }

    if BOOKTYPE_PET then table.insert(books, BOOKTYPE_PET) end

    for b = 1, table.getn(books) do
        local book = books[b]

        --[[ Walked until the book runs out rather than to a fixed count: the
             number of spells is a fact about the character, and a constant here
             would stop at whatever a level sixty rogue happened to have. ]]--
        local i = 1

        while true do
            local name = GetSpellName(i, book)
            if not name then break end

            local texture = GetSpellTexture(i, book)

            --[[ First one wins. A spell appears once per rank in this book and
                 the ranks share an icon, so the later ones have nothing to
                 add. ]]--
            if texture and not spellIcons[name] then spellIcons[name] = texture end

            i = i + 1

            --[[ A guard rather than a limit. Nothing has two thousand spells,
                 and a build whose `GetSpellName` never returns nil would
                 otherwise hang the client rather than draw a bar without an
                 icon. ]]--
            if i > 2000 then break end
        end
    end

    --[==[ **Items, because plenty of what you cast is not a spell.**

         Ollie, 2026-09-30, with a screenshot of an eight second cast bar wearing
         a question mark: *"its using the ? icon even though we know the item"*.
         It was a Portable Wormhole Generator -- and the walk above reads the
         **spellbook**, which no item is in. Every trinket, every engineering
         gadget, every bandage came up bare for the same reason.

         The client hands the cast bar a *name* and nothing else, so the map has
         to be by name, and the two places an item you can use actually is are
         your bags and your own body. Both are cheap to walk and both carry the
         texture already -- no `GetItemInfo` call and no cache to wait on. ]==]
    --[[ A texture is a path. Insisted on rather than assumed: these calls are
         the client's, forks answer them differently, and a table stored here
         would reach `SetTexture` as one -- which draws nothing and says
         nothing. ]]--
    local function remember(name, texture)
        if type(name) ~= "string" or name == "" then return end
        if type(texture) ~= "string" or texture == "" then return end

        if not spellIcons[name] then spellIcons[name] = texture end
    end

    if type(GetContainerNumSlots) == "function"
            and type(GetContainerItemInfo) == "function" then
        for bag = 0, 4 do
            local slots = GetContainerNumSlots(bag) or 0

            for slot = 1, slots do
                local texture = GetContainerItemInfo(bag, slot)
                local link = type(GetContainerItemLink) == "function"
                        and GetContainerItemLink(bag, slot) or nil

                remember(OB.ItemNameFromLink(link), texture)
            end
        end
    end

    --[[ Worn rather than carried: a trinket is the on-use item people reach for
         most, and it is in neither the spellbook nor a bag. ]]--
    if type(GetInventoryItemTexture) == "function"
            and type(GetInventoryItemLink) == "function" then
        for slot = 1, 19 do
            remember(OB.ItemNameFromLink(GetInventoryItemLink("player", slot)),
                    GetInventoryItemTexture("player", slot))
        end
    end

    return spellIcons
end

--[[ The name out of an item link -- `|cff...|Hitem:...|h[Name]|h|r`. The bracket
     pair is the only part of that shape that is the same on every client and in
     every locale, which is why it is matched rather than parsed. ]]--
function OB.ItemNameFromLink(link)
    if type(link) ~= "string" then return nil end

    local _, _, name = string.find(link, "%[(.+)%]")
    return name
end

--[==[ **The shipped item list, asked only when nothing else knew.**

     An item the player no longer carries -- one sold, or one used from a bag
     that has since emptied -- is in neither walk above, but the client may still
     have it cached and this addon ships the names of 22,397 of them. Resolving
     the name to an id is a table lookup; `GetItemInfo` then answers with the
     texture if the client has ever seen the item.

     **Built on the first miss, not at login.** Reversing 22,000 names costs a
     table that most sessions never need, and the misses that need it are rare by
     definition -- everything you are holding was answered above. ]==]
local itemIdsByName = nil

function OB.ItemIconByName(name)
    if not name or name == "" then return nil end
    if type(GetItemInfo) ~= "function" then return nil end

    local db = EqDBItems
    if type(db) ~= "table" or type(db.names) ~= "table" then return nil end

    if not itemIdsByName then
        itemIdsByName = {}

        --[[ First id wins. Several ids share a name across the catalogue -- the
             test versions, the seasonal reissues -- and they share the art with
             the one people mean. ]]--
        for id, itemName in pairs(db.names) do
            if not itemIdsByName[itemName] then itemIdsByName[itemName] = id end
        end
    end

    local id = itemIdsByName[name]
    if not id then return nil end

    local ok, _, _, _, _, _, _, _, _, texture = pcall(GetItemInfo, id)
    if not ok then return nil end

    return texture
end

--[==[ The client's own "no art for this", used where a spell cannot be
     recognised at all -- see `OB.SpellIcon`. Named once because two files draw
     it for the same reason. ]==]
UNKNOWN_SPELL_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

function OB.SpellIcon(name)
    if not name or name == "" then return nil end

    if not spellIcons then OB.RebuildSpellIcons() end

    local own = spellIcons[name]
    if own then return own end

    local seen = OB.auraIcons and OB.auraIcons[name]
    if seen then return seen end

    --[[ Last, because it is the only source that can miss the client's cache
         and the only one that builds a table to answer. Remembered either way,
         so a name that cannot be resolved is not resolved again on every
         frame. ]]--
    local fromItem = OB.ItemIconByName(name)
    if fromItem then
        spellIcons[name] = fromItem
        return fromItem
    end

    --[==[ **The question mark, rather than nothing.**

         This answered nil for a spell in neither book, on neither bar and never
         seen as an aura, and the cast bar hid its icon -- on the reasoning that
         no icon is better than somebody else's. That half is still right and
         this is not the other half: `INV_Misc_QuestionMark` is the client's own
         "there is no art for this", so it is not a spell anybody could mistake
         for another. It is the same placeholder the buff frames' preview uses
         and for the same reason.

         What it buys is a bar that is the same shape every time. An icon that
         appears and disappears depending on whether the caster happens to be in
         your spellbook makes the whole row jump, and a gap reads as a fault
         rather than as an absence. ]==]
    return UNKNOWN_SPELL_ICON
end

--[==[ **Seconds, rendered the way a cast bar reads them.**

     One decimal below ten, because the difference between 1.4 and 0.6 seconds
     is the whole of an interrupt decision and "1" for both throws it away.
     Whole numbers above ten, where a tenth of a second is noise on a number
     nobody is reacting to yet. ]==]
function OB.CastTimeText(seconds)
    if type(seconds) ~= "number" or seconds < 0 then return nil end

    if seconds < 10 then return string.format("%.1f", seconds) end
    return string.format("%d", math.floor(seconds + 0.5))
end

-- ---------------------------------------------------------------------------
-- watching for them
-- ---------------------------------------------------------------------------

--[[ **Not a module and not a tab.**

     This has no settings and nothing to draw. It is a source of answers that
     nameplates read from and unit frames will -- the same shape as
     `modules/parser.lua`, which is also not a module for the same reason.
     Registering it would put an empty page on the panel and a pointless line on
     the Modules list.

     So it carries its own event frame, which is three lines and owes nothing to
     the registry. ]]--
local M = { }
OB.casts = M

local EVENTS = {
    --[[ The player's own, which are exact. ]]--
    --[[ The spellbook changes when you learn, train or respec, and the icon
         map is built from it. ]]--
    "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB",

    --[[ Items carry icons too now, so the map goes stale when what you are
         holding or wearing changes -- a trinket just equipped, a gadget just
         bought. Dropped rather than rebuilt: the next cast rebuilds it, and
         `BAG_UPDATE` fires far more often than anybody casts. ]]--
    "BAG_UPDATE", "UNIT_INVENTORY_CHANGED",

    "SPELLCAST_START", "SPELLCAST_STOP", "SPELLCAST_FAILED",
    "SPELLCAST_INTERRUPTED", "SPELLCAST_DELAYED",
    "SPELLCAST_CHANNEL_START", "SPELLCAST_CHANNEL_STOP",

    --[==[ **Everybody else's, which arrive as sentences.**

         1.12 splits the combat log by who did what to whom, so a cast can be
         announced through any of a dozen channels and an addon has to name every
         one it wants.

         **`CREATURE_VS_SELF` was missing, and it is the one that matters most.**
         `CREATURE_VS_CREATURE` is a mob casting at another mob; a mob casting at
         *you* comes through `CREATURE_VS_SELF`, and at somebody in your group
         through `CREATURE_VS_PARTY`. Neither was registered. So the single
         commonest case in the game -- the thing you are fighting, casting at you
         -- never reached this module at all, and its nameplate never drew a bar.
         That is the reported fault, and it is an absence rather than a mistake.

         Checked against the client's own `ChatFrame.lua` rather than against
         memory or against the addon this was ported from: that file names every
         channel the client has, which is the only list that settles it. ]==]
    "CHAT_MSG_SPELL_SELF_DAMAGE",
    "CHAT_MSG_SPELL_SELF_BUFF",
    "CHAT_MSG_SPELL_HOSTILEPLAYER_DAMAGE",
    "CHAT_MSG_SPELL_HOSTILEPLAYER_BUFF",
    "CHAT_MSG_SPELL_FRIENDLYPLAYER_DAMAGE",
    "CHAT_MSG_SPELL_FRIENDLYPLAYER_BUFF",
    "CHAT_MSG_SPELL_CREATURE_VS_SELF_DAMAGE",
    "CHAT_MSG_SPELL_CREATURE_VS_SELF_BUFF",
    "CHAT_MSG_SPELL_CREATURE_VS_PARTY_DAMAGE",
    "CHAT_MSG_SPELL_CREATURE_VS_PARTY_BUFF",
    "CHAT_MSG_SPELL_CREATURE_VS_CREATURE_DAMAGE",
    "CHAT_MSG_SPELL_CREATURE_VS_CREATURE_BUFF",
    "CHAT_MSG_SPELL_PARTY_DAMAGE",
    "CHAT_MSG_SPELL_PARTY_BUFF",
    "CHAT_MSG_SPELL_PERIODIC_CREATURE_DAMAGE",
    "CHAT_MSG_SPELL_PERIODIC_CREATURE_BUFFS",

    --[==[ **And the client's own cast event, where there is one.**

         SuperWoW adds `UNIT_CASTEVENT`, which hands over the caster's GUID, the
         spell id and the cast time directly. Everything above is a sentence
         being read back into facts it was never meant to carry; this is the
         facts. Registering an event a client does not send costs nothing, so it
         is asked for unconditionally and simply never fires without it. ]==]
    "UNIT_CASTEVENT",

    --[[ **And the lines that end a cast**, which is a separate set because the
         log announces a death and an interrupt through the combat channels
         rather than the spell ones. Without these nothing ever ended anybody
         else's cast -- see `STOPS`. ]]--
    "CHAT_MSG_COMBAT_HOSTILE_DEATH",
    "CHAT_MSG_COMBAT_FRIENDLY_DEATH",
    "CHAT_MSG_COMBAT_CREATURE_VS_CREATURE_HITS",
    "CHAT_MSG_SPELL_BREAK_AURA",
}

--[[ **Read the caster and the spell out of one line.**

     `SPELLCASTOTHERSTART` is the client's own sentence -- "%s begins to cast
     %s." -- and going through the parser's pattern machinery rather than
     matching English is the same rule every other line in this addon follows:
     whatever the client says is what gets read, in whatever language it says it.

     `SPELLPERFORMOTHERSTART` is the same event for abilities rather than spells,
     and a client that lacks either simply never matches it. ]]--
local STARTS = { "SPELLCASTOTHERSTART", "SPELLPERFORMOTHERSTART" }

--[==[ **And the lines that end one, which nothing was reading.**

     `OB.StopCast` was called from exactly one place -- the player's own
     `SPELLCAST_STOP`. Nobody else's cast was ever ended: it sat in the table
     until it timed out, either at the spell's learned duration or at the five
     second cap for an unknown one. So a mob that finished casting, was
     interrupted, or died kept a cast bar showing a spell it was no longer
     casting, for as long as several seconds. That is the reported "incorrect
     spell always showing", and the fault is an absence rather than a mistake.

     **Which name is the caster differs by sentence**, so each carries the
     capture it lives in. "%s dies." has one name and it is the caster; "%s
     interrupts %s's %s." has the interrupter first and the caster second. The
     parser returns captures in the order the *pattern* declares them, which is
     what makes reading the second one safe in a language that reorders them. ]==]
--[==[ **The death half comes from the parser now, and it was missing three.**

     This listed `UNITDIESOTHER` and `UNITDESTROYEDOTHER` and stopped there --
     so a mob **you** killed kept its cast bar, because the client prints "You
     have slain %s!" for that and not "%s dies." The most common death in the
     game was the one case this did not cover.

     `OB.parser.deaths` is the full list, shared with the aura store, which has
     to forget a dead unit's debuffs for the same reason and off the same
     sentences. One answer to "what does a death look like" instead of two. ]==]
local STOPS = {
    { "SPELLINTERRUPTOTHEROTHER", 2 },
    { "SPELLINTERRUPTSELFOTHER", 1 },
}

for i = 1, table.getn(OB.parser.deaths) do
    table.insert(STOPS, OB.parser.deaths[i])
end

function M:ReadCastLine(text)
    if not text then return nil end

    for i = 1, table.getn(STARTS) do
        local sentence = getglobal(STARTS[i])

        if sentence then
            local who, spell = OB.ParseLine(text, sentence)
            if who and spell then return who, spell, i == 2 end
        end
    end

    return nil
end

function M:ReadStopLine(text)
    if not text then return nil end

    for i = 1, table.getn(STOPS) do
        local sentence = getglobal(STOPS[i][1])

        if sentence then
            local first, second = OB.ParseLine(text, sentence)
            local who = (STOPS[i][2] == 2) and second or first

            if who then return who end
        end
    end

    return nil
end

function M:OnEvent()
    if event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" then
        OB.RebuildSpellIcons()
        return
    end

    --[[ What you carry changed, so the item half of the map may be wrong.
         Forgotten rather than rebuilt here: rebuilding walks five bags and
         nineteen slots, and `BAG_UPDATE` arrives on every loot, every sale and
         every stack merge. The next cast pays for it, once. ]]--
    if event == "BAG_UPDATE" or event == "UNIT_INVENTORY_CHANGED" then
        OB.ForgetSpellIcons()
        return
    end

    --[[ The player's own casts, where the client hands over the exact
         duration. ]]--
    if event == "SPELLCAST_START" then
        OB.StartCast(UnitName("player"), arg1, arg2)
        return
    end

    if event == "SPELLCAST_CHANNEL_START" then
        --[[ Channels reverse the arguments: the duration comes first. Not a
             mistake in the reading -- it is what the client sends. ]]--
        OB.StartCast(UnitName("player"), arg2, arg1, true)
        return
    end

    if event == "SPELLCAST_STOP" or event == "SPELLCAST_FAILED"
            or event == "SPELLCAST_INTERRUPTED"
            or event == "SPELLCAST_CHANNEL_STOP" then
        OB.StopCast(UnitName("player"))
        return
    end

    --[[ A delayed cast is pushed back rather than restarted, which is what
         being hit while casting does. Restarting it would show the bar jumping
         back to the beginning, which is not what happened. ]]--
    if event == "SPELLCAST_DELAYED" then
        local cast = OB.casting[UnitName("player")]
        if cast and arg1 then cast.start = cast.start + (arg1 / 1000) end
        return
    end

    --[==[ **The client's own cast event, which needs no sentence read to it.**

         `UNIT_CASTEVENT(casterGUID, targetGUID, type, spellId, castTime)`. It
         carries what the log cannot: which *unit* is casting rather than which
         name, and how long the cast is rather than nothing at all.

         Only a start opens a bar. `CAST` is the completion of one -- or an
         instant, which has no bar to draw -- and either way it ends what was
         showing. Anything else this event carries, swings among them, is not a
         cast and is left alone rather than guessed at. ]==]
    if event == "UNIT_CASTEVENT" then
        local guid, kind, spellId, castTime = arg1, arg3, arg4, arg5

        if not guid then return end

        --[[ From here the client is telling us exactly, so the sentences below
             stop being a second, worse opinion about the same casts. ]]--
        self.eventSeen = true

        if kind == "START" or kind == "CHANNEL" then
            local spell
            if type(SpellInfo) == "function" then
                local ok, resolved = pcall(SpellInfo, spellId)
                if ok then spell = resolved end
            end

            --[[ A cast with no readable name is still a cast. It is dropped
                 rather than drawn as a blank bar: the name is the part of a
                 nameplate cast bar that carries the meaning. ]]--
            if spell and spell ~= "" then
                OB.StartCastFor(guid, spell, tonumber(castTime),
                        kind == "CHANNEL")
            end
            return
        end

        if kind == "CAST" or kind == "FAIL" then OB.StopCast(guid) end
        return
    end

    --[==[ **Everybody else, out of the log -- unless the client already said.**

         With `UNIT_CASTEVENT` every cast arrives with its GUID and its length.
         The sentence for the same cast then wrote a second record under the bare
         name, which nothing ended when the GUID's cast did: that was the bar left
         "casting" after the cast landed, and its learned or five-second length was
         the timer that disagreed with the real one. ]==]
    local who, spell, instantish = self:ReadCastLine(arg1)

    if who then
        if self.eventSeen and who ~= UnitName("player") then return end

        OB.StartCast(who, spell, nil, nil, instantish)
        return
    end

    --[[ And the end of one. Tried only when the line was not a start, because a
         line cannot be both and the start set is the commoner of the two. ]]--
    local stopped = self:ReadStopLine(arg1)
    if stopped then OB.StopCast(stopped) return end

    self:ReadFinishLine(arg1)
end

--[==[ **A cast that landed is a cast that ended.**

     The log announces the start of a cast and never its end: a cast that
     completes produces a hit, a buff or a debuff line instead. Without the
     client's cast events there was nothing to end it, so a bar sat on the plate
     -- for the full five seconds when its length was unknown -- showing an
     enemy "casting" something it had finished or was now only ticking.

     A line that begins with the caster's name and names the spell it was casting
     is the cast arriving. Only the casters currently drawn are compared, so the
     cost is a few plain-text finds per line. ]==]
function M:ReadFinishLine(text)
    if not text or not next(OB.casting) then return false end

    local ended = false

    for key, cast in pairs(OB.casting) do
        if type(key) == "string" and cast.spell
                and not (self.eventSeen and cast.keys)
                and string.find(text, key, 1, true) == 1
                and string.find(text, cast.spell, 1, true) then
            --[[ The cast landing is the cast's real length, seen from outside:
                 taught for next time where nothing better is known. ]]--
            local took = GetTime() - cast.start
            if not cast.duration and not cast.instantish and not cast.channel
                    and took >= 0.4 and took <= 10 then
                OB.LearnCastTime(cast.spell, math.floor(took * 1000 + 0.5), true)
            end

            OB.StopCast(key)
            ended = true
        end
    end

    return ended
end

M.frame = CreateFrame("Frame", "EquadisOverhaulCasts", UIParent)

for i = 1, table.getn(EVENTS) do
    M.frame:RegisterEvent(EVENTS[i])
end

--[[ Cleared on entering the world. A cast in flight across a loading screen is
     a cast whose caster is no longer there. ]]--
M.frame:RegisterEvent("PLAYER_ENTERING_WORLD")

M.frame:SetScript("OnEvent", function()
    if event == "PLAYER_ENTERING_WORLD" then
        OB.casting = {}
        return
    end

    M:OnEvent()
end)
