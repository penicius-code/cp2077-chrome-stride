// Chrome Stride - Chrome Upkeep link 1.0.0 (2026-11-30). Optional file of Chrome Stride.
// Needs Cyberslop Chrome Upkeep 1.7.0 or newer. Without it this file compiles to nothing.
//
// Worn leg chrome loses its Chrome Stride sprint bonus by Chrome Upkeep's own rules: the share lost is the Legs
// severity (0 at 80 % condition and above, growing in 5 % steps to 1 at 0 %) times Chrome Upkeep's "Penalty strength".
// At 60 % a quarter of the bonus is gone, at 30 % 62.5 %, at 10 % 87.5 %, at 0 % all of it. Off when Chrome Upkeep's
// "Chrome wear" or "Worn and failing penalties" is off. Only the Chrome Stride part of the speed shrinks: vanilla speed,
// Jenkins' Tendons, Leeroy and every other source are untouched.
//
// How: one Multiplier on MaxSpeed while sprinting that takes out the lost share of the Chrome Stride bonus
// ((1 + all % bonuses - lost) / (1 + all % bonuses)). Chrome Stride reads MaxSpeed with this multiplier in it, so its
// sprint limit, build-up and burst all work from the worn speed. With a sprint limit set, worn chrome only slows the
// normal sprint once the worn speed falls below the limit; the burst always shows it.
// Log: Chrome Stride's "Speed log" switch, lines "[ChromeStride Upkeep]" once per second while sprinting.
// The tier values below must match Chrome Stride's build_yaml.py (TIERS, IMPLANTS).

module ChromeStride.ChromeUpkeep

@if(ModuleExists("CyberslopChromeUpkeep"))
import CyberslopChromeUpkeep.*

// Chrome Stride's bonus in % at 20 points of the attuned attribute, by tier record suffix (build_yaml.py TIERS).
@if(ModuleExists("CyberslopChromeUpkeep"))
public abstract class ChromeStrideCUTiers {
  public static func Pct(record: TweakDBID, family: String) -> Float {
    if record == TDBID.Create(family + "Uncommon") { return 17.0; }
    if record == TDBID.Create(family + "UncommonPlus") { return 22.0; }
    if record == TDBID.Create(family + "Rare") { return 28.0; }
    if record == TDBID.Create(family + "RarePlus") { return 34.0; }
    if record == TDBID.Create(family + "Epic") { return 41.0; }
    if record == TDBID.Create(family + "EpicPlus") { return 50.0; }
    if record == TDBID.Create(family + "Legendary") { return 60.0; }
    if record == TDBID.Create(family + "LegendaryPlus") { return 65.0; }
    if record == TDBID.Create(family + "LegendaryPlusPlus") { return 70.0; }
    return 0.0;
  }
}

@if(ModuleExists("CyberslopChromeUpkeep"))
@addField(SprintEvents)
private let m_csuModifier: ref<gameStatModifierData>;

@if(ModuleExists("CyberslopChromeUpkeep"))
@addField(SprintEvents)
private let m_csuFactor: Float = 1.0;

@if(ModuleExists("CyberslopChromeUpkeep"))
@addField(SprintEvents)
private let m_csuTimer: Float;

@if(ModuleExists("CyberslopChromeUpkeep"))
@addField(SprintEvents)
private let m_csuLogTimer: Float;

