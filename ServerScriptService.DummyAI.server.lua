-- ServerScript to attach the Dummy AI to a dummy model
-- Place this Script under ServerScriptService in Roblox Studio and adjust DUMMY_NAME

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

-- When used in Roblox Studio, put ModuleScript named 'DummyAI' next to this script
local DummyAI = require(script:FindFirstChild("DummyAI") or script.Parent:WaitForChild("DummyAI"))

local DUMMY_NAME = "Dummy" -- change to your NPC model name in Workspace

local function attachAI(dummyModel: Model)
	local ai = DummyAI.new(dummyModel, nil)
	-- Optional: connect damage funnels if your combat system tags damage sources
	-- Example: if Weapons tag hits with attacker Player, call ai:OnDamaged(attackerPlayer)
end

local function tryAttach()
	local dummy = workspace:FindFirstChild(DUMMY_NAME)
	if dummy and dummy:IsA("Model") then
		attachAI(dummy)
	end
end

workspace.ChildAdded:Connect(function(child)
	if child.Name == DUMMY_NAME and child:IsA("Model") then
		child.AncestryChanged:Wait()
		-- Wait humanoid root part exists
		local hum = child:FindFirstChildOfClass("Humanoid")
		if hum then
			attachAI(child)
		end
	end
end)

tryAttach()
