--!strict
-- ReplicatedStorage/Shared/Config/CombatTuning.luau
-- The combat switchboard (docs/balance/COMBAT_IMPLEMENTATION_PLAN.md §4). Every boss and Alpha change in that plan
-- ships behind one of these keys. Each default is today's live behaviour, so merging a feature changes nothing until
-- its key is set in the experience's configs (ConfigService, read by ServerScriptService/Combat/CombatTuningService)
-- or, in Studio, with ConfigService:SetTestingValue.
--
-- Shared so the client knows the defaults. The server copies the keys in `ClientKeys` to player attributes
-- (ATTRIBUTE_PREFIX .. key); read them on the client with CombatTuning.ReadAttribute.

export type Spec = {
	Default: number | boolean,
	Min: number?, -- numbers only: values outside [Min, Max] fall back to Default
	Max: number?,
	Step: number, -- COMBAT_IMPLEMENTATION_PLAN.md step that reads the key
	Note: string,
}

local CombatTuning = {}

CombatTuning.ATTRIBUTE_PREFIX = "CombatTuning_"

CombatTuning.Keys = table.freeze({
	-- Step 2 (C6): a boss or Alpha that gives up heals to full. Ships on: it closes an exploit.
	BossResetHeal = table.freeze({ Default = true, Step = 2, Note = "Boss heals and resets after 5 s with no target" }),
	-- Step 3 (C1, C1b, C1c, C2): Recall.
	RecallCooldown = table.freeze({ Default = 6, Min = 1, Max = 60, Step = 3, Note = "Recall cooldown, seconds" }),
	RecallPacify = table.freeze({ Default = 2, Min = 0, Max = 5, Step = 3, Note = "Seconds heroes stop attacking after a Recall" }),
	RecallLandingOffset = table.freeze({ Default = 0, Min = 0, Max = 30, Step = 3, Note = "Studs behind the Master, away from the boss" }),
	PerfectRecallGauge = table.freeze({ Default = 0, Min = 0, Max = 100, Step = 3, Note = "Skill gauge for a Recall within 0.5 s of impact" }),
	-- Step 5 (C12): telegraphs track their target until this long before impact. 0 = lock at the start (live).
	TelegraphLockLead = table.freeze({ Default = 0, Min = 0, Max = 3, Step = 5, Note = "Seconds before impact a telegraph locks" }),
	-- Step 6 (C4): wind-ups shorten with biome depth.
	TelegraphWindupScale = table.freeze({ Default = false, Step = 6, Note = "Shorter Signature and Special wind-ups by biome" }),
	-- Step 7 (C3, C3b, C3c): boss damage and HP. 0 = live curve.
	SignatureDamageScale = table.freeze({ Default = 0, Min = 0, Max = 1, Step = 7, Note = "Blend from live to v4 Signature multipliers" }),
	BossFightSeconds = table.freeze({ Default = 0, Min = 0, Max = 300, Step = 7, Note = "Boss HP as on-curve squad DPS x seconds; 0 = live" }),
	BossBasicShare = table.freeze({ Default = 0, Min = 0, Max = 0.5, Step = 7, Note = "Boss ATK as a share of on-curve hero HP; 0 = live" }),
	-- Step 8 (C5): Phase 2 at 55% with faster Signatures and the combo.
	BossPhase2 = table.freeze({ Default = false, Step = 8, Note = "Real Phase 2" }),
	-- Step 9 (C14, C15): anti-kite.
	BossGapCloser = table.freeze({ Default = false, Step = 9, Note = "Leap onto a squad out of reach for 1 s" }),
	BossEnrageSeconds = table.freeze({ Default = 0, Min = 0, Max = 600, Step = 9, Note = "Enrage after this many seconds; 0 = off" }),
	-- Step 10 (C10).
	BossMercy = table.freeze({ Default = false, Step = 10, Note = "+5% ATK and HP per attempt after the 3rd, up to +15%" }),
	-- Step 11: a squad that fields no Healer heals itself on every hero Skill (HeroSkillEffects Rally). 0 = off.
	NoHealerRally = table.freeze({ Default = 0, Min = 0, Max = 0.3, Step = 11, Note = "Squad heal per Skill (share of max HP) when no Healer is fielded" }),
	-- Step 12 (C9): StatFormulas ATTUNEMENT headroom (live 1.25).
	AttunementHeadroom = table.freeze({ Default = 1.25, Min = 1, Max = 5, Step = 12, Note = "Rift Attunement headroom" }),
} :: { [string]: Spec })

-- Keys the client needs: the telegraph renderer, the enrage timer, the Recall button and the squad panel's "Recalled" pause.
CombatTuning.ClientKeys = table.freeze({ "TelegraphLockLead", "BossEnrageSeconds", "RecallCooldown", "RecallPacify" })

function CombatTuning.Default(key: string): any
	local spec = CombatTuning.Keys[key]
	assert(spec, "Unknown CombatTuning key " .. tostring(key))
	return spec.Default
end

-- A raw config value made safe: wrong type, NaN or out of range gives the default. The second result is false when
-- the raw value was present but rejected, so the caller can warn once.
function CombatTuning.Sanitize(key: string, raw: any): (any, boolean)
	local spec = CombatTuning.Keys[key]
	assert(spec, "Unknown CombatTuning key " .. tostring(key))
	if raw == nil then
		return spec.Default, true
	end
	if type(spec.Default) == "boolean" then
		if type(raw) == "boolean" then return raw, true end
		return spec.Default, false
	end
	if type(raw) ~= "number" or raw ~= raw then
		return spec.Default, false
	end
	if (spec.Min and raw < spec.Min) or (spec.Max and raw > spec.Max) then
		return spec.Default, false
	end
	return raw, true
end

function CombatTuning.AttributeName(key: string): string
	return CombatTuning.ATTRIBUTE_PREFIX .. key
end

-- Client side: the value the server published for this player, or the default.
function CombatTuning.ReadAttribute(player: Player, key: string): any
	local value = CombatTuning.Sanitize(key, player:GetAttribute(CombatTuning.AttributeName(key)))
	return value
end

return table.freeze(CombatTuning)
