local addonName, ns = ...
local ECB = ns.ECB
local C = ns.Constants

-------------------------------------------------------------------------------
-- EasyChatChannelButtons – Buttons
-- Container frame construction, circular channel button creation, layout/reflow,
-- visibility management, settings application, and frame lock/unlock.
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- Position persistence (module-private)
-------------------------------------------------------------------------------
local function SavePosition()
    local x, y = ECB.mainFrame:GetLeft(), ECB.mainFrame:GetBottom()
    if x and y then
        ECB_DB.x = x
        ECB_DB.y = y
    end
end

-------------------------------------------------------------------------------
-- ApplyLockState (module-private)
-- Enables or disables dragging and shows/hides the drag highlight.
-------------------------------------------------------------------------------
local function ApplyLockState(locked)
    local f = ECB.mainFrame
    if locked then
        f:SetMovable(false)
        f:EnableMouse(false)
        f:SetScript("OnDragStart", nil)
        f:SetScript("OnDragStop",  nil)
        if f._dragBg then f._dragBg:Hide() end
    else
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(self) self:StartMoving() end)
        f:SetScript("OnDragStop",  function(self)
            self:StopMovingOrSizing()
            SavePosition()
        end)
        if f._dragBg then f._dragBg:Show() end
    end
end

-------------------------------------------------------------------------------
-- ECB:LockFrame / ECB:UnlockFrame
-- Called from slash commands in Core.lua.
-------------------------------------------------------------------------------
function ECB:LockFrame()
    ECB_DB.locked = true
    SavePosition()
    ApplyLockState(true)
    print("|cff00ff00Easy Chat Channel Buttons:|r Frame locked.")
end

function ECB:UnlockFrame()
    ECB_DB.locked = false
    ApplyLockState(false)
    print("|cff00ff00Easy Chat Channel Buttons:|r Frame unlocked \226\128\147 drag to reposition, then /ecb lock.")
end

-------------------------------------------------------------------------------
-- AddCircleMask (module-private)
-- Attaches the circle mask texture to a given texture layer so it is clipped
-- to a perfect circle regardless of the button size.
-------------------------------------------------------------------------------
local function AddCircleMask(tex, parent)
    local mask = parent:CreateMaskTexture()
    mask:SetTexture(C.CIRCLE_MASK_TEX)
    mask:SetAllPoints(tex)
    tex:AddMaskTexture(mask)
end

function ECB:CreateButtonStylePreview(parent, channel, offset)
    local disk = parent:CreateTexture(nil, "ARTWORK", nil, 2)
    disk:SetSize(34, 34)
    disk:SetPoint("BOTTOM", parent, "BOTTOM", offset, 44)
    AddCircleMask(disk, parent)

    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", disk, "BOTTOM", 0, -6)
    label:SetText(channel.tooltip)

    local initial = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    initial:SetPoint("CENTER", disk, "CENTER")
    initial:SetText(channel.label)
    initial:SetTextColor(1, 1, 1)
    initial:SetShadowColor(0, 0, 0, 1)
    initial:SetShadowOffset(1, -1)

    local rim = parent:CreateTexture(nil, "ARTWORK", nil, 1)
    rim:SetPoint("TOPLEFT", disk, "TOPLEFT", -5, 5)
    rim:SetPoint("BOTTOMRIGHT", disk, "BOTTOMRIGHT", 5, -5)
    rim:SetTexture(C.BUTTON_BORDER_TEX)

    local shading = parent:CreateTexture(nil, "ARTWORK", nil, 3)
    shading:SetAllPoints(disk)
    shading:SetTexture(C.BUTTON_ORB_TEX)
    AddCircleMask(shading, parent)

    local glow
    if self:IsElvUILoaded() then
        glow = parent:CreateTexture(nil, "ARTWORK", nil, 1)
        glow:SetPoint("TOPLEFT", disk, "TOPLEFT", -2, 2)
        glow:SetPoint("BOTTOMRIGHT", disk, "BOTTOMRIGHT", 2, -2)
        AddCircleMask(glow, parent)
    end

    return function(floating, showLabels, size)
        local r, g, b = self:GetChannelColor(channel)
        disk:SetSize(size or 34, size or 34)
        disk:SetColorTexture(r, g, b, 1)
        rim:SetShown(not floating)
        shading:SetShown(not floating)
        initial:SetShown(showLabels)
        if glow then
            glow:SetColorTexture(r, g, b, 0.35)
            glow:SetShown(floating)
        end
    end
