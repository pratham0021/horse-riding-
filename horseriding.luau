


local RunService = game:GetService("RunService")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local horse = workspace:WaitForChild("horse rig")
local pp = horse:FindFirstChild("horse_realtime.002") or horse.PrimaryPart
local animController = horse:FindFirstChildOfClass("AnimationController")
local animator = animController and animController:FindFirstChildOfClass("Animator")
local seat = horse:WaitForChild("HorseSeat")
local prompt = pp:FindFirstChildOfClass("ProximityPrompt")

pp:SetNetworkOwner(nil)

local uprightAttachment = pp:FindFirstChild("UprightAttachment") or Instance.new("Attachment")
uprightAttachment.Name = "UprightAttachment"
uprightAttachment.Axis = Vector3.new(0, 1, 0)
uprightAttachment.Parent = pp

local uprightAlign = pp:FindFirstChild("UprightAlign") or Instance.new("AlignOrientation")
uprightAlign.Name = "UprightAlign"
uprightAlign.Attachment0 = uprightAttachment
uprightAlign.Mode = Enum.OrientationAlignmentMode.OneAttachment

uprightAlign.PrimaryAxisOnly = true
uprightAlign.AlignType = Enum.AlignType.PrimaryAxisParallel
uprightAlign.PrimaryAxis = Vector3.new(0, 1, 0)
uprightAlign.RigidityEnabled = false
uprightAlign.Responsiveness = 25
uprightAlign.MaxTorque = 1e7
uprightAlign.MaxAngularVelocity = 6
uprightAlign.Parent = pp

local MAX_HORIZONTAL_SPEED = 80
local MAX_UPWARD_SPEED     = 20
local MAX_DOWNWARD_SPEED   = 60
local VELOCITY_BLEND_RATE  = 25

local sprinting = false

local sprintEvent = ReplicatedStorage:WaitForChild("HorseSprintEvent")
sprintEvent.OnServerEvent:Connect(function(player, value)
	local char = player.Character
	if not char then return end
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if not humanoid then return end
	if seat.Occupant ~= humanoid then return end
	sprinting = (value == true)
end)

local animContainer = horse:FindFirstChild("horse rig")
if not animContainer or not animator then
	warn("[HorseMovement] Missing animation container or animator!")
	return
end

local tracks = {}

local function findKFS(name)
	for _, desc in animContainer:GetDescendants() do
		if desc:IsA("KeyframeSequence") and desc.Name == name then
			return desc
		end
	end
	return nil
end

local function loadAnim(name)
	local kfs = findKFS(name)
	if not kfs then
		warn("[HorseMovement] Could not find KeyframeSequence: " .. name)
		return nil
	end
	kfs.Loop = true
	local id = KeyframeSequenceProvider:RegisterKeyframeSequence(kfs)
	local anim = Instance.new("Animation")
	anim.AnimationId = id
	local track = animator:LoadAnimation(anim)
	track.Priority = Enum.AnimationPriority.Action
	return track
end

tracks.idle   = loadAnim("horse idle")
tracks.walk   = loadAnim("walk animation horse_metarig|metarigAction")
tracks.trot   = loadAnim("single footing")
tracks.canter = loadAnim("catering animation")
tracks.gallop = loadAnim("Imported Animation Clip")

local currentAnimName = nil

local function playAnim(name)
	if currentAnimName == name then return end
	if currentAnimName and tracks[currentAnimName] then
		tracks[currentAnimName]:Stop(0.3)
	end
	if tracks[name] then
		tracks[name]:Play(0.3)
		currentAnimName = name
	end
end

local function stopAllAnimations()
	if currentAnimName and tracks[currentAnimName] then
		tracks[currentAnimName]:Stop(0.3)
	end
	currentAnimName = nil
end

local animationsActive = false

local function adjustRiderPosition()
	task.spawn(function()
		local seatWeld = nil
		for _ = 1, 10 do
			task.wait(0.1)
			for _, child in seat:GetChildren() do
				if child:IsA("Weld") and child.Name == "SeatWeld" then
					seatWeld = child
					break
				end
			end
			if seatWeld then break end
		end
		if not seatWeld then return end

		local c0 = seatWeld.C0
		local pos = c0.Position
		local rotOnly = c0 - pos
		local newY = pos.Y - 1.7
		seatWeld.C0 = CFrame.new(pos.X, newY, pos.Z) * rotOnly
	end)
end

seat:GetPropertyChangedSignal("Occupant"):Connect(function()
	if seat.Occupant then
		adjustRiderPosition()

		task.defer(function()
			pp:SetNetworkOwner(nil)
		end)
	else
		sprinting = false
	end
end)

if prompt then
	prompt.Triggered:Connect(function(player)
		local character = player.Character
		if not character then return end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then return end
		if seat.Occupant then return end
		seat:Sit(humanoid)
	end)
