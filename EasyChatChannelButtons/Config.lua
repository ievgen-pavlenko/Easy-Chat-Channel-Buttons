local addonName, ns = ...
local ECB = ns.ECB
local C = ns.Constants
local floor = math.floor

-- Guard: set to true while sliders are being synchronised programmatically
-- (ApplyDefaults, OnShow).  Prevents OnValueChanged from writing
-- into ECB.workingCopy or calling ECB:ApplySettings for values that have not
-- actually changed as a result of user interaction.
local updating = false

-------------------------------------------------------------------------------
-- EasyChatChannelButtons – Config
-- Configuration UI: Blizzard settings canvas plus reusable dark manager and
-- transfer windows.  The same custom skin is used with or without ElvUI.
--
-- Data model:
--   ECB.defaults        – original default values, never mutated
--   ECB.db              – active runtime settings (mirrors ECB_DB keys)
--   ECB.workingCopy     – values being edited; modified by user slider gestures
--   ECB.savedBeforeEdit – snapshot of ECB.db taken when the panel opens;
--                         restored when the user clicks Cancel / X
--
-- Contract (enforced by code structure):
--   OnValueChanged  → working copy, live preview and saved settings
--   OK / panel.okay → CommitWorkingCopy() → persists to ECB_DB and ECB.db
--   Cancel / X      → CancelEditing()     → restores ECB.savedBeforeEdit
--   Defaults        → reset display settings and draft policy, keep user lists
--
-- Programmatic SetValue calls (ApplyDefaults, OnShow) set the
-- 'updating' guard so OnValueChanged only refreshes the readout label and
-- skips the workingCopy / ApplySettings pipeline.
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- CreateDarkButton (module-private)
-- Creates a flat dark button with no Blizzard chrome.
-- Uses manual textures so it looks minimal and ElvUI-like regardless of
-- whether ElvUI is actually loaded.
-------------------------------------------------------------------------------
local function CreateDarkButton(parent, w, h, label)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(w, h)

    -- Background: dark fill.
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.10, 0.10, 0.12, 0.95)

    -- Border: thin 1px lighter edge drawn as an inset overlay.
    local border = btn:CreateTexture(nil, "BORDER")
    border:SetAllPoints()
    border:SetColorTexture(0.30, 0.30, 0.35, 0.8)

    -- Inner body sits above the border at 1px inset so the border shows.
    local body = btn:CreateTexture(nil, "ARTWORK")
    body:SetPoint("TOPLEFT",     btn, "TOPLEFT",      1, -1)
    body:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT",  -1,  1)
    body:SetColorTexture(0.10, 0.10, 0.12, 0.95)

    -- Hover highlight.
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)

    -- Label.
    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetAllPoints()
    fs:SetJustifyH("CENTER")
    fs:SetJustifyV("MIDDLE")
    fs:SetText(label)
    btn._label = fs

    return btn
end

local function CreateDarkIconButton(parent, w, h, texturePath, tooltip)
    local button = CreateDarkButton(parent, w, h, "")
    local icon = button:CreateTexture(nil, "OVERLAY")
    icon:SetPoint("CENTER")
    icon:SetSize(math.max(1, math.min(w, h) - 4), math.max(1, math.min(w, h) - 4))
    icon:SetTexture(texturePath)
    button._icon = icon

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(tooltip, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

local function RegisterEscapeWindow(frame)
    if not frame or not frame.GetName or not frame:GetName() then return end
    UISpecialFrames = UISpecialFrames or {}
    for _, name in ipairs(UISpecialFrames) do
        if name == frame:GetName() then return end
    end
    UISpecialFrames[#UISpecialFrames + 1] = frame:GetName()
end

local function CreateTopCloseButton(parent)
    local button = CreateDarkButton(parent, 26, 22, "X")
    button:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -10, -10)
    button:SetScript("OnClick", function() parent:Hide() end)
    return button
end

-------------------------------------------------------------------------------
-- CreateLabeledSlider (module-private)
-- Returns a plain Slider (no Blizzard OptionsSliderTemplate chrome) with:
--   • a dark track texture
--   • a clean thumb
--   • a title label above it
--   • a numeric readout to its right
-- anchorFrame / offsetY position the title relative to a previous widget.
-------------------------------------------------------------------------------
local function CreateLabeledSlider(parent, cfg, anchorFrame, offsetY, width)
    width = width or 220

    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", anchorFrame, "BOTTOMLEFT", 0, offsetY)
    title:SetText(cfg.label)

    -- Plain slider: no template, so no Blizzard Low/High/Text children.
    local slider = CreateFrame("Slider", nil, parent)
    slider:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    slider:SetWidth(width)
    slider:SetHeight(14)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(cfg.min, cfg.max)
    slider:SetValueStep(cfg.step)
    slider:SetObeyStepOnDrag(true)

    -- Dark track background.
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT",  slider, "LEFT",  0,  0)
    track:SetPoint("RIGHT", slider, "RIGHT", 0,  0)
    track:SetHeight(4)
    track:SetColorTexture(0.08, 0.08, 0.10, 0.95)

    -- Track border.
    local trackBorder = slider:CreateTexture(nil, "BORDER")
    trackBorder:SetPoint("LEFT",  slider, "LEFT",  0,  0)
    trackBorder:SetPoint("RIGHT", slider, "RIGHT", 0,  0)
    trackBorder:SetHeight(6)
    trackBorder:SetColorTexture(0.28, 0.28, 0.32, 0.85)

    -- Thumb: small bright rectangle.
    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 18)
    thumb:SetColorTexture(0.65, 0.65, 0.70, 1)
    slider:SetThumbTexture(thumb)

    -- min / max range labels (plain FontStrings — no template children).
    local lowLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lowLabel:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -2)
    lowLabel:SetText(tostring(cfg.min))

    local highLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    highLabel:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -2)
    highLabel:SetText(tostring(cfg.max))

    -- Current value readout to the right of the slider.
    local valueLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valueLabel:SetPoint("LEFT", slider, "RIGHT", 8, 0)
    slider._valueLabel = valueLabel

    return slider
end

