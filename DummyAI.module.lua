-- Dummy Combat AI Module for Roblox
-- This module assumes it's required from a ServerScript and passed a Dummy model with Humanoid

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")

local DummyAI = {}
DummyAI.__index = DummyAI

export type Config = {
	DashDuration: number,
	DashForce: number,
	DashCharges: number,
	DashRechargeDelay: number,
	PunchDamage: number,
	PunchCooldown: number,
	ComboGap: number,
	Animations: {
		forward: string,
		backward: string,
		idle: string,
		dash: string,
		punch1: string,
		punch2: string,
	},
}

local DEFAULTS: Config = {
	DashDuration = 0.28,
	DashForce = 60,
	DashCharges = 3,
	DashRechargeDelay = 5.0,
	PunchDamage = 5,
	PunchCooldown = 2.0,
	ComboGap = 0.2,
	Animations = {
		forward = "rbxassetid://118508595019855",
		backward = "rbxassetid://94254345514963",
		idle = "rbxassetid://75945529822700",
		dash = "rbxassetid://114314118923734",
		punch1 = "rbxassetid://112310068569596",
		punch2 = "rbxassetid://120442873306326",
	},
}

local function getHumanoid(model: Model): Humanoid?
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Humanoid") then
			return d
		end
	end
	return nil
end

local function getPrimaryPart(model: Model): BasePart?
	if model.PrimaryPart then return model.PrimaryPart end
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function distance(a: Vector3, b: Vector3): number
	return (a - b).Magnitude
end

local function getAlivePlayers(): {Player}
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		if char then
			local hum = getHumanoid(char)
			if hum and hum.Health > 0 then
				table.insert(list, plr)
			end
		end
	end
	return list
end

local function getHumanoidHealthRatio(hum: Humanoid): number
	if hum.MaxHealth <= 0 then return 0 end
	return hum.Health / hum.MaxHealth
end

local function resolvePlayerFromCreatorTag(humanoid: Humanoid): Player?
    -- Common convention: an ObjectValue named 'creator' points to the attacker
    local function extractPlayer(obj: Instance?): Player?
        if not obj then return nil end
        if obj:IsA("Player") then return obj end
        local plr = Players:GetPlayerFromCharacter(obj)
        if plr then return plr end
        return nil
    end

    local creator = humanoid:FindFirstChild("creator")
    if creator and creator:IsA("ObjectValue") then
        local plr = extractPlayer(creator.Value)
        if plr then return plr end
    end

    -- Search up the model tree for a nested 'creator'
    local model = humanoid.Parent
    if model and model:IsA("Model") then
        local tag = model:FindFirstChild("creator", true)
        if tag and tag:IsA("ObjectValue") then
            local plr = extractPlayer(tag.Value)
            if plr then return plr end
        end
    end

    -- Attribute-based fallback if your combat sets it
    local lastUserId = humanoid:GetAttribute("LastHitUserId")
    if typeof(lastUserId) == "number" then
        local plr = Players:GetPlayerByUserId(lastUserId)
        if plr then return plr end
    end

    return nil
end

local function chooseTarget(self): Player?
	-- Priority: recently damaged attacker > lowest HP player in range
	local attackers = {}
	for plr, lastHitTime in pairs(self.recentAttackers) do
		if os.clock() - lastHitTime < 8.0 then
			if plr.Character then
				local hum = getHumanoid(plr.Character)
				if hum and hum.Health > 0 then
					attackers[plr] = true
				end
			end
		end
	end

	local candidate: Player? = nil
	local candidateHp: number = math.huge
	local all = getAlivePlayers()
	for _, plr in ipairs(all) do
		local hum = plr.Character and getHumanoid(plr.Character)
		if hum then
			local hp = hum.Health
			if attackers[plr] then
				-- Strong bias to attacker: small negative hp to outrank others unless someone is very low
				hp = hp - 5
			end
			if hp < candidateHp then
				candidateHp = hp
				candidate = plr
			end
		end
	end
	return candidate
end

local function raycastFoot(space: Workspace, origin: Vector3)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Blacklist
	params.FilterDescendantsInstances = {}
	return space:Raycast(origin, Vector3.new(0, -6, 0), params)
end

local function verticalStepJump(hum: Humanoid, root: BasePart)
	-- Try jump if grounded and there is a step/obstacle ahead
	if hum.FloorMaterial ~= Enum.Material.Air then
		hum.Jump = true
		-- small impulse upward assists jump
		root:ApplyImpulse(Vector3.new(0, hum.HipHeight * root.AssemblyMass, 0))
	end
end

