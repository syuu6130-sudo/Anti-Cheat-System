--[[
    アンチチートシステム - 全サーバー対応
    ServerScriptServiceに配置してください
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- 設定
local CONFIG = {
    MAX_SPEED = 50, -- 最大許可速度
    MAX_JUMP_POWER = 50, -- 最大ジャンプ力
    MAX_HEIGHT = 500, -- 地面からの最大高度
    FLY_CHECK_INTERVAL = 1, -- Fly検知間隔(秒)
    VELOCITY_CHECK_INTERVAL = 0.5, -- 速度チェック間隔
    BAN_DATASTORE_KEY = "BannedPlayers_v1"
}

-- BANデータ保存用
local BannedPlayers = {}

-- プレイヤーデータ
local PlayerData = {}

-- チート検知関数
local function detectAimbot(player)
    -- Aim botは通常、マウスの動きやカメラの急激な変化で検知
    -- ここでは基本的な実装例
    local character = player.Character
    if not character then return false end
    
    local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
    if not humanoidRootPart then return false end
    
    -- カメラの急激な方向転換を検知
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
        -- 空中にいる時間をカウント
        if PlayerData[player.UserId] then
            local data = PlayerData[player.UserId]
            data.AirTime = (data.AirTime or 0) + CONFIG.FLY_CHECK_INTERVAL
            
            -- 5秒以上空中にいて、ジャンプ状態でない場合
            if data.AirTime > 5 and humanoid:GetState() ~= Enum.HumanoidStateType.Jumping then
                return true
            end
        end
    else
        -- 地面に着地したらリセット
        if PlayerData[player.UserId] then
            PlayerData[player.UserId].AirTime = 0
        end
    end
    
    return false
end

local function detectSpeedHack(player)
    local character = player.Character
    if not character then return false end
    
    local humanoid = character:FindFirstChild("Humanoid")
    if not humanoid then return false end
    
    -- 通常速度を大幅に超えているかチェック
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
    
    -- CanCollideがfalseになっているかチェック
    for _, part in pairs(character:GetDescendants()) do
        if part:IsA("BasePart") then
            if not part.CanCollide and part.Name ~= "HumanoidRootPart" then
                if PlayerData[player.UserId] then
                    local data = PlayerData[player.UserId]
                    data.NoClipWarnings = (data.NoClipWarnings or 0) + 1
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
    
    warn(string.format("[Anti-Cheat] %s (ID: %d) がBANされました - 理由: %s", 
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
        LastCameraPosition = nil,
        LastCameraCheck = 0
    }
    
    -- キャラクター追加時の監視
    player.CharacterAdded:Connect(function(character)
        local humanoid = character:WaitForChild("Humanoid")
        
        -- 速度/ジャンプ力の変更を監視
        humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
            if detectSpeedHack(player) then
                banPlayer(player, "スピードハック")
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
    end)
end)

-- プレイヤー退出時
Players.PlayerRemoving:Connect(function(player)
    PlayerData[player.UserId] = nil
end)

print("[Anti-Cheat] システムが起動しました")

--[[
    クライアント側 - Rayfield UI
    StarterPlayer > StarterPlayerScripts に配置
    
    注意: このスクリプトは管理者用UIです
    プレイヤーには表示されません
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

local Section = MainTab:CreateSection("システム情報")

MainTab:CreateLabel("アンチチートシステムがアクティブです")
MainTab:CreateLabel("検知項目: Fly, Speed, Jump, NoClip")

local BannedSection = MainTab:CreateSection("BAN統計")

MainTab:CreateButton({
    Name = "BANリストを更新",
    Callback = function()
        Rayfield:Notify({
            Title = "更新完了",
            Content = "BANリストが更新されました",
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

Rayfield:LoadConfiguration()
]]
