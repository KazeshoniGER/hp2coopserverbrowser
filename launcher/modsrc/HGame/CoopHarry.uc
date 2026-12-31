//================================================================================
// CoopHarry - injected replacement of the vanilla harry class.
// Entry point of the co-op mod: spawns/owns the CoopManager on every level
// and exposes console commands (CoopHost / CoopConnect / CoopDisconnect).
// Compile-time mechanism: "injects harry" renames vanilla harry to
// harryInjBase and this class takes the name "harry" (unrealscript-injector).
//================================================================================

class CoopHarry injects harry
  Config(User);

const GETUP_START = 0.67;   // share of GetUp before the getting up itself (frame ~205 of 303)
const GETUP_RATE = 1.25;

var CoopManager coop;
var travel bool bCoopDeath;   // died in co-op (both unconscious): 30 % after loading
var bool bCoopSkipWasDown;

// HP2 Coop Launcher: in a co-op session the skip key votes (HP2CoopExt); the
// cutscene is skipped on both games at once when both players pressed it.
function PlayerInput(float DeltaTime)
{
    local bool bDown;

    if (coop != None && coop.bConnected && coop.GetExt() != None
        && HPHud(myHUD) != None && HPHud(myHUD).bCutSceneMode)
    {
        bDown = (bSkipCutScene == 1);
        bSkipCutScene = 0;
        if (bDown && !bCoopSkipWasDown)
            coop.GetExt().SkipPressed();
        bCoopSkipWasDown = bDown;
    }
    else
        bCoopSkipWasDown = false;
    Super.PlayerInput(DeltaTime);
    // the game runs on behind the open menu: a key held down when it opened
    // does not keep us walking
    if (coop != None && coop.bConnected && Player != None && HPConsole(Player.Console) != None
        && HPConsole(Player.Console).bUWindowActive)
    {
        aForward = 0;
        aStrafe = 0;
        aTurn = 0;
        aLookUp = 0;
        aUp = 0;
    }
}

// HP2 Coop Launcher: while we watch the partner's duel, our keys choose no spell.
function HandleDuelPlayerInput()
{
    if (coop != None && coop.GetExt() != None && coop.GetExt().BlockSpells())
        return;
    Super.HandleDuelPlayerInput();
}

// HP2 Coop Launcher: a duellist whose words a jinx has twisted says one of
// several by chance; who watches the duel hears the same one.
function Cast()
{
    if (bInDuelingMode && fTimeAfterHit > 1.0 && coop != None && coop.GetExt() != None && coop.GetExt().Babble())
        return;
    Super.Cast();
}

// ---- the character's voice (sounds from the launcher, CoopManager.VoiceSound)

function bool OwnVoice()
{
    return !bIsGoyle && coop != None && coop.HasVoice(false);
}

// Harry's sound s in our character's voice.
function Sound Voiced(Sound s)
{
    local Sound v;

    if (s != None && OwnVoice())
        v = coop.VoiceSound(string(s.Name), false);
    if (v == None)
        return s;
    return v;
}

// The same for a line of the speech package.
function Sound HarrySays(string id)
{
    return Voiced(Sound(DynamicLoadObject("AllDialog."$id, class'Sound')));
}

// Our lines in a scene. (Goyle's look has its own.)
event SubstituteDialog(Sound InSound, String InTxt, out Sound Replacement, out String ReplacmentTxt)
{
    ReplacmentTxt = InTxt;
    Replacement = Voiced(InSound);
}

function PlayHurtEmoteSound()
{
    if (OwnVoice())
        PlaySound(Voiced(HurtSound[Rand(ArrayCount(HurtSound))]), SLOT_Talk);
    else
        Super.PlayHurtEmoteSound();
}

function PlayDeathEmoteSound()
{
    local int i;

    if (!OwnVoice())
    {
        Super.PlayDeathEmoteSound();
        return;
    }
    i = Rand(3);
    if (i == 0)
        PlaySound(Voiced(Sound'PC_Hry_faint1'), SLOT_Talk, 0.75);
    else if (i == 1)
        PlaySound(Voiced(Sound'PC_Hry_faint2'), SLOT_Talk, 0.75);
    else
        PlaySound(Voiced(Sound'PC_Hry_faint3'), SLOT_Talk, 0.75);
}

