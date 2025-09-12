-- ============================================================================
-- MyPartyScanner - Core.lua
-- v6.1 - Compatible with direct-refresh UI
-- ============================================================================

MPS = {}
local ADDON_PREFIX = "MPSv1" -- 插件通讯的“暗号”

-- ============================================================================
-- 数据库管理
-- ============================================================================

-- 初始化数据库
function MPS:InitializeDatabase()
    if MPS_Database == nil then
        MPS_Database = {}
    end
    print("MyPartyScanner: 数据库已加载。")
end

-- 向数据库中添加一个玩家
function MPS:AddPlayerToDatabase(name, realm, note, isFromSync)
    if not name or name == "" then return false end
    if not realm or realm == "" then realm = GetRealmName() end
    if not note then note = "无" end
    local playerKey = name .. "-" .. realm

    if MPS_Database[playerKey] then
        if not isFromSync then print(name .. " 已经存在于数据库中。") end
        return false
    end

        MPS_Database[playerKey] = { name = name, realm = realm, note = note, added = time() }

    if not isFromSync then
        print("成功将 " .. name .. " 添加到数据库。")
        self:BroadcastChange("ADD|" .. playerKey .. "|" .. note)
    end

    return true
end

-- 从数据库中删除一个玩家
function MPS:DeletePlayerFromDatabase(playerKey, isFromSync)
    if MPS_Database[playerKey] then
        MPS_Database[playerKey] = nil
        if not isFromSync then
            print("已从数据库中删除: " .. playerKey)
            self:BroadcastChange("DEL|" .. playerKey)
        end
        return true
    else
        return false
    end
end

-- 更新一个玩家的备注
function MPS:UpdatePlayerNote(playerKey, newNote, isFromSync)
    if MPS_Database[playerKey] then
        MPS_Database[playerKey].note = newNote
        if not isFromSync then
            print("已更新 " .. playerKey .. " 的备注。")
            self:BroadcastChange("UPD|" .. playerKey .. "|" .. newNote)
        end
        return true
    else
        return false
    end
end

-- ============================================================================
-- 插件通讯
-- ============================================================================

-- 用来分割字符串的辅助函数
local function split(str, sep)
    local result = {}
    for part in str:gmatch("([^"..sep.."]+)") do
        table.insert(result, part)
    end
    return result
end

-- 数据序列化: 将一个玩家的数据table转换成 "备注内容;添加时间" 格式的字符串
function MPS:SerializePlayerData(data)
    return ("%s;%s"):format(data.note, data.added or time())
end

-- 数据反序列化: 将字符串转回数据table
function MPS:DeserializePlayerData(str)
    local parts = split(str, ";")
    return { note = parts[1] or "无", added = tonumber(parts[2]) or time() }
end

-- 实时广播函数 (用于增、删、改操作)
function MPS:BroadcastChange(message)
    local channel = IsInRaid() and "RAID" or (IsInGroup() and "PARTY" or nil)
    if channel then
        C_ChatInfo.SendAddonMessage(ADDON_PREFIX, message, channel)
    end
end

-- ============================================================================
-- 入队合并同步逻辑
-- ============================================================================

-- 同步流程主函数 (仅由队长调用)
function MPS:InitiateSync()
    print("作为队长，开始进行数据同步...")
    C_ChatInfo.SendAddonMessage(ADDON_PREFIX, "SYNC_QUERY", IsInRaid() and "RAID" or "PARTY")
    
    self.syncData = { members = {}, allKeys = {} }
    for key, data in pairs(MPS_Database) do
        self.syncData.allKeys[key] = data
    end
    
    C_Timer.After(20, function() self:FinalizeSync() end)
end