function DummyAI.new(model: Model, cfg: Config?)
	local self = setmetatable({}, DummyAI)
	self.model = model
	self.humanoid = assert(getHumanoid(model), "Dummy must have Humanoid")
	self.root = assert(getPrimaryPart(model), "Dummy must have PrimaryPart or HumanoidRootPart")
	self.cfg = table.clone(DEFAULTS)
	if cfg then
		for k, v in pairs(cfg) do
			self.cfg[k] = v
		end
	end
	self.dashCharges = self.cfg.DashCharges
	self.rechargeAt = 0
	self.currentTarget = nil
	self.recentAttackers = {}
	self.attacking = false
	self.lastPunchTime = 0
	self.humanoid.AutoRotate = true

	-- Load animations
	self.animator = self.humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", self.humanoid)
	self.anims = {}
	for name, id in pairs(self.cfg.Animations) do
		local anim = Instance.new("Animation")
		anim.AnimationId = id
		self.anims[name] = self.animator:LoadAnimation(anim)
	end

	-- Damage tracking
	self._diedConn = self.humanoid.Died:Connect(function()
		self:_teardown()
	end)
    self._lastHealth = self.humanoid.Health
    self._healthConn = self.humanoid.HealthChanged:Connect(function(newHealth)
        -- Track attacker on health loss
        if self._lastHealth and newHealth < self._lastHealth then
            local attacker = resolvePlayerFromCreatorTag(self.humanoid)
            if attacker then
                self:OnDamaged(attacker)
            end
        end

        if newHealth < 10 then
            -- Survival mechanic: full heal and forget
            self.humanoid.Health = self.humanoid.MaxHealth
            self.currentTarget = nil
            self.recentAttackers = {}
        end

        self._lastHealth = newHealth
    end)

	-- Hook up Touched-based damage intake marker via Humanoid:TakeDamage is not directly observable; rely on humanoid.HealthChanged + tags
	-- Users should call ai:OnDamaged(attackerPlayer) when this dummy is damaged by a player.

	-- Start think loop
	self._steppedConn = RunService.Heartbeat:Connect(function(dt)
		self:_step(dt)
	end)

	return self
end

function DummyAI:_teardown()
	if self._steppedConn then self._steppedConn:Disconnect() end
	if self._diedConn then self._diedConn:Disconnect() end
	if self._healthConn then self._healthConn:Disconnect() end
	for _, animTrack in pairs(self.anims) do
		pcall(function()
			animTrack:Stop(0.1)
		end)
	end
end

function DummyAI:OnDamaged(attackerPlayer: Player)
	if attackerPlayer then
		self.recentAttackers[attackerPlayer] = os.clock()
	end
end

function DummyAI:_intelligenceFactor(): number
	-- Less health => more intelligent (0.3 .. 1.0)
	local ratio = getHumanoidHealthRatio(self.humanoid)
	return math.clamp(1.2 - ratio, 0.3, 1.0)
end

function DummyAI:_canDash(): boolean
	if self.dashCharges <= 0 then return false end
	if os.clock() < self.rechargeAt then return false end
	return true
end

function DummyAI:_useDash()
	self.dashCharges -= 1
	if self.dashCharges <= 0 then
		self.rechargeAt = os.clock() + self.cfg.DashRechargeDelay
	end
end

function DummyAI:_tryRecharge()
	if self.dashCharges < self.cfg.DashCharges and os.clock() >= self.rechargeAt then
		self.dashCharges = self.cfg.DashCharges
	end
end

function DummyAI:_dashTowards(direction: Vector3)
	if not self:_canDash() then return end
	self:_useDash()
	local root = self.root
	local mass = root.AssemblyMass
	local endTime = os.clock() + self.cfg.DashDuration
	if self.anims.dash then self.anims.dash:Play(0.05, 1.0, 1.0) end
	while os.clock() < endTime do
		root:ApplyImpulse(direction.Unit * self.cfg.DashForce * mass)
		RunService.Heartbeat:Wait()
	end
end

function DummyAI:_shouldDash(distanceToTarget: number, approaching: boolean): boolean
	-- Near player: dash sometimes; Far: dash often
	local intel = self:_intelligenceFactor()
	if distanceToTarget > 60 then
		return math.random() < 0.8 * intel
	elseif distanceToTarget > 25 then
		return math.random() < 0.5 * intel
	else
		local base = approaching and 0.35 or 0.15
		return math.random() < base * intel
	end
end

function DummyAI:_shouldDodge(targetHum: Humanoid, targetRoot: BasePart): boolean
	-- If target is moving toward us, sometimes dodge
	local rel = (self.root.Position - targetRoot.Position)
	local relDir = rel.Unit
	local targetVel = targetRoot.AssemblyLinearVelocity
	local toward = targetVel:Dot(relDir) > 2
	return toward and (math.random() < 0.45 * self:_intelligenceFactor())
end

function DummyAI:_pathTo(targetPos: Vector3)
	local agentParams = {
		AgentRadius = 2.5,
		AgentHeight = 5.0,
		AgentCanJump = true,
		AgentJumpHeight = 7.0,
		AgentMaxSlope = 45,
	}
	local path = PathfindingService:CreatePath(agentParams)
	path:ComputeAsync(self.root.Position, targetPos)
	return path
end

