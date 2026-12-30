local _, TooltipUtils = ...
local DEBUG = false
local lastInspectGUID = nil
local tooltips = {GameTooltip, ItemRefTooltip, WhatevahTooltip, ItemRefShoppingTooltip1, ItemRefShoppingTooltip2, ShoppingTooltip1, ShoppingTooltip2}
local invToSlot = {}
invToSlot["INVTYPE_AMMO"] = 0
invToSlot["INVTYPE_HEAD"] = 1
invToSlot["INVTYPE_NECK"] = 2
invToSlot["INVTYPE_SHOULDER"] = 3
invToSlot["INVTYPE_BODY"] = 4
invToSlot["INVTYPE_CHEST"] = 5
invToSlot["INVTYPE_ROBE"] = 5
invToSlot["INVTYPE_WAIST"] = 6
invToSlot["INVTYPE_LEGS"] = 7
invToSlot["INVTYPE_FEET"] = 8
invToSlot["INVTYPE_WRIST"] = 9
invToSlot["INVTYPE_HAND"] = 10
invToSlot["INVTYPE_FINGER"] = 11
invToSlot["INVTYPE_TRINKET"] = 13
invToSlot["INVTYPE_CLOAK"] = 15
invToSlot["INVTYPE_WEAPONMAINHAND"] = 16
invToSlot["INVTYPE_WEAPONOFFHAND"] = 16
invToSlot["INVTYPE_WEAPON"] = 16
invToSlot["INVTYPE_2HWEAPON"] = 16
invToSlot["INVTYPE_HOLDABLE"] = 17
invToSlot["INVTYPE_SHIELD"] = 17
invToSlot["INVTYPE_THROWN"] = 18
invToSlot["INVTYPE_RANGED"] = 18
invToSlot["INVTYPE_RANGEDRIGHT"] = 18
invToSlot["INVTYPE_RELIC"] = 18
invToSlot["INVTYPE_TABARD"] = 19
invToSlot["INVTYPE_NON_EQUIP_IGNORE"] = false
invToSlot["INVTYPE_BAG"] = false
invToSlot["INVTYPE_QUIVER"] = false
invToSlot["INVTYPE_PROFESSION_TOOL"] = false
invToSlot["INVTYPE_PROFESSION_GEAR"] = false
local missingOnce = {}
local queue = {}
local queueRunning = false
local rosterSyncToken = 0
local hasPartyPeer = false
local peerSentFullSync = false
local msgPrefix = "TOTUD4"
local lastInspect = 0
local function IsSendSuccess(result)
    if result == true then return true end
    if type(result) == "number" then
        local okCode = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or 0
        return result == okCode
    end

    return false
end

local function IsRetryableSendResult(result)
    if result == false then return true end
    if type(result) == "number" then
        local resEnum = Enum and Enum.SendAddonMessageResult
        if result == (resEnum and resEnum.AddonMessageThrottle or 3) then return true end
        if result == (resEnum and resEnum.ChannelThrottle or 8) then return true end
        if result == (resEnum and resEnum.AddOnMessageLockdown or 11) then return true end
    end

    return false
end

local function HasGroupPeers(category)
    if not IsInGroup then return false end
    if category ~= nil then
        if not IsInGroup(category) then return false end
        if GetNumGroupMembers then return (GetNumGroupMembers(category) or 0) > 1 end
        return true
    end

    if not IsInGroup() then return false end
    if GetNumGroupMembers then return (GetNumGroupMembers() or 0) > 1 end
    return true
end

