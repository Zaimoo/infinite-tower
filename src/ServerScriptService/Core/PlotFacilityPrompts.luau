--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local FacilityConfig = require(ReplicatedStorage.Shared.Config.FacilityConfig)

local PlotFacilityPrompts = {}

function PlotFacilityPrompts.Attach(
	parent: Instance,
	name: string,
	hudAttr: string,
	objectText: string,
	actionText: string,
	keyCode: Enum.KeyCode,
	maxDist: number?,
	uiOffset: Vector2?
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt:SetAttribute("FacilityHUD", hudAttr)
	prompt.ObjectText = objectText
	prompt.ActionText = actionText
	prompt.MaxActivationDistance = maxDist or 15
	prompt.HoldDuration = 0
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = keyCode
	prompt.GamepadKeyCode = if keyCode == Enum.KeyCode.E then Enum.KeyCode.ButtonY else Enum.KeyCode.ButtonX
	prompt.ClickablePrompt = true
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	if uiOffset then
		prompt.UIOffset = uiOffset
	end
	prompt.Parent = parent
	return prompt
end

-- Market art is also installed on existing plots without going through the building constructor.
function PlotFacilityPrompts.EnsureMarket(market: Model)
	local interaction = market:FindFirstChild("FacilityInteraction")
	if not (interaction and interaction:IsA("BasePart")) then return end
	market:SetAttribute("Facility", "Market")
	local existing = interaction:FindFirstChild("FacilityHUDPrompt")
	if existing and existing:IsA("ProximityPrompt") then
		existing:SetAttribute("FacilityHUD", "Market")
		return
	end
	local cfg = FacilityConfig.FacilityLayout.Market
	PlotFacilityPrompts.Attach(interaction, "FacilityHUDPrompt", "Market", "The Market",
		cfg.PromptText or "Open Market", cfg.Keybind or Enum.KeyCode.F, 16)
end

return PlotFacilityPrompts
