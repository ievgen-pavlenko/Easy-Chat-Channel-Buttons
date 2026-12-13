local addonName, ns = ...

-------------------------------------------------------------------------------
-- EasyChatChannelButtons – Core
-- Shared namespace bootstrap, addon table, database helpers, event handler,
-- and slash command registration. Must be loaded first.
-------------------------------------------------------------------------------

local ECB = {}
ns.ECB = ECB

-- Increment when players need to complete a new revision of the setup wizard.
ECB.REQUIRED_SETUP_REVISION = 2

-------------------------------------------------------------------------------
-- Button group order
-- Kept in Core.lua because database migration runs before the later modules
-- use these definitions.  Each option is an immutable display/layout preset.
-------------------------------------------------------------------------------
ECB.DEFAULT_GROUP_ORDER = "builtins-numbered-phrases"
ECB.GROUP_ORDER_OPTIONS = {
    {
        key = "builtins-numbered-phrases",
        label = "Built-ins > Numbered > Phrases",
        groups = { "builtins", "numbered", "phrases" },
    },
    {
        key = "builtins-phrases-numbered",
        label = "Built-ins > Phrases > Numbered",
        groups = { "builtins", "phrases", "numbered" },
    },
    {
        key = "numbered-builtins-phrases",
        label = "Numbered > Built-ins > Phrases",
        groups = { "numbered", "builtins", "phrases" },
    },
    {
        key = "numbered-phrases-builtins",
        label = "Numbered > Phrases > Built-ins",
        groups = { "numbered", "phrases", "builtins" },
    },
    {
        key = "phrases-builtins-numbered",
        label = "Phrases > Built-ins > Numbered",
        groups = { "phrases", "builtins", "numbered" },
    },
    {
        key = "phrases-numbered-builtins",
        label = "Phrases > Numbered > Built-ins",
        groups = { "phrases", "numbered", "builtins" },
    },
}

ECB.GROUP_ORDER_BY_KEY = {}
for _, option in ipairs(ECB.GROUP_ORDER_OPTIONS) do
    ECB.GROUP_ORDER_BY_KEY[option.key] = option
end

function ECB:NormalizeGroupOrder(value, legacyPhrasePosition)
    if type(value) == "string" and self.GROUP_ORDER_BY_KEY[value] then
        return value
    end
    if legacyPhrasePosition == "before" then
        return "phrases-builtins-numbered"
    end
    return self.DEFAULT_GROUP_ORDER
end

function ECB:GetGroupOrderOption(value, legacyPhrasePosition)
    local key = self:NormalizeGroupOrder(value, legacyPhrasePosition)
    return self.GROUP_ORDER_BY_KEY[key]
end

function ECB:GetLegacyPhrasePosition(value)
    local option = self:GetGroupOrderOption(value, "after")
    local phraseIndex, builtInIndex
    for index, groupName in ipairs(option.groups) do
        if groupName == "phrases" then phraseIndex = index end
        if groupName == "builtins" then builtInIndex = index end
    end
    return phraseIndex < builtInIndex and "before" or "after"
end

-------------------------------------------------------------------------------
-- Prepared phrase behavior for an existing non-empty chat draft
-------------------------------------------------------------------------------
ECB.DEFAULT_PHRASE_DRAFT_BEHAVIOR = "preferred"
ECB.PHRASE_DRAFT_BEHAVIOR_OPTIONS = {
    { key = "preferred", label = "Use Preferred Channel" },
    { key = "current", label = "Keep Current Channel" },
    { key = "block", label = "Do Not Insert" },
}

ECB.PHRASE_DRAFT_BEHAVIOR_BY_KEY = {}
for _, option in ipairs(ECB.PHRASE_DRAFT_BEHAVIOR_OPTIONS) do
    ECB.PHRASE_DRAFT_BEHAVIOR_BY_KEY[option.key] = option
end

function ECB:NormalizePhraseDraftBehavior(value)
    if type(value) == "string" and self.PHRASE_DRAFT_BEHAVIOR_BY_KEY[value] then
        return value
    end
    return self.DEFAULT_PHRASE_DRAFT_BEHAVIOR
end

function ECB:GetPhraseDraftBehaviorOption(value)
    return self.PHRASE_DRAFT_BEHAVIOR_BY_KEY[
        self:NormalizePhraseDraftBehavior(value)]
end

-------------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------------
ECB.defaults = {
    bubbleSize         = 10,
    bubbleSpacing      = 7,
    floatButtons       = false,
    vertical           = false,
    barHidden          = false,
    hiddenChannels     = {},
    customChannels     = {},
    phrases            = {},
    phraseGroupSpacing = 20,
    phrasePosition     = "after",
    groupOrder         = "builtins-numbered-phrases",
    phraseDraftBehavior = "preferred",
    showButtonLabels   = false,
    comfortableClickTargets = false,
}

