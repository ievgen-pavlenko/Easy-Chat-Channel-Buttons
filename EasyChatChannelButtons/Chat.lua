local addonName, ns = ...
local ECB = ns.ECB
local C = ns.Constants

-------------------------------------------------------------------------------
-- EasyChatChannelButtons – Chat
-- Chat edit box detection, channel switching, prepared phrase actions, and
-- channel colour helpers.
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- ECB:GetActiveEditBox
-- Returns the currently active and visible chat edit box, or nil if none is
-- open.
-------------------------------------------------------------------------------
function ECB:GetActiveEditBox()
    local getActiveWindow = ChatFrameUtil and ChatFrameUtil.GetActiveWindow
        or ChatEdit_GetActiveWindow
    if not getActiveWindow then return nil end
    local box = getActiveWindow()
    if box and box:IsVisible() then return box end
    return nil
end

local function OpenChat(text)
    local openChat = ChatFrameUtil and ChatFrameUtil.OpenChat or ChatFrame_OpenChat
    if openChat then openChat(text, ChatFrame1) end
end

local function IsSecret(value)
    return issecretvalue and issecretvalue(value)
end

-- Use the same rules for previews, imports and live clicks, including old profiles.
function ECB:GetPhraseSendAction(text)
    if IsSecret(text) or type(text) ~= "string" or not text:find("%S") then
        return nil, "Enter a message or slash command before enabling Send on click."
    end
    if text:find("%c") then
        return nil, "Send on click requires one line without control characters."
    end
    if text:match("^%s*/") then
        if not text:match("^%s*/%S") then
            return nil, "Enter a command name immediately after the slash."
        end
        return "Command"
    end
    return "Message"
end

local function GetEditBoxChatType(box)
    if not box then return nil end
    local chatType
    if box.GetChatType then
        chatType = box:GetChatType()
    else
        chatType = box:GetAttribute("chatType")
    end
    if not IsSecret(chatType) then return chatType end
end

-- Attribute hooks read the current attributes directly, even during a switch.
-- Callers update the indicator after the rest of their UI changes are complete.
function ECB:ReadActiveChat(box)
    local chatType = box and box:GetAttribute("chatType")
    if IsSecret(chatType) then chatType = nil end
    self.activeChatType = chatType
    self.activeChannelTarget = chatType == "CHANNEL" and self:GetEditBoxChannelTarget(box) or nil
end

local function SetEditBoxChatType(box, chatType)
    if box.SetChatType then
        box:SetChatType(chatType)
    else
        box:SetAttribute("chatType", chatType)
    end
    if box.UpdateHeader then
        box:UpdateHeader()
    elseif ChatEdit_UpdateHeader then
        ChatEdit_UpdateHeader(box)
    end
end

local function InsertIntoEditBox(box, text)
    -- Clicking an addon button can deactivate an empty edit box before its
    -- OnClick handler runs.  Reactivate and focus the captured box before
    -- inserting so the text is written to the visible chat input.
    if not box.Insert then return end
    if ECB:GetActiveEditBox() ~= box then
        local activateChat = ChatFrameUtil and ChatFrameUtil.ActivateChat
            or ChatEdit_ActivateChat
        if activateChat then
            activateChat(box)
        elseif box.Show then
            box:Show()
        end
    end
    box:SetFocus()
    box:Insert(text)
end

-------------------------------------------------------------------------------
-- ECB:SwitchChatType(chatType)
-- Changes the active chat channel.
--
-- Two cases:
--   1. Edit box is already open – switch its chat type and update the header
--      in place so any text the player has typed is preserved.
--   2. Edit box is closed – open it directly into the requested channel via
--      the matching slash command.
-------------------------------------------------------------------------------
function ECB:SwitchChatType(chatType)
    local slash = C.CHANNEL_SLASH[chatType]
    if not slash then
        self:DebugLog("chat", "ignored unsupported chat type", chatType)
        return
    end

    local box = self:GetActiveEditBox()
    self:DebugLog("chat", "switch chat type", chatType,
        box and "edit box open" or "opening edit box")

    if box then
        -- Edit box is open: switch channel without touching the typed text.
        SetEditBoxChatType(box, chatType)
    else
        -- Edit box is closed: open it in the requested channel.
        OpenChat(slash .. " ")
    end