end

local function GetButtonBorderWidth()
    return ECB.db.floatButtons == true and 0 or 3
end

local function GetButtonVisualSize()
    return ECB.wizardPreviewBubbleSize or tonumber(ECB.db.bubbleSize) or ECB.defaults.bubbleSize
end

local function GetButtonSlotSize(visualSize)
    local size = visualSize + GetButtonBorderWidth() * 2
    if ECB.db.comfortableClickTargets then return math.max(20, size) end
    return size
end

local function FirstUTF8Character(value)
    if type(value) ~= "string" then return "" end
    value = strtrim(value)
    if value == "" then return "" end

    local first = string.byte(value, 1)
    if not first then return "" end

    local length
    if first < 0x80 then
        length = 1
    elseif first >= 0xC2 and first < 0xE0 then
        length = 2
    elseif first >= 0xE0 and first < 0xF0 then
        length = 3
    elseif first >= 0xF0 and first < 0xF5 then
        length = 4
    else
        return ""
    end

    if #value < length then return "" end
    for index = 2, length do
        local continuation = string.byte(value, index)
        if not continuation or continuation < 0x80 or continuation >= 0xC0 then
            return ""
        end
    end
    return string.sub(value, 1, length)
end

local function UpdateCircularButtonGeometry(btn, visualSize, slotSize)
    btn:SetSize(slotSize, slotSize)
    if btn._visual then btn._visual:SetSize(visualSize, visualSize) end

    -- Bubble Size always describes the colored disk. Reserve the outer border
    -- in the slot so neighboring buttons cannot overlap at zero spacing.
    local floating = ECB.db.floatButtons == true
    local borderWidth = GetButtonBorderWidth()
    btn._bezel:ClearAllPoints()
    btn._bezel:SetPoint("TOPLEFT", btn._visual, "TOPLEFT", -borderWidth, borderWidth)
    btn._bezel:SetPoint("BOTTOMRIGHT", btn._visual, "BOTTOMRIGHT", borderWidth, -borderWidth)
    local activeRingWidth = borderWidth + 2
    btn._ring:ClearAllPoints()
    btn._ring:SetPoint("TOPLEFT", btn._visual, "TOPLEFT", -activeRingWidth, activeRingWidth)
    btn._ring:SetPoint("BOTTOMRIGHT", btn._visual, "BOTTOMRIGHT", activeRingWidth, -activeRingWidth)
    if floating then
        btn._bezel:Hide()
        btn._orbShading:Hide()
        if btn._glow then btn._glow:Show() end
    else
        btn._bezel:Show()
        btn._orbShading:Show()
        if btn._glow then btn._glow:Hide() end
    end

    local label = btn._bubbleLabel
    if not label then return end

    local fontPath = btn._bubbleLabelFont
    if not fontPath and GameFontNormalSmall and GameFontNormalSmall.GetFont then
        fontPath = GameFontNormalSmall:GetFont()
        btn._bubbleLabelFont = fontPath
    end
    if fontPath then
        local fontSize = math.max(6, math.min(12, math.floor(visualSize * 0.55 + 0.5)))
        label:SetFont(fontPath, fontSize, "OUTLINE")
    end

    label:SetText(btn._buttonLabelText or "")
    if ECB.db.showButtonLabels and btn._buttonLabelText
        and btn._buttonLabelText ~= "" then
        label:Show()
    else
        label:Hide()
    end
end

