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
const FALLEN_DROP = 400.0;    // unconscious this far below the partner: fallen
const GROUND_NEAR = 250.0;
const FALLEN_WAIT = 4.0;      // ... this long, then we are put beside them
const CRUSHED_WAIT = 1.5;     // the same for who lies in a door that shut on them
var vector SafeLoc[30];
var rotator SafeRot[30];
var string SafeHide[30];        // what the map's hide triggers showed there (see HideState)
var int SafeCount, SafeNext, LastHealth;
var float SafePollAt, LastHurtAt, SafeSentAt;
var float UnstuckCooldown;    // seconds left; counts on in the (paused) menu too
var vector PartnerSafeLoc;
var rotator PartnerSafeRot;
var string PartnerSafeHide;
var string PartnerSafeMap;
var byte PendingUnstuck;      // 1 = unstuck, 2 = to the partner
var string UnstuckButtonText, UnstuckTipText, ToFriendTipText;
var string MsgUnstuckScene, MsgUnstuckDown, MsgUnstuckBoss;
var string MsgUnstuckNone, MsgUnstuckBlocked, MsgPartnerUnstuck, MsgPartnerToYou, MsgUnstuckWait, CooldownInfoText;
var string MsgFallenToPartner, MsgCrushedToPartner;
var float FallenSince;

function Init(CoopManager m)
{
    Mgr = m;
    UnstuckButtonText = Mgr.Text("UnstuckButtonText");
    UnstuckTipText = Mgr.Text("UnstuckTipText");
    ToFriendTipText = Mgr.Text("ToFriendTipText");
    MsgUnstuckNone = Mgr.Text("MsgUnstuckNone");
    MsgUnstuckBlocked = Mgr.Text("MsgUnstuckBlocked");
    MsgUnstuckScene = Mgr.Text("MsgUnstuckScene");
    MsgUnstuckDown = Mgr.Text("MsgUnstuckDown");
    MsgUnstuckBoss = Mgr.Text("MsgUnstuckBoss");
    MsgPartnerUnstuck = Mgr.Text("MsgPartnerUnstuck");
    MsgPartnerToYou = Mgr.Text("MsgPartnerToYou");
    MsgUnstuckWait = Mgr.Text("MsgUnstuckWait");
    CooldownInfoText = Mgr.Text("CooldownInfoText");
    MsgFallenToPartner = Mgr.Text("MsgFallenToPartner");
    MsgCrushedToPartner = Mgr.Text("MsgCrushedToPartner");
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
    FallenSince = -1;
}

function Tick(float dt)
{
    if (Mgr.Level.Pauser == "")
        CoolDown(dt);
    SafeSpotTick();
    UnstuckTick();
    FallenTick();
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
            PartnerSafeHide = "";
            if (n >= 9 && ValidHideState(parts[8]))
                PartnerSafeHide = parts[8];
            PartnerSafeMap = parts[3];
        }
    }
    else if (parts[2] == "UNSTUCK")
    {
        if (n >= 5 && parts[4] == Mgr.MapName() && Mgr.MayPeerSay())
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
    if (Mgr.bDowned || Mgr.InCutscene() || Mgr.CutsceneHeld()
        || Mgr.Player.Physics != PHYS_Walking || Mgr.Player.Base == None || Mover(Mgr.Player.Base) != None
        || Mgr.Player.Region.Zone == None || Mgr.Player.Region.Zone.bPainZone || Mgr.Player.Region.Zone.bWaterZone
        || Mgr.Level.TimeSeconds - LastHurtAt < SAFE_NO_HURT
        || !Mgr.Player.IsInState('PlayerWalking'))
        return;
    SafeLoc[SafeNext] = Mgr.Player.Location;
    SafeRot[SafeNext] = Mgr.Player.Rotation;
    SafeHide[SafeNext] = HideState();
    SafeNext = (SafeNext + 1) % SAFE_SPOTS;
    SafeCount = Min(SafeCount + 1, SAFE_SPOTS);
    if (Mgr.bConnected && Mgr.Level.TimeSeconds - SafeSentAt >= 2.0)
    {
        SafeSentAt = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("SAFE|"$Mgr.MapName()$"|"$int(Mgr.Player.Location.X)$"|"$int(Mgr.Player.Location.Y)$"|"$int(Mgr.Player.Location.Z)$"|"$(Mgr.Player.Rotation.Yaw & 65535)$"|"$HideState());
    }
}