-------------------------------------------------------------------------------
-- Shared runtime state
-------------------------------------------------------------------------------
ECB.mainFrame       = nil
ECB.buttons         = {}
ECB.customChannelButtons = {}
ECB.phraseButtons   = {}
ECB.ElvUIE          = nil  -- resolved at PLAYER_LOGIN
ECB.activeChatType  = nil  -- set by ChatEdit hooks; drives UpdateActiveIndicator
ECB.activeChannelTarget = nil
ECB.activeCustomChannels = {}
ECB.activeCustomChannelsByIdentity = {}
ECB.activeCustomChannelsByName = {}
ECB.activeCustomChannelsByLocalID = {}

-- Debug logging is intentionally session-only and can only be changed with
-- /ecb debug. It is not part of SavedVariables or the settings UI.
ECB.debugEnabled = false

function ECB:DebugLog(category, ...)
    if not self.debugEnabled then return end

    local parts = { "|cff8888ffECB debug|r [" .. tostring(category or "general") .. "]" }
    for index = 1, select("#", ...) do
        parts[#parts + 1] = tostring(select(index, ...))
    end
    print(table.concat(parts, " "))
end

-- Config working copies
ECB.db              = {}   -- runtime settings (mirrors ECB_DB)
ECB.workingCopy     = {}   -- values being edited in the config UI
ECB.savedBeforeEdit = {}   -- snapshot taken when config opens; restored on Cancel

-------------------------------------------------------------------------------
-- ECB:CopyTable
-------------------------------------------------------------------------------
function ECB:CopyTable(src)
    local t = {}
    for k, v in pairs(src) do
        t[k] = type(v) == "table" and self:CopyTable(v) or v
    end
    return t
end

-------------------------------------------------------------------------------
-- ECB:GetDefaults
-------------------------------------------------------------------------------
function ECB:GetDefaults()
    return self:CopyTable(self.defaults)
end

-------------------------------------------------------------------------------
-- ECB:InitializeDatabase
-- Ensures ECB_DB exists, fills every missing key from ECB.defaults (so
-- adding a new default requires no change here), then builds ECB.db as a
-- clean copy of the persisted settings.
--
-- ECB.defaults          – never mutated; the authoritative source of default values
-- ECB_DB                – WoW SavedVariables table; persisted across sessions
-- ECB.db                – runtime mirror; all addon code reads from here
-- EasyChatChannelButtonsDB – legacy SavedVariables name (pre-rename); migrated once
-------------------------------------------------------------------------------
function ECB:InitializeDatabase()
    -- One-time migration: if ECB_DB was never written but the old variable
    -- exists, reuse the player's existing settings rather than starting fresh.
    -- EasyChatChannelButtonsDB is declared in the TOC so WoW populates it at
    -- login.  After this assignment ECB_DB owns the table; the old global is
    -- left untouched and WoW will clear it naturally on the next reload once
    -- EasyChatChannelButtonsDB is removed from the TOC in a future version.
    if ECB_DB == nil and EasyChatChannelButtonsDB ~= nil then
        ECB_DB = EasyChatChannelButtonsDB
    end

    ECB_DB = ECB_DB or {}

    -- Migrate the former two-state phrase placement before generic defaults
    -- can backfill groupOrder.  Valid new values always win, making this
    -- migration safe and idempotent across reloads.
    ECB_DB.groupOrder = self:NormalizeGroupOrder(
        ECB_DB.groupOrder, ECB_DB.phrasePosition)
    ECB_DB.phrasePosition = self:GetLegacyPhrasePosition(ECB_DB.groupOrder)
    ECB_DB.phraseDraftBehavior = self:NormalizePhraseDraftBehavior(
        ECB_DB.phraseDraftBehavior)

    -- Backfill any missing key and mirror into ECB.db in one pass.
    for k, v in pairs(self.defaults) do
        if ECB_DB[k] == nil then
            ECB_DB[k] = type(v) == "table" and self:CopyTable(v) or v
        end
        self.db[k] = type(ECB_DB[k]) == "table" and self:CopyTable(ECB_DB[k]) or ECB_DB[k]
    end
end

-------------------------------------------------------------------------------
-- Startup flow
-- Called once from PLAYER_LOGIN after all other systems are ready.
-------------------------------------------------------------------------------
local function OnLogin()
    -- Resolve ElvUI core object if the addon is loaded.
    if ElvUI then ECB.ElvUIE = unpack(ElvUI) end

    -- Initialise saved variables before anything else reads ECB.db.
    ECB:InitializeDatabase()

    -- Build the button bar and register the Blizzard settings panel
    -- (or the ElvUI frame).  These methods live in Buttons.lua / Config.lua
    -- and are guaranteed to exist because the TOC loads them before Core.lua
    -- runs its events.
    ECB:CreateMainFrame()
    ECB:InitializeConfig()
    ECB:CreateMinimapButton()

    -- Active-channel indicator hooks.
    -- OnAttributeChanged is the primary hook: it fires on every
    -- SetAttribute("chatType", ...) call regardless of code path (slash
    -- commands like /s /g, Tab cycling, SwitchChatType, etc.).
    -- ChatEdit_UpdateHeader is NOT hooked: OnAttributeChanged already fires
    -- for every path that calls it, so hooking both would call
    -- UpdateActiveIndicator twice per switch.
    local chatFrameConstants = Constants and Constants.ChatFrameConstants
    local maxChatWindows = chatFrameConstants and chatFrameConstants.MaxChatWindows
        or NUM_CHAT_WINDOWS or 0
    for i = 1, maxChatWindows do
        local editBox = _G["ChatFrame" .. i .. "EditBox"]
        if editBox then
            -- Pre-allocate the OnShow timer closure once per editBox so each
            -- open event reuses the same function object instead of creating
            -- a new closure and putting pressure on the GC.
            local function onShowDeferred()
                if not ECB.mainFrame or not editBox:IsVisible() then return end
                ECB.activeChatType = editBox:GetAttribute("chatType")
                ECB.activeChannelTarget = ECB.activeChatType == "CHANNEL"
                    and ECB:GetEditBoxChannelTarget(editBox) or nil
                ECB:UpdateActiveIndicator()
            end

            editBox:HookScript("OnAttributeChanged", function(_, name, value)
                local attr = tostring(name):lower()
                if attr ~= "chattype" and attr ~= "channeltarget" then return end
                if not ECB.mainFrame or not editBox:IsVisible() then return end
                ECB.activeChatType = editBox:GetAttribute("chatType")
                ECB.activeChannelTarget = ECB.activeChatType == "CHANNEL"
                    and ECB:GetEditBoxChannelTarget(editBox) or nil
                ECB:UpdateActiveIndicator()
            end)
            -- OnShow with a one-frame defer so Blizzard finishes setting
            -- chatType before we read it (avoids the stale-previous-channel bug).
            editBox:HookScript("OnShow", function()
                if C_Timer and C_Timer.After then
                    C_Timer.After(0, onShowDeferred)
                else
                    -- Fallback: call immediately if C_Timer is not available
                    onShowDeferred()
                end
            end)
            -- OnHide clears the indicator when the box closes.
            editBox:HookScript("OnHide", function()
                if not ECB.mainFrame then return end
                ECB.activeChatType = nil
                ECB.activeChannelTarget = nil
                ECB:UpdateActiveIndicator()
            end)
        end
    end

    -- Restore saved bar visibility (right-click minimap button toggles this).
    if ECB_DB.barHidden and ECB.mainFrame then
        ECB.mainFrame:Hide()
    end

    -- Apply the saved settings so buttons reflect the persisted size/spacing
    -- from the moment they first appear on screen.
    ECB:ApplySettings(ECB.db)

    -- Print startup message.
    local function _GetAddonVersion(name)
        if C_AddOns and C_AddOns.GetAddOnMetadata then
            return C_AddOns.GetAddOnMetadata(name, "Version")
        elseif GetAddOnMetadata then
            return GetAddOnMetadata(name, "Version")
        end
        return nil
    end
    local version = _GetAddonVersion(addonName) or "?"
    local lockHint = (ECB_DB.locked ~= false)
        and "|cffc0c0c0locked|r (|cffffcc00/ecb unlock|r to move)"
        or  "|cffffff00unlocked|r (|cffffcc00/ecb lock|r when done)"
    print("|cff00ff00Easy Chat Channel Buttons|r v" .. version .. " loaded \226\128\147 frame " .. lockHint .. ".")

    -- Initial active-channel sync: if an edit box is already visible at login
    -- (e.g. the UI loaded mid-session), neither OnShow nor ChatEdit_UpdateHeader
    -- will fire, so we check the current state once after everything is ready.
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if not ECB.mainFrame then return end
            for i = 1, maxChatWindows do
                local editBox = _G["ChatFrame" .. i .. "EditBox"]
                if editBox and editBox:IsVisible() then
                    ECB.activeChatType = editBox:GetAttribute("chatType")
                    ECB.activeChannelTarget = ECB.activeChatType == "CHANNEL"
                        and ECB:GetEditBoxChannelTarget(editBox) or nil
                    ECB:UpdateActiveIndicator()
                    return
                end
            end
            -- No edit box open — ensure all rings/dimming are cleared.
            ECB.activeChatType = nil
            ECB.activeChannelTarget = nil
            ECB:UpdateActiveIndicator()
        end)
    else
        -- Fallback: execute immediately if C_Timer is unavailable
        if not ECB.mainFrame then
            -- nothing to do
        else
            local found = false
            for i = 1, maxChatWindows do
                local editBox = _G["ChatFrame" .. i .. "EditBox"]
                if editBox and editBox:IsVisible() then
                    ECB.activeChatType = editBox:GetAttribute("chatType")
                    ECB.activeChannelTarget = ECB.activeChatType == "CHANNEL"
                        and ECB:GetEditBoxChannelTarget(editBox) or nil
                    ECB:UpdateActiveIndicator()
                    found = true
                    break
                end
            end
            if not found then
                ECB.activeChatType = nil
                ECB.activeChannelTarget = nil
                ECB:UpdateActiveIndicator()
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Event handler
-------------------------------------------------------------------------------
local setupCheckedThisSession = false
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
eventFrame:RegisterEvent("PLAYER_GUILD_UPDATE")
eventFrame:RegisterEvent("UPDATE_CHAT_COLOR")
eventFrame:RegisterEvent("CHANNEL_UI_UPDATE")