end

local WALK_TROT_CAP = 16
local SPRINT_MAX     = 32
local ACCELERATION   = 15
local DECELERATION   = 30
local TURN_SPEED     = 2.5
local REVERSE_SPEED  = 12

local currentSpeed = 0
local currentSteer = 0
local STEER_SMOOTH_RATE = 4

local ownershipCheckAccum = 0
local OWNERSHIP_CHECK_INTERVAL = 1

local function applyDrivingVelocity(desiredHorizontalVel, dt)
	local current = pp.AssemblyLinearVelocity
	local blend = math.clamp(VELOCITY_BLEND_RATE * dt, 0, 1)

	local newX = current.X + (desiredHorizontalVel.X - current.X) * blend
	local newZ = current.Z + (desiredHorizontalVel.Z - current.Z) * blend

	local horiz = Vector3.new(newX, 0, newZ)
	if horiz.Magnitude > MAX_HORIZONTAL_SPEED then
		horiz = horiz.Unit * MAX_HORIZONTAL_SPEED
		newX, newZ = horiz.X, horiz.Z
	end

	local newY = math.clamp(current.Y, -MAX_DOWNWARD_SPEED, MAX_UPWARD_SPEED)

	pp.AssemblyLinearVelocity = Vector3.new(newX, newY, newZ)
end

RunService.Heartbeat:Connect(function(dt)
ownershipCheckAccum += dt
	if ownershipCheckAccum >= OWNERSHIP_CHECK_INTERVAL then
		ownershipCheckAccum = 0
		if pp:GetNetworkOwner() ~= nil then
			pp:SetNetworkOwner(nil)
		end
	end

	local occupant = seat.Occupant

	if not occupant then
		if currentSpeed > 0.1 then
			currentSpeed = math.max(currentSpeed - DECELERATION * dt, 0)
		elseif currentSpeed < -0.1 then
			currentSpeed = math.min(currentSpeed + DECELERATION * dt, 0)
		else
			currentSpeed = 0
		end

		local fwd = pp.CFrame.LookVector
		local vel = fwd * currentSpeed
		applyDrivingVelocity(vel, dt)

		playAnim("idle")
		animationsActive = false
		local av = pp.AssemblyAngularVelocity
		pp.AssemblyAngularVelocity = Vector3.new(av.X, 0, av.Z)
		return
	end

	local throttle = seat.Throttle
	local steer    = seat.Steer

	if throttle > 0 then
		animationsActive = true
	end

	local speedCap = sprinting and SPRINT_MAX or WALK_TROT_CAP

	local targetSpeed
	if throttle >= 0 then
		targetSpeed = throttle * speedCap
	else
		targetSpeed = throttle * REVERSE_SPEED
	end

	if targetSpeed > currentSpeed then
		currentSpeed = math.min(currentSpeed + ACCELERATION * dt, targetSpeed)
	elseif targetSpeed < currentSpeed then
		currentSpeed = math.max(currentSpeed - DECELERATION * dt, targetSpeed)
	end

	if not sprinting and currentSpeed > WALK_TROT_CAP then
		currentSpeed = math.max(currentSpeed - DECELERATION * dt, WALK_TROT_CAP)
	end

	local steerRate = STEER_SMOOTH_RATE * dt
	if steer > currentSteer then
		currentSteer = math.min(currentSteer + steerRate, steer)
	elseif steer < currentSteer then
		currentSteer = math.max(currentSteer - steerRate, steer)
	end

	local turnAngVel = 0
	if math.abs(currentSpeed) > 0.5 then
		local speedFactor = 1 - math.min(math.abs(currentSpeed) / SPRINT_MAX, 1) * 0.6
		turnAngVel = -currentSteer * TURN_SPEED * speedFactor
		if currentSpeed < 0 then
			turnAngVel = -turnAngVel
		end
	end
	local existingAngVel = pp.AssemblyAngularVelocity
	pp.AssemblyAngularVelocity = Vector3.new(existingAngVel.X, turnAngVel, existingAngVel.Z)

	local fwd = pp.CFrame.LookVector
	local vel = fwd * currentSpeed
	applyDrivingVelocity(vel, dt)

	if not animationsActive then
		stopAllAnimations()
	else
		local absSpeed = math.abs(currentSpeed)
		if absSpeed < 1 then
			playAnim("idle")
		elseif absSpeed < 8 then
			playAnim("walk")
		elseif absSpeed < 16 then
			playAnim("trot")
		elseif absSpeed < 24 then
			playAnim("canter")
		else
			playAnim("gallop")
		end
	end
end)

print("[HorseMovement] Horse movement script initialized (W = walk/trot, Shift+W = gallop)!")