// The map's hide triggers show and hide parts of the level as one walks
// through them (the Whomping Willow seen from the tunnel). A teleport
// walks through none: the place we go to gets the state it had there.
// One letter per hide trigger group (Event), in the level's actor order,
// the same in both games: "1" hidden, "0" shown.
function string HideState()
{
    local hideTrigger h;
    local Actor a;
    local string s, seen;

    foreach Mgr.AllActors(class'hideTrigger', h)
    {
        if (h.Event == '' || InStr(seen, "|"$h.Event$"|") >= 0 || Len(s) >= 32)
            continue;
        seen = seen$"|"$h.Event$"|";
        s = s$"0";
        foreach Mgr.AllActors(class'Actor', a, h.Event)
        {
            if (a.bHidden)
                s = Left(s, Len(s) - 1)$"1";
            break;
        }
    }
    return s;
}

function ApplyHideState(string s)
{
    local hideTrigger h;
    local Actor a;
    local string seen;
    local int i;
    local bool bHide;

    if (s == "")
        return;
    foreach Mgr.AllActors(class'hideTrigger', h)
    {
        if (h.Event == '' || InStr(seen, "|"$h.Event$"|") >= 0)
            continue;
        seen = seen$"|"$h.Event$"|";
        if (i >= Len(s))
            return;
        bHide = Mid(s, i, 1) == "1";
        i++;
        // as hideTrigger does it
        foreach Mgr.AllActors(class'Actor', a, h.Event)
        {
            a.bHidden = bHide;
            a.SetCollision(,, !bHide);
        }
    }
}

// From the partner: only "0" and "1", only as many groups as a map can have.
static function bool ValidHideState(string s)
{
    local int i;

    if (Len(s) > 32)
        return false;
    for (i = 0; i < Len(s); i++)
        if (Mid(s, i, 1) != "0" && Mid(s, i, 1) != "1")
            return false;
    return true;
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
    else if (Mgr.InCutscene() || Mgr.CutsceneHeld())
        why = "cutscene";
    else if (Mgr.bDowned && !bToFriend)
        why = "unconscious";
    else if (!Mgr.Player.IsInState('PlayerWalking') && !(bToFriend && Mgr.bDowned))
        why = "state "$Mgr.Player.GetStateName();
    else if (bToFriend && !MenuShowToFriend())
        why = "partner not on this map";
    else if (bToFriend && Mgr.Player.BossTarget != None)
        why = "boss fight";
    if (why != "")
    {
        Mgr.LogMsg("unstuck not possible: "$why);
        if (why == "cutscene")
            Mgr.ShowMsg(MsgUnstuckScene);
        else if (why == "unconscious" && MenuShowToFriend())
            Mgr.ShowMsg(Mgr.StrReplace(MsgUnstuckDown, "{name}", Mgr.RemoteName));
        else if (why == "boss fight")
            Mgr.ShowMsg(MsgUnstuckBoss);
        else
            Mgr.ShowMsg(MsgUnstuckBlocked);
        return;
    }
    // asked for the last save by mistake: this takes it back
    if (CoopExtMain(Mgr.Ext) != None && CoopExtMain(Mgr.Ext).LoadVote != None)
        CoopExtMain(Mgr.Ext).LoadVote.Cancel();
    if (bToFriend)
        ToPartnerSpot();
    else
        ToOwnSafeSpot();
}