local function CreateWizardPreviews(self, parent)
    local offsets = { SAY = -50, GUILD = 0, PARTY = 50 }
    local previews = {}
    for _, channel in ipairs(C.CHANNELS) do
        local offset = offsets[channel.key]
        if offset then
            previews[#previews + 1] = self:CreateButtonStylePreview(parent, channel, offset)
        end
    end

    return function(floating, labels, size)
        for _, render in ipairs(previews) do
            render(floating, labels, size)
        end
    end
end

local function CanSeeWizardButton(self, dialog)
    local bar = self.mainFrame
    if not bar or not bar:IsVisible() then return false end

    local screenX, screenY, screenWidth, screenHeight = UIParent:GetRect()
    local dialogX, dialogY, dialogWidth, dialogHeight = dialog:GetRect()
    if not screenX or not dialogX then return false end

    for _, group in ipairs({ self.buttons, self.customChannelButtons, self.phraseButtons }) do
        for _, button in ipairs(group) do
            if button:IsVisible() then
                local x, y, width, height = button:GetRect()
                if x then
                    local rightEdge, topEdge = x + width, y + height
                    local onScreen = x >= screenX and y >= screenY
                        and rightEdge <= screenX + screenWidth and topEdge <= screenY + screenHeight
                    local clearOfWizard = rightEdge <= dialogX or x >= dialogX + dialogWidth
                        or topEdge <= dialogY or y >= dialogY + dialogHeight
                    if onScreen and clearOfWizard then return true end
                end
            end
        end
    end
    return false
end

local function CreateWizardSizePage(self, dialog, title)
    local page = CreateFrame("Frame", nil, dialog)
    page:SetAllPoints()
    page:Hide()

    local sample = CreateFrame("Frame", nil, page)
    sample:SetAllPoints()
    local renderSample = CreateWizardPreviews(self, sample)
    local slider = CreateLabeledSlider(page, C.SLIDER.bubbleSize, title, -12, 270)
    local layoutPending = false

    local function RefreshLayout()
        layoutPending = false
        self:RefreshButtons()
    end

    local function RefreshPreview()
        local value = floor(slider:GetValue() + 0.5)
        slider._valueLabel:SetText(tostring(value))
        local inCombat = InCombatLockdown and InCombatLockdown()
        if not inCombat then
            local previewSize = value ~= self.db.bubbleSize and value or nil
            if layoutPending or self.wizardPreviewBubbleSize ~= previewSize then
                self.wizardPreviewBubbleSize = previewSize
                RefreshLayout()
            end
        end

        local showSample = inCombat or not CanSeeWizardButton(self, dialog)
        sample:SetShown(showSample)
        if showSample then
            renderSample(self.db.floatButtons == true, self.db.showButtonLabels == true, value)
        end
    end

    slider:SetScript("OnValueChanged", function()
        if page:IsVisible() then RefreshPreview() end
    end)
    page:SetScript("OnShow", function()
        page:RegisterEvent("PLAYER_REGEN_DISABLED")
        page:RegisterEvent("PLAYER_REGEN_ENABLED")
        RefreshPreview()
    end)
    page:SetScript("OnEvent", function(_, event)
        if page:IsVisible() then
            RefreshPreview()
        else
            page:UnregisterEvent(event)
            if layoutPending then RefreshLayout() end
        end
    end)

    local function Close()
        if not page:IsShown() then return end
        page:Hide()
        page:UnregisterEvent("PLAYER_REGEN_DISABLED")
        layoutPending = layoutPending or self.wizardPreviewBubbleSize ~= nil
        self.wizardPreviewBubbleSize = nil
        if layoutPending and InCombatLockdown and InCombatLockdown() then return end

        page:UnregisterEvent("PLAYER_REGEN_ENABLED")
        if layoutPending then RefreshLayout() end
    end

    return page, slider, Close
end

local function CreateWizardChoiceCard(self, dialog)
    local card = CreateDarkButton(dialog, 166, 116, "")
    card._label:ClearAllPoints()
    card._label:SetPoint("TOP", 0, -11)

    local current = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    current:SetPoint("BOTTOM", 0, 9)
    current:SetText("Current")
    local renderPreview = CreateWizardPreviews(self, card)
    return card, function(name, selected, floating, labels)
        card._label:SetText(name)
        current:SetShown(selected)
        renderPreview(floating, labels)
    end
end

local function SaveWizardSetting(self, setting, value)
    ECB_DB[setting] = value
    self.db[setting] = value
    self.workingCopy[setting] = value
    self.savedBeforeEdit[setting] = value
end

local function CanChangeWizardSettings()
    if InCombatLockdown and InCombatLockdown() then
        print("Easy Chat Channel Buttons: You can change button appearance after combat.")
        return false
    end
    return true
end

local function CreateSetupWizard(self)
    local dialog = CreateFrame("Frame", "EasyChatChannelButtonsSetupWizard", UIParent)
    dialog:Hide()
    dialog:SetSize(380, 225)
    dialog:SetPoint("CENTER")
    dialog:SetFrameStrata("DIALOG")
    dialog:EnableMouse(true)
    RegisterEscapeWindow(dialog)
    CreateTopCloseButton(dialog)

    local border = dialog:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.30, 0.30, 0.35, 0.95)

    local background = dialog:CreateTexture(nil, "BACKGROUND", nil, 1)
    background:SetPoint("TOPLEFT", 1, -1)
    background:SetPoint("BOTTOMRIGHT", -1, 1)
    background:SetColorTexture(0.055, 0.055, 0.075, 0.98)

    local title = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)

    local hint = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("BOTTOM", 0, 11)
    hint:SetText("Change anytime in /ecb > Appearance.")

    local left, renderLeft = CreateWizardChoiceCard(self, dialog)
    left:SetPoint("BOTTOMLEFT", 16, 62)
    local right, renderRight = CreateWizardChoiceCard(self, dialog)
    right:SetPoint("BOTTOMRIGHT", -16, 62)

    local back = CreateDarkButton(dialog, 90, 24, "Back")
    back:SetPoint("BOTTOMLEFT", 16, 30)
    local nextButton = CreateDarkButton(dialog, 90, 24, "Next")
    nextButton:SetPoint("BOTTOMRIGHT", -16, 30)
    local sizePage, sizeSlider, closeSizePage = CreateWizardSizePage(self, dialog, title)

    local step = 1
    local function ShowStep()
        local choosingSize = step == 3
        back:SetShown(step > 1)
        nextButton._label:SetText(choosingSize and "Finish" or "Next")
        left:SetShown(not choosingSize)
        right:SetShown(not choosingSize)

        if choosingSize then
            title:SetText("Choose Your Button Size")
            sizePage:Show()
            return
        end

        closeSizePage()
        local floating = self.db.floatButtons == true
        local labels = self.db.showButtonLabels == true
        if step == 2 then
            title:SetText("Show Button Labels?")
            renderLeft("Without Labels", not labels, floating, false)
            renderRight("Show Labels", labels, floating, true)
        else
            title:SetText("Choose Your Chat Button Style")
            renderLeft("Gold Rim Buttons", not floating, false, labels)
            renderRight("Float Buttons", floating, true, labels)
        end
    end

    local function ChooseOption(enabled)
        if not CanChangeWizardSettings() then return end

        if step == 2 then
            SaveWizardSetting(self, "showButtonLabels", enabled)
            self._blizzPanel._showLabelsCheck:SetChecked(enabled)
        else
            SaveWizardSetting(self, "floatButtons", enabled)
            self._blizzPanel._floatButtonsCheck:SetChecked(enabled)
        end
        self:RefreshButtons()
        self:UpdateActiveIndicator()
        ShowStep()
    end

    local function Finish()
        if not CanChangeWizardSettings() then return end

        local value = floor(sizeSlider:GetValue() + 0.5)
        self.wizardPreviewBubbleSize = nil
        SaveWizardSetting(self, "bubbleSize", value)
        local wasUpdating = updating
        updating = true
        self._blizzPanel._sizeSlider:SetValue(value)
        updating = wasUpdating
        self:RefreshButtons()
        self:UpdateActiveIndicator()

        local completedRevision = tonumber(ECB_DB.setupCompletedRevision) or 0
        ECB_DB.setupCompletedRevision = math.max(completedRevision, self.REQUIRED_SETUP_REVISION)
        dialog:Hide()
    end

    left:SetScript("OnClick", function() ChooseOption(false) end)
    right:SetScript("OnClick", function() ChooseOption(true) end)
    back:SetScript("OnClick", function()
        step = step - 1
        ShowStep()
    end)
    nextButton:SetScript("OnClick", function()
        if step == 3 then
            Finish()
        else
            step = step + 1
            ShowStep()
        end
    end)

    dialog:SetScript("OnShow", function()
        step = 1
        closeSizePage()
        sizeSlider:SetValue(self.db.bubbleSize)
        ShowStep()
    end)
    dialog:SetScript("OnHide", closeSizePage)
    return dialog
end

function ECB:ShowSetupWizard()
    if not self._blizzPanel or not self.mainFrame then return end

    if not self._setupWizard then
        self._setupWizard = CreateSetupWizard(self)
    end
    self._setupWizard:Show()
end

-------------------------------------------------------------------------------
-- CreateLabeledCheckbox (module-private)
-- Returns a CheckButton with a title label to its right.
-- anchorFrame / offsetY position the checkbox relative to a previous widget.
-------------------------------------------------------------------------------
local function CreateLabeledCheckbox(parent, label, anchorFrame, offsetY)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(20, 20)
    cb:SetPoint("TOPLEFT", anchorFrame, "BOTTOMLEFT", 0, offsetY)

    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    lbl:SetText(label)
    cb._label = lbl

    -- Blizzard's template only makes the square clickable.  Expand the hit
    -- region over the visible label so all settings checkboxes behave like a
    -- single control without changing their layout size.
    cb:SetHitRectInsets(0, -(lbl:GetStringWidth() + 4), 0, 0)

    return cb
end

-------------------------------------------------------------------------------
-- CreateDarkEditBox (module-private)
-- Compact single-line editor used by phrases and manual channel entry.
-------------------------------------------------------------------------------
local function CreateDarkEditBox(parent, width)
    local edit = CreateFrame("EditBox", nil, parent)
    edit:SetSize(width, 22)
    edit:SetAutoFocus(false)
    edit:SetFontObject(GameFontHighlightSmall)
    edit:SetJustifyH("LEFT")
    edit:SetTextInsets(6, 6, 0, 0)

    local border = edit:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.30, 0.30, 0.35, 0.9)
    local body = edit:CreateTexture(nil, "BACKGROUND", nil, 1)
    body:SetPoint("TOPLEFT", edit, "TOPLEFT", 1, -1)
    body:SetPoint("BOTTOMRIGHT", edit, "BOTTOMRIGHT", -1, 1)
    body:SetColorTexture(0.07, 0.07, 0.09, 0.98)

    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEnterPressed",  function(self) self:ClearFocus() end)
    return edit
end

local function CanAddPhrase()
    if #ECB.workingCopy.phrases < C.MAX_PHRASES then return true end
    print("|cff00ff00Easy Chat Channel Buttons:|r The limit is " .. C.MAX_PHRASES .. " phrases.")
    return false
end

local function PersistPhraseField(index, phrase, field, value)
    phrase[field] = value
    if type(ECB_DB.phrases) ~= "table" then ECB_DB.phrases = {} end
    local saved = ECB_DB.phrases
    if type(saved[index]) == "table" then
        saved[index][field] = value
    else
        saved[index] = ECB:CopyTable(phrase)
    end
    ECB:UpdatePhraseField(index, phrase, field)
end

local function PersistPhraseChanges()
    local phrases = type(ECB.workingCopy.phrases) == "table"
        and ECB.workingCopy.phrases or {}
    ECB.workingCopy.phrases = phrases
    ECB_DB.phrases = ECB:CopyTable(phrases)
    ECB:ApplySettings(ECB.workingCopy)
end

local function CreateDarkSelectorButton(parent, width, height)
    local selector = CreateDarkButton(parent, width, height or 20, "")
    selector._label:ClearAllPoints()
    selector._label:SetPoint("LEFT", selector, "LEFT", 7, 0)
    selector._label:SetPoint("RIGHT", selector, "RIGHT", -20, 0)
    selector._label:SetJustifyH("LEFT")

    local arrow = selector:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    arrow:SetPoint("RIGHT", selector, "RIGHT", -7, 0)
    arrow:SetText("v")

    function selector:SetOption(option)
        if not option then return end
        self._optionKey = option.key
        self._label:SetText(option.label)
    end
    return selector
end

-- Share the frame layers while keeping each menu's focus and dismissal rules.
local function CreateMenuFrames(name, width, options)
    local dismiss = CreateFrame("Button", nil, UIParent)
    dismiss:SetAllPoints(UIParent)
    dismiss:SetFrameStrata("FULLSCREEN_DIALOG")
    dismiss:SetFrameLevel(500)
    dismiss:RegisterForClicks("AnyUp")
    dismiss:EnableMouse(true)
    dismiss:Hide()

    local menu = CreateFrame("Frame", name, UIParent)
    menu:SetSize(width, (#options * 24) + 8)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(502)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:Hide()
    RegisterEscapeWindow(menu)

    local border = menu:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.32, 0.32, 0.38, 1)
    local body = menu:CreateTexture(nil, "BACKGROUND", nil, 1)
    body:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -1)
    body:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", -1, 1)
    body:SetColorTexture(0.055, 0.055, 0.07, 0.99)
    menu:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" then
            if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
            self:Hide()
        elseif self.SetPropagateKeyboardInput then
            self:SetPropagateKeyboardInput(true)
        end
    end)
    return menu, dismiss
end

local function PrepareMenu(menu, dismiss)
    dismiss:Show()
    if menu.EnableKeyboard then menu:EnableKeyboard(true) end
    if menu.SetPropagateKeyboardInput then menu:SetPropagateKeyboardInput(true) end
end