end

-------------------------------------------------------------------------------
-- ECB:GetEditBoxChannelTarget
-- Returns the resolved local channel ID for a chat edit box.  Retail mixins
-- expose GetChannelTarget(); the attribute fallback keeps this defensive.
-------------------------------------------------------------------------------
function ECB:GetEditBoxChannelTarget(box)
    if not box then return nil end
    local target = box.GetAttribute and box:GetAttribute("channelTarget")
    if IsSecret(target) then return nil end
    if box.GetChannelTarget then
        target = box:GetChannelTarget()
    elseif target and GetChannelName then
        target = GetChannelName(target)
    end
    if IsSecret(target) then return nil end
    target = tonumber(target)
    return target and target > 0 and target or nil
end

-------------------------------------------------------------------------------
-- ECB:SwitchCustomChannel
-- Resolves the favorite immediately before switching so a zone transition can
-- never leave a button pointing at the wrong numbered channel.
-------------------------------------------------------------------------------
function ECB:SwitchCustomChannel(favorite)
    self:RefreshCustomChannels(false)
    local channel = self:ResolveCustomChannel(favorite)
    if not channel then
        self:DebugLog("custom-channel", "switch failed; channel unavailable",
            type(favorite) == "table" and favorite.name or favorite)
        print("|cff00ff00Easy Chat Channel Buttons:|r Channel is not available.")
        return
    end

    self:DebugLog("custom-channel", "switch", channel.name,
        "local ID", channel.localID)

    local box = self:GetActiveEditBox()
    if box then
        if box.SetChannelTarget then
            box:SetChannelTarget(channel.localID)
        else
            box:SetAttribute("channelTarget", channel.localID)
        end
        SetEditBoxChatType(box, "CHANNEL")
        self.activeChatType = "CHANNEL"
        self.activeChannelTarget = channel.localID
        self:UpdateActiveIndicator()
    else
        OpenChat("/" .. channel.localID .. " ")
    end
end

-------------------------------------------------------------------------------
-- ECB:InsertPhrase(text, preferredChannel)
-- Inserts a prepared phrase at the cursor without sending it.  CURRENT keeps
-- the existing behavior.  A supported preferred channel switches the edit box
-- first, subject to the global non-empty-draft rule.  Unavailable channels
-- silently fall back to CURRENT so a phrase can still be used anywhere.
-------------------------------------------------------------------------------
function ECB:InsertPhrase(text, preferredChannel)
    if type(text) ~= "string" or text == "" then return end

    local box = self:GetActiveEditBox()
    self:DebugLog("phrase", "insert", "preferred channel", preferredChannel or "CURRENT")

    local target = C.NormalizePhraseChannel(preferredChannel)
    if target ~= C.DEFAULT_PHRASE_CHANNEL and (not C.IsChannelAvailable(target)
        or (ChatTypeInfo and not ChatTypeInfo[target])) then
        target = C.DEFAULT_PHRASE_CHANNEL
    end

    if not box then
        local slash = C.CHANNEL_SLASH[target]
        OpenChat(slash and (slash .. " " .. text) or text)
        return
    end

    if target ~= C.DEFAULT_PHRASE_CHANNEL then
        if GetEditBoxChatType(box) ~= target then
            -- Change the active box in place: OpenChat can choose a different
            -- box in classic chat mode, even with a preferred chat frame.
            if not box.HasText or box:HasText() then
                local behavior = self:NormalizePhraseDraftBehavior(self.db.phraseDraftBehavior)
                if behavior == "block" then return end
                if behavior == "current" then
                    target = C.DEFAULT_PHRASE_CHANNEL
                end
            end
            if target ~= C.DEFAULT_PHRASE_CHANNEL then SetEditBoxChatType(box, target) end
        end
    end

    InsertIntoEditBox(box, text)
end

