--!strict
-- Shared accessibility and typography pass for imperative and React screen UI.
-- Upgrades legacy sans/serif fonts to FredokaOne with crisp rounded dark ink outlines,
-- preserves authored sizes, borders and fades, and covers lazily mounted windows as well as the HUD.
local TextReadability = {}
local INK = Color3.fromRGB(6, 10, 16)
local FREDOKA = Font.fromEnum(Enum.Font.FredokaOne)

local function shouldUpgradeToFredoka(family: string): boolean
	local lower = string.lower(family)
	if string.find(lower, "fredoka", 1, true) ~= nil then
		return false
	end
	if string.find(lower, "code", 1, true) ~= nil or string.find(lower, "mono", 1, true) ~= nil then
		return false
	end
	return string.find(lower, "gotham", 1, true) ~= nil
		or string.find(lower, "buildersans", 1, true) ~= nil
		or string.find(lower, "sourcesans", 1, true) ~= nil
		or string.find(lower, "arial", 1, true) ~= nil
		or string.find(lower, "cinzel", 1, true) ~= nil
		or string.find(lower, "garamond", 1, true) ~= nil
		or string.find(lower, "legacy", 1, true) ~= nil
		or string.find(lower, "fondamento", 1, true) ~= nil
end

function TextReadability.Watch(root: Instance)
	local watched: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local function visit(instance: Instance)
		if not (instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox")) then return end
		local screenGui = instance:FindFirstAncestorOfClass("ScreenGui")
		if not screenGui or watched[instance] then return end
		if screenGui:GetAttribute("NoTextReadability") or instance:GetAttribute("NoTextReadability") then
			return
		end
		watched[instance] = true
		local obj = instance :: TextLabel
		local connections: { RBXScriptConnection } = {}
		local applying = false
		local function apply()
			if applying or not obj.Parent then return end
			applying = true
			local face = obj.FontFace
			local familyLower = string.lower(face.Family)
			if not obj:GetAttribute("KeepFont") and shouldUpgradeToFredoka(face.Family) then
				obj.FontFace = FREDOKA
			elseif string.find(familyLower, "fredoka", 1, true) ~= nil then
				-- FredokaOne only defines Regular weight; keep native Regular so it never falls back.
				if face.Weight ~= Enum.FontWeight.Regular or face.Style ~= Enum.FontStyle.Normal then
					obj.FontFace = FREDOKA
				end
			elseif face.Weight.Value < Enum.FontWeight.ExtraBold.Value then
				obj.FontFace = Font.new(face.Family, Enum.FontWeight.ExtraBold, face.Style)
			end
			if obj:GetAttribute("NoReadabilityStroke") == true then
				local existingInk = obj:FindFirstChild("ReadabilityInk")
				if existingInk and existingInk:IsA("UIStroke") then
					existingInk:Destroy()
				end
				applying = false
				return
			end
			local ink: UIStroke? = nil
			for _, child in obj:GetChildren() do
				if child:IsA("UIStroke") and child.ApplyStrokeMode == Enum.ApplyStrokeMode.Contextual then
					ink = child
					break
				end
			end
			if not ink then
				ink = Instance.new("UIStroke")
				ink.Name = "ReadabilityInk"
				ink.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
				ink.Parent = obj
			end
			local stroke = ink :: UIStroke
			-- Dark lettering on gold buttons needs a light outline.
			local color = obj.TextColor3
			local isDenseBody = (not obj.TextScaled) and obj.TextSize <= 14
			stroke.Color = if math.max(color.R, color.G, color.B) < 0.3 then Color3.fromRGB(255, 239, 190) else INK
			stroke.Thickness = if obj.TextScaled then 2.4 elseif isDenseBody then 1.0 else math.clamp(obj.TextSize * 0.12, 1.5, 2.8)
			stroke.LineJoinMode = Enum.LineJoinMode.Round
			stroke.Transparency = if isDenseBody then math.max(obj.TextTransparency, 0.45) else obj.TextTransparency
			obj.TextStrokeTransparency = 1 -- avoid stacking the legacy one-pixel stroke
			applying = false
		end
		apply()
		for _, property in { "FontFace", "TextSize", "TextScaled", "TextColor3", "TextTransparency" } do
			table.insert(connections, obj:GetPropertyChangedSignal(property):Connect(apply))
		end
		table.insert(connections, obj.Destroying:Connect(function()
			for _, connection in connections do connection:Disconnect() end
		end))
	end
	-- The class check runs before deferring: most descendants (frames, rig parts in viewports) are
	-- not text, and scheduling a deferred thread for each of them was most of this module's cost.
	local function isText(d: Instance): boolean
		return d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox")
	end
	for _, descendant in root:GetDescendants() do
		if isText(descendant) then task.defer(visit, descendant) end
	end
	return root.DescendantAdded:Connect(function(descendant)
		if isText(descendant) then task.defer(visit, descendant) end
	end)
end

return TextReadability