local function HighlightOption(rows, selectedKey)
    for _, row in ipairs(rows) do
        if row._optionKey == selectedKey then
            row._label:SetTextColor(1, 0.82, 0, 1)
        else
            row._label:SetTextColor(1, 1, 1, 1)
        end
    end
end

-------------------------------------------------------------------------------
-- CreateGroupOrderSelector (module-private)
-- A custom dark dropdown that matches the rest of the settings controls.
-- A transparent dismiss layer handles outside clicks while the selector stays
-- above it so clicking the selector a second time still closes the menu.
-------------------------------------------------------------------------------
local function CreateGroupOrderSelector(parent, anchorFrame, offsetY, onSelect)
    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", anchorFrame, "BOTTOMLEFT", 0, offsetY or -8)
    title:SetText("Button Group Order")

    local selector = CreateDarkSelectorButton(parent, 220, 22)
    selector:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
    local selectorBaseStrata = selector:GetFrameStrata()
    local selectorBaseLevel = selector:GetFrameLevel()

    local menu, dismiss = CreateMenuFrames(
        "EasyChatChannelButtonsGroupOrderDropdown", 220, ECB.GROUP_ORDER_OPTIONS)
    menu:SetPoint("TOPLEFT", selector, "BOTTOMLEFT", 0, -2)

    local rows = {}
    for index, option in ipairs(ECB.GROUP_ORDER_OPTIONS) do
        local optionKey = option.key
        local row = CreateDarkButton(menu, 212, 22, option.label)
        row:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - ((index - 1) * 24))
        row._optionKey = optionKey
        row:SetScript("OnClick", function()
            menu:Hide()
            if onSelect then onSelect(optionKey) end
        end)
        rows[index] = row
    end

    function selector:SetGroupOrder(value, legacyPhrasePosition)
        local option = ECB:GetGroupOrderOption(value, legacyPhrasePosition)
        self._groupOrder = option.key
        self._label:SetText(option.label)
        HighlightOption(rows, self._groupOrder)
    end

    function selector:CloseMenu()
        menu:Hide()
    end

    selector:SetScript("OnClick", function()
        GameTooltip:Hide()
        if menu:IsShown() then
            menu:Hide()
        else
            HighlightOption(rows, selector._groupOrder)
            dismiss:Show()
            menu:Show()
            menu:Raise()
        end
    end)
    selector:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Button Group Order", 1, 1, 1)
        GameTooltip:AddLine(
            "Choose how Built-ins, Numbered Channels, and Prepared Phrases are arranged. Order runs left to right horizontally and top to bottom vertically.",
            0.75, 0.75, 0.75, true)
        GameTooltip:Show()
    end)
    selector:SetScript("OnLeave", function() GameTooltip:Hide() end)

    dismiss:SetScript("OnClick", function()
        GameTooltip:Hide()
        menu:Hide()
    end)
    menu:SetScript("OnShow", function(self)
        selector:SetFrameStrata("FULLSCREEN_DIALOG")
        selector:SetFrameLevel(501)
        PrepareMenu(self, dismiss)
    end)
    menu:SetScript("OnHide", function()
        dismiss:Hide()
        selector:SetFrameStrata(selectorBaseStrata)
        selector:SetFrameLevel(selectorBaseLevel)
    end)

    selector._menu = menu
    selector._dismiss = dismiss
    selector._title = title
    return selector
end

-------------------------------------------------------------------------------
-- Shared dark option menus
-- Phrase rows reuse one channel menu instead of allocating ten menu buttons
-- per row.  The same primitive also drives the single draft-behavior selector.
-------------------------------------------------------------------------------
local activeDarkOptionMenu

local function CreateDarkOptionMenu(name, width, options)
    local menu, dismiss = CreateMenuFrames(name, width, options)
    local optionRows = {}
    for index, option in ipairs(options) do
        local optionKey = option.key
        local row = CreateDarkButton(menu, width - 8, 22, option.label)
        row:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - ((index - 1) * 24))
        row._optionKey = optionKey
        row:SetScript("OnClick", function()
            local onSelect = menu._onSelect
            menu:Hide()
            if onSelect then onSelect(optionKey) end
        end)
        optionRows[index] = row
    end

    function menu:Open(anchor, selectedKey, onSelect)
        if self:IsShown() and self._anchor == anchor then
            self:Hide()
            return
        end
        if activeDarkOptionMenu and activeDarkOptionMenu ~= self then
            activeDarkOptionMenu:Hide()
        end

        self._anchor = anchor
        self._onSelect = onSelect
        self._anchorBaseStrata = anchor:GetFrameStrata()
        self._anchorBaseLevel = anchor:GetFrameLevel()
        HighlightOption(optionRows, selectedKey)

        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
        anchor:SetFrameStrata("FULLSCREEN_DIALOG")
        anchor:SetFrameLevel(501)
        activeDarkOptionMenu = self
        dismiss:Show()
        self:Show()
        self:Raise()
    end

    dismiss:SetScript("OnClick", function() menu:Hide() end)
    menu:SetScript("OnShow", function(self) PrepareMenu(self, dismiss) end)
    menu:SetScript("OnHide", function(self)
        dismiss:Hide()
        local anchor = self._anchor
        if anchor then
            anchor:SetFrameStrata(self._anchorBaseStrata)
            anchor:SetFrameLevel(self._anchorBaseLevel)
        end
        self._anchor = nil
        self._onSelect = nil
        if activeDarkOptionMenu == self then activeDarkOptionMenu = nil end
    end)
    return menu
end

