//================================================================================
// CoopWhompRoot - injected into the Whomping Willow's roots (Adv1Willow).
//
// The game lets each root strike after random-free but player-paced cycles:
// a root starts when the player of that game comes near and keeps going
// while the player stays. In co-op the host paces every root: the host's
// root starts when either player is near, and each strike it begins goes to
// the guest (CoopExtHazards), whose root then does that one strike at the
// same timing stage and waits for the next. A root hurts the player of its
// own game only, so both see the same strikes and each is hit where he
// stands.
//================================================================================

class CoopWhompRoot injects WhompWRController;

const NEAR = 500.0;

var bool bHostGo;            // guest: the host started a strike
var int HostStage;

// The co-op manager while the partner plays this map with us, else None.
function CoopManager CoopHere()
{
    local CoopManager m;

    if (PlayerHarry == None)
        return None;
    m = PlayerHarry.GetCoop();
    if (m != None && m.PartnerOnMap())
        return m;
    return None;
}

// Is a player near the root (host: either player).
function bool AnyNear(CoopManager m)
{
    if (VSize2D(PlayerHarry.Location - ColObj[1].Location) < NEAR)
        return true;
    return m != None && VSize2D(m.RLoc - ColObj[1].Location) < NEAR;
}

// Guest: the host's root begins a strike at this stage.
function CoopHostStrike(int stage)
{
    if (bGoDisabled)
        return;
    HostStage = Clamp(stage, 0, 9);
    bHostGo = true;
}

auto state stateIdle
{
begin:
    do
    {
        Sleep(0.1);
        if (CoopHere() != None && !CoopHere().bIsHost)
        {
            // the host decides when this root strikes
            if (bHostGo)
                break;
        }
        else if (AnyNear(CoopHere()))
            break;
    }
    until (false);
    if (!bGoDisabled)
        GotoState('ThrashingAndSmashing');
    bHostGo = false;
    Goto('begin');
}

state ThrashingAndSmashing
{
begin:
    if (FRand() < 0.5)
        BackGroundRootSound = Sound'willow_base_growl';
    else
        BackGroundRootSound = Sound'willow_base_woodmovement';
strike:
    if (CoopHere() != None)
    {
        if (CoopHere().bIsHost)
            CoopHere().SendPeer("WW|"$tree.Name$"|"$WhichRoot$"|"$TimingStage);
        else if (bHostGo)
        {
            TimingStage = HostStage;
            bHostGo = false;
        }
    }
    ColObj[1].PlaySound(BackGroundRootSound,SLOT_Misc,RandRange(0.8,1.0) * 0.5,,,RandRange(0.60,0.80));
    ColObj[1].PlaySound(Sound'pig_squeal1',SLOT_Pain,RandRange(0.40,0.41),,,RandRange(0.23,0.25999999));
    switch (Rand(3))
    {
      case 0:
      ColObj[1].PlaySound(Sound'Root_up_creak1',SLOT_None,RandRange(0.8,1.0) * 0.5,,,RandRange(0.80,1.20));
      break;
      case 1:
      ColObj[1].PlaySound(Sound'Root_up_creak2',SLOT_None,RandRange(0.8,1.0) * 0.5,,,RandRange(0.8,1.20));
      break;
      default:
      ColObj[1].PlaySound(Sound'Root_up_creak3',SLOT_None,RandRange(0.8,1.0) * 0.5,,,RandRange(0.80,1.20));
    }
    PlayAnim(RootAnimNameUp,tree.GetUpAnimRate(WhichRoot,TimingStage),0.1);
    FinishAnim();
    PlayAnim(RootAnimNameLoop,1.0,0.1);
    Sleep(tree.GetUpTime(WhichRoot,TimingStage));
    PlayAnim(RootAnimNameDown,tree.GetDownAnimRate(WhichRoot,TimingStage),0.1);
    ColObj[1].PlaySound(Sound'whomp06',SLOT_None,RandRange(0.8,1.0),,,RandRange(0.69999999,0.80));
    do
    {
      Sleep(0.0001);
    }
    until (AnimFrame > 3.0 / 9.0);
    DoHitGroundEffects();
    AnimRate = 1.0;
    FinishAnim();
    ColObj[1].StopSound(BackGroundRootSound,SLOT_Misc);
    ColObj[1].StopSound(Sound'pig_squeal1',SLOT_Pain,1.0);
    if (CoopHere() != None && !CoopHere().bIsHost)
    {
        // the guest's root rests until the host's next strike
        do
        {
            Sleep(0.05);
            if (bHostGo || bGoDisabled || CoopHere() == None)
                break;
        }
        until (false);
        if (bHostGo && !bGoDisabled)
            Goto('strike');
        GotoState('stateIdle');
    }
    Sleep(tree.GetOnGroundTime(WhichRoot,TimingStage));
    TimingStage++;
    if (TimingStage >= 10 || tree.GetUpAnimRate(WhichRoot,TimingStage) == 0)
        TimingStage = 0;
    if (!AnyNear(CoopHere()) || bGoDisabled)
        GotoState('stateIdle');
    Goto('strike');
}