eventFrame:SetScript("OnEvent", function(_, event)
    ECB:DebugLog("event", event)
    if event == "PLAYER_LOGIN" then
        OnLogin()
    elseif event == "UPDATE_CHAT_COLOR" then
        -- Player changed a chat color in Interface Options — repaint buttons.
        if ECB.mainFrame then ECB:UpdateButtonColors() end
    elseif event == "CHANNEL_UI_UPDATE" then
        if ECB.mainFrame then ECB:RefreshCustomChannels(true) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if ECB.mainFrame then
            ECB:UpdateButtonVisibility()
            local function FinishWorldEntry()
                if not ECB.mainFrame then return end
                ECB:RefreshCustomChannels(true)
                -- Wait for the world-entry UI transition before showing setup.
                if not setupCheckedThisSession then
                    setupCheckedThisSession = true
                    local completedRevision = tonumber(ECB_DB.setupCompletedRevision) or 0
                    if completedRevision < ECB.REQUIRED_SETUP_REVISION then
                        ECB:ShowSetupWizard()
                    end
                end
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(0, FinishWorldEntry)
            else
                FinishWorldEntry()
            end
        end
    else
        -- Any group/world event may change which channels are relevant.
        if ECB.mainFrame then ECB:UpdateButtonVisibility() end
    end
end)