function DummyAI:_moveAlongPath(path)
	if path.Status ~= Enum.PathStatus.Success then
		-- Try a direct move with obstacle avoidance via small dashes/jumps
		verticalStepJump(self.humanoid, self.root)
		return
	end
	local waypoints = path:GetWaypoints()
	for i, wp in ipairs(waypoints) do
		local dir = (wp.Position - self.root.Position)
		if dir.Magnitude > 2 then
            -- Switch to forward locomotion while moving
            if self.anims.idle and self.anims.idle.IsPlaying then
                self.anims.idle:Stop(0.1)
            end
            if self.anims.forward and not self.anims.forward.IsPlaying then
                self.anims.forward:Play(0.1, 1.0, 1.0)
            end
			self.humanoid:Move(dir.Unit)
			if wp.Action == Enum.PathWaypointAction.Jump then
				verticalStepJump(self.humanoid, self.root)
			end
			-- opportunistic micro dash to clear corners
			if self:_canDash() and math.random() < 0.12 * self:_intelligenceFactor() then
				self:_dashTowards(dir.Unit)
			end
		end
	end
end

function DummyAI:_face(targetPos: Vector3)
	local root = self.root
	local look = CFrame.lookAt(root.Position, Vector3.new(targetPos.X, root.Position.Y, targetPos.Z))
	root.CFrame = look
end

function DummyAI:_hitboxOnce(size: Vector3, offset: Vector3, damage: number, targetHum: Humanoid?)
	local hb = Instance.new("Part")
	hb.Size = size
	hb.Anchored = true
	hb.CanCollide = false
	hb.Transparency = 1
	hb.Name = "AI_Hitbox"
	hb.CFrame = self.root.CFrame * CFrame.new(offset)
	hb.Parent = workspace

	local hit = false
	local touchedConn
	touchedConn = hb.Touched:Connect(function(other)
		if hit then return end
		local hum = other.Parent and other.Parent:FindFirstChildOfClass("Humanoid")
		if hum and hum ~= self.humanoid then
			hit = true
			if targetHum and hum ~= targetHum then
				-- Only damage the intended target if provided
				return
			end
			hum:TakeDamage(damage)
		end
	end)

	delay(0.12, function()
		if touchedConn then touchedConn:Disconnect() end
		hb:Destroy()
	end)
end

function DummyAI:_tryPunch(targetHum: Humanoid, targetRoot: BasePart)
	if self.attacking then return end
	if os.clock() - self.lastPunchTime < self.cfg.PunchCooldown then return end
	local dist = distance(self.root.Position, targetRoot.Position)
	if dist > 6.5 then return end
	self.attacking = true
	self.lastPunchTime = os.clock()
	self:_face(targetRoot.Position)
	if self.anims.punch1 then self.anims.punch1:Play(0.05, 1.0, 1.0) end
	self:_hitboxOnce(Vector3.new(4,4,4), Vector3.new(0,0,-3), self.cfg.PunchDamage, targetHum)
	RunService.Heartbeat:Wait()
	RunService.Heartbeat:Wait()
	if self.anims.punch2 then self.anims.punch2:Play(0.05, 1.0, 1.0) end
	self:_hitboxOnce(Vector3.new(4,4,4), Vector3.new(0,0,-3), self.cfg.PunchDamage, targetHum)
	delay(self.cfg.PunchCooldown, function()
		self.attacking = false
	end)
end

function DummyAI:_step(dt: number)
	self:_tryRecharge()

	-- Acquire/refresh target
	if not self.currentTarget or not self.currentTarget.Character or not getHumanoid(self.currentTarget.Character) or getHumanoid(self.currentTarget.Character).Health <= 0 then
		self.currentTarget = chooseTarget(self)
	end

	-- Idle anim
	if self.anims.idle and not self.attacking then
		if not self.anims.idle.IsPlaying then
			self.anims.idle:Play(0.2, 1.0, 0.9)
		end
	end

	local target = self.currentTarget
	if not target then
		self.humanoid:Move(Vector3.zero)
		return
	end
	local targetChar = target.Character
	if not targetChar then return end
	local targetHum = getHumanoid(targetChar)
	local targetRoot = getPrimaryPart(targetChar)
	if not targetHum or not targetRoot then return end

	-- Combat logic
	local dist = distance(self.root.Position, targetRoot.Position)
	self:_face(targetRoot.Position)

	-- Dodge if approaching
	if self:_shouldDodge(targetHum, targetRoot) and self:_canDash() then
		local right = self.root.CFrame.RightVector
		local dir = (math.random() < 0.5) and right or -right
		self:_dashTowards(dir)
	end

	-- Move toward with pathfinding
	if dist > 4 then
		local p = self:_pathTo(targetRoot.Position)
		self:_moveAlongPath(p)
	else
		self.humanoid:Move(Vector3.zero)
        -- Stop forward locomotion when stationary
        if self.anims.forward and self.anims.forward.IsPlaying then
            self.anims.forward:Stop(0.1)
        end
	end

	-- Approach dash logic
	local approaching = (targetRoot.AssemblyLinearVelocity - self.root.AssemblyLinearVelocity).Magnitude > 2
	if self:_shouldDash(dist, approaching) then
		local dir = (targetRoot.Position - self.root.Position)
		self:_dashTowards(dir)
	end

	-- Try punch combo
	self:_tryPunch(targetHum, targetRoot)
end

return DummyAI