function PlayLandedEmoteSound()
{
    local Sound s;

    if (!OwnVoice())
    {
        Super.PlayLandedEmoteSound();
        return;
    }
    if (IsCurrentlySpeaking())
        return;
    switch (Rand(5))
    {
      case 0:
        s = Sound'landing1';
        break;
      case 1:
        s = Sound'landing2';
        break;
      case 2:
        s = Sound'landing3';
        break;
      case 3:
        s = Sound'landing4';
        break;
      default:
        s = Sound'landing5';
    }
    PlaySound(Voiced(s), SLOT_Talk);
}

function PlayFallingPullupEmoteSound()
{
    if (!OwnVoice())
        Super.PlayFallingPullupEmoteSound();
    else if (!IsCurrentlySpeaking())
        PlaySound(Voiced(Sound'pull_up3'), SLOT_Talk);
}

function PlayEasyPullupEmoteSound()
{
    if (!OwnVoice())
        Super.PlayEasyPullupEmoteSound();
    else if (!IsCurrentlySpeaking())
        PlaySound(Voiced(Sound'EmotiveHarry5_b_pullup6'), SLOT_Talk);
}

function PlayHardPullupEmoteSound()
{
    if (!OwnVoice())
        Super.PlayHardPullupEmoteSound();
    else if (!IsCurrentlySpeaking())
        PlaySound(Voiced(Sound'EmotiveHarry5_a_pullup5'), SLOT_Talk);
}

function PlayFallDeepEmoteSound()
{
    if (OwnVoice())
        PlaySound(Voiced(Sound'falldeep2'), SLOT_Talk);
    else
        Super.PlayFallDeepEmoteSound();
}

function StopFallDeepEmoteSound()
{
    if (OwnVoice())
        StopSound(Voiced(Sound'falldeep2'), SLOT_Talk);
    else
        Super.StopFallDeepEmoteSound();
}

function PlayJumpEmoteSound()
{
    if (!OwnVoice())
        Super.PlayJumpEmoteSound();
    else if (!IsCurrentlySpeaking())
        PlayOwnedSound(Voiced(JumpSound), SLOT_Talk, 1.5, False, 1200.0, 1.0);
}

function PlayIncantationEmoteSound(ESpellType SpellType)
{
    local int k;

    switch (SpellType)
    {
      case SPELL_Alohomora:
        k = 1;
        break;
      case SPELL_Flipendo:
        k = 2;
        break;
      case SPELL_Lumos:
        k = 3;
        break;
      case SPELL_Skurge:
        k = 4;
        break;
      case SPELL_Diffindo:
        k = 5;
        break;
      case SPELL_Rictusempra:
      case SPELL_DuelRictusempra:
        k = 6;
        break;
      case SPELL_Spongify:
        k = 7;
        break;
      case SPELL_DuelMimblewimble:
        k = 8;
        break;
    }
    if (k == 0 || !OwnVoice())
        Super.PlayIncantationEmoteSound(SpellType);
    else if (!SoundSlotOccupied(SLOT_Talk))
        PlaySound(HarrySays("PC_Hry_SpellCast_0"$k$Mid("abc", Rand(3), 1)), SLOT_Talk, 0.75, True);
}

// Expelliarmus is called inside these: ours takes its place at once.
function SayExpelliarmus(bool bCalled)
{
    if (bCalled && OwnVoice())
        PlaySound(HarrySays("PC_Hry_SpellCast_09"$Mid("abc", Rand(3), 1)), SLOT_Talk);
}

function bool HandleSpellDuelRictusempra(optional baseSpell spell, optional Vector vHitLocation)
{
    local bool bCalled, bRet;

    bCalled = bReboundingSpells && !bDuelIsOver;
    bRet = Super.HandleSpellDuelRictusempra(spell, vHitLocation);
    SayExpelliarmus(bCalled);
    return bRet;
}

function bool HandleSpellDuelMimblewimble(optional baseSpell spell, optional Vector vHitLocation)
{
    local bool bCalled, bRet;

    bCalled = bReboundingSpells && !bDuelIsOver;
    bRet = Super.HandleSpellDuelMimblewimble(spell, vHitLocation);
    SayExpelliarmus(bCalled);
    return bRet;
}