function TooltipUtils:GetGroupChatType()
    if DEBUG then return "SAY" end
    if IsInRaid and IsInRaid() then return nil end
    if LE_PARTY_CATEGORY_INSTANCE and HasGroupPeers(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if LE_PARTY_CATEGORY_HOME then
        if HasGroupPeers(LE_PARTY_CATEGORY_HOME) then return "PARTY" end
        return nil
    end

    if HasGroupPeers(nil) then return "PARTY" end
    return nil
end

function TooltipUtils:CanSendToChannel(chatType)
    if chatType == nil then return false end
    if DEBUG and chatType == "SAY" then return true end
    if chatType == "PARTY" then
        if IsInRaid and IsInRaid() then return false end
        if LE_PARTY_CATEGORY_HOME then return HasGroupPeers(LE_PARTY_CATEGORY_HOME) end
        return HasGroupPeers(nil)
    elseif chatType == "INSTANCE_CHAT" then
        if IsInRaid and IsInRaid() then return false end
        if not LE_PARTY_CATEGORY_INSTANCE then return false end
        return HasGroupPeers(LE_PARTY_CATEGORY_INSTANCE)
    elseif chatType == "RAID" then
        return IsInRaid ~= nil and not not IsInRaid() and (not GetNumGroupMembers or (GetNumGroupMembers() or 0) > 1)
    elseif chatType == "GUILD" then
        return IsInGuild ~= nil and not not IsInGuild()
    end

    return true
end

function TooltipUtils:ClearGroupQueue()
    for i = #queue, 1, -1 do
        local chatType = queue[i][4]
        if not TooltipUtils:CanSendToChannel(chatType) then tremove(queue, i) end
    end
end

function TooltipUtils:AddDoubleLine(tt, textLeft, textRight, noIcon)
    if noIcon then
        tt:AddDoubleLine(textLeft, textRight)
    else
        tt:AddDoubleLine(format("|T%s:16:16:0:0|t ", TooltipUtils:GetAddonIcon()) .. textLeft, textRight)
    end
end

function TooltipUtils:SendMsg(typ, key, value, chatType, target)
    local message = typ .. ";" .. key .. ";" .. (value or "")
    if DEBUG then
        chatType = "SAY"
        TooltipUtils:DEB("SendMsg", message, chatType)
    end

    if not TooltipUtils:CanSendToChannel(chatType) then return false, false, false end
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage then return false, false, false end
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return false, true, false end
    local callOk, result = pcall(C_ChatInfo.SendAddonMessage, msgPrefix, message, chatType, target)
    if not callOk then return false, false, true end
    if IsSendSuccess(result) then return true, false, true end
    local retry = IsRetryableSendResult(result)
    if DEBUG then TooltipUtils:INFO("SendMsg FAILED", chatType, result, message) end
    return false, retry, true
end

function TooltipUtils:QueueMsg(typ, key, value, chatType, target)
    if DEBUG then chatType = "SAY" end
    if not TooltipUtils:CanSendToChannel(chatType) then return end
    for i = 1, #queue do
        local entry = queue[i]
        if entry[1] == typ and entry[2] == key and entry[4] == chatType and entry[5] == target then
            entry[3] = value
            return
        end
    end

    tinsert(queue, {typ, key, value, chatType, target})
    if not queueRunning then
        queueRunning = true
        TooltipUtils:After(0.1, function() TooltipUtils:QueueThink("Queue") end, "QueueStart")
    end
end

function TooltipUtils:QueueThink(from)
    while #queue > 0 do
        local msgData = queue[1]
        local ok, retry, attempted = TooltipUtils:SendMsg(msgData[1], msgData[2], msgData[3], msgData[4], msgData[5])
        if ok then
            tremove(queue, 1)
            if #queue > 0 then
                queueRunning = true
                TooltipUtils:After(0.9, function() TooltipUtils:QueueThink("Success") end, "QueueSuccess")
            else
                queueRunning = false
            end

            return
        elseif retry then
            queueRunning = true
            TooltipUtils:After(1.8, function() TooltipUtils:QueueThink("Failed") end, "QueueFailed")
            return
        else
            tremove(queue, 1)
            if attempted then
                local failedChannel = msgData[4]
                for i = #queue, 1, -1 do
                    if queue[i][4] == failedChannel then tremove(queue, i) end
                end
            end
        end
    end

    queueRunning = false
end

function TooltipUtils:IsSafeUnit(unit)
    return pcall(UnitExists, unit)
end

function TooltipUtils:PlyTab(unitId)
    if not TooltipUtils:IsSafeUnit(unitId) then return false end
    local guid = UnitGUID(unitId)
    if guid == nil then return false end
    if string.find(guid, "Player", 1, true) == nil then return false end
    if unitId ~= "player" and UnitInParty(unitId) == false then return false end
    TOUT["units"][guid] = TOUT["units"][guid] or {}
    return true
end

function TooltipUtils:ItemLinkToItemString(itemLink)
    local pattern = "|H(item:.-)|h"
    return itemLink:match(pattern)
end

local xpBar = nil
function TooltipUtils:AddXPBar(tt, unitId)
    if TooltipUtils:PlyTab(unitId) then
        local guid = UnitGUID(unitId)
        local cur = TOUT["units"][guid]["curxp"]
        local max = TOUT["units"][guid]["maxxp"]
        if UnitIsUnit(unitId, "player") then
            cur = UnitXP("player")
            max = UnitXPMax("player")
        end
        if type(cur) ~= "number" or type(max) ~= "number" or max <= 0 then
            if xpBar then xpBar:Hide() end
            return
        end

        local per = cur / max * 100
        if xpBar == nil then
            local sw = 10
            local sh = 22
            xpBar = CreateFrame("StatusBar", nil, tt)
            xpBar:SetSize(sw, sh)
            xpBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
            xpBar:SetStatusBarColor(0, 0.5, 1)
            xpBar:SetPoint("TOPLEFT", tt, "TOPLEFT", 4, 4 + sh)
            xpBar:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -4, 4 + sh)
            xpBar.Bg = xpBar:CreateTexture(nil, "BACKGROUND")
            xpBar.Bg:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
            xpBar.Bg:SetAllPoints()
            xpBar.Bg:SetVertexColor(0.2, 0.2, 0.2, 0.8)
            xpBar.textCenter = xpBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            xpBar.textCenter:SetPoint("CENTER")
            xpBar.textCenter:SetJustifyH("CENTER")
            xpBar.textCenter:SetJustifyV("MIDDLE")
            xpBar.textLeft = xpBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            xpBar.textLeft:SetPoint("LEFT", 4, 0)
            xpBar.textLeft:SetJustifyH("LEFT")
            xpBar.textLeft:SetJustifyV("MIDDLE")
            xpBar.textRight = xpBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            xpBar.textRight:SetPoint("RIGHT", -4, 0)
            xpBar.textRight:SetJustifyH("RIGHT")
            xpBar.textRight:SetJustifyV("MIDDLE")
        end

        xpBar:SetMinMaxValues(0, max)
        xpBar:SetValue(cur)
        xpBar.textCenter:SetText(string.format("%s: %0.2f%%", XP, per))
        xpBar.textLeft:SetText(AbbreviateNumbers(cur))
        xpBar.textRight:SetText(AbbreviateNumbers(max))
        xpBar:Show()
    end