-------------------------------------------------------------------------------
-- Slash commands
--   /ecb            opens the config UI
--   /ecb config     opens the config UI
--   /ecb setup      opens the button style wizard
--   /ecb lock       locks the frame position
--   /ecb unlock     unlocks the frame position
--   /ecb debug      toggles session-only debug logging
-------------------------------------------------------------------------------
SLASH_EASYCHATCHANNELBUTTONS1 = "/ecb"
SlashCmdList["EASYCHATCHANNELBUTTONS"] = function(msg)
    local cmd = strtrim(msg):lower()
    ECB:DebugLog("command", cmd == "" and "<empty>" or cmd)
    if cmd == "" or cmd == "config" then
        ECB:OpenConfig()
    elseif cmd == "setup" then
        ECB:ShowSetupWizard()
    elseif cmd == "lock" then
        ECB:LockFrame()
    elseif cmd == "unlock" then
        ECB:UnlockFrame()
    elseif cmd == "debug" then
        ECB.debugEnabled = not ECB.debugEnabled
        print("|cff00ff00Easy Chat Channel Buttons:|r Debug logging "
            .. (ECB.debugEnabled and "enabled for this session." or "disabled."))
    elseif cmd == "debug on" then
        ECB.debugEnabled = true
        print("|cff00ff00Easy Chat Channel Buttons:|r Debug logging enabled for this session.")
    elseif cmd == "debug off" then
        ECB.debugEnabled = false
        print("|cff00ff00Easy Chat Channel Buttons:|r Debug logging disabled.")
    else
        print("|cff00ff00Easy Chat Channel Buttons:|r Usage:")
        print("  |cffffcc00/ecb|r or |cffffcc00/ecb config|r \226\128\147 open settings")
        print("  |cffffcc00/ecb setup|r                   \226\128\147 open the button style wizard")
        print("  |cffffcc00/ecb lock|r                    \226\128\147 lock frame position")
        print("  |cffffcc00/ecb unlock|r                  \226\128\147 unlock frame position")
        print("  |cffffcc00/ecb debug|r [on|off]          \226\128\147 toggle session-only debug logging")
    end
end
