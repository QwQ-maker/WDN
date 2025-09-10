-- ============================================================================
-- MyPartyScanner - UI.lua
-- v6.2 - Final Clean Version
-- ============================================================================

function MPS:CreateUI()
    -- 1. 创建主窗口 (包含位置记忆)
    local mainWindow = CreateFrame("Frame", "MPSMainWindow", UIParent, "BasicFrameTemplateWithInset")
    mainWindow:SetSize(600, 450)
    
    if MPS_Database and MPS_Database.windowPosition then
        mainWindow:SetPoint(unpack(MPS_Database.windowPosition))
    else
        mainWindow:SetPoint("CENTER")
    end

    mainWindow:SetMovable(true)
    mainWindow:EnableMouse(true)
    mainWindow:RegisterForDrag("LeftButton")
    mainWindow:SetScript("OnDragStart", mainWindow.StartMoving)
    
    mainWindow:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if not MPS_Database.windowPosition then MPS_Database.windowPosition = {} end
        MPS_Database.windowPosition[1] = select(1, self:GetPoint())
        MPS_Database.windowPosition[2] = select(2, self:GetPoint())
        MPS_Database.windowPosition[3] = select(3, self:GetPoint())
        MPS_Database.windowPosition[4] = select(4, self:GetPoint())
        MPS_Database.windowPosition[5] = select(5, self:GetPoint())
    end)
    
    mainWindow.TitleText:SetText("My Party Scanner v6.2")
    mainWindow:Hide()

    -- 2. 创建顶部的操作按钮
    local scanButton = CreateFrame("Button", "MPSScanButton", mainWindow, "UIPanelButtonTemplate")
    scanButton:SetSize(120, 25)
    scanButton:SetPoint("TOPLEFT", 15, -40)
    scanButton:SetText("扫描队伍/团队")

    local addButton = CreateFrame("Button", "MPSAddButton", mainWindow, "UIPanelButtonTemplate")
    addButton:SetSize(120, 25)
    addButton:SetPoint("LEFT", scanButton, "RIGHT", 10, 0)
    addButton:SetText("添加当前目标")

-- 3. 创建扫描结果框
    local resultsFrame = CreateFrame("ScrollingMessageFrame", "MPSResultsFrame", mainWindow)
    resultsFrame:SetPoint("TOPLEFT", scanButton, "BOTTOMLEFT", 0, -15)
    resultsFrame:SetSize(250, 320)
    resultsFrame:SetFont("Fonts\\ARHei.ttf", 12, "")
    resultsFrame:SetMaxLines(100)
    resultsFrame:SetJustifyH("LEFT")
    
    local function AddToResults(message, r, g, b)
        resultsFrame:AddMessage(message, r, g, b)
    end
    
-- 修正了扫描自己时服务器名为空的BUG
    scanButton:SetScript("OnClick", function()
        resultsFrame:Clear()
        AddToResults("--- 开始扫描 ---", 1, 1, 0)

        local unitsToScan = {}
        if IsInGroup() then
            if IsInRaid() then
                for i = 1, GetNumGroupMembers() do table.insert(unitsToScan, "raid"..i) end
            else
                table.insert(unitsToScan, "player")
                for i = 1, GetNumGroupMembers() - 1 do table.insert(unitsToScan, "party"..i) end
            end
        else
            table.insert(unitsToScan, "player")
        end

        local foundCount = 0
        for _, unitId in ipairs(unitsToScan) do
            if UnitExists(unitId) then
                local name, realm = UnitName(unitId)
                
                -- 【关键修正】
                -- 检查realm是否为nil。如果是（通常在扫描自己时发生），
                -- 就手动获取当前服务器名。
                if not realm then
                    realm = GetRealmName()
                end
                
                local fullName = name .. "-" .. realm
                if MPS_Database[fullName] then
                    local info = string.format("发现: %s (备注: %s)", fullName, MPS_Database[fullName].note)
                    AddToResults(info, 0, 1, 0)
                    foundCount = foundCount + 1
                end
            end
        end

        if foundCount == 0 then
            AddToResults("扫描完毕，未发现目标。", 1, 1, 1)
        else
            AddToResults("扫描完毕，共发现 " .. foundCount .. " 名成员。", 1, 1, 0)
        end
    end)

