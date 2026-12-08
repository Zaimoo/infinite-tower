-- Run on the client in a disposable Studio playtest while the Master is in the hub.
return function()
	assert(game:GetService("RunService"):IsStudio())
	local rs = game:GetService("ReplicatedStorage")
	local catalog = require(rs.Shared.Config.ArtifactCatalog)
	local plots = workspace:WaitForChild("WaitingRoomPlots", 10)
	local visuals = workspace:WaitForChild("ClientForgePedestalVisuals", 10)
	assert(plots and visuals, "The forge renderer must be running")
	local id = "PedestalTest_" .. game:GetService("HttpService"):GenerateGUID(false)
	local seed = table.clone(catalog.Seeds.art_hunters_shortbow)
	seed.TemplateId, seed.ModelAssetId = id, id
	catalog.Seeds[id] = seed

	local plot = Instance.new("Folder")
	local source = Instance.new("Model")
	source.Name = id
	local function waitFor(predicate, message)
		local deadline = os.clock() + 8
		repeat
			if predicate() then return end
			task.wait(0.1)
		until os.clock() >= deadline
		error(message)
	end
	local ok, err = pcall(function()
		local forge = Instance.new("Model", plot)
		forge.Name = "Building_Blacksmith"
		local slots = Instance.new("Folder", forge)
		slots.Name = "Pedestals"
		local pedestal = Instance.new("Model", slots)
		pedestal.Name = "Pedestal_1"
		pedestal:SetAttribute("Unlocked", true)
		pedestal:SetAttribute("TemplateId", id)
		local root = Instance.new("Part", pedestal)
		root.Name = "PedestalRoot"
		root.Anchored = true
		root.Position = Vector3.new(20, 10, 0)
		local anchor = Instance.new("Attachment", root)
		anchor.Name = "DisplayAnchor"
		local handle = Instance.new("Part", source)
		handle.Name = "Handle"
		handle.Transparency = 1
		source.Parent = rs.Assets.Weapons
		plot.Parent = plots
		task.wait(0.3)
		forge:SetAttribute("RollBatchSeq", 1)
		task.wait(6) -- the roll and its reveal grace period have expired
		assert(not visuals:FindFirstChild(id), "An invisible handle was cached as a weapon")
		local blade = Instance.new("Part", source)
		blade.Name = "Blade"
		blade.Size = Vector3.new(0.5, 3, 0.5)
		local function displayed()
			local model = visuals:FindFirstChild(id)
			return model and model:FindFirstChild("Blade") and (model:GetPivot().Position - anchor.WorldPosition).Magnitude < 1
		end
		waitFor(displayed, "Late geometry never appeared above the pedestal")
		anchor.Parent = nil
		waitFor(function() return not visuals:FindFirstChild(id) end, "Detached anchor kept a visual")
		anchor.Parent = root
		waitFor(displayed, "Returning anchor did not restore the offer")
		local bow = catalog.Seeds.art_hunters_shortbow
		local function bowDisplayed()
			for _, model in visuals:GetChildren() do
				if model:IsA("Model") and model.Name == bow.ModelAssetId
					and (model:GetPivot().Position - anchor.WorldPosition).Magnitude < 1 then
					return true
				end
			end
			return false
		end
		pedestal:SetAttribute("TemplateId", bow.TemplateId)
		waitFor(function() return bowDisplayed() and not visuals:FindFirstChild(id) end, "Catalog shortbow did not replace the previous offer")
		pedestal:SetAttribute("TemplateId", "")
		waitFor(function() return not bowDisplayed() end, "Cleared offer retained a weapon")
	end)
	plot:Destroy()
	source:Destroy()
	catalog.Seeds[id] = nil
	assert(ok, err)
	return "Delayed geometry, anchor replacement, catalog weapon swap, and cleared offer passed"
end