// Unconscious and fallen where the partner cannot come to revive us (far
// below them, in a pain or water zone, inside the door that crushed us): after
// FALLEN_WAIT or CRUSHED_WAIT we are put beside them, still unconscious.
function FallenTick()
{
    local CoopExtMain e;
    local ZoneInfo z;
    local float wait;
    local string msg;

    e = CoopExtMain(Mgr.Ext);
    if (Mgr.Player == None || !Mgr.bDowned || !Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName() || Mgr.bRemoteDowned
        || Mgr.Level.Pauser != "" || Mgr.InCutscene() || Mgr.CutsceneHeld()
        || Mgr.Level.TimeSeconds - Mgr.LastRecvTime > 2.0
        || (e != None && e.Match != None && (e.Match.Playing() || e.Match.Watching())))
    {
        FallenSince = -1;
        return;
    }
    z = Mgr.Player.Region.Zone;
    wait = FALLEN_WAIT;
    if (Mgr.bCrushed)
        wait = CRUSHED_WAIT;
    else if (Mgr.RLoc.Z - Mgr.Player.Location.Z < FALLEN_DROP && (z == None || (!z.bPainZone && !z.bWaterZone)))
    {
        FallenSince = -1;
        return;
    }
    if (FallenSince < 0)
    {
        FallenSince = Mgr.Level.TimeSeconds;
        return;
    }
    if (Mgr.Level.TimeSeconds - FallenSince < wait)
        return;
    FallenSince = -1;
    msg = MsgFallenToPartner;
    if (Mgr.bCrushed)
        msg = MsgCrushedToPartner;
    Mgr.bCrushed = false;
    if (ToPartnerSpot(true))
    {
        Mgr.LogMsg("fallen or crushed: brought to "$Mgr.RemoteName);
        Mgr.ShowMsg(msg, Mgr.RemoteName);
    }
    else
        ToOwnSafeSpot();
}

// (bBrought: not asked for, the buttons stay free)
function bool PlaceAt(vector L, rotator R, optional bool bBrought)
{
    if (!CoopExtMain(Mgr.Ext).Cut.PutThere(L))
        return false;
    R.Pitch = 0;
    R.Roll = 0;
    Mgr.Player.SetRotation(R);
    Mgr.Player.Velocity = vect(0,0,0);
    Mgr.Player.Acceleration = vect(0,0,0);
    if (!bBrought)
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
            ApplyHideState(SafeHide[k]);
            Mgr.LogMsg("unstuck: back to a safe spot");
            Mgr.SendPeer("UNSTUCK|0|"$Mgr.MapName());
            return;
        }
    }
    Mgr.ShowMsg(MsgUnstuckNone);
}

// Their place is their word: there has to be ground near below. (bBrought: we
// did not ask for it, so no exit may be there either.)
function bool Fits(vector L, bool bBrought)
{
    if (bBrought)
        return CoopExtMain(Mgr.Ext).Cut.MayPut(L, None);
    return CoopExtMain(Mgr.Ext).Cut.Ground(L, GROUND_NEAR);
}

function bool ToPartnerSpot(optional bool bBrought)
{
    local vector spot;

    // their safe spot must be near their figure, else straight to the figure
    if (VSize(PartnerSafeLoc - Mgr.RLoc) > 1500)
    {
        PartnerSafeLoc = Mgr.RLoc;
        PartnerSafeRot = Mgr.RRot;
    }
    spot = CoopExtMain(Mgr.Ext).Cut.SpotBeside(PartnerSafeLoc, PartnerSafeRot);
    if ((Fits(spot, bBrought) && PlaceAt(spot, PartnerSafeRot, bBrought)) || (Fits(PartnerSafeLoc, bBrought) && PlaceAt(PartnerSafeLoc, PartnerSafeRot, bBrought)))
    {
        ApplyHideState(PartnerSafeHide);
        CoopExtMain(Mgr.Ext).Cut.PutByPeer();
        Mgr.LogMsg("unstuck: to "$Mgr.RemoteName);
        Mgr.SendPeer("UNSTUCK|1|"$Mgr.MapName());
        return true;
    }
    if (!bBrought)
        Mgr.ShowMsg(MsgUnstuckNone);
    return false;
}
