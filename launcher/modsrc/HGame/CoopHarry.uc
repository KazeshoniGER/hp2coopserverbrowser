//================================================================================
// CoopHarry - injected replacement of the vanilla harry class.
// Entry point of the co-op mod: spawns/owns the CoopManager on every level
// and exposes console commands (CoopHost / CoopConnect / CoopDisconnect).
// Compile-time mechanism: "injects harry" renames vanilla harry to
// harryInjBase and this class takes the name "harry" (unrealscript-injector).
//================================================================================

class CoopHarry injects harry
  Config(User);

var CoopManager coop;
var bool bCoopSkipWasDown;

// HP2 Coop Launcher: in a co-op session the skip key votes; the cutscene is
// skipped on both games at once when both players pressed it.
function PlayerInput(float DeltaTime)
{
    local bool bDown;

    if (coop != None && coop.bConnected && HPHud(myHUD) != None && HPHud(myHUD).bCutSceneMode)
    {
        bDown = (bSkipCutScene == 1);
        bSkipCutScene = 0;
        if (bDown && !bCoopSkipWasDown)
            coop.VoteSkip();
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
function CoopRebindAnimChannel()
{
    local Animation harryAnims;

    if (HarryAnimChannel != None)
        HarryAnimChannel.Destroy();
    HarryAnimChannel = cHarryAnimChannel(CreateAnimChannel(class'cHarryAnimChannel', AT_Replace, 'bip01 Spine1'));
    if (HarryAnimChannel == None)
    {
        log("[HP2Coop] anim channel rebuild failed");
        return;
    }
    HarryAnimChannel.SetOwner(self);
    harryAnims = Animation(DynamicLoadObject("HPModels.skHarryAnims", class'Animation'));
    if (Mesh != None && Mesh.Name != 'skharryMesh' && harryAnims != None)
        HarryAnimChannel.LinkSkelAnim(harryAnims);
    log("[HP2Coop] anim channel rebuilt: hasCast="$HarryAnimChannel.HasAnim('Cast')$" hasKnockBack="$HarryAnimChannel.HasAnim('KnockBack'));
}

// HP2 Coop Launcher: in co-op (partner on the same map) Harry does not
// die and reload a save game: he lies unconscious until the partner revives
// him with a spell. Solo, without a partner or in boss fights: as before.
function KillHarry(bool bImmediateDeath)
{
    if (IsInState('stateCoopDowned'))
        return;
    if (baseBoss(BossTarget) == None && GetCoop().CanGoDown())
    {
        coop.OnDowned();
        GotoState('stateCoopDowned');
        return;
    }
    Super.KillHarry(bImmediateDeath);
}

function CoopRevive(float frac)
{
    SetHealth(Max(1, int(float(managerStatus.GetHealthPotentialCount()) * frac)));
    GotoState('PlayerWalking');
    PlayAnim('GetUp', 1.0, 0.1);
}

// A cutscene started while unconscious: health back, the cutscene takes
// over the pawn (leave the unconscious state if it has not already).
function CoopWakeForCutscene(float frac)
{
    SetHealth(Max(1, int(float(managerStatus.GetHealthPotentialCount()) * frac)));
    if (IsInState('stateCoopDowned'))
        GotoState('PlayerWalking');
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
    if (coop != None)
        coop.OnPreTravel();
    Super.PreClientTravel();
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