end

function TooltipUtils:GetItemTooltipText(itemLink)
    local tooltip = CreateFrame("GameTooltip", "MyScanningTooltip", nil, "GameTooltipTemplate")
    tooltip:SetOwner(UIParent, "ANCHOR_NONE")
    tooltip:SetHyperlink(itemLink)
    local lines = {}
    for i = 1, tooltip:NumLines() do
        local left = _G["MyScanningTooltipTextLeft" .. i]
        local right = _G["MyScanningTooltipTextRight" .. i]
        if left then table.insert(lines, {left:GetText(), right:GetText()}) end
    end
    return lines
end

local comparers = {}
local comparers2 = {}
function TooltipUtils:AddComparer(tab, i, itemLink, unitId)
    if itemLink == nil then return end
    local parent = GameTooltip
    if GameTooltip:GetLeft() and ShoppingTooltip1:GetLeft() and GameTooltip:GetLeft() < ShoppingTooltip1:GetLeft() then parent = ShoppingTooltip1 end
    if i > 1 then parent = tab[i - 1] end
    if tab[i] == nil then
        local name = "Comparer" .. i
        if tab == comparers2 then name = name .. "_2" end
        tab[i] = CreateFrame("GameTooltip", name, GameTooltip:GetParent(), "GameTooltipTemplate")
        local comparer = tab[i]
        hooksecurefunc(GameTooltip, "Hide", function() comparer:Hide() end)
    end

    tab[i]:SetOwner(parent, "ANCHOR_NONE")
    tab[i]:ClearAllPoints()
    if i == 1 then
        if tab == comparers2 then
            tab[i]:SetPoint("BOTTOMLEFT", parent, "TOPRIGHT", 10, 0)
        else
            tab[i]:SetPoint("TOPLEFT", parent, "TOPRIGHT", 10, 0)
        end
    else
        tab[i]:SetPoint("TOPLEFT", parent, "TOPRIGHT", 0, 0)
    end

    tab[i]:SetScale(GameTooltip:GetScale())
    tab[i]:SetHyperlink(itemLink)
    tab[i]:AddLine("   ")
    tab[i]:AddDoubleLine(COMMUNITY_MEMBER_ROLE_NAME_OWNER or "OWNER", UnitName(unitId))
    tab[i]:Show()
