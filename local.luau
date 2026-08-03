local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local sprintEvent = ReplicatedStorage:WaitForChild("HorseSprintEvent")

local sprinting = false

local function isOnHorseSeat()
    local char = player.Character
    if not char then return false end
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if not humanoid then return false end
    local seatPart = humanoid.SeatPart
    if not seatPart then return false end
    return seatPart.Name == "HorseSeat"
end

local function setSprint(value)
    if sprinting == value then return end
    sprinting = value
    sprintEvent:FireServer(sprinting)
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
        if isOnHorseSeat() then
            setSprint(true)
        end
    end
end)

UserInputService.InputEnded:Connect(function(input, gameProcessed)
    if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
        setSprint(false)
    end
end)

-- Safety: if the player dismounts (or dies) while sprint flag is still true, clear it
local function watchHumanoid(humanoid)
    humanoid:GetPropertyChangedSignal("SeatPart"):Connect(function()
        if not humanoid.SeatPart or humanoid.SeatPart.Name ~= "HorseSeat" then
            setSprint(false)
        end
    end)
end

if player.Character then
    local hum = player.Character:FindFirstChildOfClass("Humanoid")
    if hum then watchHumanoid(hum) end
end

player.CharacterAdded:Connect(function(char)
    local humanoid = char:WaitForChild("Humanoid")
    watchHumanoid(humanoid)
end)

print("[HorseSprintInput] Sprint input listener initialized!")