function CoopManager GetCoop()
{
    if (coop != None)
        return coop;

    foreach AllActors(class'CoopManager', coop)
    {
        log("GetCoop(): found existing "$coop);
        // The game may swap the pawn (cutscenes, double TravelPostAccept) -
        // make sure the manager drives the current harry, not a dead one.
        coop.InitCoop(Self);
        return coop;
    }

    coop = Spawn(class'CoopManager');
    coop.InitCoop(Self);
    log("GetCoop(): spawned "$coop);
    return coop;
}

// HP2 Coop Launcher: re-create the upper-body anim channel after a model
// swap, so the new model also plays Harry's cast/aim/hit/throw animations.
function CoopRebindAnimChannel(Animation harryAnims)
{
    if (HarryAnimChannel != None)
        HarryAnimChannel.Destroy();
    HarryAnimChannel = cHarryAnimChannel(CreateAnimChannel(class'cHarryAnimChannel', AT_Replace, 'bip01 Spine1'));
    if (HarryAnimChannel == None)
    {
        log("[HP2Coop] anim channel rebuild failed");
        return;
    }
    HarryAnimChannel.SetOwner(self);
    if (Mesh != None && Mesh.Name != 'skharryMesh' && harryAnims != None)
        HarryAnimChannel.LinkSkelAnim(harryAnims);
    log("[HP2Coop] anim channel rebuilt: hasCast="$HarryAnimChannel.HasAnim('Cast')$" hasKnockBack="$HarryAnimChannel.HasAnim('KnockBack'));
}

// An angry line moves the eyebrows. A figure without any (Filch, Peeves, the
// Bloody Baron) would play it with its whole body: it stood upright on its
// broom.
function PlayFacialAnim(name AnimName, bool bDefaultAnim, float TweenTime, float HoldTime)
{
    if (BoneNumber(BrowRootBoneName) > 0)
        Super.PlayFacialAnim(AnimName, bDefaultAnim, TweenTime, HoldTime);
}

// A scene moves our figure while the partner plays on: what he sets off can
// roll over it, crush it or drop it. Then the scene never ends here. The game
// itself only keeps ordinary hits away from a figure in a scene.
function bool HeldByScene()
{
    return bIsCaptured && Director == None && coop != None && coop.PartnerOnMap();
}

function TakeDamage(int Damage, Pawn InstigatedBy, vector HitLocation, vector Momentum, name DamageType)
{
    if (!HeldByScene())
        Super.TakeDamage(Damage, InstigatedBy, HitLocation, Momentum, DamageType);
}

// HP2 Coop Launcher: in co-op (partner on the same map) Harry does not
// die and reload a save game: he lies unconscious until the partner revives
// him with a spell. Solo, without a partner, in boss fights and in
// Quidditch (one player plays it, HP2CoopExt): as before.
function KillHarry(bool bImmediateDeath)
{
    if (IsInState('stateCoopDowned') || HeldByScene())
        return;
    if (baseBoss(BossTarget) == None && Director == None && GetCoop().CanGoDown())
    {
        coop.OnDowned(bClubDeath && !bSlowDeath);
        GotoState('stateCoopDowned');
        return;
    }
    // died for real (a boss fight): the game then loads the save, for both
    // (ConsoleCommand below)
    Super.KillHarry(bImmediateDeath);
}

// Casting at the unconscious partner: just the spell sound, no incantation.
function HandleSpellIncantationSound(ESpellType SpellType)
{
    if (coop != None && coop.IsReviveCast())
    {
        PlaySpellCastSound(SpellType);
        // released while aiming at the partner, fully charged: revive now
        // (does not depend on the spell actually touching the figure)
        coop.SpellHitPuppet();
        return;
    }
    Super.HandleSpellIncantationSound(SpellType);
}

// The abyss hides the figure for good (the game would load a save then).
function CoopShowAgain()
{
    bHidden = false;
    bInstantDeath = false;
    bClubDeath = false;
    bSlowDeath = false;
}