end

function TooltipUtils:GetSheepStatus(unit)
    local _, cType = UnitCreatureType(unit)
    local classification = UnitClassification(unit)
    local validTypes = {
        [1] = true,
        [7] = true,
    }

    if classification == "worldboss" then
        return "|cffff0000" .. IMMUNE .. " (" .. BOSS .. ")|r"
    elseif validTypes[cType] then
        return "|cff00ff00" .. YES .. "|r"
    else
        return "|cffff0000" .. NO .. "|r"
    end
end

function TooltipUtils:AddPoly(tt, unitId)
    if not TooltipUtils:IsSafeUnit(unitId) then return end
    if not UnitCanAttack("player", unitId) then return end
    TooltipUtils:AddDoubleLine(tt, TooltipUtils:Trans("LID_POLYMORPHABLE"), TooltipUtils:GetSheepStatus(unitId), false)
end

function TooltipUtils:GetBanishableStatus(unit)
    local _, cType = UnitCreatureType(unit)
    local classification = UnitClassification(unit)
    local validTypes = {
        [2] = true,
        [3] = true,
    }

    if classification == "worldboss" then
        return "|cffff0000" .. IMMUNE .. " (" .. BOSS .. ")|r"
    elseif validTypes[cType] then
        return "|cff00ff00" .. YES .. "|r"
    else
        return "|cffff0000" .. NO .. "|r"
    end
end

function TooltipUtils:AddBanishable(tt, unitId)
    if not TooltipUtils:IsSafeUnit(unitId) then return end
    if not UnitCanAttack("player", unitId) then return end
    TooltipUtils:AddDoubleLine(tt, TooltipUtils:Trans("LID_BANISHABLE"), TooltipUtils:GetBanishableStatus(unitId), false)
end

function TooltipUtils:GetBonusIDs(itemLink)
    if not itemLink then return "Kein Item gefunden" end
    -- Zerlege den Link in seine Einzelteile
    local parts = {strsplit(":", itemLink)}
    -- Wir extrahieren alles ab Index 8 bis zum Ende des Tables
    local resultParts = {}
    for i = 14, #parts do
        -- Wir nehmen auch leere Felder ("") mit, um die Struktur zu erhalten
        table.insert(resultParts, parts[i] == "" and "0" or parts[i])
    end
    -- Wir geben die Kette mit Bindestrichen oder Kommas getrennt aus
    return table.concat(resultParts, ":")
end

function TooltipUtils:OnTooltipSetItem(tt, data)
    if tt == nil or tt:IsForbidden() then return end
    local itemLink = nil
    if data and data.id then
        itemLink = select(2, TooltipUtils:GetItemInfo(data.id))
    elseif tt.GetItem then
        itemLink = select(2, tt:GetItem())
    end

    if itemLink then
        local ItemLink = select(2, C_Item.GetItemInfo(itemLink)) or itemLink
        if ItemLink then
            local IconID = select(10, TooltipUtils:GetItemInfo(ItemLink))
            if IconID and TOUT["SHOWICONID"] then TooltipUtils:AddDoubleLine(tt, "IconID", IconID) end
            local ItemID = GetItemInfoFromHyperlink(ItemLink)
            if ItemID and TOUT["SHOWITEMID"] then TooltipUtils:AddDoubleLine(tt, "ItemID", ItemID) end
            local SpellID = select(2, C_Item.GetItemSpell(ItemLink))
            if SpellID and TOUT["SHOWSPELLID"] then TooltipUtils:AddDoubleLine(tt, "SpellID", SpellID) end
            local bonusIDS = TooltipUtils:GetBonusIDs(itemLink)
            if bonusIDS and TOUT["SHOWBONUSIDS"] then TooltipUtils:AddDoubleLine(tt, "Bonus-IDs", bonusIDS) end
            local slotId = nil
            for i = 0, 23 do
                if GetInventoryItemLink("player", i) == itemLink then
                    slotId = i
                    break
                end
            end

            if slotId ~= nil and TOUT["SHOWSLOTID"] then TooltipUtils:AddDoubleLine(tt, "SlotId", slotId) end
            local equipmentSlotName = select(9, C_Item.GetItemInfo(itemLink))
            if slotId == nil and equipmentSlotName then
                if invToSlot[equipmentSlotName] == nil then
                    if missingOnce[equipmentSlotName] == nil then
                        missingOnce[equipmentSlotName] = true
                        TooltipUtils:INFO("MISSING INVTYPE [" .. equipmentSlotName .. "]")
                    end
                else
                    slotId = invToSlot[equipmentSlotName]
                end
            end

            local slotId2 = nil
            if slotId == 11 then
                slotId2 = 12
            elseif slotId == 12 then
                slotId2 = 11
            elseif slotId == 13 then
                slotId2 = 14
            elseif slotId == 14 then
                slotId2 = 13
            elseif slotId == 16 then
                slotId2 = 17
            elseif slotId == 17 then
                slotId2 = 16
            end

            if tt == GameTooltip then
                if IsShiftKeyDown() and TOUT["SHOWPARTYITEMS"] then
                    for i = 1, 4 do
                        local partyUnit = "party" .. i
                        if DEBUG then partyUnit = "player" end
                        if UnitExists(partyUnit) and TOUT["units"][UnitGUID(partyUnit)] then
                            local slots = TOUT["units"][UnitGUID(partyUnit)]["slots"]
                            if slots and itemLink then
                                if slotId ~= nil and slots[slotId] then
                                    local slotLink = select(2, C_Item.GetItemInfo(slots[slotId]))
                                    if slotLink then TooltipUtils:AddComparer(comparers, i, slotLink, partyUnit) end
                                end

                                if slotId2 ~= nil and slots[slotId2] then
                                    local slotLink = select(2, C_Item.GetItemInfo(slots[slotId2]))
                                    if slotLink then TooltipUtils:AddComparer(comparers2, i, slotLink, partyUnit) end
                                end
                            end
                        end
                    end
                else
                    for i, v in pairs(comparers) do
                        v:Hide()
                    end

                    for i, v in pairs(comparers2) do
                        v:Hide()
                    end
                end
            end
        end
    end