-- 最终化同步流程 (超时或人齐后由队长调用)
function MPS:FinalizeSync()
    if not self.syncData then return end
    print("数据收集完毕，开始计算差异并分发...")
    
    local newEntries = {}
    for key, data in pairs(self.syncData.allKeys) do
        if not MPS_Database[key] then
            newEntries[key] = data
            MPS_Database[key] = data
        end
    end
    
    if next(newEntries) then
        local messageParts = {"SYNC_DISTRIBUTE"}
        for key, data in pairs(newEntries) do
            table.insert(messageParts, key .. "=" .. self:SerializePlayerData(data))
        end
        
        local message = table.concat(messageParts, "|")
        C_ChatInfo.SendAddonMessage(ADDON_PREFIX, message, IsInRaid() and "RAID" or "PARTY")
        print("同步完成！已向团队广播 " .. #newEntries .. " 个新条目。")
    else
        print("同步完成！没有发现新数据。")
    end
    
    self.syncData = nil
    -- 注意：根据新架构，这里不再主动刷新UI。刷新将由用户的下一次手动操作触发。
end

-- 处理所有收到的消息
function MPS:ProcessIncomingMessage(prefix, message, sender)
    if prefix ~= ADDON_PREFIX or sender == UnitName("player") then return end
    
    local parts = split(message, "|")
    local action = parts[1]

    -- 实时同步消息处理
    if action == "ADD" then
        local name, realm = strsplit("-", parts[2])
        self:AddPlayerToDatabase(name, realm, parts[3], true)
    elseif action == "DEL" then
        self:DeletePlayerFromDatabase(parts[2], true)
    elseif action == "UPD" then
        self:UpdatePlayerNote(parts[2], parts[3], true)
    -- 合并同步消息处理
    elseif action == "SYNC_QUERY" and not UnitIsGroupLeader("player") then
        local keys = {}
        for key in pairs(MPS_Database) do table.insert(keys, key) end
        if #keys > 0 then
            C_ChatInfo.SendAddonMessage(ADDON_PREFIX, "SYNC_RESPONSE|" .. table.concat(keys, ","), "WHISPER", sender)
        end
    elseif action == "SYNC_RESPONSE" and UnitIsGroupLeader("player") then
        if not self.syncData or self.syncData.members[sender] then return end
        self.syncData.members[sender] = true
        local memberKeys = split(parts[2], ",")
        for _, key in ipairs(memberKeys) do
            if not self.syncData.allKeys[key] then
                C_ChatInfo.SendAddonMessage(ADDON_PREFIX, "SYNC_REQ_DATA|" .. key, "WHISPER", sender)
            end
        end
    elseif action == "SYNC_REQ_DATA" then
        local key = parts[2]
        if MPS_Database[key] then
            local response = "SYNC_RESP_DATA|" .. key .. "=" .. self:SerializePlayerData(MPS_Database[key])
            C_ChatInfo.SendAddonMessage(ADDON_PREFIX, response, "WHISPER", sender)
        end
    elseif action == "SYNC_RESP_DATA" and UnitIsGroupLeader("player") then
        if not self.syncData then return end
        local dataPart = split(parts[2], "=")
        self.syncData.allKeys[dataPart[1]] = self:DeserializePlayerData(dataPart[2])
    elseif action == "SYNC_DISTRIBUTE" then
        for i = 2, #parts do
            local dataPart = split(parts[i], "=")
            if not MPS_Database[dataPart[1]] then
                local name, realm = strsplit("-", dataPart[1])
                local data = self:DeserializePlayerData(dataPart[2])
                self:AddPlayerToDatabase(name, realm, data.note, true)
            end
        end
    end
end

-- ============================================================================
-- 游戏事件注册与处理
-- ============================================================================

local eventFrame = CreateFrame("Frame", "MPSEventFrame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" and select(1, ...) == "MyPartyScanner" then
        MPS:InitializeDatabase()
        -- 调用UI.lua中的函数来创建界面
        MPS:CreateUI()
        
    elseif event == "CHAT_MSG_ADDON" then
        local prefix, message, _, sender = ...
        MPS:ProcessIncomingMessage(prefix, message, sender)
        
    elseif event == "GROUP_ROSTER_UPDATE" then
        -- 只有在组队状态下，并且是队长时，才触发同步
        if IsInGroup() and UnitIsGroupLeader("player") then
            -- 延迟2秒再开始同步, 防止事件过于频繁触发
            C_Timer.After(2, function()
                if IsInGroup() and UnitIsGroupLeader("player") then -- 再次确认
                    MPS:InitiateSync()
                end
            end)
        end
    end
end)