local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")

local M1Config = require(ReplicatedStorage:WaitForChild("M1Config"))

-- Remotos
local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes") or Instance.new("Folder")
remotesFolder.Name = "Remotes"
remotesFolder.Parent = ReplicatedStorage

local M1Request = remotesFolder:FindFirstChild("M1Request") or Instance.new("RemoteEvent")
M1Request.Name = "M1Request"
M1Request.Parent = remotesFolder

local M1Play = remotesFolder:FindFirstChild("M1Play") or Instance.new("RemoteEvent")
M1Play.Name = "M1Play"
M1Play.Parent = remotesFolder

-- Estado por jogador
local playerState = {}

local function getCharacterHumanoid(player)
  local character = player.Character
  if not character then return end
  local humanoid = character:FindFirstChildOfClass("Humanoid")
  return character, humanoid
end

local function raycastForward(character, distance)
  local root = character:FindFirstChild("HumanoidRootPart")
  if not root then return nil end
  local params = RaycastParams.new()
  params.FilterType = Enum.RaycastFilterType.Exclude
  params.FilterDescendantsInstances = { character }
  params.IgnoreWater = true
  return workspace:Raycast(root.Position, root.CFrame.LookVector * distance, params)
end

local function dashIfClear(character)
  local root = character:FindFirstChild("HumanoidRootPart")
  if not root then return end
  local hit = raycastForward(character, M1Config.DashDistance)
  if hit == nil then
    root.CFrame = root.CFrame + root.CFrame.LookVector * M1Config.DashDistance
  end
end

local function setWalkSpeedForDuration(humanoid, speed, duration, fallbackSpeed)
  if not humanoid then return end
  local original = humanoid.WalkSpeed
  humanoid.WalkSpeed = speed
  task.delay(duration, function()
    if humanoid and humanoid.Parent then
      humanoid.WalkSpeed = fallbackSpeed or original
    end
  end)
end

local function applyStunToHumanoid(humanoid, duration)
  if not humanoid or humanoid.Health <= 0 then return end
  local previous = humanoid.WalkSpeed
  humanoid:SetAttribute("Stunned", true)
  humanoid.WalkSpeed = 0
  task.delay(duration, function()
    if humanoid and humanoid.Parent then
      humanoid:SetAttribute("Stunned", false)
      if not humanoid:GetAttribute("Stunned") then
        humanoid.WalkSpeed = previous
      end
    end
  end)
end

local function findEffectsRoot()
  local node = ReplicatedStorage
  for _, name in ipairs(M1Config.EffectsPath or {}) do
    node = node:FindFirstChild(name)
    if not node then
      return nil
    end
  end
  return node
end

local function spawnEffectForAttack(character, side)
  local root = character:FindFirstChild("HumanoidRootPart")
  if not root then return end
  local effectsRoot = findEffectsRoot()
  if not effectsRoot then return end

  local effectName = side == "Left" and M1Config.Effects.Left or M1Config.Effects.Right
  if not effectName then return end
  local template = effectsRoot:FindFirstChild(effectName)
  if not template then return end

  local userId = tostring(character:GetAttribute("OwnerUserId") or 0)
  local opposite = side == "Left" and "Right" or "Left"
  local targetNameOpp = "M1Effect_" .. userId .. "_" .. opposite

  for _, inst in ipairs(workspace:GetChildren()) do
    if inst.Name == targetNameOpp then
      inst:Destroy()
    end
  end

  local clone = template:Clone()
  clone.Name = "M1Effect_" .. userId .. "_" .. side

  if clone:IsA("Model") then
    local primary = clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart", true)
    if primary then
      clone:PivotTo(root.CFrame)
    end
  elseif clone:IsA("BasePart") then
    clone.Anchored = true
    clone.CFrame = root.CFrame
  end

  clone.Parent = workspace
  Debris:AddItem(clone, M1Config.Effects.Lifetime or 2)
end

local function buildHitboxCFrame(root)
  local position = root.Position + root.CFrame.LookVector * (M1Config.Hitbox.ForwardOffset or 4)
  local orientation = root.CFrame - root.CFrame.Position
  return CFrame.new(position) * orientation
end

local function performHit(character)
  local humanoid = character:FindFirstChildOfClass("Humanoid")
  local root = character:FindFirstChild("HumanoidRootPart")
  if not humanoid or not root then return false end

  local part = Instance.new("Part")
  part.Name = "M1Hitbox"
  part.Color = (M1Config.Hitbox.Color or Color3.new(1, 0, 0))
  part.Transparency = M1Config.Hitbox.Transparency or 0.7
  part.CanCollide = false
  part.CanTouch = false
  part.Anchored = true
  part.Size = M1Config.Hitbox.Size or Vector3.new(5, 5, 6)
  part.CFrame = buildHitboxCFrame(root)
  part.Parent = workspace
  Debris:AddItem(part, M1Config.Hitbox.Lifetime or 0.15)

  local params = OverlapParams.new()
  params.FilterType = Enum.RaycastFilterType.Exclude
  params.FilterDescendantsInstances = { character }
  params.MaxParts = 100

  local parts = workspace:GetPartBoundsInBox(part.CFrame, part.Size, params)
  local damaged = false
  local alreadyDamaged = {}

  for _, p in ipairs(parts) do
    local parent = p and p.Parent
    if parent then
      local targetHumanoid = parent:FindFirstChildOfClass("Humanoid")
      if targetHumanoid and targetHumanoid.Health > 0 and not alreadyDamaged[targetHumanoid] then
        alreadyDamaged[targetHumanoid] = true
        damaged = true
        local dmg = M1Config.Damage
        if math.random() < (M1Config.CriticalChance or 0) then
          dmg = M1Config.CriticalDamage or dmg
        end
        targetHumanoid:TakeDamage(dmg)
        applyStunToHumanoid(targetHumanoid, M1Config.StunDuration or 1.0)
      end
    end
  end

  return damaged
end

Players.PlayerAdded:Connect(function(player)
  player.CharacterAdded:Connect(function(character)
    character:SetAttribute("OwnerUserId", player.UserId)
  end)
end)

M1Request.OnServerEvent:Connect(function(player)
  local character, humanoid = getCharacterHumanoid(player)
  if not character or not humanoid or humanoid.Health <= 0 then return end

  local now = os.clock()
  local state = playerState[player] or { comboIndex = 0, lastAttackTime = 0, cooldownUntil = 0 }
  playerState[player] = state

  if now < (state.cooldownUntil or 0) then return end

  if (now - (state.lastAttackTime or 0)) > (M1Config.ComboWindow or 0.6) then
    state.comboIndex = 0
  end

  if state.comboIndex == 4 then return end

  local nextIndex = (state.comboIndex or 0) + 1

  setWalkSpeedForDuration(humanoid, M1Config.AttackWalkSpeed or 5, 0.35, M1Config.DefaultWalkSpeed or 16)

  if nextIndex == 1 then
    dashIfClear(character)
  end

  local side = (nextIndex % 2 == 1) and "Right" or "Left"
  spawnEffectForAttack(character, side)

  performHit(character)

  state.comboIndex = nextIndex
  state.lastAttackTime = now

  M1Play:FireClient(player, side, nextIndex)

  if state.comboIndex >= 4 then
    state.cooldownUntil = now + (M1Config.CooldownAfterFullCombo or 1.0)
    task.delay(0.35, function()
      if humanoid and humanoid.Parent then
        humanoid.WalkSpeed = M1Config.DefaultWalkSpeed or 16
      end
    end)
    state.comboIndex = 0
    state.lastAttackTime = 0
  end
end)