-- 4. 创建数据库玩家列表 (使用双行布局)
    local scrollFrame = CreateFrame("ScrollFrame", "MPSPlayerListScrollFrame", mainWindow, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", resultsFrame, "TOPRIGHT", 10, 0)
    scrollFrame:SetSize(300, 350)
    
    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(280, 1)
    scrollFrame:SetScrollChild(scrollChild)

    -- 经过修复的、稳定的双行布局列表刷新函数
    local listLines = {}
    function MPS:RefreshDatabaseList()
        for i = 1, #listLines do listLines[i]:Hide() end
        local sortedKeys = {}
        if MPS_Database then
            for k in pairs(MPS_Database) do table.insert(sortedKeys, k) end
            table.sort(sortedKeys)
        end
        local yOffset = -10
        local lineHeight = 40
        for i, playerKey in ipairs(sortedKeys) do
            local playerData = MPS_Database[playerKey]
            local line = listLines[i]
            if not line then
                line = CreateFrame("Frame", nil, scrollChild)
                line:SetSize(280, lineHeight)
                line.nameText = line:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
                line.nameText:SetJustifyH("LEFT")
                line.noteText = line:CreateFontString(nil, "ARTWORK", "GameFontNormal")
                line.noteText:SetTextColor(0.8, 0.8, 0.8)
                line.noteText:SetJustifyH("LEFT")
                line.deleteButton = CreateFrame("Button", nil, line, "UIPanelCloseButton")
                line.deleteButton:SetSize(20, 20)
                line.editButton = CreateFrame("Button", nil, line, "UIPanelButtonTemplate")
                line.editButton:SetSize(50, 20)
                line.editButton:SetText("编辑")
                listLines[i] = line
            end
            line.deleteButton:SetPoint("RIGHT", -10, 0)
            line.editButton:SetPoint("RIGHT", line.deleteButton, "LEFT", -5, 0)
            local textWidth = 200
            line.nameText:SetPoint("TOPLEFT", 10, -5)
            line.nameText:SetWidth(textWidth)
            line.noteText:SetPoint("BOTTOMLEFT", 10, 5)
            line.noteText:SetWidth(textWidth)
            line:SetPoint("TOPLEFT", 0, yOffset)
            line.nameText:SetText(playerKey)
            line.noteText:SetText("备注: " .. (playerData.note or "无"))
            line.deleteButton:SetScript("OnClick", function()
                MPS:DeletePlayerFromDatabase(playerKey)
                MPS:RefreshDatabaseList()
            end)
            line.editButton:SetScript("OnClick", function()
                mainWindow.editBox:SetText(playerData.note)
                mainWindow.editBox:SetFocus()
                mainWindow.editBox.playerKey = playerKey
                mainWindow.editBox:Show()
                mainWindow.saveButton:Show()
            end)
            line:Show()
            yOffset = yOffset - lineHeight - 5
        end
        scrollChild:SetHeight(math.abs(yOffset) + 10)
    end

-- 5. 创建编辑备注的输入框和保存按钮
    local editBox = CreateFrame("EditBox", "MPSEditBox", mainWindow, "InputBoxTemplate")
    mainWindow.editBox = editBox
    editBox:SetSize(200, 30)
    editBox:SetPoint("BOTTOMLEFT", 15, 40)
    editBox:SetAutoFocus(false)
    editBox:Hide()

    local saveButton = CreateFrame("Button", "MPSSaveButton", mainWindow, "UIPanelButtonTemplate")
    mainWindow.saveButton = saveButton
    saveButton:SetSize(80, 25)
    saveButton:SetPoint("LEFT", editBox, "RIGHT", 5, 0)
    saveButton:SetText("保存备注")
    saveButton:Hide()

    saveButton:SetScript("OnClick", function()
        local playerKey = editBox.playerKey
        local newNote = editBox:GetText()
        if playerKey and newNote then
            MPS:UpdatePlayerNote(playerKey, newNote)
            editBox.playerKey = nil
            editBox:SetText("")
            editBox:Hide()
            saveButton:Hide()
            MPS:RefreshDatabaseList()
        end
    end)
    
    -- 6. 整合按钮功能与斜杠命令
    addButton:SetScript("OnClick", function()
        local name, realm = UnitName("target")
        if not UnitExists("target") or not UnitIsPlayer("target") then
            AddToResults("请先选择一个玩家目标。", 1, 0, 0)
            return
        end
        if MPS:AddPlayerToDatabase(name, realm, "手动添加") then
            MPS:RefreshDatabaseList()
        end
    end)
    
    -- 注册斜杠命令
    SLASH_MYPARTYSCANNER1 = "/mps"
    SlashCmdList["MYPARTYSCANNER"] = function()
        if mainWindow:IsShown() then
            mainWindow:Hide()
        else
            mainWindow:Show()
            MPS:RefreshDatabaseList()
        end
    end
end