//================================================================================
// CoopExtLoadVote - "Back to the last save" from the ESC menu (button:
// CoopExtMenu), for when something hangs that no other button fixes. One
// player asks, the other agrees within 30 s (ESC, same button), then both
// games load the last shared save (both have the same one, CoopExtSave).
// A guest can never make us load alone: a go counts only while our own
// vote is open. The host may force it: clicking again while the host's own
// vote is open loads in both games (the guest saw the vote first).
//================================================================================

class CoopExtLoadVote extends Object;

var CoopManager Mgr;
var CoopExtSession Session;

const VOTE_TIME = 30;         // seconds the other player has to agree (wall clock: runs on in the menu)
const VOTE_COOLDOWN = 10;     // between two votes of ours
const FORCE_AFTER = 4;        // the guest sees the vote this long before the host can force it
const FORCE_EVERY = 30;       // both games count this, so they never disagree
const PEER_VOTE_EVERY = 5;    // the partner's votes, at most this often
const GO_GRACE = 3;           // a go sent just before our vote ended still counts

var config int LastForce;     // wall clock of the last forced load (kept across the load)
var int MyVoteAt;             // wall clock of our open vote, 0 = none
var int PeerVoteAt;           // wall clock of the partner's open vote, 0 = none
var int CooldownUntil;
var int EndedAt;              // wall clock our vote ended without a go, 0 = none
var int PeerVoteGotAt;
var bool bRequest;            // clicked in the menu: done when the game runs again
var bool bForced;             // the host forces it: we load as soon as the limits allow
var int GoAt;                 // we agreed
var bool bGoAgain;            // after a break: LOADGO may be lost
var bool bAgreed;             // we voted for the load that comes now
var bool bGo;                 // both agreed: load when the game runs again
var int GoSince;              // ... since (wall clock)
var int ShownLeft;
var string LoadButtonText, LoadTipText, MsgLoadMine, MsgLoadPartner, MsgLoadEnded, MsgLoadGo, MsgLoadBlocked;
var string LoadForceTipText, MsgLoadForced;

function Init(CoopManager m)
{
    Mgr = m;
    LoadButtonText = Mgr.Text("LoadButtonText");
    LoadTipText = Mgr.Text("LoadTipText");
    MsgLoadMine = Mgr.Text("MsgLoadMine");
    MsgLoadPartner = Mgr.Text("MsgLoadPartner");
    MsgLoadEnded = Mgr.Text("MsgLoadEnded");
    MsgLoadGo = Mgr.Text("MsgLoadGo");
    MsgLoadBlocked = Mgr.Text("MsgUnstuckBlocked");
    LoadForceTipText = Mgr.Text("LoadForceTipText");
    MsgLoadForced = Mgr.Text("MsgLoadForced");
}

// A new level or a loaded save: an open vote was for the old place.
function LevelReset()
{
    MyVoteAt = 0;
    PeerVoteAt = 0;
    EndedAt = 0;
    GoAt = 0;
    bGoAgain = false;
    bRequest = false;
    bGo = false;
    bAgreed = false;
    bForced = false;
    ShownLeft = 0;
}

// The link broke: what we said last may be lost. (Heard twice, it counts once.)
function LinkReset()
{
    if (VoteOpen(MyVoteAt))
        Mgr.SendPeer("LOADVOTE|"$Mgr.MapName());
    // (a break is noticed only after some seconds)
    else
        bGoAgain = GoAt != 0;
}

function Go()
{
    GoAt = Mgr.WallSeconds();
    bAgreed = true;
    Mgr.SendPeer("LOADGO|"$Mgr.MapName());
}

function bool Possible()
{
    return Mgr.bConnected && Mgr.Player != None && Mgr.RemoteMap == Mgr.MapName();
}

function bool MenuShow()
{
    return Mgr.bConnected;
}

function int CooldownLeft()
{
    return Max(0, CooldownUntil - Mgr.WallSeconds());
}

function bool VoteOpen(int at)
{
    return at != 0 && !Mgr.WallPassed(at, VOTE_TIME);
}

