local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local M1Config = require(ReplicatedStorage:WaitForChild("M1Config"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local M1Request = remotes:WaitForChild("M1Request")
local M1Play = remotes:WaitForChild("M1Play")

local ContextActionService = game:GetService("ContextActionService")

local function getHumanoid()
  local character = player.Character or player.CharacterAdded:Wait()
  return character:FindFirstChildOfClass("Humanoid")
end

local function playAnimation(side)
  local humanoid = getHumanoid()
  if not humanoid then return end
  local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid)

  local animId = nil
  if side == "Right" then
    animId = M1Config.Animations.Right
  else
    animId = M1Config.Animations.Left
  end

  -- Fallback: tentar encontrar em ReplicatedStorage/Animations/Zenitsu
  local animationInstance = nil
  if not animId then
    local animationsRoot = ReplicatedStorage:FindFirstChild("Animations")
    if animationsRoot then
      local zenitsu = animationsRoot:FindFirstChild("Zenitsu")
      if zenitsu then
        animationInstance = zenitsu:FindFirstChild(side == "Right" and "M1Right" or "M1Left")
      end
    end
  end

  if animId or animationInstance then
    local track
    if animId then
      local animation = Instance.new("Animation")
      animation.AnimationId = animId
      track = animator:LoadAnimation(animation)
    else
      track = animator:LoadAnimation(animationInstance)
    end
    if track then
      track.Priority = Enum.AnimationPriority.Action
      track:Play(0.05, 1.0, 1.0)
    end
  end
end

M1Play.OnClientEvent:Connect(function(side)
  playAnimation(side)
end)

local function handleM1(actionName, inputState)
  if inputState == Enum.UserInputState.Begin then
    M1Request:FireServer()
  end
end

ContextActionService:BindAction("M1_Attack", handleM1, true, Enum.UserInputType.MouseButton1)