local function CreateCircularButtonBase(parent)
    local visualSize = GetButtonVisualSize()
    local slotSize = GetButtonSlotSize(visualSize)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(slotSize, slotSize)
    btn:SetNormalTexture("")
    btn:SetPushedTexture("")
    btn:SetHighlightTexture("")
    btn:SetDisabledTexture("")

    local visual = CreateFrame("Frame", nil, btn)
    visual:SetPoint("CENTER")
    visual:SetSize(visualSize, visualSize)
    visual:EnableMouse(false)
    btn._visual = visual

    if ECB:IsElvUILoaded() then
        local glow = btn:CreateTexture(nil, "BACKGROUND", nil, -1)
        glow:SetPoint("TOPLEFT", visual, "TOPLEFT", -2, 2)
        glow:SetPoint("BOTTOMRIGHT", visual, "BOTTOMRIGHT", 2, -2)
        AddCircleMask(glow, btn)
        btn._glow = glow
    end

    local ring = btn:CreateTexture(nil, "BACKGROUND", nil, -1)
    ring:SetPoint("TOPLEFT", visual, "TOPLEFT", -2, 2)
    ring:SetPoint("BOTTOMRIGHT", visual, "BOTTOMRIGHT", 2, -2)
    ring:SetColorTexture(1, 1, 1, 0.9)
    AddCircleMask(ring, btn)
    ring:Hide()
    btn._ring = ring

    -- Draw the gold rim behind the channel color.
    local bezel = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
    bezel:SetAllPoints(visual)
    bezel:SetTexture(C.BUTTON_BORDER_TEX)
    bezel:SetBlendMode("BLEND")
    btn._bezel = bezel

    local bg = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints(visual)
    AddCircleMask(bg, btn)
    btn._bg = bg

    -- The neutral shading preserves the color of every channel and phrase.
    local orbShading = btn:CreateTexture(nil, "BACKGROUND", nil, 2)
    orbShading:SetAllPoints(bg)
    orbShading:SetTexture(C.BUTTON_ORB_TEX)
    AddCircleMask(orbShading, btn)
    btn._orbShading = orbShading

    local highlight = btn:CreateTexture(nil, "HIGHLIGHT", nil, 0)
    highlight:SetAllPoints(bg)
    highlight:SetColorTexture(1, 1, 1, 0.22)
    AddCircleMask(highlight, btn)

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetAllPoints(visual)
    label:SetJustifyH("CENTER")
    label:SetJustifyV("MIDDLE")
    label:SetTextColor(1, 1, 1, 1)
    label:SetShadowColor(0, 0, 0, 1)
    label:SetShadowOffset(1, -1)
    label:Hide()
    btn._bubbleLabel = label

    UpdateCircularButtonGeometry(btn, visualSize, slotSize)
    return btn
end

local function SetButtonColor(btn, r, g, b)
    btn._bg:SetColorTexture(r, g, b, 1)
    if btn._glow then btn._glow:SetColorTexture(r, g, b, 0.35) end
end

local function HideButtonTooltip()
    GameTooltip:Hide()
end

local function ShowChannelTooltip(btn)
    local channel = btn._customChannelRuntime
    local title = channel and channel.name or (btn._channelDef and btn._channelDef.tooltip)
    if not title then return end
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:AddLine(title, 1, 1, 1)
    if channel then
        GameTooltip:AddLine("Channel /" .. channel.localID, 0.75, 0.75, 0.75)
    end
    GameTooltip:AddLine("Click to switch chat.", 0.75, 0.75, 0.75)
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- CreateChannelButton (module-private)
-- Builds one circular button for the given channel definition.
--
-- The default style shades the colored fill and adds a gold border.
-- Float button restores the plain dot and
-- optional ElvUI glow. The outer active-channel ring is shared by both styles.
-------------------------------------------------------------------------------
local function CreateChannelButton(parent, channelDef)
    local btn = CreateCircularButtonBase(parent)
    SetButtonColor(btn, ECB:GetChannelColor(channelDef))
    btn._channelDef = channelDef
    btn._buttonLabelText = channelDef.label

    btn:SetScript("OnEnter", ShowChannelTooltip)
    btn:SetScript("OnLeave", HideButtonTooltip)
    btn:SetScript("OnClick", function() ECB:SwitchChatType(channelDef.chatType) end)

    return btn
end

-------------------------------------------------------------------------------
-- CreateCustomChannelButton (module-private)
-- Uses the same visual language as built-in channels, but reads its saved
-- favorite and current runtime resolution from fields updated during sync.
-------------------------------------------------------------------------------
local function CreateCustomChannelButton(parent)
    local btn = CreateCircularButtonBase(parent)

    btn:SetScript("OnEnter", ShowChannelTooltip)
    btn:SetScript("OnLeave", HideButtonTooltip)
    btn:SetScript("OnClick", function(self)
        if self._customChannelDef then
            ECB:SwitchCustomChannel(self._customChannelDef)
        end
    end)
    return btn
end