// Seconds left of the open vote (ours or the partner's), 0 = none.
function int VoteLeft()
{
    if (VoteOpen(MyVoteAt))
        return Max(1, VOTE_TIME - (Mgr.WallSeconds() - MyVoteAt));
    if (VoteOpen(PeerVoteAt))
        return Max(1, VOTE_TIME - (Mgr.WallSeconds() - PeerVoteAt));
    return 0;
}

// The host can force a load while the host's own vote is open.
function bool CanForce()
{
    return Mgr.bIsHost && VoteOpen(MyVoteAt) && Mgr.WallPassed(MyVoteAt, FORCE_AFTER)
        && Mgr.WallPassed(LastForce, FORCE_EVERY);
}

// Grey: on cooldown, or our vote is open already (nothing to click; the
// host can still force it).
function bool Greyed()
{
    if (CanForce())
        return false;
    return VoteOpen(MyVoteAt) || (CooldownLeft() > 0 && !VoteOpen(PeerVoteAt));
}

// keyTag: the key for it, " (F9)" or "".
function string Tip(string keyTag)
{
    local string tip;

    tip = LoadButtonText$keyTag$" - "$Mgr.StrReplace(LoadTipText, "{n}", string(VOTE_TIME));
    if (VoteOpen(PeerVoteAt))
        tip = Mgr.StrReplace(MsgLoadPartner, "{n}", string(VoteLeft()));
    else if (VoteOpen(MyVoteAt))
    {
        tip = Mgr.StrReplace(MsgLoadMine, "{n}", string(VoteLeft()));
        if (CanForce())
            tip = tip$" - "$LoadForceTipText;
    }
    // the name is inserted last, so it can never add placeholders
    return Mgr.StrReplace(tip, "{name}", Mgr.RemoteName);
}

// From the ESC menu; done in the next frame the game runs.
function MenuRequest()
{
    bRequest = true;
}

function Tick(float dt)
{
    local int left;

    // too early only when the connection hung and both came at once: the
    // host's game has loaded, so we wait, but never refuse
    bForced = bForced && Mgr.bConnected;
    // (not once the host has loaded)
    if (bGoAgain && Mgr.bConnected && CoopExtMain(Mgr.Ext).Session.SameWorld())
    {
        bGoAgain = false;
        if (!Mgr.WallPassed(GoAt, VOTE_TIME))
            Mgr.SendPeer("LOADGO|"$Mgr.MapName());
    }
    if (bForced && Mgr.WallPassed(PeerVoteGotAt, FORCE_AFTER - 2) && Mgr.WallPassed(LastForce, FORCE_EVERY - 2))
    {
        bForced = false;
        Forced();
        Mgr.LogMsg("load vote: forced by "$Mgr.RemoteName$" (host)");
        Mgr.ShowMsg(MsgLoadForced, Mgr.RemoteName);
        bGo = true;
    }
    if (!bGo)
        GoSince = 0;
    else if (GoSince == 0)
        GoSince = Max(1, Mgr.WallSeconds());
    // (a break in between: not much later)
    if (bGo && Mgr.WallPassed(GoSince, VOTE_TIME))
        bGo = false;
    if (bGo && !(Mgr.bIsHost && Mgr.JustReady()))
    {
        bGo = false;
        Load();
        return;
    }
    if (bRequest)
    {
        bRequest = false;
        Vote();
    }
    if (MyVoteAt != 0 && !VoteOpen(MyVoteAt))
        EndVote();
    if (PeerVoteAt != 0 && !VoteOpen(PeerVoteAt))
        PeerVoteAt = 0;
    // the hint again every 5 s while a vote is open
    left = VoteLeft();
    if (left > 0 && (ShownLeft == 0 || ShownLeft - left >= 5))
    {
        ShownLeft = left;
        if (VoteOpen(MyVoteAt))
            Mgr.ShowMsg(Mgr.StrReplace(MsgLoadMine, "{n}", string(left)), Mgr.RemoteName);
        else
            Mgr.ShowMsg(Mgr.StrReplace(MsgLoadPartner, "{n}", string(left)), Mgr.RemoteName);
    }
    if (left == 0)
        ShownLeft = 0;
}