// Goyle's look ends: the character's own again, not Harry's.
function SetNewMesh()
{
    Super.SetNewMesh();
    if (!bIsGoyle && coop != None)
        coop.ApplyLocalCharacter();
}

function CoopRevive(float frac)
{
    SetHealth(Max(1, int(float(managerStatus.GetHealthPotentialCount()) * frac)));
    bHarryKilled = false;   // set by the damage that knocked us out
    CoopShowAgain();
    GotoState('stateCoopGettingUp');
}

// Getting up after being revived (the game's own GetUp animation, as after
// the crash at the Whomping Willow); then normal walking.
state stateCoopGettingUp
{
    ignores TakeDamage, AltFire, Fire, DoJump;

    function PlayerMove(float DeltaTime)
    {
        Acceleration = vect(0,0,0);
        Velocity.X = 0;
        Velocity.Y = 0;
    }

Begin:
    Velocity = vect(0,0,0);
    Acceleration = vect(0,0,0);
    if (HasAnim('GetUp'))
    {
        // GetUp is 303 frames: lying and looking around until frame ~205,
        // then the actual getting up; play only that part, a bit faster
        PlayAnim('GetUp', GETUP_RATE, 0.0);
        AnimFrame = GETUP_START;
        FinishAnim();
    }
    GotoState('PlayerWalking');
}

// A cutscene started while unconscious: health back, the cutscene takes
// over the pawn (leave the unconscious state if it has not already).
function CoopWakeForCutscene(float frac)
{
    SetHealth(Max(1, int(float(managerStatus.GetHealthPotentialCount()) * frac)));
    bHarryKilled = false;
    CoopShowAgain();
    if (IsInState('stateCoopDowned'))
        GotoState('PlayerWalking');
}

// Waiting for the partner before a cutscene: no moving, casting or damage.
function CoopFreeze(bool b)
{
    if (b && !IsInState('stateCoopWaiting'))
        GotoState('stateCoopWaiting');
    else if (!b && IsInState('stateCoopWaiting'))
        GotoState('PlayerWalking');
}

state stateCoopWaiting
{
    ignores TakeDamage, AltFire, Fire, DoJump;

    function BeginState()
    {
        Velocity = vect(0,0,0);
        Acceleration = vect(0,0,0);
        // caught pulling up a ledge (the game moves him by the animation
        // there): drop to the ground instead of gliding on
        if (Physics != PHYS_Walking && Physics != PHYS_Falling && Physics != PHYS_Swimming)
            SetPhysics(PHYS_Falling);
        LoopAnim(GetCurrIdleAnimName(), 1.0, 0.2);   // not keep running in place
    }

    function PlayerMove(float DeltaTime)
    {
        Acceleration = vect(0,0,0);
        Velocity.X = 0;
        Velocity.Y = 0;
    }

    // stand still even while a move key is held (every frame, before physics)
    event Tick(float DeltaTime)
    {
        Global.Tick(DeltaTime);
        Acceleration = vect(0,0,0);
        Velocity.X = 0;
        Velocity.Y = 0;
    }
}

// A cutscene takes the figure only if it has health; unconscious we have
// none, so wake up just before (inside the cutscene, seen and able to vote).
function bool CutCommand(string Command, optional string cue, optional bool bFastFlag)
{
    if (Left(Command, 7) ~= "Capture" && IsInState('stateCoopDowned') && coop != None)
        coop.WakeForCapture();
    return Super.CutCommand(Command, cue, bFastFlag);
}

state stateCoopDowned
{
    ignores TakeDamage, AltFire, Tick, Fire, DoJump;

    function BeginState()
    {
        Velocity = vect(0,0,0);
        Acceleration = vect(0,0,0);
        CoopShowAgain();
        PlayAnim('faint', 1.0, 0.2);
    }

    function PlayerMove(float DeltaTime)
    {
        Acceleration = vect(0,0,0);
    }
}

event TravelPostAccept()
{
    Super.TravelPostAccept();
    log("TravelPostAccept CoopHarry");
    GetCoop().OnPlayerReady();
}