end

function TooltipUtils:OnTooltipSetSpell(tt, data)
    if tt == nil or tt:IsForbidden() then return end
    local spellID = nil
    if data and data.id then
        spellID = data.id
    elseif tt.GetSpell then
        spellID = select(2, tt:GetSpell())
    end

    if spellID then
        local IconID = select(3, TooltipUtils:GetSpellInfo(spellID))
        if IconID and TOUT["SHOWICONID"] then TooltipUtils:AddDoubleLine(tt, "IconID", IconID) end
        local SpellID = select(7, TooltipUtils:GetSpellInfo(spellID))
        if SpellID and TOUT["SHOWSPELLID"] then TooltipUtils:AddDoubleLine(tt, "SpellID", SpellID) end
    end
end

function TooltipUtils:OnTooltipSetUnit(tt, data)
    if tt == nil or tt:IsForbidden() then return end
    if xpBar then xpBar:Hide() end
    local unitId = nil
    pcall(function()
        if tt.GetUnit then unitId = select(2, tt:GetUnit()) end
        if unitId == nil then
            if xpBar then xpBar:Hide() end
            return
        end

        TooltipUtils:PlyTab(unitId)
        if TOUT["SHOWGUID"] then TooltipUtils:AddDoubleLine(tt, "GUID", UnitGUID(unitId)) end
        if TOUT["POLYMORPHABLE"] == true then TooltipUtils:AddPoly(tt, unitId) end
        if TOUT["BANISHABLE"] == true then TooltipUtils:AddBanishable(tt, unitId) end
        if TOUT["SHOWITEMLEVEL"] and unitId and not InCombatLockdown() and pcall(UnitExists, unitId) and UnitIsPlayer(unitId) and CanInspect(unitId) then
            local guid = UnitGUID(unitId)
            local cachedLevel = TooltipUtils:GetCachedItemLevel(guid)
            if not cachedLevel and (InspectFrame == nil or not InspectFrame:IsShown()) and TooltipUtils:GetInspectCache(guid) == nil and unitId and UnitExists(unitId) and UnitIsPlayer(unitId) and CanInspect(unitId) and lastInspect < GetTime() then
                lastInspect = GetTime() + 2
                TooltipUtils:SaveToInspectCache(guid)
                lastInspectGUID = guid
                NotifyInspect(unitId)
            elseif cachedLevel then
                TooltipUtils:AddDoubleLine(tt, "ilvl:", format("%d", cachedLevel))
                tt:Show()
            end
        end

        if TOUT["SHOWPARTYXPBAR"] == false and xpBar then
            if xpBar then xpBar:Hide() end
            return
        end

        if unitId and TooltipUtils:IsSafeUnit(unitId) and TooltipUtils:IsSafeUnit("player") and unitId == "player" and UnitExists("player") and TooltipUtils:PlyTab("player") then
            TooltipUtils:AddXPBar(tt, "player")
            return
        end

        for i = 1, 4 do
            local unit = "party" .. i
            if TooltipUtils:IsSafeUnit(unit) and TooltipUtils:IsSafeUnit(unitId) and UnitExists(unit) and UnitGUID(unit) == UnitGUID(unitId) and TooltipUtils:PlyTab(unit) then
                TooltipUtils:AddXPBar(tt, unit)
                return
            end
        end

        if xpBar then xpBar:Hide() end
    end)
