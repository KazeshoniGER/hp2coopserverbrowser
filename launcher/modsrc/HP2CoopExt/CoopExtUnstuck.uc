//================================================================================
// CoopExtUnstuck - "Unstuck" and "To <partner>" from the ESC menu (buttons:
// CoopExtMenu). Recent safe spots of ours and the partner's newest; a shared
// cooldown. Reached from HGame through the CoopExt hooks.
//================================================================================

class CoopExtUnstuck extends Object;

var CoopManager Mgr;

const SAFE_SPOTS = 30;
const SAFE_EVERY = 1.0;       // seconds between two spots
const SAFE_NO_HURT = 3.0;     // no spot this long after taking damage
const UNSTUCK_MIN_DIST = 120.0;
const UNSTUCK_COOLDOWN = 10.0;
var vector SafeLoc[30];
var rotator SafeRot[30];
var int SafeCount, SafeNext, LastHealth;
var float SafePollAt, LastHurtAt, SafeSentAt;
var float UnstuckCooldown;    // seconds left; counts on in the (paused) menu too
var vector PartnerSafeLoc;
var rotator PartnerSafeRot;
var string PartnerSafeMap;
var byte PendingUnstuck;      // 1 = unstuck, 2 = to the partner
var string UnstuckButtonText, ToFriendButtonText, UnstuckTipText, ToFriendTipText;
var string MsgUnstuckNone, MsgUnstuckBlocked, MsgPartnerUnstuck, MsgPartnerToYou, MsgUnstuckWait, CooldownInfoText;

function Init(CoopManager m)
{
    Mgr = m;
    UnstuckButtonText = Mgr.Text("UnstuckButtonText");
    ToFriendButtonText = Mgr.Text("ToFriendButtonText");
    UnstuckTipText = Mgr.Text("UnstuckTipText");
    ToFriendTipText = Mgr.Text("ToFriendTipText");
    MsgUnstuckNone = Mgr.Text("MsgUnstuckNone");
    MsgUnstuckBlocked = Mgr.Text("MsgUnstuckBlocked");
    MsgPartnerUnstuck = Mgr.Text("MsgPartnerUnstuck");
    MsgPartnerToYou = Mgr.Text("MsgPartnerToYou");
    MsgUnstuckWait = Mgr.Text("MsgUnstuckWait");
    CooldownInfoText = Mgr.Text("CooldownInfoText");
    LevelReset();
}

function LevelReset()
{
    SafeCount = 0;
    SafeNext = 0;
    LastHealth = -1;
    LastHurtAt = -100;
    UnstuckCooldown = 0;
    PartnerSafeMap = "";
    PendingUnstuck = 0;
}

function Tick(float dt)
{
    if (Mgr.Level.Pauser == "")
        CoolDown(dt);
    SafeSpotTick();
    UnstuckTick();
}

// SAFE / UNSTUCK from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "SAFE")
    {
        // the partner's newest safe spot (numbers only, this map only)
        if (n >= 8 && parts[3] == Mgr.MapName())
        {
            PartnerSafeLoc.X = class'CoopManager'.static.PeerFloat(parts[4], 1000000);
            PartnerSafeLoc.Y = class'CoopManager'.static.PeerFloat(parts[5], 1000000);
            PartnerSafeLoc.Z = class'CoopManager'.static.PeerFloat(parts[6], 1000000);
            PartnerSafeRot.Yaw = int(parts[7]) & 65535;
            PartnerSafeMap = parts[3];
        }
    }
    else if (parts[2] == "UNSTUCK")
    {
        if (n >= 5 && parts[4] == Mgr.MapName())
        {
            if (parts[3] == "1")
                Mgr.ShowMsg(MsgPartnerToYou, Mgr.RemoteName);
            else
                Mgr.ShowMsg(MsgPartnerUnstuck, Mgr.RemoteName);
        }
    }
    else
        return false;
    return true;
}


// Remembers where we stood safely: walking on solid, unmoving ground, not
// in a pain or water zone, not shortly after taking damage, not in a
// cutscene or one of our own states. The newest is sent to the partner.
function SafeSpotTick()
{
    local int h;

    if (Mgr.Player == None)
        return;
    h = Mgr.MyHudHealth(false);
    if (h >= 0 && LastHealth >= 0 && h < LastHealth)
        LastHurtAt = Mgr.Level.TimeSeconds;
    LastHealth = h;
    if (Mgr.Level.TimeSeconds < SafePollAt)
        return;
    SafePollAt = Mgr.Level.TimeSeconds + SAFE_EVERY;
    if (Mgr.bDowned || Mgr.InCutscene() || Mgr.PendingCut != None
        || Mgr.Player.Physics != PHYS_Walking || Mgr.Player.Base == None || Mover(Mgr.Player.Base) != None
        || Mgr.Player.Region.Zone == None || Mgr.Player.Region.Zone.bPainZone || Mgr.Player.Region.Zone.bWaterZone
        || Mgr.Level.TimeSeconds - LastHurtAt < SAFE_NO_HURT
        || !Mgr.Player.IsInState('PlayerWalking'))
        return;
    SafeLoc[SafeNext] = Mgr.Player.Location;
    SafeRot[SafeNext] = Mgr.Player.Rotation;
    SafeNext = (SafeNext + 1) % SAFE_SPOTS;
    SafeCount = Min(SafeCount + 1, SAFE_SPOTS);
    if (Mgr.bConnected && Mgr.Level.TimeSeconds - SafeSentAt >= 2.0)
    {
        SafeSentAt = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("SAFE|"$Mgr.MapName()$"|"$int(Mgr.Player.Location.X)$"|"$int(Mgr.Player.Location.Y)$"|"$int(Mgr.Player.Location.Z)$"|"$(Mgr.Player.Rotation.Yaw & 65535));
    }
}