-------------------------------------------------------------------------------
-- CreatePhraseButton (module-private)
-- Builds a circular button whose colour, tooltip, and inserted text are read
-- from btn._phraseDef.  Reading the current definition at interaction time lets
-- the config editor update buttons in place without leaking frames.
-------------------------------------------------------------------------------
local function GetPhraseMacroText(phrase)
    if phrase.sendOnClick == true then
        local action, err = ECB:GetPhraseSendAction(phrase.text)
        if action == "Command" then return phrase.text end
        return nil, err
    end
end

local function IsInCombatLockdown()
    return InCombatLockdown and InCombatLockdown()
end

local function ShowPhraseTooltip(owner, phrase)
    if not phrase then return end
    local tooltip = phrase.tooltip
    if type(tooltip) ~= "string" or tooltip == "" then
        tooltip = phrase.text
    end
    if type(tooltip) ~= "string" or tooltip == "" then return end
    local command, err = GetPhraseMacroText(phrase)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    if tooltip ~= command then GameTooltip:AddLine(tooltip, 1, 1, 1, true) end
    if command then GameTooltip:AddLine(command:gsub("|", "||"), 1, 0.82, 0, true) end
    local preferredChannel = C.NormalizePhraseChannel(phrase.preferredChannel)
    if preferredChannel ~= C.DEFAULT_PHRASE_CHANNEL then
        local option = C.GetPhraseChannelOption(preferredChannel)
        GameTooltip:AddLine("Channel: " .. option.label, 0.75, 0.75, 0.75)
    end
    local hint = "Click to insert phrase."
    if err then
        hint = err
    elseif command then
        hint = "Click to run slash command out of combat."
    elseif phrase.sendOnClick == true then
        hint = "Click to send phrase."
    end
    GameTooltip:AddLine(hint, 0.75, 0.75, 0.75)
    GameTooltip:Show()
end

local function ReportUnavailablePhraseCommand()
    if IsInCombatLockdown() then
        print("|cff00ff00Easy Chat Channel Buttons:|r Phrase commands are unavailable in combat.")
    else
        print("|cff00ff00Easy Chat Channel Buttons:|r Phrase commands are unavailable on this client.")
    end
end

local function CreatePhraseButton(parent)
    local btn = CreateCircularButtonBase(parent)
    btn:SetScript("OnEnter", function() ShowPhraseTooltip(btn, btn._phraseDef) end)
    btn:SetScript("OnLeave", HideButtonTooltip)
    btn:SetScript("OnClick", function()
        local phrase = btn._phraseDef
        if not phrase then return end
        if GetPhraseMacroText(phrase) then
            ReportUnavailablePhraseCommand()
        elseif phrase.sendOnClick == true then
            ECB:SendPhrase(phrase.text, phrase.preferredChannel)
        else
            ECB:InsertPhrase(phrase.text, phrase.preferredChannel)
        end
    end)

    return btn
end

-- Blizzard's non-protected action template only runs macros out of combat.
-- Parenting the click target to its visible button keeps their geometry and
-- visibility in sync without protecting the rest of the bar.
local function SyncPhraseCommand(btn, macroText, inCombat)
    local action = btn._phraseCommand
    if not macroText then
        if action then action:Hide() end
        return
    end
    if inCombat then
        if action then action:Hide() end
        ECB.phraseCommandsPending = true
        return
    end

    if not action and not btn._phraseCommandUnavailable then
        local ok, frame = pcall(CreateFrame, "Button", nil, btn, "InsecureActionButtonTemplate")
        if not ok then
            btn._phraseCommandUnavailable = true
            ECB:DebugLog("phrase", "slash action template unavailable", frame)
            return
        end
        action = frame
        btn._phraseCommand = action
        action:SetAllPoints(btn)
        action:RegisterForClicks("LeftButtonUp")
        action:SetAttribute("useOnKeyDown", false)
        action:SetScript("OnEnter", function() ShowPhraseTooltip(action, btn._phraseDef) end)
        action:SetScript("OnLeave", HideButtonTooltip)
        action:SetScript("PreClick", function(self, button, down)
            if IsInCombatLockdown() then
                ReportUnavailablePhraseCommand()
                return
            end
            -- Clear the previous action first. Channel availability can
            -- change independently of the phrase button's layout or settings.
            self:SetAttribute("type1", nil)
            self:SetAttribute("macrotext1", nil)
            if button ~= "LeftButton" or down or not btn:IsVisible() then return end
            local phrase = btn._phraseDef
            local text = phrase and GetPhraseMacroText(phrase)
            if text and ECB:CheckPhraseSendChannel(phrase.preferredChannel) then
                self:SetAttribute("macrotext1", text)
                self:SetAttribute("type1", "macro")
            end
        end)
        action:SetScript("PostClick", function(self)
            if not IsInCombatLockdown() then
                self:SetAttribute("type1", nil)
                self:SetAttribute("macrotext1", nil)
            end
        end)
    end
    if action then action:Show() end
