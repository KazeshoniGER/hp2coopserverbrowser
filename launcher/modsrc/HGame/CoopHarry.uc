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

// HP2 Coop Launcher: in co-op (partner on the same map) Harry does not
// die and reload a save game: he lies unconscious until the partner revives
// him with a spell. Solo, without a partner, in boss fights and in
// Quidditch (one player plays it, HP2CoopExt): as before.
function KillHarry(bool bImmediateDeath)
{
    if (IsInState('stateCoopDowned'))
        return;
    if (baseBoss(BossTarget) == None && Director == None && GetCoop().CanGoDown())
    {
        coop.OnDowned();
        GotoState('stateCoopDowned');
        return;
    }
    Super.KillHarry(bImmediateDeath);
    // died for real (e.g. in a boss fight): the partner loads the save too,
    // so the whole fight starts again for both
    if (IsInState('stateDead') && coop != None)
        coop.OnSoloDeath();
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

function CoopRevive(float frac)
{
    SetHealth(Max(1, int(float(managerStatus.GetHealthPotentialCount()) * frac)));
    bHarryKilled = false;   // set by the damage that knocked us out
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

// Every save is also made in the partner's game (save books, level start).
function SaveGame()
{
    if (coop != None && !coop.bSaveFromPeer)
        coop.OnLocalSave();
    Super.SaveGame();
    // HP2 Coop Launcher: the launcher keeps a copy of every shared save
    // (start point "last shared save")
    if (coop != None && coop.bConnected)
        coop.SendLauncher("SAVED|"$coop.MapName());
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
    if (coop != None && coop.GetExt() != None && coop.GetExt().BlockSpells())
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