event PreClientTravel()
{
    local bool bWasCoopDeath;

    bWasCoopDeath = bCoopDeath && bHarryKilled;
    bCoopDeath = false;
    if (coop != None)
        coop.OnPreTravel();
    Super.PreClientTravel();
    if (bWasCoopDeath)
        SetHealth(Max(1, int(float(managerStatus.GetHealthPotentialCount()) * 0.3)));   // CoopManager.REVIVE_HEALTH
}

// Both unconscious: die as in the solo game, which loads the last save
// (the partner's game does the same; saves are shared, see CoopManager).
function CoopSoloDeath(bool bCoopHealth)
{
    if (IsInState('stateDead'))
        return;
    bCoopDeath = bCoopHealth;
    bHarryKilled = true;
    bAllowHarryToDie = true;
    GotoState('stateDead');
}

// Every save is made in both games, when the host says so (HP2CoopExt).
function SaveGame()
{
    if (coop != None && coop.CatchSave())
        return;
    Super.SaveGame();
    // HP2 Coop Launcher: the launcher keeps a copy of every shared save
    // (start point "last shared save")
    if (coop != None && coop.bConnected)
        coop.SendLauncher("SAVED|"$coop.MapName());
}

// The game loads the save by console command (a death, Goyle, a cutscene
// script). In co-op the host decides that for both games (HP2CoopExt);
// everything else goes on to the game unchanged.
function string ConsoleCommand(string Command)
{
    if (coop != None && coop.CatchCommand(Command))
        return "";
    return Super.ConsoleCommand(Command);
}

// An exit, or the menu's duel or Quidditch match: the same.
function LoadLevel(string LevelName)
{
    if (coop != None && coop.CatchTravel(LevelName))
        return;
    Super.LoadLevel(LevelName);
}

// The menu does not stop one game alone: the extension stops both
// (CoopExtSession, HP2CoopExt).
function bool SetPause(bool bPause)
{
    if (bPause && coop != None && coop.bConnected)
        return false;
    return Super.SetPause(bPause);
}

// In co-op both games save and load together (CoopExtSave, CoopExtLoadVote).
exec function QuickSave()
{
    if (coop == None || (!coop.QuickKey(false) && !coop.bConnected))
        Super.QuickSave();
}

exec function QuickLoad()
{
    if (coop == None || (!coop.QuickKey(true) && !coop.bConnected))
        Super.QuickLoad();
}

// Changes one game only.

exec function RestartLevel()
{
    if (coop == None || !coop.bConnected)
        Super.RestartLevel();
}

exec function God()
{
    if (coop == None || !coop.bConnected)
        Super.God();
}

exec function Fly()
{
    if (coop == None || !coop.bConnected)
        Super.Fly();
}

exec function Ghost()
{
    if (coop == None || !coop.bConnected)
        Super.Ghost();
}

exec function PlayersOnly()
{
    if (coop == None || !coop.bConnected)
        Super.PlayersOnly();
}

exec function KillAll(class<Actor> aClass)
{
    if (coop == None || !coop.bConnected)
        Super.KillAll(aClass);
}

exec function KillPawns()
{
    if (coop == None || !coop.bConnected)
        Super.KillPawns();
}

exec function Summon(string ClassName)
{
    if (coop == None || !coop.bConnected)
        Super.Summon(ClassName);
}

// HP2 Coop Launcher: the game is paused while waiting for a partner who
// dropped out (Level.Pauser "HP2Coop", HP2CoopExt), or we watch the
// partner's duel: no spells meanwhile.
exec function AltFire(optional float f)
{
    local CoopManager coop;

    if (Level.Pauser == "HP2Coop")
        return;
    coop = GetCoop();
    if (coop != None && coop.GetExt() != None && (coop.GetExt().BlockSpells() || coop.GetExt().MouseTaken()))
        return;
    Super.AltFire(f);
}

exec function CoopHost(optional int port)
{
    GetCoop().Host(port);
}

exec function CoopConnect(string ip, optional int port)
{
    GetCoop().ConnectTo(ip, port);
}

exec function CoopDisconnect()
{
    if (coop != None)
        coop.DisconnectNow();
}

exec function CoopStatus()
{
    GetCoop().PrintStatus();
}

exec function CoopDebug()
{
    GetCoop().ToggleDebug();
}