-------------------------------------------------------------------------------
-- CreatePhraseEditor (module-private)
-- Scrollable editor for an arbitrary number of prepared phrases.  Rows are
-- reused while the panel is alive; each callback reads row._index so removal
-- and reordering never leave stale closures pointing at the wrong phrase.
-------------------------------------------------------------------------------
local function CreatePhraseEditor(parent, topAnchor)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -9)
    scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -32, 20)

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)

    -- Keep the scroll child inside the canvas at every Settings window size.
    -- UIPanelScrollFrameTemplate reserves roughly 28 px for its scrollbar.
    local function UpdateEditorWidth(width)
        child:SetWidth(math.max(1, (width or scroll:GetWidth()) - 28))
    end
    scroll:HookScript("OnSizeChanged", function(_, width)
        UpdateEditorWidth(width)
    end)
    UpdateEditorWidth()

    local rows = {}
    local Refresh
    local ROW_HEIGHT = 132
    local ROW_STEP = 136
    local channelMenu = CreateDarkOptionMenu(
        "EasyChatChannelButtonsPhraseChannelDropdown", 170,
        C.PHRASE_CHANNEL_OPTIONS)

    local emptyText = child:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyText:SetPoint("TOPLEFT", child, "TOPLEFT", 6, -8)
    emptyText:SetPoint("RIGHT", child, "RIGHT", -10, 0)
    emptyText:SetJustifyH("LEFT")
    emptyText:SetText("No prepared phrases yet. Click Add Phrase to create one.")

    local function UpdateColor(row, r, g, b)
        local index = row._index
        local phrase = index and ECB.workingCopy.phrases[index]
        if not phrase then return end
        phrase.color = { r = r, g = g, b = b }
        row._colorTex:SetColorTexture(r, g, b, 1)
        PersistPhraseChanges()
    end

    local function OpenColorPicker(row)
        local index = row._index
        local phrase = index and ECB.workingCopy.phrases[index]
        if not phrase or not ColorPickerFrame then return end

        local r, g, b = C.GetPhraseColor(phrase)
        local original = { r = r, g = g, b = b }
        local function ApplyColor()
            local r, g, b = ColorPickerFrame:GetColorRGB()
            UpdateColor(row, r, g, b)
        end
        local function CancelColor(previous)
            previous = previous or original
            UpdateColor(row, previous.r or original.r,
                previous.g or original.g, previous.b or original.b)
        end

        local info = {
            r = original.r,
            g = original.g,
            b = original.b,
            swatchFunc = ApplyColor,
            cancelFunc = CancelColor,
        }
        if ColorPickerFrame.SetupColorPickerAndShow then
            ColorPickerFrame:SetupColorPickerAndShow(info)
        else
            ColorPickerFrame.hasOpacity = false
            ColorPickerFrame.previousValues = original
            ColorPickerFrame.func = ApplyColor
            ColorPickerFrame.cancelFunc = CancelColor
            ColorPickerFrame:SetColorRGB(original.r, original.g, original.b)
            ColorPickerFrame:Show()
        end
    end

    local function EnsureRowVisible(index)
        if not index then return end
        if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end

        local rowTop = (index - 1) * ROW_STEP
        local rowBottom = rowTop + ROW_HEIGHT
        local scrollTop = scroll:GetVerticalScroll()
        local viewportHeight = scroll:GetHeight()
        local target = scrollTop

        if rowTop < scrollTop then
            target = rowTop
        elseif viewportHeight > 0 and rowBottom > scrollTop + viewportHeight then
            target = rowBottom - viewportHeight
        end

        local maxScroll = scroll:GetVerticalScrollRange()
        scroll:SetVerticalScroll(math.max(0, math.min(target, maxScroll)))
    end

    local function SetMoveButtonEnabled(button, enabled)
        if enabled then
            button:Enable()
            button:SetAlpha(1)
        else
            button:Disable()
            button:SetAlpha(0.35)
        end
    end

    local function MovePhrase(row, offset)
        local phrases = type(ECB.workingCopy.phrases) == "table"
            and ECB.workingCopy.phrases or {}
        local index = row._index
        local targetIndex = index and (index + offset) or nil
        if not targetIndex or targetIndex < 1 or targetIndex > #phrases then return end

        -- Edit boxes retain keyboard focus when another frame is clicked.  Clear
        -- every reusable row before rebinding them so later typing cannot edit
        -- whichever phrase moved into the focused row position.
        for _, editorRow in ipairs(rows) do
            if editorRow._textEdit then editorRow._textEdit:ClearFocus() end
            if editorRow._tooltipEdit then editorRow._tooltipEdit:ClearFocus() end
        end

        phrases[index], phrases[targetIndex] = phrases[targetIndex], phrases[index]
        PersistPhraseChanges()
        Refresh()
        EnsureRowVisible(targetIndex)
    end

    -- Keep the player's choice while a command is incomplete during typing.
    local function UpdateSendLabel(row, phrase)
        local invalid = phrase.sendOnClick == true and not ECB:GetPhraseSendAction(phrase.text)
        row._sendLabel:SetText(invalid and "Send on click  |cffff8080Fix text or turn off to export.|r"
            or "Send on click")
    end

    local function CreateRow(index)
        local row = CreateFrame("Frame", nil, child)
        row:SetHeight(ROW_HEIGHT)

        local rowBg = row:CreateTexture(nil, "BACKGROUND")
        rowBg:SetAllPoints()
        rowBg:SetColorTexture(0.10, 0.10, 0.12, index % 2 == 0 and 0.55 or 0.35)

        local numberLabel = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        numberLabel:SetPoint("TOPLEFT", row, "TOPLEFT", 5, -3)
        numberLabel:SetSize(64, 18)
        numberLabel:SetJustifyH("LEFT")
        numberLabel:SetJustifyV("MIDDLE")
        row._numberLabel = numberLabel

        local moveUpButton = CreateDarkIconButton(
            row, 22, 18,
            "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up",
            "Move phrase up")
        moveUpButton:SetPoint("LEFT", numberLabel, "RIGHT", 4, 0)
        moveUpButton:SetScript("OnClick", function() MovePhrase(row, -1) end)
        row._moveUpButton = moveUpButton

        local moveDownButton = CreateDarkIconButton(
            row, 22, 18,
            "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up",
            "Move phrase down")
        moveDownButton:SetPoint("LEFT", moveUpButton, "RIGHT", 4, 0)
        moveDownButton:SetScript("OnClick", function() MovePhrase(row, 1) end)
        row._moveDownButton = moveDownButton

        local removeButton = CreateDarkButton(row, 56, 18, "Remove")
        removeButton:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -3)
        removeButton:SetScript("OnClick", function()
            if not row._index then return end
            table.remove(ECB.workingCopy.phrases, row._index)
            PersistPhraseChanges()
            Refresh()
        end)

        local colorButton = CreateDarkButton(row, 54, 18, "Color")
        colorButton:SetPoint("RIGHT", removeButton, "LEFT", -4, 0)
        local colorTex = colorButton:CreateTexture(nil, "OVERLAY")
        colorTex:SetPoint("LEFT", colorButton, "LEFT", 4, 0)
        colorTex:SetSize(10, 10)
        row._colorTex = colorTex
        colorButton._label:ClearAllPoints()
        colorButton._label:SetPoint("LEFT", colorTex, "RIGHT", 3, 0)
        colorButton._label:SetText("Color")
        colorButton:SetScript("OnClick", function() OpenColorPicker(row) end)

        local duplicateButton = CreateDarkButton(row, 66, 18, "Duplicate")
        duplicateButton:SetPoint("RIGHT", colorButton, "LEFT", -4, 0)
        duplicateButton:SetScript("OnClick", function()
            local phraseIndex = row._index
            local phrase = phraseIndex and ECB.workingCopy.phrases[phraseIndex]
            if type(phrase) ~= "table" then return end

            if not CanAddPhrase() then return end
            local duplicateIndex = phraseIndex + 1
            table.insert(ECB.workingCopy.phrases, duplicateIndex, ECB:CopyTable(phrase))
            PersistPhraseChanges()
            Refresh()
            EnsureRowVisible(duplicateIndex)
        end)

        local channelLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        channelLabel:SetPoint("TOPLEFT", row, "TOPLEFT", 5, -29)
        channelLabel:SetText("Channel")
        local channelSelector = CreateDarkSelectorButton(row, 10, 20)
        channelSelector:SetPoint("LEFT", channelLabel, "LEFT", 50, 0)
        channelSelector:SetPoint("RIGHT", row, "RIGHT", -5, 0)
        channelSelector:SetScript("OnClick", function()
            local phraseIndex = row._index
            local phrase = phraseIndex and ECB.workingCopy.phrases[phraseIndex]
            if type(phrase) ~= "table" then return end
            local selected = C.NormalizePhraseChannel(phrase.preferredChannel)
            channelMenu:Open(channelSelector, selected, function(value)
                local currentPhrase = ECB.workingCopy.phrases[phraseIndex]
                if type(currentPhrase) ~= "table" then return end
                currentPhrase.preferredChannel = C.NormalizePhraseChannel(value)
                channelSelector:SetOption(
                    C.GetPhraseChannelOption(currentPhrase.preferredChannel))
                PersistPhraseChanges()
            end)
        end)
        row._channelSelector = channelSelector

        local textLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        textLabel:SetPoint("TOPLEFT", row, "TOPLEFT", 5, -56)
        textLabel:SetText("Text")
        local textEdit = CreateDarkEditBox(row, 10)
        textEdit:SetMaxBytes(C.MAX_PHRASE_FIELD_BYTES)
        textEdit:SetPoint("LEFT", textLabel, "LEFT", 50, 0)
        textEdit:SetPoint("RIGHT", row, "RIGHT", -5, 0)
        textEdit:SetScript("OnTextChanged", function(self, userInput)
            if updating or not userInput or not row._index then return end
            local phrase = ECB.workingCopy.phrases[row._index]
            if not phrase then return end
            PersistPhraseField(row._index, phrase, "text", self:GetText())
            UpdateSendLabel(row, phrase)
        end)
        row._textEdit = textEdit

        local tooltipLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        tooltipLabel:SetPoint("TOPLEFT", row, "TOPLEFT", 5, -83)
        tooltipLabel:SetText("Tooltip")
        local tooltipEdit = CreateDarkEditBox(row, 10)
        tooltipEdit:SetMaxBytes(C.MAX_PHRASE_FIELD_BYTES)
        tooltipEdit:SetPoint("LEFT", tooltipLabel, "LEFT", 50, 0)
        tooltipEdit:SetPoint("RIGHT", row, "RIGHT", -5, 0)
        tooltipEdit:SetScript("OnTextChanged", function(self, userInput)
            if updating or not userInput or not row._index then return end
            local phrase = ECB.workingCopy.phrases[row._index]
            if not phrase then return end
            PersistPhraseField(row._index, phrase, "tooltip", self:GetText())
        end)
        row._tooltipEdit = tooltipEdit

        local sendCheck = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        sendCheck:SetSize(20, 20)
        sendCheck:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -105)
        local sendLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sendLabel:SetPoint("LEFT", sendCheck, "RIGHT", 2, 0)
        sendLabel:SetText("Send on click")
        row._sendLabel = sendLabel
        sendCheck:SetHitRectInsets(0, -(sendLabel:GetStringWidth() + 4), 0, 0)
        sendCheck:SetScript("OnClick", function(self)
            local phrase = row._index and ECB.workingCopy.phrases[row._index]
            if not phrase then return end
            local enabled = self:GetChecked() == true
            if enabled then
                local action, err = ECB:GetPhraseSendAction(phrase.text)
                if not action then
                    self:SetChecked(false)
                    print("|cff00ff00Easy Chat Channel Buttons:|r " .. err)
                    return
                end
            end
            phrase.sendOnClick = enabled
            UpdateSendLabel(row, phrase)
            PersistPhraseChanges()
        end)
        row._sendCheck = sendCheck

        rows[index] = row
        return row
    end

    Refresh = function()
        local phrases = type(ECB.workingCopy.phrases) == "table"
            and ECB.workingCopy.phrases or {}
        ECB.workingCopy.phrases = phrases
        updating = true
        for i, row in ipairs(rows) do row:Hide() end
        for i, phrase in ipairs(phrases) do
            if type(phrase) ~= "table" then
                phrase = {
                    text = tostring(phrase or ""),
                    tooltip = "",
                    preferredChannel = C.DEFAULT_PHRASE_CHANNEL,
                    color = ECB:CopyTable(C.PHRASE_COLORS[1]),
                }
                phrases[i] = phrase
            end
            local row = rows[i] or CreateRow(i)
            row._index = i
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -((i - 1) * ROW_STEP))
            row:SetPoint("TOPRIGHT", child, "TOPRIGHT", -4, -((i - 1) * ROW_STEP))
            row._numberLabel:SetText((i > C.MAX_PHRASES and "Off bar " or "Phrase ") .. i)
            SetMoveButtonEnabled(row._moveUpButton, i > 1)
            SetMoveButtonEnabled(row._moveDownButton, i < #phrases)
            row._channelSelector:SetOption(
                C.GetPhraseChannelOption(phrase.preferredChannel))
            row._textEdit:SetText(type(phrase.text) == "string" and phrase.text or "")
            row._tooltipEdit:SetText(type(phrase.tooltip) == "string" and phrase.tooltip or "")
            row._sendCheck:SetChecked(phrase.sendOnClick == true)
            UpdateSendLabel(row, phrase)
            local r, g, b = C.GetPhraseColor(phrase)
            row._colorTex:SetColorTexture(r, g, b, 1)
            row:Show()
        end
        child:SetHeight(math.max(30, #phrases * ROW_STEP))
        if #phrases == 0 then emptyText:Show() else emptyText:Hide() end
        if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
        local maxScroll = scroll:GetVerticalScrollRange()
        if scroll:GetVerticalScroll() > maxScroll then
            scroll:SetVerticalScroll(maxScroll)
        end
        updating = false
    end

    return scroll, Refresh, function() channelMenu:Hide() end
end

local function CreateMovableDialog(name, width, height, offsetY)
    local dialog = CreateFrame("Frame", name, UIParent)
    dialog:SetSize(width, height)
    dialog:SetPoint("CENTER", UIParent, "CENTER", 0, offsetY)
    dialog:SetFrameStrata("DIALOG")
    dialog:SetFrameLevel(200)
    dialog:SetClampedToScreen(true)
    dialog:SetMovable(true)
    dialog:EnableMouse(true)
    dialog:RegisterForDrag("LeftButton")
    dialog:SetScript("OnDragStart", function(self) self:StartMoving() end)
    dialog:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    dialog:Hide()
    RegisterEscapeWindow(dialog)
    return dialog
end

-------------------------------------------------------------------------------
-- Prepared phrase transfer dialog
-- A single reusable modal serves both export and import.  Export text is
-- selected automatically; import validates before showing a destructive
-- replacement confirmation.
-------------------------------------------------------------------------------
local function CreatePhraseTransferDialog()
    if ECB._phraseTransferDialog then return ECB._phraseTransferDialog end

    local dialog = CreateMovableDialog("EasyChatChannelButtonsPhraseTransferDialog", 520, 340, 40)

    local border = dialog:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.32, 0.32, 0.38, 1)
    local body = dialog:CreateTexture(nil, "BACKGROUND", nil, 1)
    body:SetPoint("TOPLEFT", dialog, "TOPLEFT", 1, -1)
    body:SetPoint("BOTTOMRIGHT", dialog, "BOTTOMRIGHT", -1, 1)
    body:SetColorTexture(0.055, 0.055, 0.07, 0.99)

    local title = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", dialog, "TOPLEFT", 18, -17)
    dialog._title = title

    CreateTopCloseButton(dialog)

    local instruction = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    instruction:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    instruction:SetPoint("RIGHT", dialog, "RIGHT", -18, 0)
    instruction:SetJustifyH("LEFT")
    dialog._instruction = instruction

    local editScroll = CreateFrame(
        "ScrollFrame", nil, dialog, "UIPanelScrollFrameTemplate")
    editScroll:SetPoint("TOPLEFT", dialog, "TOPLEFT", 18, -70)
    editScroll:SetPoint("BOTTOMRIGHT", dialog, "BOTTOMRIGHT", -32, 66)

    local edit = CreateFrame("EditBox", nil, editScroll)
    edit:SetSize(1, 1)
    edit:SetAutoFocus(false)
    edit:SetMultiLine(true)
    edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    edit:SetJustifyH("LEFT")
    edit:SetJustifyV("TOP")
    edit:SetTextInsets(8, 8, 8, 8)
    editScroll:SetScrollChild(edit)

    local measure = dialog:CreateFontString(nil, "OVERLAY")
    measure:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    measure:SetAlpha(0)
    measure:SetWordWrap(true)
    if measure.SetNonSpaceWrap then measure:SetNonSpaceWrap(true) end

    local function UpdateTransferEditLayout()
        local width = math.max(1, editScroll:GetWidth() - 4)
        edit:SetWidth(width)
        measure:SetWidth(math.max(1, width - 16))
        measure:SetText(edit:GetText() or "")
        edit:SetHeight(math.max(editScroll:GetHeight(), measure:GetStringHeight() + 20))
        if editScroll.UpdateScrollChildRect then editScroll:UpdateScrollChildRect() end
    end

    editScroll:HookScript("OnSizeChanged", UpdateTransferEditLayout)
    edit:SetScript("OnTextChanged", UpdateTransferEditLayout)
    edit:SetScript("OnCursorChanged", function(_, _, y, _, height)
        local cursorTop = math.max(0, -(y or 0))
        local cursorBottom = cursorTop + (height or 0)
        local scrollTop = editScroll:GetVerticalScroll()
        local scrollBottom = scrollTop + editScroll:GetHeight()
        if cursorTop < scrollTop then
            editScroll:SetVerticalScroll(cursorTop)
        elseif cursorBottom > scrollBottom then
            editScroll:SetVerticalScroll(cursorBottom - editScroll:GetHeight())
        end
    end)
    edit:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        dialog:Hide()
    end)
    edit:SetScript("OnKeyDown", function(self, key)
        if key == "A" and IsControlKeyDown and IsControlKeyDown() then
            self:HighlightText()
        end
    end)
    dialog._edit = edit
    dialog._editScroll = editScroll

    local editBorder = dialog:CreateTexture(nil, "ARTWORK")
    editBorder:SetPoint("TOPLEFT", editScroll, "TOPLEFT", -1, 1)
    editBorder:SetPoint("BOTTOMRIGHT", editScroll, "BOTTOMRIGHT", 1, -1)
    editBorder:SetColorTexture(0.30, 0.30, 0.35, 0.95)
    local editBody = dialog:CreateTexture(nil, "ARTWORK", nil, 1)
    editBody:SetAllPoints(editScroll)
    editBody:SetColorTexture(0.025, 0.025, 0.035, 1)

    local status = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("BOTTOMLEFT", dialog, "BOTTOMLEFT", 18, 45)
    status:SetPoint("RIGHT", dialog, "RIGHT", -18, 0)
    status:SetJustifyH("LEFT")
    dialog._status = status

    local closeButton = CreateDarkButton(dialog, 80, 24, "Close")
    closeButton:SetPoint("BOTTOMRIGHT", dialog, "BOTTOMRIGHT", -16, 14)
    closeButton:SetScript("OnClick", function() dialog:Hide() end)

    local importButton = CreateDarkButton(dialog, 90, 24, "Import")
    importButton:SetPoint("RIGHT", closeButton, "LEFT", -8, 0)
    dialog._importButton = importButton

    local nextBatch = CreateDarkButton(dialog, 100, 24, "Next group")
    nextBatch:SetPoint("RIGHT", closeButton, "LEFT", -8, 0)
    nextBatch:Hide()
    dialog._nextBatch = nextBatch

    dialog:SetScript("OnHide", function()
        edit:ClearFocus()
        status:SetText("")
        dialog._review = nil
        nextBatch:SetScript("OnClick", nil)
        nextBatch:Hide()
    end)

    local function ShowImportInput(text)
        dialog._review = nil
        dialog._instruction:SetText("Paste an Easy Chat Channel Buttons phrase export, then click Import.")
        importButton._label:SetText("Import")
        edit:SetText(text)
        editScroll:SetVerticalScroll(0)
    end
    dialog._showImportInput = ShowImportInput

    importButton:SetScript("OnClick", function()
        local review = dialog._review
        local transfer
        if review then
            if edit:GetText() ~= review.text then
                ShowImportInput(review.source)
                status:SetText("Preview changed. Review the original import again.")
                return
            end
            transfer = review.transfer
        else
            local source = edit:GetText()
            local err
            transfer, err = ECB:DeserializePhrases(source)
            if not transfer then
                status:SetText("|cffff5050" .. (err or "Invalid phrase export.") .. "|r")
                return
            end
            local lines = {}
            for i, phrase in ipairs(transfer.phrases) do
                if phrase.sendOnClick then
                    local action = ECB:GetPhraseSendAction(phrase.text)
                    local literal = phrase.text:gsub("|", "||")
                    lines[#lines + 1] = string.format("%d. %s (%s)\n%s",
                        i, action, phrase.preferredChannel, literal)
                end
            end
            if #lines > 0 then
                local text = table.concat(lines, "\n\n")
                dialog._review = { source = source, transfer = transfer, text = text }
                dialog._instruction:SetText("Review these Send on click actions. Only import commands you trust.")
                importButton._label:SetText("Continue")
                status:SetText("Slash commands can choose their own destination.")
                edit:ClearFocus()
                edit:SetText(text)
                edit:SetCursorPosition(0)
                editScroll:SetVerticalScroll(0)
                return
            end
        end

        status:SetText("")
        local behaviorNotice = transfer.version >= 2
            and "\n\nThis will also replace the When Chat Has Text setting." or ""
        if review then
            behaviorNotice = behaviorNotice
                .. "\n\nSome phrases have Send on click enabled."
        end
        local popup = StaticPopup_Show(
            "ECB_CONFIRM_PHRASE_IMPORT", tostring(#transfer.phrases),
            behaviorNotice, {
            transfer = transfer,
            dialog = dialog,
        })
        if popup then
            -- Keep the confirmation above this high-level modal on every UI
            -- scale.  Cancelling the popup restores the import window.
            dialog:Hide()
            if review then ShowImportInput(review.source) end
        else
            status:SetText("|cffff5050Unable to open the confirmation dialog.|r")
        end
    end)

    ECB._phraseTransferDialog = dialog
    return dialog
end

StaticPopupDialogs["ECB_CONFIRM_PHRASE_IMPORT"] = {
    text = "Are you sure you want to import %s prepared phrases?\n\nThis will replace the current phrase list.%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, data)
        local transfer = data and data.transfer
        if not transfer or type(transfer.phrases) ~= "table" then return end
        ECB.workingCopy.phrases = ECB:CopyTable(transfer.phrases)
        -- Confirmation makes the import an explicit committed action.  Keep
        -- it even if the legacy Interface Options panel later fires Cancel;
        -- unrelated settings still restore from their original snapshot.
        ECB.savedBeforeEdit.phrases = ECB:CopyTable(transfer.phrases)
        if transfer.version >= 2 and transfer.phraseDraftBehavior then
            local behavior = ECB:NormalizePhraseDraftBehavior(
                transfer.phraseDraftBehavior)
            ECB.workingCopy.phraseDraftBehavior = behavior
            ECB.savedBeforeEdit.phraseDraftBehavior = behavior
            ECB_DB.phraseDraftBehavior = behavior
        end
        PersistPhraseChanges()
        if ECB._blizzPanel and ECB._blizzPanel._refreshPhrases then
            ECB._blizzPanel._refreshPhrases()
        end
        if ECB._blizzPanel and ECB._blizzPanel._phraseDraftBehaviorSelector then
            ECB._blizzPanel._phraseDraftBehaviorSelector:SetOption(
                ECB:GetPhraseDraftBehaviorOption(
                    ECB.workingCopy.phraseDraftBehavior))
        end
        if data.dialog then data.dialog:Hide() end
        print("|cff00ff00Easy Chat Channel Buttons:|r Imported "
            .. #transfer.phrases .. " prepared phrases.")
    end,
    OnCancel = function(_, data)
        if data and data.dialog then
            data.dialog:Show()
            data.dialog:Raise()
            data.dialog._edit:SetFocus()
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

function ECB:ShowPhraseExportDialog()
    local phrases = type(self.workingCopy.phrases) == "table"
        and self.workingCopy.phrases or self.db.phrases
    local behavior = self.workingCopy.phraseDraftBehavior or self.db.phraseDraftBehavior
    local dialog = CreatePhraseTransferDialog()
    dialog._review = nil
    dialog._importButton:Hide()
    local groups = math.max(1, math.ceil(#phrases / C.MAX_PHRASES))
    local group = 0
    local function ShowNextGroup()
        group = group % groups + 1
        local batch = {}
        for i = (group - 1) * C.MAX_PHRASES + 1, math.min(group * C.MAX_PHRASES, #phrases) do
            batch[#batch + 1] = phrases[i]
        end
        local data, err = self:SerializePhrases(batch, behavior)
        local suffix = groups > 1 and (" (" .. group .. "/" .. groups .. ")") or ""
        dialog._title:SetText("Export Prepared Phrases" .. suffix)
        dialog._instruction:SetText(groups > 1
            and "Copy each group separately. Importing one group replaces your list."
            or "Press Ctrl+C to copy the selected export text.")
        dialog._status:SetText(err or "")
        dialog._edit:SetText(data or "")
        dialog._editScroll:SetVerticalScroll(0)
        dialog._edit:SetFocus()
        dialog._edit:HighlightText()
    end
    dialog._nextBatch:SetShown(groups > 1)
    dialog._nextBatch:SetScript("OnClick", ShowNextGroup)
    dialog:Show()
    dialog:Raise()
    ShowNextGroup()
end

function ECB:ShowPhraseImportDialog()
    local dialog = CreatePhraseTransferDialog()
    dialog._nextBatch:Hide()
    dialog._title:SetText("Import Prepared Phrases")
    dialog._status:SetText("")
    dialog._importButton:Show()
    dialog._showImportInput("")
    dialog:Show()
    dialog:Raise()
    dialog._edit:SetFocus()
end

-------------------------------------------------------------------------------
-- Custom channel manager
-------------------------------------------------------------------------------
local function CreateCustomChannelManager()
    if ECB._customChannelManager then return ECB._customChannelManager end

    local manager = CreateMovableDialog("EasyChatChannelButtonsCustomChannelManager", 640, 520, 20)

    local border = manager:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.30, 0.30, 0.35, 0.98)
    local body = manager:CreateTexture(nil, "BACKGROUND", nil, 1)
    body:SetPoint("TOPLEFT", manager, "TOPLEFT", 1, -1)
    body:SetPoint("BOTTOMRIGHT", manager, "BOTTOMRIGHT", -1, 1)
    body:SetColorTexture(0.055, 0.055, 0.075, 0.99)

    local title = manager:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", manager, "TOPLEFT", 16, -16)
    title:SetText("Custom Channels")

    local subtitle = manager:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
    subtitle:SetText("Favorite numbered text channels. The addon does not join or leave channels.")

    CreateTopCloseButton(manager)

    local inputLabel = manager:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    inputLabel:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -14)
    inputLabel:SetText("Channel name or active /N")

    local input = CreateDarkEditBox(manager, 430)
    input:SetPoint("TOPLEFT", inputLabel, "BOTTOMLEFT", 0, -6)
    input:SetMaxLetters(255)

    local addManualButton = CreateDarkButton(manager, 92, 22, "Add Channel")
    addManualButton:SetPoint("LEFT", input, "RIGHT", 8, 0)

    local status = manager:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", input, "BOTTOMLEFT", 0, -5)
    status:SetPoint("RIGHT", manager, "RIGHT", -16, 0)
    status:SetJustifyH("LEFT")
    status:SetText("")
    manager._status = status

    local favoritesHeader = manager:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    favoritesHeader:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -16)
    favoritesHeader:SetText("Favorites")

    local availableHeader = manager:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    availableHeader:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 310, -16)
    availableHeader:SetText("Available in This Location")

    local function CreateList(left, right, header)
        local scroll = CreateFrame("ScrollFrame", nil, manager, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -8)
        scroll:SetPoint("BOTTOMRIGHT", manager, "BOTTOMLEFT", right, 48)
        local child = CreateFrame("Frame", nil, scroll)
        child:SetSize(math.max(1, right - left - 28), 1)
        scroll:SetScrollChild(child)
        return scroll, child
    end

    local favoritesScroll, favoritesChild = CreateList(16, 302, favoritesHeader)
    local availableScroll, availableChild = CreateList(326, 612, availableHeader)
    local favoriteRows, availableRows = {}, {}

    local favoritesEmpty = favoritesChild:CreateFontString(
        nil, "OVERLAY", "GameFontDisableSmall")
    favoritesEmpty:SetPoint("TOPLEFT", favoritesChild, "TOPLEFT", 6, -8)
    favoritesEmpty:SetPoint("RIGHT", favoritesChild, "RIGHT", -8, 0)
    favoritesEmpty:SetJustifyH("LEFT")
    favoritesEmpty:SetText("No favorite channels yet.")

    local availableEmpty = availableChild:CreateFontString(
        nil, "OVERLAY", "GameFontDisableSmall")
    availableEmpty:SetPoint("TOPLEFT", availableChild, "TOPLEFT", 6, -8)
    availableEmpty:SetPoint("RIGHT", availableChild, "RIGHT", -8, 0)
    availableEmpty:SetJustifyH("LEFT")

    local function CreateChannelRow(parent, index, height)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(258, height)
        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.10, 0.10, 0.12, index % 2 == 0 and 0.55 or 0.35)

        local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        name:SetJustifyH("LEFT")
        name:SetWordWrap(false)
        row._name = name
        return row
    end

    local function CreateFavoriteRow(index)
        local row = CreateChannelRow(favoritesChild, index, 38)
        row._name:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -5)
        row._name:SetPoint("RIGHT", row, "RIGHT", -70, 0)

        local rowStatus = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rowStatus:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 5)
        rowStatus:SetPoint("RIGHT", row, "RIGHT", -70, 0)
        rowStatus:SetJustifyH("LEFT")
        row._status = rowStatus

        local remove = CreateDarkButton(row, 60, 20, "Remove")
        remove:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        remove:SetScript("OnClick", function()
            if not row._index then return end
            local favorites = ECB:CopyTable(ECB.workingCopy.customChannels or {})
            table.remove(favorites, row._index)
            ECB:SetCustomChannelFavorites(favorites)
            status:SetText("|cff55dd77Channel removed.|r")
        end)
        favoriteRows[index] = row
        return row
    end

    local function HasFavorite(favorites, candidate)
        local candidateIdentity = ECB:GetCustomChannelIdentity(candidate)
        local candidateName = string.lower(strtrim(candidate.name or ""))
        for _, favorite in ipairs(favorites) do
            if ECB:GetCustomChannelIdentity(favorite) == candidateIdentity then return true end
            if not favorite.zoneChannelID and
                string.lower(strtrim(favorite.name or "")) == candidateName then return true end
        end
        return false
    end

    local function AddFavorite(channel)
        local favorite = ECB:BuildCustomChannelFavorite(channel)
        if not favorite then return false end
        local favorites = ECB:NormalizeCustomChannelFavorites(ECB.workingCopy.customChannels)
        if HasFavorite(favorites, favorite) then
            status:SetText("|cffffcc00That channel is already a favorite.|r")
            return false
        end
        favorites[#favorites + 1] = favorite
        ECB:SetCustomChannelFavorites(favorites)
        status:SetText("|cff55dd77Channel added.|r")
        return true
    end

    local function CreateAvailableRow(index)
        local row = CreateChannelRow(availableChild, index, 34)
        row._name:SetPoint("LEFT", row, "LEFT", 6, 0)
        row._name:SetPoint("RIGHT", row, "RIGHT", -58, 0)

        local add = CreateDarkButton(row, 48, 20, "Add")
        add:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        add:SetScript("OnClick", function() AddFavorite(row._channel) end)
        availableRows[index] = row
        return row
    end

    local function Refresh()
        local favorites = ECB:NormalizeCustomChannelFavorites(ECB.workingCopy.customChannels)
        ECB.workingCopy.customChannels = favorites

        for _, row in ipairs(favoriteRows) do row:Hide() end
        for i, favorite in ipairs(favorites) do
            local row = favoriteRows[i] or CreateFavoriteRow(i)
            local channel = ECB:ResolveCustomChannel(favorite)
            row._index = i
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", favoritesChild, "TOPLEFT", 0, -((i - 1) * 40))
            row._name:SetText(channel and channel.name or favorite.name)
            if channel then
                row._status:SetText("|cff55dd77Active (/" .. channel.localID .. ")|r")
            else
                row._status:SetText("|cff888888Unavailable|r")
            end
            row:Show()
        end
        if #favorites == 0 then favoritesEmpty:Show() else favoritesEmpty:Hide() end
        favoritesChild:SetHeight(math.max(30, #favorites * 40))
        if favoritesScroll.UpdateScrollChildRect then favoritesScroll:UpdateScrollChildRect() end

        for _, row in ipairs(availableRows) do row:Hide() end
        local available = {}
        for _, channel in ipairs(ECB.activeCustomChannels or {}) do
            if not HasFavorite(favorites, channel) then
                available[#available + 1] = channel
            end
        end
        for i, channel in ipairs(available) do
            local row = availableRows[i] or CreateAvailableRow(i)
            row._channel = channel
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", availableChild, "TOPLEFT", 0, -((i - 1) * 36))
            row._name:SetText(channel.name .. "  |cff888888/" .. channel.localID .. "|r")
            row:Show()
        end
        if #available == 0 then
            if #(ECB.activeCustomChannels or {}) == 0 then
                availableEmpty:SetText("No available numbered channels in this location.")
            else
                availableEmpty:SetText("All available channels are already favorites.")
            end
            availableEmpty:Show()
        else
            availableEmpty:Hide()
        end
        availableChild:SetHeight(math.max(30, #available * 36))
        if availableScroll.UpdateScrollChildRect then availableScroll:UpdateScrollChildRect() end
    end

    addManualButton:SetScript("OnClick", function()
        local raw = strtrim(input:GetText() or "")
        if raw == "" then
            status:SetText("|cffff5050Enter a channel name or an active /N.|r")
            return
        end

        local channel = ECB:ResolveCustomChannel(raw)
        local numeric = string.match(raw, "^/?%d+$")
        if numeric and not channel then
            status:SetText("|cffff5050That numbered channel is not active.|r")
            return
        end

        if AddFavorite(channel or { name = raw }) then
            input:SetText("")
            input:ClearFocus()
        end
    end)
    input:SetScript("OnEnterPressed", function()
        addManualButton:Click()
    end)
    input:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        manager:Hide()
    end)

    local bottomCloseButton = CreateDarkButton(manager, 80, 24, "Close")
    bottomCloseButton:SetPoint("BOTTOMRIGHT", manager, "BOTTOMRIGHT", -16, 14)
    bottomCloseButton:SetScript("OnClick", function() manager:Hide() end)

    ECB._refreshCustomChannelManager = Refresh
    manager:SetScript("OnShow", function()
        status:SetText("")
        ECB:RefreshCustomChannels(true)
        Refresh()
    end)
    manager:SetScript("OnHide", function()
        input:ClearFocus()
        status:SetText("")
    end)

    ECB._customChannelManager = manager
    return manager
end

function ECB:RefreshCustomChannelManager()
    local manager = self._customChannelManager
    if manager and manager:IsShown() and self._refreshCustomChannelManager then
        self._refreshCustomChannelManager()
    end
end

function ECB:ShowCustomChannelManager()
    local manager = CreateCustomChannelManager()
    manager:Show()
    manager:Raise()
end

-- Keep live controls and saved values in sync even when Settings closes
-- without calling panel.okay. Programmatic slider updates only set the label.
local function SaveControlValue(control, value)
    if updating then return end
    local key = control._settingKey
    ECB.workingCopy[key] = value
    ECB_DB[key] = value
    ECB:ApplySettings(ECB.workingCopy)
end

local function OnSliderChanged(self, rawValue)
    local value = floor(rawValue + 0.5)
    self._valueLabel:SetText(tostring(value))
    SaveControlValue(self, value)
end

local function OnCheckChanged(self)
    SaveControlValue(self, self:GetChecked() and true or false)
end

-- Copy only settings keys. Preserve position, migration flags and minimap data.
local function SaveSettings(settings)
    for key, value in pairs(settings) do
        ECB_DB[key] = type(value) == "table" and ECB:CopyTable(value) or value
    end
end

-------------------------------------------------------------------------------
-- CommitWorkingCopy (module-private)
-- Persists ECB.workingCopy to ECB_DB and ECB.db, then applies the committed
-- settings visually.  Called on OK / panel.okay.
-------------------------------------------------------------------------------
local function CommitWorkingCopy()
    SaveSettings(ECB.workingCopy)
    ECB.db = ECB:CopyTable(ECB.workingCopy)
    -- Re-apply from the now-committed ECB.db so the visual state is always in
    -- sync with persisted values, even if live preview was never triggered.
    ECB:ApplySettings(ECB.db)
    ECB:RefreshCustomChannelManager()
end

-------------------------------------------------------------------------------
-- CancelEditing (module-private)
-- Restores the pre-open snapshot and reapplies it live.  Called on Cancel / X.
-------------------------------------------------------------------------------
local function CancelEditing()
    ECB.workingCopy = ECB:CopyTable(ECB.savedBeforeEdit)
    ECB:ApplySettings(ECB.savedBeforeEdit)
    -- Restore ECB_DB to the pre-open snapshot so that any changes written
    -- by the auto-save handlers above are rolled back on Cancel.
    SaveSettings(ECB.savedBeforeEdit)
    ECB:RefreshCustomChannelManager()
end

-------------------------------------------------------------------------------
-- ECB:CreateBlizzardConfig
-- Builds and registers the Blizzard Interface Options canvas panel.
-- The panel frame itself is a Blizzard canvas (required for Settings API
-- registration).  All controls inside it use the same dark flat styling as
-- the ElvUI standalone frame.
-- Called once; subsequent calls return the cached panel.
-------------------------------------------------------------------------------
function ECB:CreateBlizzardConfig()
    if self._blizzPanel then return self._blizzPanel end

    local panel = CreateFrame("Frame")
    -- The canvas starts visible before Settings attaches it. Let Settings
    -- trigger the first OnShow when the player opens the category.
    panel:Hide()
    panel.name  = C.ADDON_DISPLAY

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(C.ADDON_DISPLAY)

    local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    subtitle:SetText("Configure the button bar and shortcuts.")

    local appearanceHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    appearanceHeader:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -12)
    appearanceHeader:SetText("Appearance")

    local sizeSlider = CreateLabeledSlider(
        panel, C.SLIDER.bubbleSize, appearanceHeader, -10, 220)
    local spacingSlider = CreateLabeledSlider(
        panel, C.SLIDER.bubbleSpacing, sizeSlider, -20, 220)
    local groupGapSlider = CreateLabeledSlider(
        panel, C.SLIDER.phraseGroupSpacing, spacingSlider, -20, 220)

    sizeSlider._settingKey = "bubbleSize"
    spacingSlider._settingKey = "bubbleSpacing"
    groupGapSlider._settingKey = "phraseGroupSpacing"
    sizeSlider:SetScript("OnValueChanged", OnSliderChanged)
    spacingSlider:SetScript("OnValueChanged", OnSliderChanged)
    groupGapSlider:SetScript("OnValueChanged", OnSliderChanged)

    local groupOrderSelector
    groupOrderSelector = CreateGroupOrderSelector(panel, groupGapSlider, -18, function(value)
        if updating then return end
        local groupOrder = ECB:NormalizeGroupOrder(
            value, ECB.workingCopy.phrasePosition)
        local phrasePosition = ECB:GetLegacyPhrasePosition(groupOrder)
        ECB.workingCopy.groupOrder = groupOrder
        ECB.workingCopy.phrasePosition = phrasePosition
        ECB_DB.groupOrder = groupOrder
        ECB_DB.phrasePosition = phrasePosition
        groupOrderSelector:SetGroupOrder(groupOrder, phrasePosition)
        ECB:ApplySettings(ECB.workingCopy)
    end)

    local verticalCheck = CreateLabeledCheckbox(panel, "Vertical layout", groupOrderSelector, -8)
    verticalCheck._settingKey = "vertical"
    verticalCheck:SetScript("OnClick", OnCheckChanged)

    local floatButtonsCheck = CreateLabeledCheckbox(panel, "Float button", verticalCheck, 0)
    floatButtonsCheck:ClearAllPoints()
    floatButtonsCheck:SetPoint("LEFT", verticalCheck, "LEFT", 140, 0)
    floatButtonsCheck._settingKey = "floatButtons"
    floatButtonsCheck:SetScript("OnClick", OnCheckChanged)

    local accessibilityHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    accessibilityHeader:SetPoint("TOPLEFT", verticalCheck, "BOTTOMLEFT", 0, -6)
    accessibilityHeader:SetText("Accessibility")

    local showLabelsCheck = CreateLabeledCheckbox(
        panel, "Show button labels", accessibilityHeader, -1)
    showLabelsCheck._settingKey = "showButtonLabels"
    showLabelsCheck:SetScript("OnClick", OnCheckChanged)

    local comfortableTargetsCheck = CreateLabeledCheckbox(
        panel, "Comfortable click targets", showLabelsCheck, 0)
    comfortableTargetsCheck._settingKey = "comfortableClickTargets"
    comfortableTargetsCheck:SetScript("OnClick", OnCheckChanged)

    -- Prepared phrases are edited in a dedicated scrollable column so the
    -- existing channel controls remain compact and easy to scan.
    local phraseHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    phraseHeader:SetPoint("TOPLEFT", panel, "TOPLEFT", 285, -54)
    phraseHeader:SetText("Prepared Phrases")

    local addPhraseButton = CreateDarkButton(panel, 90, 22, "Add Phrase")
    addPhraseButton:SetPoint("TOPLEFT", phraseHeader, "BOTTOMLEFT", 0, -10)

    local draftBehaviorLabel = panel:CreateFontString(
        nil, "OVERLAY", "GameFontNormal")
    draftBehaviorLabel:SetPoint("TOPLEFT", addPhraseButton, "BOTTOMLEFT", 0, -8)
    draftBehaviorLabel:SetText("When Chat Has Text")

    local draftBehaviorSelector = CreateDarkSelectorButton(panel, 220, 22)
    draftBehaviorSelector:SetPoint(
        "TOPLEFT", draftBehaviorLabel, "BOTTOMLEFT", 0, -5)
    local draftBehaviorMenu = CreateDarkOptionMenu(
        "EasyChatChannelButtonsPhraseDraftBehaviorDropdown", 220,
        ECB.PHRASE_DRAFT_BEHAVIOR_OPTIONS)
    draftBehaviorSelector:SetScript("OnClick", function()
        local selected = ECB:NormalizePhraseDraftBehavior(
            ECB.workingCopy.phraseDraftBehavior)
        draftBehaviorMenu:Open(draftBehaviorSelector, selected, function(value)
            local behavior = ECB:NormalizePhraseDraftBehavior(value)
            ECB.workingCopy.phraseDraftBehavior = behavior
            ECB_DB.phraseDraftBehavior = behavior
            draftBehaviorSelector:SetOption(
                ECB:GetPhraseDraftBehaviorOption(behavior))
            ECB:ApplySettings(ECB.workingCopy)
        end)
    end)
    draftBehaviorSelector:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("When Chat Has Text", 1, 1, 1)
        GameTooltip:AddLine(
            "Choose whether a phrase switches an existing non-empty draft to its preferred channel, keeps the current channel, or is not inserted.",
            0.75, 0.75, 0.75, true)
        GameTooltip:Show()
    end)
    draftBehaviorSelector:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local exportPhrasesButton = CreateDarkButton(panel, 110, 22, "Export Phrases")
    exportPhrasesButton:SetPoint(
        "TOPLEFT", draftBehaviorSelector, "BOTTOMLEFT", 0, -7)
    exportPhrasesButton:SetScript("OnClick", function()
        ECB:ShowPhraseExportDialog()
    end)

    local importPhrasesButton = CreateDarkButton(panel, 110, 22, "Import Phrases")
    importPhrasesButton:SetPoint("LEFT", exportPhrasesButton, "RIGHT", 8, 0)
    importPhrasesButton:SetScript("OnClick", function()
        ECB:ShowPhraseImportDialog()
    end)

    local phraseScroll, refreshPhrases, closePhraseChannelMenu =
        CreatePhraseEditor(panel, exportPhrasesButton)
    addPhraseButton:SetScript("OnClick", function()
        if type(ECB.workingCopy.phrases) ~= "table" then
            ECB.workingCopy.phrases = {}
        end
        if not CanAddPhrase() then return end
        local nextIndex = #ECB.workingCopy.phrases + 1
        local preset = C.PHRASE_COLORS[((nextIndex - 1) % #C.PHRASE_COLORS) + 1]
        table.insert(ECB.workingCopy.phrases, {
            text = "",
            tooltip = "",
            preferredChannel = C.DEFAULT_PHRASE_CHANNEL,
            color = { r = preset.r, g = preset.g, b = preset.b },
        })
        PersistPhraseChanges()
        refreshPhrases()
        if phraseScroll.UpdateScrollChildRect then phraseScroll:UpdateScrollChildRect() end
        phraseScroll:SetVerticalScroll(phraseScroll:GetVerticalScrollRange())
    end)

    -- Positive visibility controls remain backed by the existing
    -- hiddenChannels SavedVariables table.  Two semantic columns keep the
    -- panel compact: local/social chats on the left, group chats on the right.
    local builtInHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    builtInHeader:SetPoint("TOPLEFT", comfortableTargetsCheck, "BOTTOMLEFT", 0, -6)
    builtInHeader:SetText("Built-in Buttons")

    local channelCheckboxes = {}
    local columnAnchors = { builtInHeader, builtInHeader }
    for index, ch in ipairs(C.CHANNELS) do
        local column = index <= 5 and 1 or 2
        local firstInColumn = index == 1 or index == 6
        local cb = CreateLabeledCheckbox(
            panel, ch.tooltip, columnAnchors[column], 0)
        if firstInColumn and column == 2 then
            cb:ClearAllPoints()
            cb:SetPoint("TOPLEFT", builtInHeader, "BOTTOMLEFT", 126, 0)
        end

        local key = ch.key
        cb:SetScript("OnClick", function(self)
            if updating then return end
            if self:GetChecked() then
                ECB.workingCopy.hiddenChannels[key] = nil
                ECB_DB.hiddenChannels[key] = nil
            else
                ECB.workingCopy.hiddenChannels[key] = true
                ECB_DB.hiddenChannels[key] = true
            end
            ECB:ApplySettings(ECB.workingCopy)
        end)
        channelCheckboxes[key] = cb
        columnAnchors[column] = cb
    end

    local builtInBottomAnchor = columnAnchors[1]

    local function SyncControls()
        local settings = ECB.workingCopy
        updating = true
        sizeSlider:SetValue(settings.bubbleSize)
        spacingSlider:SetValue(settings.bubbleSpacing)
        groupGapSlider:SetValue(settings.phraseGroupSpacing)
        verticalCheck:SetChecked(settings.vertical)
        floatButtonsCheck:SetChecked(settings.floatButtons == true)
        showLabelsCheck:SetChecked(settings.showButtonLabels == true)
        comfortableTargetsCheck:SetChecked(
            settings.comfortableClickTargets == true)
        local hidden = settings.hiddenChannels or {}
        for key, cb in pairs(channelCheckboxes) do
            cb:SetChecked(not hidden[key])
        end
        groupOrderSelector:SetGroupOrder(
            settings.groupOrder, settings.phrasePosition)
        draftBehaviorSelector:SetOption(
            ECB:GetPhraseDraftBehaviorOption(
                settings.phraseDraftBehavior))
        updating = false
        refreshPhrases()
    end

    local function ApplyDefaults()
        -- Keep player-created lists and the minimap visibility toggle.
        local defaults = ECB:GetDefaults()
        defaults.phrases = ECB.workingCopy.phrases
        defaults.customChannels = ECB.workingCopy.customChannels
        defaults.barHidden = ECB.db.barHidden
        ECB.workingCopy = defaults
        SaveSettings(defaults)
        SyncControls()
        ECB:ApplySettings(defaults)
        ECB:RefreshCustomChannelManager()
    end

    local defaultsBtn = CreateDarkButton(panel, 90, 22, "Defaults")
    defaultsBtn:SetPoint("TOPLEFT", builtInBottomAnchor, "BOTTOMLEFT", 0, -6)
    defaultsBtn:SetScript("OnClick", ApplyDefaults)

    local lockBtn = CreateDarkButton(panel, 90, 22, "")
    lockBtn:SetPoint("LEFT", defaultsBtn, "RIGHT", 8, 0)

    local resetBtn = CreateDarkButton(panel, 110, 22, "Reset Position")
    -- Keep this action on its own row.  The phrase list occupies the right
    -- column and can otherwise overlap this wider button on narrow canvases.
    resetBtn:SetPoint("TOPLEFT", defaultsBtn, "BOTTOMLEFT", 0, -4)
    resetBtn:SetScript("OnClick", function()
        -- Clear persisted custom position and re-anchor to default above ChatFrame1Tab
        ECB_DB.x = nil
        ECB_DB.y = nil
        if ECB.mainFrame then
            ECB.mainFrame:ClearAllPoints()
            if ChatFrame1Tab then
                ECB.mainFrame:SetPoint("BOTTOMLEFT", ChatFrame1Tab, "TOPLEFT", 25, ECB.db.bubbleSpacing)
            else
                -- fallback to screen center if ChatFrame1Tab missing
                ECB.mainFrame:SetPoint("CENTER", UIParent, "CENTER")
            end
        end
        print("|cff00ff00Easy Chat Channel Buttons:|r Position reset to default.")
    end)

    local customChannelsBtn = CreateDarkButton(panel, 150, 22, "Manage Custom Channels")
    customChannelsBtn:SetPoint("LEFT", resetBtn, "RIGHT", 8, 0)
    customChannelsBtn:SetScript("OnClick", function()
        ECB:ShowCustomChannelManager()
    end)

    local function RefreshLockButton()
        local locked = (ECB_DB.locked ~= false)
        lockBtn._label:SetText(locked and "Unlock" or "Lock")
    end

    lockBtn:SetScript("OnClick", function()
        if ECB_DB.locked ~= false then
            ECB:UnlockFrame()
        else
            ECB:LockFrame()
        end
        RefreshLockButton()
    end)

    panel._sizeSlider        = sizeSlider
    panel._spacingSlider     = spacingSlider
    panel._groupGapSlider    = groupGapSlider
    panel._verticalCheck     = verticalCheck
    panel._floatButtonsCheck = floatButtonsCheck
    panel._showLabelsCheck   = showLabelsCheck
    panel._comfortableTargetsCheck = comfortableTargetsCheck
    panel._channelCheckboxes = channelCheckboxes
    -- Compatibility alias for code that may still use the original local
    -- control name.  The persisted key also intentionally remains unchanged.
    panel._phraseGapSlider   = groupGapSlider
    panel._groupOrderSelector = groupOrderSelector
    panel._phraseDraftBehaviorSelector = draftBehaviorSelector
    panel._refreshPhrases    = refreshPhrases
    panel._phraseScroll      = phraseScroll
    panel._customChannelsButton = customChannelsBtn

    -- OnShow: seed model and sync sliders under the updating guard.
    panel:SetScript("OnShow", function()
        ECB.savedBeforeEdit = ECB:CopyTable(ECB.db)
        ECB.workingCopy     = ECB:CopyTable(ECB.db)
        SyncControls()
        ECB:RefreshCustomChannelManager()
        RefreshLockButton()
    end)

    panel:SetScript("OnHide", function()
        if ECB._customChannelManager then ECB._customChannelManager:Hide() end
        groupOrderSelector:CloseMenu()
        draftBehaviorMenu:Hide()
        closePhraseChannelMenu()
    end)

    -- Blizzard panel lifecycle callbacks (called by the game, not by us).
    panel.okay    = CommitWorkingCopy
    panel.cancel  = CancelEditing
    panel.default = ApplyDefaults

    -- Register with the Retail / Midnight Settings API; fall back for older clients.
    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        panel._category = category
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end

    self._blizzPanel = panel
    return panel
end

-------------------------------------------------------------------------------
-- ECB:CreateConfigUI
-- Lazily creates the Blizzard config panel.
-- Safe to call multiple times; guarded by a cached reference.
-------------------------------------------------------------------------------
function ECB:CreateConfigUI()
    return self:CreateBlizzardConfig()
end

-------------------------------------------------------------------------------
-- ECB:InitializeConfig
-- Called once from Core.lua's OnLogin() after the database is ready.
-- Eagerly builds and registers the Blizzard options panel so it appears in
-- Interface > AddOns without the player needing to type /ecb first.
-------------------------------------------------------------------------------
function ECB:InitializeConfig()
    self:CreateConfigUI()
end

-------------------------------------------------------------------------------
-- ECB:OpenConfig
-- OnShow owns the edit snapshot and control initialization. Reopening an
-- already visible panel must preserve the original values for Cancel.
-------------------------------------------------------------------------------
function ECB:OpenConfig()
    if not self.mainFrame then return end
    local ui = self:CreateConfigUI()
    if ui:IsVisible() then return end

    -- Open Blizzard Interface Options to this addon's panel.
    -- Settings.OpenToCategory expects the numeric ID, not the category object.
    if ui._category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(ui._category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(ui)
    end
end
