param(
    [string]$LuauDirectory = (Join-Path $env:TEMP 'infinite-tower-luau-0.743'),
    [switch]$InstallLuau
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$version = '0.743'
$luau = Join-Path $LuauDirectory 'luau.exe'
$compiler = Join-Path $LuauDirectory 'luau-compile.exe'

if ($InstallLuau -and (-not (Test-Path -LiteralPath $luau))) {
    New-Item -ItemType Directory -Path $LuauDirectory -Force | Out-Null
    $archive = Join-Path $LuauDirectory 'luau.zip'
    Invoke-WebRequest -Uri "https://github.com/luau-lang/luau/releases/download/$version/luau-windows.zip" -OutFile $archive
    Expand-Archive -LiteralPath $archive -DestinationPath $LuauDirectory -Force
}
if (-not (Test-Path -LiteralPath $luau) -or -not (Test-Path -LiteralPath $compiler)) {
    throw 'Official Luau CLI not found. Run tests\run.ps1 -InstallLuau, or supply -LuauDirectory with luau.exe and luau-compile.exe.'
}

# Compile every production script in its original form. No test loader transforms
# are applied to this check, so malformed production files cannot hide in shims.
$sources = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'src') -Filter '*.luau' -Recurse | ForEach-Object { $_.FullName })
# In batches: every full path on one command line overflows Windows' 32,767-character limit.
for ($first = 0; $first -lt $sources.Count; $first += 100) {
    $batch = $sources[$first..([Math]::Min($first + 99, $sources.Count - 1))]
    & $compiler --null @batch
    if ($LASTEXITCODE -ne 0) { throw 'Production Luau compilation failed.' }
}