end

function TooltipUtils:SendAllSlots()
    local chatType = TooltipUtils:GetGroupChatType()
    if not chatType then return end
    if not hasPartyPeer and not DEBUG then return end
    local chunk = {}
    local chunkLen = 0
    local batchIndex = 1
    for i = 0, 23 do
        local val = TOUT["slots"][i]
        if val and val ~= "" then
            local part = i .. "=" .. val
            local addLen = #part + (chunkLen > 0 and 1 or 0)
            if chunkLen > 0 and chunkLen + addLen > 220 then
                TooltipUtils:QueueMsg("units/slots", "batch" .. batchIndex, table.concat(chunk, ","), chatType)
                batchIndex = batchIndex + 1
                chunk = {}
                chunkLen = 0
                addLen = #part
            end

            tinsert(chunk, part)
            chunkLen = chunkLen + addLen
        end
    end

    if chunkLen > 0 then TooltipUtils:QueueMsg("units/slots", "batch" .. batchIndex, table.concat(chunk, ","), chatType) end
end

function TooltipUtils:SendPartySync(chatType)
    chatType = chatType or TooltipUtils:GetGroupChatType()
    if not chatType then return end
    if not hasPartyPeer and not DEBUG then return end
    peerSentFullSync = true
    TooltipUtils:QueueMsg("units", "maxxp", UnitXPMax("player"), chatType)
    TooltipUtils:QueueMsg("units", "curxp", UnitXP("player"), chatType)
    TooltipUtils:SendAllSlots()
end

function TooltipUtils:ScheduleRosterSync()
    rosterSyncToken = rosterSyncToken + 1
    local token = rosterSyncToken
    if not TooltipUtils:GetGroupChatType() then
        hasPartyPeer = false
        peerSentFullSync = false
        return
    end

    TooltipUtils:After(8, function()
        if token ~= rosterSyncToken then return end
        local chatType = TooltipUtils:GetGroupChatType()
        if not chatType then return end
        TooltipUtils:QueueMsg("peer", "hello", "1", chatType)
    end, "RosterSync")
end

local function ResolveSenderGUID(sender, target)
    local guid = target and UnitGUID(target) or nil
    if guid then return guid end
    if not sender then return nil end
    guid = UnitGUID(sender)
    if guid then return guid end
    local shortName = strsplit("-", sender)
    if shortName then
        guid = UnitGUID(shortName)
        if guid then return guid end
    end

    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local fullName = GetUnitName and GetUnitName(unit, true) or nil
            local baseName = UnitName(unit)
            if fullName == sender or baseName == sender or (shortName and baseName == shortName) then return UnitGUID(unit) end
        end
    end

    return nil
end