// The multiplier for the current leg condition: 1.0 = full Chrome Stride bonus.
@if(ModuleExists("CyberslopChromeUpkeep"))
@addMethod(SprintEvents)
private final func CSU_Factor(scriptInterface: ref<StateGameScriptInterface>, log: Bool) -> Float {
  let player: ref<PlayerPuppet> = scriptInterface.executionOwner as PlayerPuppet;
  if !IsDefined(player) {
    return 1.0;
  }
  let gi: GameInstance = player.GetGame();
  let s: ref<ChromeUpkeepSettings> = ChromeUpkeepSettings.Get(gi);
  let wear: ref<ChromeWear> = ChromeWear.Get(gi);
  if !IsDefined(s) || !IsDefined(wear) || !s.wear || !s.penalties {
    return 1.0;
  }
  let share: Float = ClampF(wear.Severity(ChromeArea.Legs()) * Cast<Float>(s.penaltyStrength) / 100.0, 0.0, 1.0);
  if share <= 0.0 && !log {
    return 1.0;
  }
  let data: ref<EquipmentSystemPlayerData> = EquipmentSystem.GetData(player);
  if !IsDefined(data) {
    return 1.0;
  }
  let id: StatsObjectID = Cast<StatsObjectID>(player.GetEntityID());
  let stats: ref<StatsSystem> = GameInstance.GetStatsSystem(gi);
  // Chrome Stride gives half of the bonus only above 25 % health (ChromeStride.NotBadlyHurt).
  let halves: Float = GameInstance.GetStatPoolsSystem(gi).GetStatPoolValue(id, gamedataStatPoolType.Health, true) > 25.0 ? 2.0 : 1.0;
  let bonus: Float = 0.0;
  let slots: Int32 = data.GetNumberOfSlots(gamedataEquipmentArea.LegsCW);
  let i: Int32 = 0;
  while i < slots {
    let item: ItemID = data.GetItemInEquipSlot(gamedataEquipmentArea.LegsCW, i);
    if ItemID.IsValid(item) {
      let record: TweakDBID = ItemID.GetTDBID(item);
      let attr: gamedataStatType = gamedataStatType.Reflexes;
      let pct: Float = ChromeStrideCUTiers.Pct(record, "Items.AdvancedBoostedTendons");
      if pct <= 0.0 {
        pct = ChromeStrideCUTiers.Pct(record, "Items.AdvancedReinforcedMuscles");
        attr = gamedataStatType.Strength;
      }
      if pct > 0.0 {
        // Per half: v / 4 + v / 80 x attribute (build_yaml.py half_group), so v at 20 points with both halves.
        let v: Float = pct / 100.0;
        bonus += (v / 4.0 + v / 80.0 * stats.GetStatValue(id, attr)) * halves;
      }
    }
    i += 1;
  }
  let lost: Float = bonus * share;
  let factor: Float = 1.0;
  let sum: Float = 0.0;
  if lost > 0.0 {
    // Sum of all AdditiveMultipliers on MaxSpeed (Chrome Stride, Jenkins, Leeroy, perks ...). The engine stacks them as
    // (1 + sum); taking "lost" out of that sum is the same as this one Multiplier.
    let details: array<gameStatDetailedData> = stats.GetStatDetails(id);
    for detail in details {
      if Equals(detail.statType, gamedataStatType.MaxSpeed) {
        for modifier in detail.modifiers {
          if Equals(modifier.modifierType, gameStatModifierType.AdditiveMultiplier) {
            sum += modifier.value;
          }
        }
      }
    }
    // Right at the start of a sprint the Chrome Stride packages may not be applied yet: never take out more than is there.
    lost = MinF(lost, MaxF(0.0, sum));
    factor = ClampF((1.0 + sum - lost) / MaxF(0.05, 1.0 + sum), 0.05, 1.0);
  }
  if log {
    FTLog("[ChromeStride Upkeep] legs " + FloatToStringPrec(wear.Condition(ChromeArea.Legs()), 1) + " %, share lost " + FloatToStringPrec(share * 100.0, 1) + " % of Chrome Stride bonus +" + FloatToStringPrec(bonus * 100.0, 1) + " %, all % bonuses +" + FloatToStringPrec(sum * 100.0, 1) + " %, speed x" + FloatToStringPrec(factor, 3));
  }
  return factor;
}

@if(ModuleExists("CyberslopChromeUpkeep"))
@addMethod(SprintEvents)
private final func CSU_Clear(scriptInterface: ref<StateGameScriptInterface>) -> Void {
  if IsDefined(this.m_csuModifier) {
    scriptInterface.GetStatsSystem().RemoveModifier(Cast<StatsObjectID>(scriptInterface.ownerEntityID), this.m_csuModifier);
    this.m_csuModifier = null;
  }
  this.m_csuFactor = 1.0;
}

@if(ModuleExists("CyberslopChromeUpkeep"))
@addMethod(SprintEvents)
private final func CSU_Apply(scriptInterface: ref<StateGameScriptInterface>, log: Bool) -> Void {
  let cs: ref<ChromeStrideSettings> = ChromeStrideSettings.Get(scriptInterface.executionOwner.GetGame());
  let factor: Float = this.CSU_Factor(scriptInterface, log && IsDefined(cs) && cs.speedLog);
  if IsDefined(this.m_csuModifier) && AbsF(factor - this.m_csuFactor) < 0.002 {
    return;
  }
  this.CSU_Clear(scriptInterface);
  if factor < 0.998 {
    this.m_csuFactor = factor;
    this.m_csuModifier = RPGManager.CreateStatModifier(gamedataStatType.MaxSpeed, gameStatModifierType.Multiplier, factor);
    scriptInterface.GetStatsSystem().AddModifier(Cast<StatsObjectID>(scriptInterface.ownerEntityID), this.m_csuModifier);
  }
}

// This folder sorts after ChromeStride, so these wraps run outside Chrome Stride's: the multiplier is in place before
// Chrome Stride reads MaxSpeed.
@if(ModuleExists("CyberslopChromeUpkeep"))
@wrapMethod(SprintEvents)
public func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  this.m_csuTimer = 0.25;
  this.m_csuLogTimer = 0.0;
  this.CSU_Apply(scriptInterface, false);
  wrappedMethod(stateContext, scriptInterface);
}

// Re-checked 4 times a second (condition, health and the bonus sum change slowly; the first checks catch the Chrome
// Stride packages coming on at the start of a sprint).
@if(ModuleExists("CyberslopChromeUpkeep"))
@wrapMethod(SprintEvents)
protected func OnUpdate(timeDelta: Float, stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  this.m_csuTimer -= timeDelta;
  this.m_csuLogTimer -= timeDelta;
  if this.m_csuTimer <= 0.0 {
    this.m_csuTimer = 0.25;
    let log: Bool = this.m_csuLogTimer <= 0.0;
    if log {
      this.m_csuLogTimer = 1.0;
    }
    this.CSU_Apply(scriptInterface, log);
  }
  wrappedMethod(timeDelta, stateContext, scriptInterface);
}

// Every way out of the Sprint state runs this (Chrome Stride wraps it too).
@if(ModuleExists("CyberslopChromeUpkeep"))
@wrapMethod(SprintEvents)
private final func CleanupTwoStepSprint(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  this.CSU_Clear(scriptInterface);
}
