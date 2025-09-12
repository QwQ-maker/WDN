-- ============================================================================
-- MyPartyScanner - UI.lua
-- v6.3 - Added Manual Add, Manual Sync, and Time-based Sorting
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

    mainWindow.TitleText:SetText("My Party Scanner v6.3")
    mainWindow:Hide()

    -- 2. 创建顶部的操作按钮
    local scanButton = CreateFrame("Button", "MPSScanButton", mainWindow, "UIPanelButtonTemplate")
    scanButton:SetSize(100, 25) -- 调整尺寸以容纳更多按钮
    scanButton:SetPoint("TOPLEFT", 15, -40)
    scanButton:SetText("扫描队伍")

    local addButton = CreateFrame("Button", "MPSAddButton", mainWindow, "UIPanelButtonTemplate")
    addButton:SetSize(100, 25) -- 调整尺寸
    addButton:SetPoint("LEFT", scanButton, "RIGHT", 10, 0)
    addButton:SetText("添加目标")

    -- ============================================================================
    -- 【新增功能 1】: 手动添加入口按钮
    -- ============================================================================
    local manualAddButton = CreateFrame("Button", "MPSManualAddButton", mainWindow, "UIPanelButtonTemplate")
    manualAddButton:SetSize(100, 25)
    manualAddButton:SetPoint("LEFT", addButton, "RIGHT", 10, 0)
    manualAddButton:SetText("手动添加")
    manualAddButton:SetScript("OnClick", function()
        MPSManualAddFrame:Show() -- 这个Frame我们将在下面创建
        MPSManualAddFrame.NameInput:SetText("")
        MPSManualAddFrame.RealmInput:SetText(GetRealmName()) -- 默认填充当前服务器
        MPSManualAddFrame.NameInput:SetFocus()
    end)




    -- 3. 创建扫描结果框
    local resultsFrame = CreateFrame("ScrollingMessageFrame", "MPSResultsFrame", mainWindow)
    resultsFrame:SetPoint("TOPLEFT", scanButton, "BOTTOMLEFT", 0, -15)
    resultsFrame:SetSize(200, 320)
    resultsFrame:SetFont("Fonts\\ARHei.ttf", 12, "")
    resultsFrame:SetMaxLines(100)
    resultsFrame:SetJustifyH("LEFT")

    local function AddToResults(message, r, g, b)
        resultsFrame:AddMessage(message, r, g, b)
    end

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

    -- ============================================================================
    -- 【新增功能 2】: 手动同步按钮
    -- ============================================================================
    local syncButton = CreateFrame("Button", "MPSSyncButton", mainWindow, "UIPanelButtonTemplate")
    syncButton:SetSize(100, 25)
    syncButton:SetPoint("LEFT", manualAddButton, "RIGHT", 10, 0)
    syncButton:SetText("手动同步")
    syncButton:SetScript("OnClick", function()
        if IsInGroup() and UnitIsGroupLeader("player") then
            MPS:InitiateSync()
            resultsFrame:AddMessage("已作为队长发起手动同步。", 0, 1, 1)
        else
            resultsFrame:AddMessage("错误: 只有队长才能发起同步。", 1, 0, 0)
        end
    end)

    -- 4. 创建数据库玩家列表
    local scrollFrame = CreateFrame("ScrollFrame", "MPSPlayerListScrollFrame", mainWindow, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", resultsFrame, "TOPRIGHT", 10, 0)
    scrollFrame:SetSize(340, 350)

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(320, 1)
    scrollFrame:SetScrollChild(scrollChild)

    local listLines = {}
    function MPS:RefreshDatabaseList()
        for i = 1, #listLines do listLines[i]:Hide() end

        local sortedKeys = {}
        if MPS_Database then
            for k in pairs(MPS_Database) do
                -- 确保数据是table类型，防止因旧的/损坏的数据报错
                if type(MPS_Database[k]) == "table" then
                    table.insert(sortedKeys, k)
                end
            end

            -- ============================================================================
            -- 【新增功能 3】: 按时间倒序排序 (新->旧)
            -- ============================================================================
            table.sort(sortedKeys, function(a, b)
                local dataA = MPS_Database[a]
                local dataB = MPS_Database[b]

                -- 兼容旧数据, 没有时间的排在最后
                local timeA = (dataA and type(dataA.added) == "number") and dataA.added or 0
                local timeB = (dataB and type(dataB.added) == "number") and dataB.added or 0

                return timeA > timeB
            end)
        end

        local yOffset = -10
        local lineHeight = 40
        for i, playerKey in ipairs(sortedKeys) do
            local playerData = MPS_Database[playerKey]
            local line = listLines[i]
            if not line then
                line = CreateFrame("Frame", nil, scrollChild)
                line:SetSize(320, lineHeight)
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
            local textWidth = 250
            line.nameText:SetPoint("TOPLEFT", 10, -5)
            line.nameText:SetWidth(textWidth)
            line.noteText:SetPoint("BOTTOMLEFT", 10, 5)
            line.noteText:SetWidth(textWidth)
            line:SetPoint("TOPLEFT", 0, yOffset)
            line.nameText:SetText(playerKey)

            -- 在备注前显示添加日期
            local addedTime = (playerData.added and type(playerData.added) == "number") and date("%y/%m/%d", playerData.added) or "未知"
            line.noteText:SetText(string.format("[%s] 备注: %s", addedTime, playerData.note or "无"))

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
            AddToResults("成功添加目标: " .. name, 0, 1, 0)
        else
            AddToResults(name .. " 已存在于数据库中。", 1, 1, 0)
        end
    end)

    -- ============================================================================
    -- 【新增功能 1 的实现】: 创建手动添加弹窗
    -- ============================================================================