function TooltipUtils:HandleAddonMessage(prefix, message, chatTyp, sender, target)
    if prefix ~= msgPrefix then return end
    local guid = ResolveSenderGUID(sender, target)
    if not guid then return end
    local isOther = guid ~= UnitGUID("player")
    local typ, key, value = strsplit(";", message)
    if DEBUG then TooltipUtils:DEB("RECEIVE", "guid", guid, "typ", typ, "key", key, "value", value) end
    if isOther and (chatTyp == "PARTY" or chatTyp == "INSTANCE_CHAT") then hasPartyPeer = true end
    if typ == "peer" then
        if not isOther then return end
        local chatType = TooltipUtils:GetGroupChatType()
        if not chatType then return end
        if key == "hello" then
            TooltipUtils:QueueMsg("peer", "ack", "1", chatType)
            TooltipUtils:SendPartySync(chatType)
        elseif key == "ack" and not peerSentFullSync then
            TooltipUtils:SendPartySync(chatType)
        end

        return
    end

    TOUT["units"] = TOUT["units"] or {}
    TOUT["units"][guid] = TOUT["units"][guid] or {}
    if typ == "units" then
        TOUT["units"][guid][key] = value
    elseif typ == "units/slots" then
        TOUT["units"][guid]["slots"] = TOUT["units"][guid]["slots"] or {}
        if key and string.sub(key, 1, 5) == "batch" then
            if not value or value == "" then return end
            for pair in string.gmatch(value, "[^,]+") do
                local sKey, sVal = string.match(pair, "^(%d+)=(.+)$")
                if sKey and sVal then TOUT["units"][guid]["slots"][tonumber(sKey)] = tonumber(sVal) or sVal end
            end
        elseif key ~= "all" then
            local slotNum = tonumber(key)
            if not slotNum then return end
            if value == nil or value == "" then
                TOUT["units"][guid]["slots"][slotNum] = nil
            else
                TOUT["units"][guid]["slots"][slotNum] = tonumber(value) or value
            end
        end
    end
end

