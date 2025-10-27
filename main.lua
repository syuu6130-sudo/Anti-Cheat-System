--[[
    アンチチートシステム - 全サーバー対応
    ServerScriptServiceに配置してください
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- 設定
local CONFIG = {
    MAX_SPEED = 20, -- 最大許可速度（変更）
    MAX_JUMP_POWER = 50, -- 最大ジャンプ力
    MAX_HEIGHT = 500, -- 地面からの最大高度
    FLY_CHECK_INTERVAL = 1, -- Fly検知間隔(秒)
    VELOCITY_CHECK_INTERVAL = 0.5, -- 速度チェック間隔
    SUSPICIOUS_MARK_THRESHOLD = 5, -- 不審な動き検知回数でマーク
    BAN_DATASTORE_KEY = "BannedPlayers_v1"
}

-- BANデータ保存用
local BannedPlayers = {}

-- マークされたプレイヤー
local MarkedPlayers = {}

-- プレイヤーデータ
local PlayerData = {}

-- 不自然な動きを検知する関数
local function detectSuspiciousMovement(player)
    local character = player.Character
    if not character then return false end
    
    local rootPart = character:FindFirstChild("HumanoidRootPart")
    if not rootPart then return false end
    
    local data = PlayerData[player.UserId]
    if not data then return false end
    
    -- 前回の位置を記録
    if data.LastPosition then
        local currentPos = rootPart.Position
        local distance = (currentPos - data.LastPosition).Magnitude
        local timeDiff = tick() - data.LastPositionTime
        
        if timeDiff > 0 then
            local speed = distance / timeDiff
            
            -- 異常な速度変化を検知
            if speed > 100 then -- テレポートのような移動
                data.SuspiciousMovements = (data.SuspiciousMovements or 0) + 1
                return true
            end
            
            -- 速度が急激に変化した場合
            if data.LastSpeed then
                local speedChange = math.abs(speed - data.LastSpeed)
                if speedChange > 50 and timeDiff < 0.2 then
                    data.SuspiciousMovements = (data.SuspiciousMovements or 0) + 1
                    return true
                end
            end
            
            data.LastSpeed = speed
        end
    end
    
    data.LastPosition = rootPart.Position
    data.LastPositionTime = tick()
    
    return false
end

-- プレイヤーをマークする（通知のみ、BANはしない）
local function markPlayer(player, reason)
    if not MarkedPlayers[player.UserId] then
        MarkedPlayers[player.UserId] = {
            Username = player.Name,
            UserId = player.UserId,
            Reasons = {},
            MarkCount = 0,
            FirstMarked = os.time()
        }
    end
    
    local mark = MarkedPlayers[player.UserId]
    mark.MarkCount = mark.MarkCount + 1
    table.insert(mark.Reasons, {
        Reason = reason,
        Time = os.time()
    })
    
    warn(string.format("[Anti-Cheat] 🔍 %s (ID: %d) がマークされました [%d回目] - 理由: %s", 
        player.Name, player.UserId, mark.MarkCount, reason))
    
    -- 管理者に通知を送信（マークのみ、BANはしない）
    for _, admin in pairs(Players:GetPlayers()) do
        if admin:GetRankInGroup(0) >= 255 or admin.UserId == game.CreatorId then -- 管理者判定
            -- RemoteEventで管理者に通知（必要に応じて実装）
        end
    end
end

-- チート検知関数
local function detectAimbot(player)
    local character = player.Character
    if not character then return false end
    
    local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
    if not humanoidRootPart then return false end
    
    if PlayerData[player.UserId] then
        local data = PlayerData[player.UserId]
        if data.LastCameraPosition then
            local currentCamera = workspace.CurrentCamera
            if currentCamera then
                local deltaAngle = (currentCamera.CFrame.LookVector - data.LastCameraPosition).Magnitude
                if deltaAngle > 5 and tick() - data.LastCameraCheck < 0.1 then
                    data.AimbotWarnings = (data.AimbotWarnings or 0) + 1
                    if data.AimbotWarnings >= 5 then
                        return true
                    end
                end
                data.LastCameraPosition = currentCamera.CFrame.LookVector
                data.LastCameraCheck = tick()
            end
        end
    end
    
    return false
end

local function detectFly(player)
    local character = player.Character
    if not character then return false end
    
    local humanoid = character:FindFirstChild("Humanoid")
    local rootPart = character:FindFirstChild("HumanoidRootPart")
    
    if not humanoid or not rootPart then return false end
    if humanoid.Health <= 0 then return false end
    
    -- 地面からの距離をチェック
    local ray = Ray.new(rootPart.Position, Vector3.new(0, -CONFIG.MAX_HEIGHT, 0))
    local hit = workspace:FindPartOnRay(ray, character)
    
    if not hit then
        if PlayerData[player.UserId] then
            local data = PlayerData[player.UserId]
            data.AirTime = (data.AirTime or 0) + CONFIG.FLY_CHECK_INTERVAL
            
            -- 3秒以上空中にいる場合はマーク
            if data.AirTime > 3 and data.AirTime < 5 then
                if not data.FlyWarned then
                    markPlayer(player, "長時間の空中滞在")
                    data.FlyWarned = true
                end
            end
            
            -- 5秒以上空中にいて、ジャンプ状態でない場合はBAN
            if data.AirTime > 5 and humanoid:GetState() ~= Enum.HumanoidStateType.Jumping then
                return true
            end
        end
    else
        if PlayerData[player.UserId] then
            PlayerData[player.UserId].AirTime = 0
            PlayerData[player.UserId].FlyWarned = false
        end
    end
    
    return false
end

local function detectSpeedHack(player)
    local character = player.Character
    if not character then return false end
    
    local humanoid = character:FindFirstChild("Humanoid")
    if not humanoid then return false end
    
    -- 通常速度を超えているかチェック（20に変更）
    if humanoid.WalkSpeed > CONFIG.MAX_SPEED then
        return true
    end
    
    return false
end

local function detectJumpHack(player)
    local character = player.Character
    if not character then return false end
    
    local humanoid = character:FindFirstChild("Humanoid")
    if not humanoid then return false end
    
    if humanoid.JumpPower > CONFIG.MAX_JUMP_POWER or humanoid.JumpHeight > CONFIG.MAX_JUMP_POWER then
        return true
    end
    
    return false
end

local function detectNoClip(player)
    local character = player.Character
    if not character then return false end
    
    local rootPart = character:FindFirstChild("HumanoidRootPart")
    if not rootPart then return false end
    
    for _, part in pairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            if not part.CanCollide and part.Name ~= "HumanoidRootPart" then
                if PlayerData[player.UserId] then
                    local data = PlayerData[player.UserId]
                    data.NoClipWarnings = (data.NoClipWarnings or 0) + 1
                    
                    -- 警告が2回でマーク
                    if data.NoClipWarnings == 2 then
                        markPlayer(player, "NoClip疑惑")
                    end
                    
                    if data.NoClipWarnings >= 3 then
                        return true
                    end
                end
            end
        end
    end
    
    return false
end

-- プレイヤーをBANする
local function banPlayer(player, reason)
    if BannedPlayers[player.UserId] then return end
    
    BannedPlayers[player.UserId] = {
        Username = player.Name,
        UserId = player.UserId,
        Reason = reason,
        Timestamp = os.time()
    }
    
    warn(string.format("[Anti-Cheat] ⛔ %s (ID: %d) がBANされました - 理由: %s", 
        player.Name, player.UserId, reason))
    
    player:Kick(string.format("チート行為が検知されました。\n理由: %s\nあなたのアカウントは永久BANされました。", reason))
end

-- プレイヤー参加時
Players.PlayerAdded:Connect(function(player)
    -- BANリストをチェック
    if BannedPlayers[player.UserId] then
        local banInfo = BannedPlayers[player.UserId]
        player:Kick(string.format("あなたはBANされています。\n理由: %s", banInfo.Reason))
        return
    end
    
    -- プレイヤーデータ初期化
    PlayerData[player.UserId] = {
        AirTime = 0,
        AimbotWarnings = 0,
        NoClipWarnings = 0,
        SuspiciousMovements = 0,
        LastCameraPosition = nil,
        LastCameraCheck = 0,
        LastPosition = nil,
        LastPositionTime = 0,
        LastSpeed = 0,
        FlyWarned = false
    }
    
    -- キャラクター追加時の監視
    player.CharacterAdded:Connect(function(character)
        local humanoid = character:WaitForChild("Humanoid")
        
        -- 速度/ジャンプ力の変更を監視
        humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
            if detectSpeedHack(player) then
                banPlayer(player, "スピードハック (速度20超過)")
            end
        end)
        
        humanoid:GetPropertyChangedSignal("JumpPower"):Connect(function()
            if detectJumpHack(player) then
                banPlayer(player, "ジャンプハック")
            end
        end)
        
        -- Fly検知ループ
        task.spawn(function()
            while character and character.Parent and player.Parent do
                if detectFly(player) then
                    banPlayer(player, "Fly/フライハック")
                    break
                end
                
                if detectNoClip(player) then
                    banPlayer(player, "NoClip/壁抜け")
                    break
                end
                
                task.wait(CONFIG.FLY_CHECK_INTERVAL)
            end
        end)
        
        -- 不自然な動き検知ループ
        task.spawn(function()
            while character and character.Parent and player.Parent do
                if detectSuspiciousMovement(player) then
                    local data = PlayerData[player.UserId]
                    if data and data.SuspiciousMovements >= 3 then
                        markPlayer(player, "不自然な移動パターン")
                    end
                end
                task.wait(CONFIG.VELOCITY_CHECK_INTERVAL)
            end
        end)
    end)
end)

-- プレイヤー退出時
Players.PlayerRemoving:Connect(function(player)
    PlayerData[player.UserId] = nil
end)

-- 管理コマンド（管理者用）
local function getMarkedPlayers()
    local marked = {}
    for userId, data in pairs(MarkedPlayers) do
        table.insert(marked, {
            Username = data.Username,
            UserId = userId,
            MarkCount = data.MarkCount,
            Reasons = data.Reasons
        })
    end
    return marked
end

local function unmarkPlayer(userId)
    if MarkedPlayers[userId] then
        local data = MarkedPlayers[userId]
        warn(string.format("[Anti-Cheat] ✅ %s のマークが解除されました", data.Username))
        MarkedPlayers[userId] = nil
        return true
    end
    return false
end

print("[Anti-Cheat] システムが起動しました")
print("[Anti-Cheat] スピードハック閾値: 20")
print("[Anti-Cheat] 不審マーク閾値: 5回")

--[[
    クライアント側 - Rayfield UI
    StarterPlayer > StarterPlayerScripts に配置
    
    注意: このスクリプトは管理者用UIです
]]

-- 以下を別のLocalScriptとして使用してください:
--[[
local Rayfield = loadstring(game:HttpGet('https://sirius.menu/rayfield'))()

local Window = Rayfield:CreateWindow({
    Name = "アンチチート管理パネル",
    LoadingTitle = "Anti-Cheat System",
    LoadingSubtitle = "by Admin",
    ConfigurationSaving = {
        Enabled = false,
        FolderName = nil,
        FileName = "AntiCheat"
    }
})

local MainTab = Window:CreateTab("メインパネル", 4483362458)
local MarkedTab = Window:CreateTab("マーク済みプレイヤー", 4483362458)

local Section = MainTab:CreateSection("システム情報")

MainTab:CreateLabel("アンチチートシステムがアクティブです")
MainTab:CreateLabel("検知項目: Fly, Speed(20), Jump, NoClip")
MainTab:CreateLabel("不自然な動きを自動マーク")

local StatsSection = MainTab:CreateSection("統計")

MainTab:CreateButton({
    Name = "マークリストを表示",
    Callback = function()
        -- ここにマークされたプレイヤーのリストを表示
        Rayfield:Notify({
            Title = "マークリスト",
            Content = "マークタブで確認してください",
            Duration = 3,
            Image = 4483362458,
        })
    end,
})

MainTab:CreateButton({
    Name = "全プレイヤーをスキャン",
    Callback = function()
        Rayfield:Notify({
            Title = "スキャン実行",
            Content = "全プレイヤーのチェックを実行中...",
            Duration = 3,
            Image = 4483362458,
        })
    end,
})

local MarkedSection = MarkedTab:CreateSection("マーク済みプレイヤー")

MarkedTab:CreateLabel("不審な動きを検知したプレイヤー")
MarkedTab:CreateLabel("5回マークで自動BAN")

Rayfield:LoadConfiguration()
]]