local function IsNumberedChannelAvailable(localID)
    if not localID then return false end
    if not GetChannelList then return true end
    local channels = { GetChannelList() }
    for index = 1, #channels, 3 do
        local id = channels[index]
        if not IsSecret(id) and id == localID then
            local disabled = channels[index + 2]
            return not IsSecret(disabled) and disabled ~= true
        end
    end
    return false
end

local function ReportPhraseSendError(message)
    print("|cff00ff00Easy Chat Channel Buttons:|r " .. message)
end

local function IsAvailableSendType(chatType)
    return not IsSecret(chatType) and type(chatType) == "string"
        and (not ChatTypeInfo or ChatTypeInfo[chatType])
        and (not C.CHANNEL_AVAILABLE[chatType] or C.IsChannelAvailable(chatType))
end

-- A configured channel is a requirement for both text and slash actions.
-- Current and older phrases without a channel do not require a specific type.
function ECB:CheckPhraseSendChannel(chatType)
    if not IsSecret(chatType) and (chatType == nil or chatType == C.DEFAULT_PHRASE_CHANNEL
        or (type(chatType) == "string" and C.PHRASE_CHANNEL_BY_KEY[chatType]
            and IsAvailableSendType(chatType))) then
        return true
    end
    ReportPhraseSendError("The selected channel is unavailable.")
    return false
end

-- Called by the phrase button's opt-in click path. Read the destination from
-- one edit box; using its send or parse methods would touch the player's draft.
function ECB:SendPhrase(text, preferredChannel)
    local action, err = self:GetPhraseSendAction(text)
    if not action then
        ReportPhraseSendError(err)
        return
    end
    if action ~= "Message" then return end

    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    if type(send) ~= "function" then
        ReportPhraseSendError("Chat sending is unavailable.")
        return
    end

    local chatType = preferredChannel
    if not self:CheckPhraseSendChannel(chatType) then return end
    local useCurrent = chatType == nil or chatType == C.DEFAULT_PHRASE_CHANNEL

    local box = self:GetActiveEditBox()
    if not box and ChatFrameUtil and ChatFrameUtil.ChooseBoxForSend then
        box = ChatFrameUtil.ChooseBoxForSend()
    end
    box = box or _G.ChatFrame1EditBox

    if useCurrent then
        chatType = GetEditBoxChatType(box)
        if not IsAvailableSendType(chatType) then
            ReportPhraseSendError("The current chat channel is unavailable. Phrase was not sent.")
            return
        end
    end

    local recipient
    if chatType == "CHANNEL" then
        local localID = self:GetEditBoxChannelTarget(box)
        if not IsNumberedChannelAvailable(localID) then
            ReportPhraseSendError("No available numbered channel is selected.")
            return
        end
        recipient = tostring(localID)
    elseif chatType == "WHISPER" then
        if box and box.GetTellTarget then
            recipient = box:GetTellTarget()
        elseif box then
            recipient = box:GetAttribute("tellTarget")
        end
        if IsSecret(recipient) or type(recipient) ~= "string" or recipient == "" then
            ReportPhraseSendError("No available whisper recipient is selected.")
            return
        end
    elseif chatType == "BN_WHISPER" then
        ReportPhraseSendError("Choose another channel to send this phrase.")
        return
    end

    local languageID = box and box.languageID
    if IsSecret(languageID) then
        ReportPhraseSendError("The current chat language is unavailable.")
        return
    end
    if not pcall(send, text, chatType, languageID, recipient) then
        ReportPhraseSendError("The game did not allow sending this phrase.")
    end
end

-------------------------------------------------------------------------------
-- ECB:GetChannelColor(channelDef)
-- Returns r, g, b from the game's live ChatTypeInfo so colors always match
-- the player's own chat color settings.  Falls back to white if ChatTypeInfo
-- is unavailable (e.g. very early load order edge cases).
-------------------------------------------------------------------------------
function ECB:GetChannelColor(channelDef)
    local info = ChatTypeInfo and ChatTypeInfo[channelDef.chatType]
    if info and info.r then return info.r, info.g, info.b end
    return 1, 1, 1  -- neutral fallback; ChatTypeInfo is always present at PLAYER_LOGIN
end