function TooltipUtils:Init()
    TOUT = TOUT or {}
    TOUT["slots"] = TOUT["slots"] or {}
    TOUT["units"] = TOUT["units"] or {}
    TOUT["units"][UnitGUID("player")] = TOUT["units"][UnitGUID("player")] or {}
    TOUT["units"][UnitGUID("player")]["slots"] = TOUT["units"][UnitGUID("player")]["slots"] or {}
    local successfulRequest = C_ChatInfo.RegisterAddonMessagePrefix(msgPrefix)
    if not successfulRequest then
        TooltipUtils:MSG("[Init] PREFIX FAILED TO ADD")
        return
    end

    for i = 0, 23 do
        local itemLink = GetInventoryItemLink("player", i)
        if itemLink then
            itemLink = TooltipUtils:ItemLinkToItemString(itemLink)
            TOUT["units"][UnitGUID("player")]["slots"][i] = itemLink
            TOUT["slots"][i] = itemLink
        else
            TOUT["units"][UnitGUID("player")]["slots"][i] = ""
            TOUT["slots"][i] = ""
        end
    end

    for _, frame in pairs(tooltips) do
        if frame and not frame:IsForbidden() then
            frame:HookScript("OnTooltipCleared", function(tt)
                if xpBar and xpBar:GetParent() == tt then xpBar:Hide() end
            end)
        end
    end

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and TooltipUtils:GetWoWBuild() ~= "TBC" then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data) TooltipUtils:OnTooltipSetItem(tt, data) end)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, function(tt, data) TooltipUtils:OnTooltipSetSpell(tt, data) end)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt, data) TooltipUtils:OnTooltipSetUnit(tt, data) end)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.UnitAura, function(tt, data) TooltipUtils:OnTooltipSetSpell(tt, data) end)
    else
        for _, frame in pairs(tooltips) do
            if frame then
                if frame.HasScript and frame:HasScript("OnTooltipSetItem") then
                    frame:HookScript("OnTooltipSetItem", function(tt, ...)
                        if xpBar then xpBar:Hide() end
                        TooltipUtils:OnTooltipSetItem(tt, ...)
                    end)
                end

                if frame.HasScript and frame:HasScript("OnTooltipSetSpell") then
                    frame:HookScript("OnTooltipSetSpell", function(tt, ...)
                        if xpBar then xpBar:Hide() end
                        TooltipUtils:OnTooltipSetSpell(tt, ...)
                    end)
                end

                if frame.HasScript and frame:HasScript("OnTooltipSetUnit") then frame:HookScript("OnTooltipSetUnit", function(tt, ...) TooltipUtils:OnTooltipSetUnit(tt, ...) end) end
                if frame == GameTooltip then
                    hooksecurefunc(frame, "SetAction", function(tt, slot)
                        if tt == nil then return end
                        if slot == nil then return end
                        local actionType, MacroID = GetActionInfo(slot)
                        if actionType == "macro" and MacroID and TOUT["SHOWMACROID"] then
                            TooltipUtils:AddDoubleLine(tt, "MacroID", MacroID)
                            tt:Show()
                        end
                    end)
                end
            end
        end
    end

    local equip = CreateFrame("Frame")
    TooltipUtils:RegisterEvent(equip, "PLAYER_EQUIPMENT_CHANGED")
    TooltipUtils:OnEvent(equip, function(sel, event, slot, empty)
        TOUT = TOUT or {}
        TOUT["slots"] = TOUT["slots"] or {}
        TOUT["units"] = TOUT["units"] or {}
        TOUT["units"][UnitGUID("player")] = TOUT["units"][UnitGUID("player")] or {}
        TOUT["units"][UnitGUID("player")]["slots"] = TOUT["units"][UnitGUID("player")]["slots"] or {}
        local itemLink = GetInventoryItemLink("player", slot)
        if itemLink then
            itemLink = TooltipUtils:ItemLinkToItemString(itemLink)
            TOUT["units"][UnitGUID("player")]["slots"][slot] = itemLink
            TOUT["slots"][slot] = itemLink
        else
            TOUT["units"][UnitGUID("player")]["slots"][slot] = ""
            TOUT["slots"][slot] = ""
        end

        local chatType = TooltipUtils:GetGroupChatType()
        if chatType and (hasPartyPeer or DEBUG) then TooltipUtils:QueueMsg("units/slots", slot, TOUT["slots"][slot], chatType) end
    end, "equip")

    local roster = CreateFrame("Frame")
    TooltipUtils:RegisterEvent(roster, "GROUP_ROSTER_UPDATE")
    TooltipUtils:OnEvent(roster, function(sel, event, ...)
        TooltipUtils:ClearGroupQueue()
        TooltipUtils:ScheduleRosterSync()
    end, "roster")
    local receiver = CreateFrame("Frame")
    TooltipUtils:RegisterEvent(receiver, "CHAT_MSG_ADDON")
    TooltipUtils:OnEvent(receiver, function(sel, event, prefix, message, chatTyp, sender, target)
        TooltipUtils:HandleAddonMessage(prefix, message, chatTyp, sender, target)
    end, "receiver")

    local maxxp = UnitXPMax("player")
    local xpgain = CreateFrame("Frame")
    TooltipUtils:RegisterEvent(xpgain, "PLAYER_XP_UPDATE")
    TooltipUtils:OnEvent(xpgain, function(sel, event, ...)
        local chatType = TooltipUtils:GetGroupChatType()
        local curMaxXP = UnitXPMax("player")
        if maxxp ~= curMaxXP then
            maxxp = curMaxXP
            if chatType and (hasPartyPeer or DEBUG) then TooltipUtils:QueueMsg("units", "maxxp", curMaxXP, chatType) end
        end

        if chatType and (hasPartyPeer or DEBUG) then TooltipUtils:QueueMsg("units", "curxp", UnitXP("player"), chatType) end
    end, "xpgain")

    TooltipUtils:After(2, function()
        local chatType = TooltipUtils:GetGroupChatType()
        if not chatType then return end
        TooltipUtils:QueueMsg("peer", "hello", "1", chatType)
    end, "INIT")
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("INSPECT_READY")
frame:SetScript("OnEvent", function(self, event, guid)
    if event == "INSPECT_READY" and lastInspectGUID and guid == lastInspectGUID then
        if not TOUT["SHOWITEMLEVEL"] then return end
        local cachedLevel = TooltipUtils:GetCachedItemLevel(guid)
        if cachedLevel then return end
        pcall(function()
            local _, unit = GameTooltip:GetUnit()
            if InCombatLockdown() then return end
            if not pcall(UnitExists, unit) then return end
            if unit and UnitExists(unit) and UnitGUID(unit) == guid then
                if C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel then
                    local ilevel = C_PaperDollInfo.GetInspectItemLevel(unit)
                    if ilevel and ilevel > 0 then
                        TooltipUtils:SaveToItemLevelCache(guid, ilevel)
                        TooltipUtils:AddDoubleLine(GameTooltip, "ilvl:", format("%d", ilevel))
                        GameTooltip:Show()
                        lastInspectGUID = nil
                    end
                else
                    local ilevel = TooltipUtils:GetInspectILvl(unit)
                    if ilevel and ilevel > 0 then
                        TooltipUtils:SaveToItemLevelCache(guid, ilevel)
                        TooltipUtils:AddDoubleLine(GameTooltip, "ilvl:", format("%d", ilevel))
                        GameTooltip:Show()
                        lastInspectGUID = nil
                    end
                end
            end
        end)
    end
end)