function EndVote()
{
    MyVoteAt = 0;
    EndedAt = Mgr.WallSeconds();
    Mgr.ShowMsg(MsgLoadEnded);
}

// We helped ourselves another way (unstuck, to the partner): our vote is off.
function Cancel()
{
    if (!VoteOpen(MyVoteAt))
        return;
    EndVote();
    Mgr.LogMsg("load vote: taken back");
    Mgr.SendPeer("LOADSTOP|"$Mgr.MapName());
}

function Vote()
{
    if (!Possible())
    {
        Mgr.ShowMsg(MsgLoadBlocked);
        return;
    }
    // the partner asked already: this is the second vote
    if (VoteOpen(PeerVoteAt))
    {
        Go();
        Load();
        return;
    }
    // the host clicks again: load in both games without waiting
    if (CanForce())
    {
        Mgr.SendPeer("LOADFORCE|"$Mgr.MapName());
        Mgr.LogMsg("load vote: forced by us (host)");
        Forced();
        Load();
        return;
    }
    if (VoteOpen(MyVoteAt) || CooldownLeft() > 0)
        return;
    MyVoteAt = Mgr.WallSeconds();
    CooldownUntil = MyVoteAt + VOTE_COOLDOWN;
    ShownLeft = 0;
    Mgr.LogMsg("load vote: asking "$Mgr.RemoteName);
    Mgr.SendPeer("LOADVOTE|"$Mgr.MapName());
}

// LOADVOTE / LOADSTOP / LOADFORCE / LOADGO from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "LOADVOTE")
    {
        if (n < 4 || parts[3] != Mgr.MapName() || Mgr.Player == None)
            return true;
        if (PeerVoteGotAt != 0 && !Mgr.WallPassed(PeerVoteGotAt, PEER_VOTE_EVERY))
            return true;
        PeerVoteGotAt = Mgr.WallSeconds();
        // both asked at once: both load
        if (VoteOpen(MyVoteAt))
        {
            Go();
            bGo = true;
            return true;
        }
        PeerVoteAt = Mgr.WallSeconds();
        ShownLeft = 0;
        Mgr.LogMsg("load vote: "$Mgr.RemoteName$" asks");
    }
    else if (parts[2] == "LOADSTOP")
    {
        // (their go may be on its way already: then both load)
        if (n >= 4 && parts[3] == Mgr.MapName() && VoteOpen(PeerVoteAt))
        {
            PeerVoteAt = 0;
            Mgr.ShowMsg(MsgLoadEnded);
        }
    }
    else if (parts[2] == "LOADFORCE")
    {
        // only from the host, and only while the host's vote is open here
        if (n >= 4 && !Mgr.bIsHost && parts[3] == Mgr.MapName() && VoteOpen(PeerVoteAt))
            bForced = true;
    }
    else if (parts[2] == "LOADGO")
    {
        // only as the answer to our own vote (they load already, also if it
        // ended while the go was on its way)
        if (n >= 4 && parts[3] == Mgr.MapName()
            && (VoteOpen(MyVoteAt) || (EndedAt != 0 && !Mgr.WallPassed(EndedAt, GO_GRACE))))
        {
            bAgreed = true;
            bGo = true;
        }
    }
    else
        return false;
    return true;
}

function Forced()
{
    LastForce = Mgr.WallSeconds();
    default.LastForce = LastForce;
    SaveConfig();
}

function Load()
{
    MyVoteAt = 0;
    PeerVoteAt = 0;
    if (Mgr.Player == None)
        return;
    // (so soon after a load the engine takes no other)
    if (Mgr.bIsHost && Mgr.JustReady())
    {
        bGo = true;
        return;
    }
    Mgr.LogMsg("load vote: both agree, loading the last save");
    Mgr.ShowMsg(MsgLoadGo);
    // the guest's game loads with the host's go (CoopExtSession)
    if (Mgr.bIsHost)
        Mgr.Player.ConsoleCommand("LoadGame 0");
}