function bool MenuShowUnstuck()
{
    return Mgr.bConnected;
}

function bool MenuShowToFriend()
{
    return Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName() && PartnerSafeMap == Mgr.MapName();
}

// From the ESC menu; done in the next frame the game runs.
function MenuRequest(bool bToFriend)
{
    if (bToFriend)
        PendingUnstuck = 2;
    else
        PendingUnstuck = 1;
}

function int UnstuckCooldownLeft()
{
    if (UnstuckCooldown <= 0)
        return 0;
    return int(UnstuckCooldown + 0.99);
}

// Game time while the game runs, real time from the menu while paused
// (CoopInGamePage), never both.
function CoolDown(float dt)
{
    UnstuckCooldown = FMax(0, UnstuckCooldown - dt);
}

// "Unstuck - ... (cooldown 10 s) - still 7 s"
function string UnstuckTip(string tip)
{
    tip = tip$" ("$Mgr.StrReplace(CooldownInfoText, "{n}", int(UNSTUCK_COOLDOWN))$")";
    if (UnstuckCooldownLeft() > 0)
        tip = tip$" - "$Mgr.StrReplace(MsgUnstuckWait, "{n}", UnstuckCooldownLeft());
    return tip;
}

function UnstuckTick()
{
    local bool bToFriend;
    local string why;

    if (PendingUnstuck == 0)
        return;
    bToFriend = (PendingUnstuck == 2);
    PendingUnstuck = 0;
    if (Mgr.Player == None)
        return;
    if (UnstuckCooldownLeft() > 0)
    {
        Mgr.ShowMsg(Mgr.StrReplace(MsgUnstuckWait, "{n}", UnstuckCooldownLeft()));
        return;
    }
    if (!Mgr.bConnected)
        why = "not connected";
    else if (Mgr.InCutscene() || Mgr.PendingCut != None)
        why = "cutscene";
    else if (Mgr.bDowned)
        why = "unconscious";
    else if (!Mgr.Player.IsInState('PlayerWalking'))
        why = "state "$Mgr.Player.GetStateName();
    else if (bToFriend && !MenuShowToFriend())
        why = "partner not on this map";
    else if (bToFriend && Mgr.Player.BossTarget != None)
        why = "boss fight";
    if (why != "")
    {
        Mgr.LogMsg("unstuck not possible: "$why);
        Mgr.ShowMsg(MsgUnstuckBlocked);
        return;
    }
    if (bToFriend)
        ToPartnerSpot();
    else
        ToOwnSafeSpot();
}

function bool PlaceAt(vector L, rotator R)
{
    if (!Mgr.Player.SetLocation(L))
        return false;
    R.Pitch = 0;
    R.Roll = 0;
    Mgr.Player.SetRotation(R);
    Mgr.Player.Velocity = vect(0,0,0);
    Mgr.Player.Acceleration = vect(0,0,0);
    UnstuckCooldown = UNSTUCK_COOLDOWN;
    return true;
}

// Newest own safe spot a bit away from here (the newest may be the very
// place we are stuck at); an older one if that place is blocked now.
function ToOwnSafeSpot()
{
    local int i, k;

    for (i = 1; i <= SafeCount; i++)
    {
        k = (SafeNext - i + SAFE_SPOTS) % SAFE_SPOTS;
        if (VSize(SafeLoc[k] - Mgr.Player.Location) < UNSTUCK_MIN_DIST)
            continue;
        if (PlaceAt(SafeLoc[k], SafeRot[k]))
        {
            Mgr.LogMsg("unstuck: back to a safe spot");
            Mgr.SendPeer("UNSTUCK|0|"$Mgr.MapName());
            return;
        }
    }
    Mgr.ShowMsg(MsgUnstuckNone);
}

function ToPartnerSpot()
{
    if (PlaceAt(Mgr.SpotBeside(PartnerSafeLoc, PartnerSafeRot), PartnerSafeRot) || PlaceAt(PartnerSafeLoc, PartnerSafeRot))
    {
        Mgr.LogMsg("unstuck: to "$Mgr.RemoteName);
        Mgr.SendPeer("UNSTUCK|1|"$Mgr.MapName());
        return;
    }
    Mgr.ShowMsg(MsgUnstuckNone);
}