# The CLI has no Roblox DataModel. Bundle unchanged module bodies inside loader
# closures, supplying only module lookup and the Color3 constructors used by the
# catalog. The actual math, economy validation and transactions run as shipped.
$modulePaths = @(
    'ReplicatedStorage/Shared/Config/EconomyTuning.luau',
    'ReplicatedStorage/Shared/Config/StatBalance.luau',
    'ReplicatedStorage/Shared/Config/TowerHardcoreConfig.luau',
    'ReplicatedStorage/Shared/Config/HeroCatalog.luau',
    'ReplicatedStorage/Shared/Config/ArtifactCatalog.luau',
    'ReplicatedStorage/Shared/Config/WeaponVfxConfig.luau',
    'ReplicatedStorage/Shared/Config/ArchetypeCombatSkills.luau',
    'ReplicatedStorage/Shared/Config/FacilityConfig.luau',
    'ReplicatedStorage/Shared/Config/PitBalanceConfig.luau',
    'ReplicatedStorage/Shared/Util/SupportRules.luau',
    'ReplicatedStorage/Shared/Config/MobCatalog.luau',
    'ServerScriptService/Core/TowerLayout.luau',
    'ReplicatedStorage/Shared/Config/TowerPortalAssets.luau',
    'ServerScriptService/Core/TowerBiomeKit.luau',
    'ReplicatedStorage/Shared/Config/HubLayout.luau',
    'ReplicatedStorage/Shared/Config/MoonbridgeGardenSurface.luau',
    'ReplicatedStorage/Shared/Util/HubGrassMask.luau',
    'ReplicatedStorage/Assets/MeshBakeSource.luau',
    'ServerStorage/MeshBake/RunesmithMeshes/runesmith_sanctuary.luau',
    'ReplicatedStorage/Assets/RunesmithMeshes/runesmith_sanctuary.luau',
    'ReplicatedStorage/Assets/RunesmithMeshData.luau',
    'ReplicatedStorage/Assets/GroupChestMeshes/group_chest.luau',
    'ReplicatedStorage/Assets/GroupChestMeshData.luau',
    'ServerStorage/MeshBake/HubPathMeshes/hub_cobble_paths.luau',
    'ReplicatedStorage/Assets/HubPathMeshes/hub_cobble_paths.luau',
    'ReplicatedStorage/Assets/HubPathMeshData.luau',
    'ReplicatedStorage/Shared/Config/HubLighting.luau',
    'ReplicatedStorage/Shared/Config/RelicConfig.luau',
    'ReplicatedStorage/Shared/Config/SettingsConfig.luau',
    'ReplicatedStorage/Shared/Config/AnimeSfxManifest.luau',
    'ReplicatedStorage/Shared/Config/SoundCatalog.luau',
    'ReplicatedStorage/Shared/Config/TowerFloorConfig.luau',
    'ReplicatedStorage/Shared/Config/FirstBiomeCombat.luau',
    'ReplicatedStorage/Shared/Config/CombatTuning.luau',
    'ReplicatedStorage/Assets/EnemyClips/Common.luau',
    'ReplicatedStorage/Assets/EnemyClips/Bipeds.luau',
    'ReplicatedStorage/Assets/EnemyClips/Colossi.luau',
    'ReplicatedStorage/Assets/EnemyClips/Creatures.luau',
    'ReplicatedStorage/Assets/TowerEnemyClips.luau',
    'ReplicatedStorage/Assets/EnemyAnimator.luau',
    'ReplicatedStorage/Shared/Config/TowerEnemyModelIndex.luau',
    'ReplicatedStorage/Assets/HeroRig/HeroRigSpec.luau',
    'ReplicatedStorage/Assets/HeroRig/HeroSockets.luau',
    'ReplicatedStorage/Assets/HeroRig/HeroCostumeMath.luau',
    'ReplicatedStorage/Assets/HeroRig/HeroCostumes.luau',
    'ReplicatedStorage/Assets/HeroRig/HeroClips.luau',
    'ReplicatedStorage/Assets/HeroRig/HeroBowString.luau',
    'ReplicatedStorage/Shared/Util/HeroActionTiming.luau',
    'ReplicatedStorage/Shared/Config/SkillVfxCatalog.luau',
    'ReplicatedStorage/Assets/CombatVfx/VfxMath.luau',
    'ReplicatedStorage/Shared/Util/AttackTimeline.luau',
    'ReplicatedStorage/Shared/Util/MercyRules.luau',
    'ReplicatedStorage/Shared/Util/EnemyActionState.luau',
    'ReplicatedStorage/Shared/Util/TowerProtocol.luau',
    'ReplicatedStorage/Shared/Util/TowerRequestPolicy.luau',
    'ReplicatedStorage/Shared/Util/TowerSanctuaryRules.luau',
    'ReplicatedStorage/Shared/Config/ReforgeConfig.luau',
    'ReplicatedStorage/Shared/Util/ReforgeRules.luau',
    'ReplicatedStorage/Shared/Util/ReforgeView.luau',
    'ReplicatedStorage/Shared/Util/StatFormulas.luau',
    'ReplicatedStorage/Shared/Util/WeaponPromotion.luau',
    'ReplicatedStorage/Shared/Util/RestedXpRules.luau',
    'ReplicatedStorage/Shared/Util/TowerProgress.luau',
    'ServerScriptService/Combat/CampWaves.luau',
    'ReplicatedStorage/Shared/Util/CampRoster.luau',
    'ReplicatedStorage/Shared/Util/PatrolPath.luau',
    'ReplicatedStorage/Shared/Util/AffixRules.luau',
    'ReplicatedStorage/Shared/Config/TowerEventConfig.luau',
    'ReplicatedStorage/Shared/Util/TowerEventRules.luau',
    'ReplicatedStorage/Shared/Config/RaidConfig.luau',
    'ReplicatedStorage/Shared/Config/RaidPortalAssets.luau',
    'ReplicatedStorage/Shared/Util/RaidRules.luau',
    'ReplicatedStorage/Shared/Util/GrimoireIcons.luau',
    'ReplicatedStorage/Shared/Util/TowerRun.luau',
    'ReplicatedStorage/Shared/Util/DispatchLedger.luau',
    'ReplicatedStorage/Shared/Util/SquadBarRules.luau',
    'ReplicatedStorage/Shared/Util/LootDuel.luau',
    'ReplicatedStorage/Shared/Config/FortressTreeConfig.luau',
    'ReplicatedStorage/Shared/Config/OnboardingConfig.luau',
    'ReplicatedStorage/Shared/Util/OnboardingFunnel.luau',
    'ReplicatedStorage/Shared/Util/NewsRules.luau',
    'ReplicatedStorage/Shared/Config/AnnouncementConfig.luau',
    'ReplicatedStorage/Shared/Util/AnnouncementRules.luau',
    'ReplicatedStorage/Shared/Util/GlobalAnnounceRules.luau',
    'ReplicatedStorage/Shared/Config/GuideConfig.luau',
    'ServerScriptService/Core/GuideLessons.luau',
    'ReplicatedStorage/Shared/Util/FrontierIncome.luau',
    'ReplicatedStorage/Shared/Config/ShopConfig.luau',
    'ReplicatedStorage/Shared/Util/FortressTree.luau',
    'ReplicatedStorage/Shared/Util/RelicSatchel.luau',
    'ReplicatedStorage/Shared/Util/InventoryCapacity.luau',
    'ReplicatedStorage/Shared/Util/OutskirtsRules.luau',
    'ReplicatedStorage/Shared/Util/PlotQueue.luau',
    'ReplicatedStorage/Shared/Util/FacilityWorkerRules.luau',
    'ReplicatedStorage/Shared/Util/SummonLuck.luau',
    'ReplicatedStorage/Shared/Util/SummonCutsceneRules.luau',
    'ReplicatedStorage/Shared/Util/DiscoveryRules.luau',
    'ReplicatedStorage/Shared/Util/CeremonyRules.luau',
    'ReplicatedStorage/Shared/Util/SummonPacing.luau',
    'ReplicatedStorage/Shared/Util/ForgeRevealRules.luau',
    'ReplicatedStorage/Shared/Util/PitRitualRules.luau',
    'ReplicatedStorage/Shared/Util/RollLuck.luau',
    'ReplicatedStorage/Shared/Util/ForgeRollRules.luau',
    'ReplicatedStorage/Shared/Util/BannerFairness.luau',
    'ReplicatedStorage/Shared/Util/AutoSynthRules.luau',
    'ReplicatedStorage/Shared/Util/GuardPostIncome.luau',
    'ReplicatedStorage/Shared/Util/HeroBannerOdds.luau',
    'ReplicatedStorage/Shared/Config/ShopConfig.luau',
    'ReplicatedStorage/Shared/Util/MirrorBanner.luau',
    'ReplicatedStorage/Shared/Util/AnvilBanner.luau',
    'ReplicatedStorage/Shared/Util/PreloadManifest.luau',
    'ReplicatedStorage/Shared/Util/Onboarding.luau',
    'ReplicatedStorage/Shared/Config/PotionConfig.luau',
    'ReplicatedStorage/Shared/Util/PotionRules.luau',
    'ReplicatedStorage/Shared/Config/RewardsConfig.luau',
    'ReplicatedStorage/Shared/Config/BattlePassConfig.luau',
    'ReplicatedStorage/Shared/Util/BattlePassRules.luau',
    'ReplicatedStorage/Shared/Util/RewardRules.luau',
    'ReplicatedStorage/Shared/Util/NotorietyRules.luau',
    'ServerScriptService/Core/RewardCodes.luau',
    'ServerScriptService/Core/RewardCodeRules.luau',
    'ServerScriptService/Core/ProfileMigrations.luau',
    'ServerScriptService/Core/ProfileCodec.luau',
    'ReplicatedStorage/Shared/Util/PitMath.luau',
    'ServerScriptService/Core/PitService.luau',
    'ServerScriptService/Core/RestedXpService.luau',
    'ReplicatedStorage/Shared/Util/EquipBest.luau',
    'ReplicatedStorage/Shared/Util/UiKitRules.luau',
    'ReplicatedStorage/Shared/Util/HudLayoutMath.luau',
    'ReplicatedStorage/Shared/Util/PromptPlacement.luau',
    'ReplicatedStorage/Shared/Util/ShopLayoutMath.luau',
    'ReplicatedStorage/Shared/Util/TravelGuard.luau',
    'ReplicatedStorage/Shared/Util/TowerActionLock.luau',
    'ReplicatedStorage/Shared/Util/SquadHop.luau',
    'ReplicatedStorage/Shared/Util/ArrivalCameraMath.luau',
    'ReplicatedStorage/Shared/Util/TowerCameraMath.luau',
    'ReplicatedStorage/Shared/Util/BillboardBudgetRules.luau',
    'ReplicatedStorage/Shared/Util/WorldSignStyle.luau',
    'ReplicatedStorage/Shared/Util/LeaderboardRules.luau',
    'ReplicatedStorage/Shared/Util/HeroPickerFilter.luau',
    'ReplicatedStorage/Shared/Util/FodderSelectRules.luau',
    'ReplicatedStorage/Shared/Util/EffectCullingRules.luau',
    'ReplicatedStorage/Shared/Util/ProfileDelta.luau',
    'ServerScriptService/Core/ForgeTransactions.luau',
    'ServerScriptService/Combat/HeroImpactQueue.luau',
    'ServerScriptService/Combat/HeroSkillEffects.luau',
    'ServerScriptService/Combat/HeroTargeting.luau',
    'ServerScriptService/Combat/HeroCombatMovement.luau',
    'ServerScriptService/Combat/BossFightTracker.luau',
    'ServerScriptService/Combat/CombatResets.luau',
    'ServerScriptService/Combat/RecallRules.luau',
    'ServerScriptService/Combat/BossPhaseRules.luau',
    'ServerScriptService/Combat/WindupLadder.luau',
    'ServerScriptService/Combat/AntiKiteRules.luau',
    'ServerScriptService/Combat/BossCurveRules.luau',
    'ServerScriptService/Combat/CombatTuningService.luau',
    'ServerScriptService/Core/TowerTraversal.luau',
    'ServerScriptService/Core/TowerNavigationGraph.luau',
    'ServerScriptService/Core/TowerTerrain.luau',
    'ServerScriptService/Core/TowerSetPieces/InfernalFoundry.luau',
    'ServerScriptService/Core/TowerSetPieces/InfernalFloor24.luau',
    'ServerScriptService/Core/TowerSetPieces/InfernalFloor25.luau',
    'ServerScriptService/Core/TowerSetPieces/ThunderHighlands.luau',
    'ServerScriptService/Core/TowerSetPieces/ThunderFloor27.luau',
    'ServerScriptService/Core/TowerSetPieces/ThunderFloor28.luau',
    'ServerScriptService/Core/TowerSetPieces/ThunderFloor29.luau',
    'ServerScriptService/Core/TowerSetPieces/ThunderFloor30.luau',
    'ServerScriptService/Core/TowerSetPieces/CorruptedGrove.luau',
    'ServerScriptService/Core/TowerSetPieces/CorruptedFloor32.luau',
    'ServerScriptService/Core/TowerSetPieces/CorruptedFloor33.luau',
    'ServerScriptService/Core/TowerSetPieces/CorruptedFloor34.luau',
    'ServerScriptService/Core/TowerSetPieces/CorruptedFloor35.luau',
    'ServerScriptService/Core/TowerSetPieces/SunkenSanctuary.luau',
    'ServerScriptService/Core/TowerSetPieces/SunkenFloor37.luau',
    'ServerScriptService/Core/TowerSetPieces/SunkenFloor38.luau',
    'ServerScriptService/Core/TowerSetPieces/SunkenFloor39.luau',
    'ServerScriptService/Core/TowerSetPieces/SunkenFloor40.luau',
    'ServerScriptService/Core/TowerSetPieces/AstralFloor41.luau',
    'ServerScriptService/Core/TowerSetPieces/AstralFloor42.luau',
    'ServerScriptService/Core/TowerSetPieces/AstralFloor43.luau',
    'ServerScriptService/Core/TowerSetPieces/AstralFloor44.luau',
    'ServerScriptService/Core/TowerSetPieces/AstralFloor45.luau',
    'ServerScriptService/Core/TowerSetPieces/AbyssalCollision.luau',
    'ServerScriptService/Core/TowerSetPieces/AbyssalFloor46.luau',
    'ServerScriptService/Core/TowerSetPieces/AbyssalFloor47.luau',
    'ServerScriptService/Core/TowerSetPieces/AbyssalFloor48.luau',
    'ServerScriptService/Core/TowerSetPieces/AbyssalFloor49.luau',
    'ServerScriptService/Core/TowerSetPieces/AbyssalFloor50.luau',
    'ServerScriptService/Core/NavigationRecovery.luau',
    'ServerScriptService/Core/NavigationQueue.luau',
    'ServerScriptService/Combat/CombatXpRules.luau',
    'ServerScriptService/Combat/SquadMovement.luau',
    'ServerScriptService/Core/NavGroundRules.luau',
    'ServerScriptService/Combat/StuckWatchdog.luau',
    'ReplicatedFirst/LoadingScreen/LoadingProgress.luau',
    'ServerScriptService/BaseOverhaul/WardensSpring.luau',
    'ServerScriptService/BaseOverhaul/FountainBuilder.luau',
    'ServerScriptService/Combat/TowerEncounterRuntime.luau'
)
$bundleParts = [System.Collections.Generic.List[string]]::new()
$bundleParts.Add([System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'roblox-module-shim.luau')))
foreach ($modulePath in $modulePaths) {
    $sourcePath = Join-Path (Join-Path $repoRoot 'src') $modulePath
    $moduleName = ($modulePath -replace '\.luau$', '') -replace '/', '.'
    $bundleParts.Add("register('$moduleName', function(script)")
    $bundleParts.Add([System.IO.File]::ReadAllText($sourcePath))
    $bundleParts.Add("`nend)")
}
foreach ($suite in @('settings-persistence.spec.luau', 'pit.spec.luau', 'forge.spec.luau', 'forge-roll.spec.luau', 'forge-workbench.spec.luau', 'equip-best.spec.luau', 'combat-skills.spec.luau', 'tower.spec.luau', 'tower-transport.spec.luau', 'tower-combat.spec.luau', 'tower-rework.spec.luau', 'tower-action-lock.spec.luau', 'phase1-combat-tempo.luau', 'hero-rig.spec.luau', 'summon-cutscene.spec.luau', 'discovery-rules.spec.luau', 'ceremony-rules.spec.luau', 'summon-pacing.spec.luau', 'forge-reveal.spec.luau', 'pit-cutscene.spec.luau', 'phase2-floor-loop.spec.luau', 'hero-action.spec.luau', 'hero-targeting.spec.luau', 'hero-combat-movement.spec.luau', 'combat-tuning.spec.luau', 'economy-tuning.spec.luau', 'unified-curve.spec.luau', 'attunement-reference.spec.luau', 'attunement-headroom.spec.luau', 'weapon-auto-promote.spec.luau', 'combat-xp-curve.spec.luau', 'rested-xp.spec.luau', 'gem-reanchor.spec.luau', 'banner-fairness.spec.luau', 'auto-synth.spec.luau', 'welcome-back.spec.luau', 'pass-v3.spec.luau', 'seed-parity.spec.luau', 'boss-fight-tracker.spec.luau', 'combat-resets.spec.luau', 'recall-rules.spec.luau', 'boss-phase.spec.luau', 'mercy.spec.luau', 'telegraph-lock.spec.luau', 'windup-ladder.spec.luau', 'anti-kite.spec.luau', 'boss-curve.spec.luau', 'tower-navigation.spec.luau', 'squad-movement.spec.luau', 'squad-hop.spec.luau', 'dispatch-ledger.spec.luau', 'squad-bar.spec.luau', 'afk-facility.spec.luau', 'squad-terrain-pathing.spec.luau', 'combat-vfx.spec.luau', 'phase4-progression.luau', 'profile-persistence.spec.luau', 'tower-run-loop.spec.luau', 'tower-camp-roster.spec.luau', 'tower-support.spec.luau', 'tower-patrols.spec.luau', 'tower-affixes.spec.luau', 'tower-events.spec.luau', 'tower-portals.spec.luau', 'tower-biome-kit.spec.luau', 'tower-layout-variants.spec.luau', 'tower-authored-refactor.spec.luau', 'hublayout.spec.luau', 'plot-queue.spec.luau', 'hub-grass-mask.spec.luau', 'runesmith-sanctuary.spec.luau', 'group-chest.spec.luau', 'hub-cobble-paths.spec.luau', 'leaderboard-redesign.spec.luau', 'outskirts-waves.spec.luau', 'facility-workers.spec.luau', 'relic-biome-config.spec.luau', 'relic-satchel.spec.luau', 'inventory-capacity.spec.luau', 'hero-banner-odds.spec.luau', 'mirror.spec.luau', 'liora.spec.luau', 'halcyon.spec.luau', 'roster-expansion.spec.luau', 'anvil.spec.luau', 'preload-manifest.spec.luau', 'anime-sfx.spec.luau', 'ui-kit.spec.luau', 'hud-layout.spec.luau', 'prompt-placement.spec.luau', 'shop-layout.spec.luau', 'travel-guard.spec.luau', 'arrival-camera.spec.luau', 'tower-camera.spec.luau', 'billboard-budget.spec.luau', 'world-sign-style.spec.luau', 'hero-picker-filter.spec.luau', 'fodder-select.spec.luau', 'effect-culling.spec.luau', 'profile-delta.spec.luau', 'raid.spec.luau', 'rewards.spec.luau', 'battlepass.spec.luau', 'onboarding-funnel.spec.luau', 'onboarding-guide.spec.luau', 'carry-steal.spec.luau', 'news.spec.luau', 'announcement.spec.luau', 'global-announce.spec.luau', 'notoriety.spec.luau', 'enemy-models.spec.luau', 'enemy-clips.spec.luau', 'reforge.spec.luau', 'reforge-view.spec.luau', 'loading-progress.spec.luau', 'fountain-colliders.spec.luau')) {
    $bundleParts.Add('do local function runSuite()')
    $bundleParts.Add([System.IO.File]::ReadAllText((Join-Path $PSScriptRoot $suite)))
    $bundleParts.Add("`nend`nrunSuite()`nend")
}
# Keep generated tests out of the installed CLI directory, which may be read-only.
$bundlePath = Join-Path $env:TEMP 'infinite-tower-tests.luau'
[System.IO.File]::WriteAllText($bundlePath, ($bundleParts -join "`n"), [System.Text.UTF8Encoding]::new($false))
& $luau $bundlePath
if ($LASTEXITCODE -ne 0) { throw 'Pit/tower regression tests failed.' }