-- ============================================================================
-- 【新增功能 1 的实现】: 创建手动添加弹窗 (已修正)
-- ============================================================================
    local manualFrame = CreateFrame("Frame", "MPSManualAddFrame", mainWindow, "BasicFrameTemplate") -- 【修正1】使用 BasicFrameTemplate 模板
    manualFrame:SetSize(300, 180)
    manualFrame:SetPoint("CENTER", mainWindow, "CENTER")
    manualFrame:SetFrameStrata("DIALOG")
    manualFrame:EnableMouse(true)
    manualFrame:SetMovable(true)
    manualFrame:RegisterForDrag("LeftButton")
    manualFrame:SetScript("OnDragStart", manualFrame.StartMoving)
    manualFrame:SetScript("OnDragStop", manualFrame.StopMovingOrSizing)
    manualFrame.TitleText:SetText("手动添加玩家") -- 【修正2】使用正确的控件名 TitleText
    manualFrame:Hide()

    local nameLabel = manualFrame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    nameLabel:SetPoint("TOPLEFT", 20, -30)
    nameLabel:SetText("玩家名称:")

    local nameInput = CreateFrame("EditBox", nil, manualFrame, "InputBoxTemplate")
    nameInput:SetSize(180, 30)
    nameInput:SetPoint("LEFT", nameLabel, "RIGHT", 5, 0)
    manualFrame.NameInput = nameInput

    local realmLabel = manualFrame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    realmLabel:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 0, -25)
    realmLabel:SetText("服务器:")

    local realmInput = CreateFrame("EditBox", nil, manualFrame, "InputBoxTemplate")
    realmInput:SetSize(180, 30)
    realmInput:SetPoint("LEFT", realmLabel, "RIGHT", 5, 0)
    realmInput:SetText(GetRealmName()) -- 默认填充当前服务器
    manualFrame.RealmInput = realmInput

    local confirmButton = CreateFrame("Button", nil, manualFrame, "UIPanelButtonTemplate")
    confirmButton:SetSize(100, 25)
    confirmButton:SetPoint("BOTTOMLEFT", 40, 20)
    confirmButton:SetText("确认添加")
    confirmButton:SetScript("OnClick", function()
        local name = nameInput:GetText()
        local realm = realmInput:GetText()
        if not name or name:match("^%s*$") then
            AddToResults("错误: 玩家名称不能为空。", 1, 0, 0)
            return
        end
        if not realm or realm:match("^%s*$") then
            realm = GetRealmName() -- 如果服务器为空，则使用当前服务器
        end

        if MPS:AddPlayerToDatabase(name, realm, "手动添加") then
            MPS:RefreshDatabaseList()
            AddToResults("成功添加玩家: " .. name .. "-" .. realm, 0, 1, 0)
            manualFrame:Hide()
        else
            AddToResults(name .. "-" .. realm .. " 已存在于数据库中。", 1, 1, 0)
        end
    end)

    local cancelButton = CreateFrame("Button", nil, manualFrame, "UIPanelButtonTemplate")
    cancelButton:SetSize(100, 25)
    cancelButton:SetPoint("BOTTOMRIGHT", -40, 20)
    cancelButton:SetText("取消")
    cancelButton:SetScript("OnClick", function()
        manualFrame:Hide()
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