end


-------------------------------------------------------------------------------
-- ECB:SyncPhraseButtons
-- Reuses existing phrase button frames, creating only when the configured list
-- grows.  Empty phrases remain editable in settings but do not appear in the
-- live bar.
-------------------------------------------------------------------------------
function ECB:SyncPhraseButtons()
    if not self.mainFrame then return end

    local phrases = type(self.db.phrases) == "table" and self.db.phrases or {}
    local inCombat = IsInCombatLockdown()
    self.phraseCommandsPending = nil
    -- Older profiles may have more rows. Only the first page owns click targets.
    local count = math.min(#phrases, C.MAX_PHRASES)
    for i = 1, count do
        local phrase = phrases[i]
        if type(phrase) ~= "table" then phrase = {} end
        local btn = self.phraseButtons[i]
        if not btn then
            btn = CreatePhraseButton(self.mainFrame)
            self.phraseButtons[i] = btn
        end

        btn._phraseDef = phrase
        SyncPhraseCommand(btn, GetPhraseMacroText(phrase), inCombat)
        btn._buttonLabelText = FirstUTF8Character(phrase.tooltip)
        SetButtonColor(btn, C.GetPhraseColor(phrase))

        if type(phrase.text) == "string" and phrase.text ~= "" then
            btn:Show()
        else
            btn:Hide()
        end
    end

    for i = count + 1, #self.phraseButtons do
        local btn = self.phraseButtons[i]
        btn._phraseDef = nil
        SyncPhraseCommand(btn, nil, inCombat)
        btn:Hide()
    end
end

-- Edits keep the same row, color and ordering. Only a visibility change
-- requires laying out the other buttons again.
function ECB:UpdatePhraseField(index, phrase, field)
    local btn = self.phraseButtons[index]
    self.db.phrases[index] = phrase
    if index > C.MAX_PHRASES then return end
    if not btn then
        self:SyncPhraseButtons()
        self:RefreshButtons()
        return
    end
    btn._phraseDef = phrase
    if field == "tooltip" then
        local initial = FirstUTF8Character(phrase.tooltip)
        if initial ~= btn._buttonLabelText then
            btn._buttonLabelText = initial
            local size = GetButtonVisualSize()
            UpdateCircularButtonGeometry(btn, size, GetButtonSlotSize(size))
        end
        return
    end
    SyncPhraseCommand(btn, GetPhraseMacroText(phrase), IsInCombatLockdown())
    local visible = phrase.text ~= ""
    if btn:IsShown() ~= visible then
        btn:SetShown(visible)
        self:RefreshButtons()
        self:UpdateActiveIndicator()
    end
end

local phraseCommandEvents = CreateFrame("Frame")
phraseCommandEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
phraseCommandEvents:SetScript("OnEvent", function()
    if ECB.phraseCommandsPending then ECB:SyncPhraseButtons() end
end)

local function GetCustomChannelColor(channel)
    local info = channel and ChatTypeInfo
        and ChatTypeInfo["CHANNEL" .. tostring(channel.localID)]
    if not info and ChatTypeInfo then info = ChatTypeInfo.CHANNEL end
    if info and info.r then return info.r, info.g, info.b end
    return 1, 1, 1
end

-------------------------------------------------------------------------------
-- ECB:SyncCustomChannelButtons
-- Keeps one reusable frame per saved favorite.  Unavailable favorites retain
-- their frame and settings entry but remain hidden until discovery resolves
-- them again.
-------------------------------------------------------------------------------
function ECB:SyncCustomChannelButtons()
    if not self.mainFrame then return end

    local favorites = self:NormalizeCustomChannelFavorites(self.db.customChannels)
    local displayed = {}
    for i, favorite in ipairs(favorites) do
        local btn = self.customChannelButtons[i]
        if not btn then
            btn = CreateCustomChannelButton(self.mainFrame)
            self.customChannelButtons[i] = btn
        end

        local channel = self:ResolveCustomChannel(favorite)
        -- A legacy name and a zone ID may currently resolve to the same chat.
        if channel and displayed[channel.localID] then channel = nil end
        if channel then displayed[channel.localID] = true end
        btn._customChannelDef = favorite
        btn._customChannelRuntime = channel
        btn._buttonLabelText = channel and tostring(channel.localID) or ""
        if channel then
            SetButtonColor(btn, GetCustomChannelColor(channel))
            btn:Show()
        else
            btn:Hide()
        end
    end

    for i = #favorites + 1, #self.customChannelButtons do
        local btn = self.customChannelButtons[i]
        btn._customChannelDef = nil
        btn._customChannelRuntime = nil
        btn:Hide()
    end
end

-------------------------------------------------------------------------------
-- ECB:RefreshButtons
-- Resizes every button to the current bubbleSize, then reflows only the
-- visible buttons horizontally (hidden buttons leave no gap).  The container
-- frame is resized to match the visible content exactly.
-------------------------------------------------------------------------------
function ECB:RefreshButtons()
    local visualSize = GetButtonVisualSize()
    local size     = GetButtonSlotSize(visualSize)
    local spacing  = self.db.bubbleSpacing
    local vertical = self.db.vertical
    local groupGap = self.db.phraseGroupSpacing or 20
    local prev     = nil
    local prevGroup = nil
    local count    = 0
    local total    = 0

    local function AddGroup(buttons, groupName)
        for _, btn in ipairs(buttons) do
            UpdateCircularButtonGeometry(btn, visualSize, size)
            if btn:IsShown() then
                btn:ClearAllPoints()
                local gap = spacing
                if prev and prevGroup ~= groupName then gap = groupGap end

                if prev == nil then
                    if vertical then
                        btn:SetPoint("TOP", self.mainFrame, "TOP", 0, 0)
                    else
                        btn:SetPoint("LEFT", self.mainFrame, "LEFT", 0, 0)
                    end
                elseif vertical then
                    btn:SetPoint("TOP", prev, "BOTTOM", 0, -gap)
                else
                    btn:SetPoint("LEFT", prev, "RIGHT", gap, 0)
                end

                if count > 0 then total = total + gap end
                total = total + size
                prev      = btn
                prevGroup = groupName
                count     = count + 1
            end
        end
    end

    -- Built-in chat types, numbered channel Favorites, and prepared phrases
    -- are distinct visual groups.  AddGroup only inserts groupGap when both
    -- adjacent groups contain at least one visible button, so unavailable or
    -- empty groups never leave redundant whitespace.
    local groups = {
        builtins = self.buttons,
        numbered = self.customChannelButtons,
        phrases = self.phraseButtons,
    }
    local order = self:GetGroupOrderOption(
        self.db.groupOrder, self.db.phrasePosition)
    for _, groupName in ipairs(order.groups) do
        AddGroup(groups[groupName], groupName)
    end

    if count == 0 then total = 1 end
    if vertical then
        self.mainFrame:SetSize(size, total)
    else
        self.mainFrame:SetSize(total, size)
    end
end

-------------------------------------------------------------------------------
-- ECB:ToggleBarVisibility
-- Shows or hides the main button bar and persists the state so it survives
-- reloads.  Bound to right-click on the minimap button.
-------------------------------------------------------------------------------
function ECB:ToggleBarVisibility()
    if not self.mainFrame then return end
    if self.mainFrame:IsShown() then
        self.mainFrame:Hide()
        ECB_DB.barHidden = true
        self.db.barHidden = true
    else
        self.mainFrame:Show()
        ECB_DB.barHidden = false
        self.db.barHidden = false
    end
end

-------------------------------------------------------------------------------
-- ECB:UpdateButtonVisibility
-- Evaluates each channel's visible predicate and shows/hides the matching
-- button, then reflows the layout so there are no gaps.
-------------------------------------------------------------------------------
function ECB:UpdateButtonVisibility()
    self:DebugLog("buttons", "update visibility")
    for i, btn in ipairs(self.buttons) do
        if C.CHANNELS[i].visible() then btn:Show() else btn:Hide() end
    end
    self:RefreshButtons()
end

-------------------------------------------------------------------------------
-- ECB:UpdateButtonColors
-- Re-reads ChatTypeInfo for every button and applies the current game colors
-- to the background (and optional glow) textures.  Call this whenever the
-- player changes chat colors in Interface Options (UPDATE_CHAT_COLOR event).
-------------------------------------------------------------------------------
function ECB:UpdateButtonColors()
    for _, btn in ipairs(self.buttons) do
        if btn._channelDef and btn._bg then
            SetButtonColor(btn, self:GetChannelColor(btn._channelDef))
        end
    end
    self:SyncCustomChannelButtons()
    self:SyncPhraseButtons()
end

local function SetButtonActive(btn, isActive, inactiveAlpha)
    if btn._ring then
        if isActive then btn._ring:Show() else btn._ring:Hide() end
    end
    btn:SetAlpha(isActive and 1.0 or inactiveAlpha)
end

-------------------------------------------------------------------------------
-- ECB:UpdateActiveIndicator
-- Shows the bright ring on the button whose chatType matches the currently
-- active edit-box channel, and hides it on all others.  Safe to call when
-- no edit box is open (activeChatType is nil → all rings hidden).
-------------------------------------------------------------------------------
function ECB:UpdateActiveIndicator()
    local activeChatType = self.activeChatType  -- plain field read, no method call
    local activeChannelTarget = self.activeChannelTarget
    self:DebugLog("chat", "active indicator", "chat type",
        activeChatType or "none", "channel target", activeChannelTarget or "none")
    local chatBoxOpen    = activeChatType ~= nil
    local inactiveAlpha  = chatBoxOpen and 0.5 or 1.0
    local buttons        = self.buttons
    for i = 1, #buttons do
        local btn      = buttons[i]
        local isActive = chatBoxOpen
                      and btn._channelDef
                      and btn._channelDef.chatType == activeChatType
        SetButtonActive(btn, isActive, inactiveAlpha)
    end

    local customButtons = self.customChannelButtons
    for i = 1, #customButtons do
        local btn = customButtons[i]
        local channel = btn._customChannelRuntime
        local isActive = chatBoxOpen
            and activeChatType == "CHANNEL"
            and channel
            and channel.localID == activeChannelTarget
        SetButtonActive(btn, isActive, inactiveAlpha)
    end
end

-------------------------------------------------------------------------------
-- ECB:ApplySettings(settings)
-- The single entry point for applying any settings table to the live UI.
-- Accepts ECB.db, ECB.workingCopy, ECB.savedBeforeEdit, or a defaults table.
--
-- Steps:
--   1. Write bubbleSize and bubbleSpacing into ECB.db so all layout code reads
--      the new values immediately.
--   2. Re-evaluate every channel visibility predicate so buttons that should
--      appear or disappear react to the new size/spacing.
--   3. Reflow the layout: resize buttons, reanchor visible ones, resize the
--      container frame.  Hidden buttons leave no gap.
--
-- Does NOT write to ECB_DB — persistence is the caller's responsibility.
-------------------------------------------------------------------------------
function ECB:ApplySettings(settings)
    self:DebugLog("settings", "apply settings")
    self.db.bubbleSize     = settings.bubbleSize
    self.db.bubbleSpacing  = settings.bubbleSpacing
    self.db.floatButtons   = settings.floatButtons == true
    self.db.vertical       = settings.vertical
    self.db.hiddenChannels = settings.hiddenChannels or {}
    self.db.customChannels = self:NormalizeCustomChannelFavorites(settings.customChannels)
    self.db.phrases        = type(settings.phrases) == "table" and settings.phrases or {}
    self.db.phraseGroupSpacing = math.max(
        C.SLIDER.phraseGroupSpacing.min,
        math.min(C.SLIDER.phraseGroupSpacing.max,
            tonumber(settings.phraseGroupSpacing) or self.defaults.phraseGroupSpacing))
    self.db.groupOrder = self:NormalizeGroupOrder(
        settings.groupOrder, settings.phrasePosition)
    self.db.phrasePosition = self:GetLegacyPhrasePosition(self.db.groupOrder)
    self.db.phraseDraftBehavior = self:NormalizePhraseDraftBehavior(
        settings.phraseDraftBehavior)
    self.db.showButtonLabels = settings.showButtonLabels == true
    self.db.comfortableClickTargets = settings.comfortableClickTargets == true
    self:SyncCustomChannelButtons()
    self:SyncPhraseButtons()
    -- UpdateButtonVisibility re-checks show/hide predicates and then calls
    -- RefreshButtons, so size, spacing, visibility, and layout are all updated
    -- in one pass.
    self:UpdateButtonVisibility()
    self:UpdateActiveIndicator()
end

-------------------------------------------------------------------------------
-- ECB:InitializeButtons
-- Creates every channel button and attaches them to the container frame.
-- Safe to call only once; guarded by ECB.mainFrame existence check.
-------------------------------------------------------------------------------
function ECB:InitializeButtons()
    for i, channelDef in ipairs(C.CHANNELS) do
        self.buttons[i] = CreateChannelButton(self.mainFrame, channelDef)
    end
    self:SyncCustomChannelButtons()
    self:SyncPhraseButtons()
    self:UpdateButtonVisibility()
end

-------------------------------------------------------------------------------
-- ECB:CreateMainFrame
-- Creates the container frame anchored above the first chat tab, builds all
-- buttons, restores a saved position if one exists, and applies the lock state.
-- Called once from OnLogin() in Core.lua.
-------------------------------------------------------------------------------
function ECB:CreateMainFrame()
    if self.mainFrame then return end
    if not ChatFrame1Tab then return end

    local f = CreateFrame("Frame", "EasyChatChannelButtonsFrame", UIParent)
    f:SetSize(1, self.db.bubbleSize)
    f:SetPoint("BOTTOMLEFT", ChatFrame1Tab, "TOPLEFT", 25, self.db.bubbleSpacing)
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(100)

    -- Semi-transparent yellow background visible only when the frame is unlocked.
    local padding = 6
    local dragBg = f:CreateTexture(nil, "BACKGROUND", nil, -2)
    dragBg:SetPoint("TOPLEFT", f, "TOPLEFT", -padding, padding)
    dragBg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", padding, -padding)
    dragBg:SetColorTexture(1, 0.8, 0, 0.25)
    dragBg:Hide()
    f._dragBg = dragBg

    -- Make the visible drag background handle mouse dragging as a fallback
    -- for clients or UI setups where the frame itself does not receive drag.
    -- Enabled only when the background is shown (ApplyLockState controls visibility).
    dragBg:EnableMouse(true)
    dragBg:SetScript("OnMouseDown", function(self, button)
        if ECB_DB.locked ~= false then return end
        local parent = self:GetParent()
        parent:StartMoving()
    end)
    dragBg:SetScript("OnMouseUp", function(self, button)
        local parent = self:GetParent()
        parent:StopMovingOrSizing()
        SavePosition()
    end)

    -- Create an invisible drag handle frame that expands the clickable area
    -- so the user can drag even when the main frame is small or empty.
    local dragHandle = CreateFrame("Frame", nil, f)
    dragHandle:SetPoint("TOPLEFT", f, "TOPLEFT", -padding, padding)
    dragHandle:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", padding, -padding)
    dragHandle:Hide()
    dragHandle:EnableMouse(true)
    dragHandle:SetScript("OnMouseDown", function(self, button)
        if ECB_DB.locked ~= false then return end
        if self:GetParent()._dragBg then
            self:GetParent()._dragBg:SetColorTexture(1, 0.8, 0, 0.45)
            self:GetParent()._dragBg:Show()
        end
        self:GetParent():StartMoving()
    end)
    dragHandle:SetScript("OnMouseUp", function(self, button)
        local parent = self:GetParent()
        parent:StopMovingOrSizing()
        if parent._dragBg then
            parent._dragBg:SetColorTexture(1, 0.8, 0, 0.25)
        end
        SavePosition()
    end)
    f._dragHandle = dragHandle

    self.mainFrame = f

    self:InitializeButtons()

    -- Restore saved position (overrides the default anchor above ChatFrame1Tab).
    if ECB_DB.x and ECB_DB.y then
        f:ClearAllPoints()
        f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", ECB_DB.x, ECB_DB.y)
    end

    ApplyLockState(ECB_DB.locked ~= false)
end
