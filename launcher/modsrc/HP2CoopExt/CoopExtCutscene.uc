//================================================================================
// CoopExtCutscene - cutscenes in co-op. A cutscene started in one game
// starts in the other too; a cutscene triggered while the partner is away
// is held, the triggering player waits (frozen) until the partner walks in.
// Also: waking up in cutscenes while unconscious, and "both unconscious"
// (the last save is loaded, as in the solo game). The figures' states stay
// in HGame (CoopHarry); HGame.CoopCutScene asks HoldCutscene.
//================================================================================

class CoopExtCutscene extends Object;

var CoopManager Mgr;
// Cutscene sync: cutscenes seen playing here (announced once per run).
var CutScene CutSeen[64];
var byte CutWasPlaying[64];
var int CutSeenCount;
var float CutPollAt;
var string QueuedPeerCut;     // partner's cutscene, waits for ours to end
var float QueuedPeerCutAt;
var CutScene DeferredCut;     // our held cutscene, plays after the partner's
// Waiting for the partner before a cutscene (see HoldCutscene).
const CUT_NEAR = 100.0;      // right beside, in sight (PartnerNear)
var CutScene PendingCut;      // held here, we wait (frozen)
var float PendingCutSentAt;
var bool bCutPlayNow;         // play without holding
var string PartnerWaitCut;    // the partner waits for us at this cutscene
var float PartnerWaitAt;
var string CutWaitSelfText, CutWaitPartnerText;
var float CutWakeSentAt;
var float CutWakeAt;          // partner's cutscene started while we are down
var float RestartAt;          // both unconscious: restart the level at this time
var string MsgBothDown;

function Init(CoopManager m)
{
    Mgr = m;
    CutWaitSelfText = Mgr.Text("CutWaitSelfText");
    CutWaitPartnerText = Mgr.Text("CutWaitPartnerText");
    MsgBothDown = Mgr.Text("MsgBothDown");
    LevelReset();
}

// New level or loaded save; also clears every actor reference.
function LevelReset()
{
    local int i;

    for (i = 0; i < CutSeenCount; i++)
        CutSeen[i] = None;
    CutSeenCount = 0;
    RestartAt = 0;
    CutWakeAt = 0;
    PendingCut = None;
    DeferredCut = None;
    QueuedPeerCut = "";
    PartnerWaitCut = "";
    PartnerWaitAt = -100;
    bCutPlayNow = false;
}

function Tick(float dt)
{
    WaitTick();
    SyncTick();
}

// CUTSTART / CUTWAIT / CUTWAKE from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "CUTSTART")
    {
        if (n >= 5 && parts[3] == Mgr.MapName())
            PlayPeerCutscene(parts[4]);
    }
    else if (parts[2] == "CUTWAIT")
    {
        if (n >= 5 && parts[3] == Mgr.MapName() && class'CoopManager'.static.SafeMapName(parts[4]))
        {
            PartnerWaitCut = parts[4];
            PartnerWaitAt = Mgr.Level.TimeSeconds;
        }
    }
    else if (parts[2] == "CUTWAKE")
    {
        // The partner's cutscene started while we are unconscious. Our own
        // copy of the cutscene (CUTSTART) normally starts too and wakes us
        // inside it (ReviveTick); only if it does not, get up beside the
        // partner.
        if (Mgr.bDowned && CutWakeAt == 0)
            CutWakeAt = Mgr.Level.TimeSeconds;
    }
    else
        return false;
    return true;
}

// Cutscene sync: a cutscene started in one game starts in the other too
// (mid-level cutscenes are triggered only where a player touches them).
// Only a name goes over the wire; the receiver plays a CutScene actor of
// its own current map with that name, through the game's own Play(), which
// refuses disabled cutscenes and play-once cutscenes already played.

function SyncTick()
{
    local CutScene c;
    local int i;

    if (Mgr.Level.TimeSeconds < CutPollAt)
        return;
    CutPollAt = Mgr.Level.TimeSeconds + 0.1;
    // our held cutscene that the partner's cutscene interrupted
    if (DeferredCut != None && QueuedPeerCut == "" && !AnyCutscenePlaying())
    {
        c = DeferredCut;
        DeferredCut = None;
        if (!c.bPlaying && !(c.bPlayOnce && c.nPlayedCount > 0))
            PlayCutNow(c);
    }
    // a partner's cutscene that arrived while one of ours was playing
    if (QueuedPeerCut != "")
    {
        if (Mgr.Level.TimeSeconds - QueuedPeerCutAt > 60.0)
            QueuedPeerCut = "";
        else if (!AnyCutscenePlaying())
            PlayPeerCutscene(QueuedPeerCut);
    }
    foreach Mgr.AllActors(class'CutScene', c)
    {
        for (i = 0; i < CutSeenCount; i++)
            if (CutSeen[i] == c)
                break;
        if (i == CutSeenCount)
        {
            if (CutSeenCount >= 64)
                continue;
            CutSeen[i] = c;
            CutWasPlaying[i] = 0;
            CutSeenCount++;
        }
        if (c.bPlaying && CutWasPlaying[i] == 0 && Mgr.bConnected)
        {
            Mgr.SendPeer("CUTSTART|"$Mgr.MapName()$"|"$string(c.Name));
            Mgr.LogMsg("cutscene "$string(c.Name)$" started: told "$Mgr.RemoteName);
        }
        CutWasPlaying[i] = byte(c.bPlaying);
    }
}

function bool AnyCutscenePlaying()
{
    local CutScene c;

    if (Mgr.InCutscene())
        return true;
    foreach Mgr.AllActors(class'CutScene', c)
        if (c.bPlaying)
            return true;
    return false;
}

function PlayCutNow(CutScene c)
{
    bCutPlayNow = true;
    c.Play();
    bCutPlayNow = false;
}

// Called by every cutscene before it plays. True: held (we wait for the
// partner to walk into the same trigger). Played at once: solo, level
// start, partner away from the map or unconscious (the cutscene wakes
// them), partner right beside us (cutscenes started by events, not by a
// trigger the partner can reach), the partner already waits (they walked
// in first), or a cutscene the partner started.
function bool HoldCutscene(CutScene c)
{
    if (bCutPlayNow || c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
        return false;
    if (!Mgr.bConnected || Mgr.Link == None || Mgr.Player == None || Mgr.Puppet == None || Mgr.Puppet.bHidden
        || Mgr.RemoteMap != Mgr.MapName() || Mgr.bRemoteDowned || Mgr.bDowned)
        return false;
    if (c.bLevelLoadStarts || Mgr.Level.TimeSeconds < Mgr.JustTraveledUntil)
        return false;
    if (PartnerNear())
        return false;
    // the partner already waits at another cutscene: no waiting for each
    // other; ours plays now and brings the partner in
    if (PendingCut == None && PartnerWaiting())
        return false;
    if (PendingCut == None)
    {
        PendingCut = c;
        PendingCutSentAt = 0;
        Mgr.Player.CoopFreeze(true);
        Mgr.LogMsg("cutscene "$string(c.Name)$": waiting for "$Mgr.RemoteName);
    }
    return true;
}

function WaitTick()
{
    local CutScene c;

    if (PendingCut == None)
        return;
    c = PendingCut;
    if (c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
    {
        // started meanwhile (the partner triggered it too)
        PendingCut = None;
        Mgr.Player.CoopFreeze(false);
        return;
    }
    if (!Mgr.bConnected || Mgr.Link == None || Mgr.Puppet == None || Mgr.Puppet.bHidden || Mgr.RemoteMap != Mgr.MapName()
        || Mgr.bRemoteDowned || PartnerNear()
        || (PartnerWaiting() && PartnerWaitCut ~= string(c.Name))   // the partner walked into it too
        || (Mgr.bIsHost && PartnerWaiting()))   // held at different ones: the host's plays first
    {
        PendingCut = None;
        Mgr.Player.CoopFreeze(false);
        Mgr.LogMsg("cutscene "$string(c.Name)$": partner is here, playing");
        PlayCutNow(c);
        return;
    }
    if (Mgr.Level.TimeSeconds - PendingCutSentAt > 1.0)
    {
        PendingCutSentAt = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("CUTWAIT|"$Mgr.MapName()$"|"$string(c.Name));
    }
}

// Partner close and not behind a wall or door.
function bool PartnerNear()
{
    return Mgr.Puppet != None && Mgr.Player != None
        && VSize(Mgr.Puppet.Location - Mgr.Player.Location) < CUT_NEAR
        && Mgr.FastTrace(Mgr.Puppet.Location, Mgr.Player.Location);
}

function bool PartnerWaiting()
{
    return PartnerWaitCut != "" && Mgr.Level.TimeSeconds - PartnerWaitAt < 2.5;
}

function PlayPeerCutscene(string cutName)
{
    local CutScene c;

    if (!class'CoopManager'.static.SafeMapName(cutName))
        return;
    // Two cutscenes at once fight over the camera (black screen): ours
    // ends first, then the partner's plays.
    if (AnyCutscenePlaying())
    {
        if (QueuedPeerCut != cutName)
        {
            QueuedPeerCut = cutName;
            QueuedPeerCutAt = Mgr.Level.TimeSeconds;
        }
        return;
    }
    QueuedPeerCut = "";
    foreach Mgr.AllActors(class'CutScene', c)
    {
        if (string(c.Name) ~= cutName)
        {
            if (c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
                return;
            Mgr.LogMsg("playing "$Mgr.RemoteName$"'s cutscene "$cutName);
            // the cutscene expects to start where the partner triggered it
            if (Mgr.Player != None && Mgr.Puppet != None && !Mgr.Puppet.bHidden && Mgr.RemoteMap == Mgr.MapName() && !PartnerNear())
            {
                if (!Mgr.Player.SetLocation(Mgr.SpotBeside(Mgr.RLoc, Mgr.RRot)))
                    Mgr.Player.SetLocation(Mgr.RLoc);
                Mgr.Player.Velocity = vect(0,0,0);
            }
            if (PendingCut != None)
            {
                if (PendingCut != c)
                    DeferredCut = PendingCut;
                PendingCut = None;
                Mgr.Player.CoopFreeze(false);
            }
            PlayCutNow(c);
            MarkCutAnnounced(c);
            return;
        }
    }
}

// A cutscene the partner started is not announced back (no ping-pong for
// cutscenes that may play more than once).
function MarkCutAnnounced(CutScene c)
{
    local int i;

    for (i = 0; i < CutSeenCount; i++)
        if (CutSeen[i] == c)
        {
            CutWasPlaying[i] = 1;
            return;
        }
    if (CutSeenCount < 64)
    {
        CutSeen[CutSeenCount] = c;
        CutWasPlaying[CutSeenCount] = 1;
        CutSeenCount++;
    }
}

// A cutscene is about to take our figure while we are unconscious.
function WakeForCapture()
{
    if (!Mgr.bDowned || RestartAt != 0 || Mgr.Player == None)
        return;
    Mgr.bDowned = false;
    CutWakeAt = 0;
    Mgr.Player.CoopWakeForCutscene(Mgr.CutsceneWakeHealth());
    Mgr.LogMsg("woke up for the cutscene (health "$Mgr.MyHudHealth(false)$"/"$Mgr.MyHudHealth(true)$")");
}

// Waking in cutscenes and "both unconscious". True while we are down
// (the reviving of the partner waits then).
function bool DownedTick(float dt)
{
    // A cutscene runs only in the game of who triggered it: tell an
    // unconscious partner, who then gets up beside us (CUTWAKE).
    if (Mgr.bRemoteDowned && Mgr.InCutscene() && Mgr.Level.TimeSeconds - CutWakeSentAt > 0.5)
    {
        CutWakeSentAt = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("CUTWAKE");
    }
    // A cutscene always wakes you up, inside the cutscene (the cutscene
    // keeps control of the figure; no teleport, no state change).
    if (Mgr.bDowned && Mgr.InCutscene())
        WakeForCapture();
    // The partner's cutscene did not start here: get up beside the partner.
    // (not while a cutscene plays here: it wakes us when it takes the figure)
    if (Mgr.bDowned && CutWakeAt > 0 && Mgr.Level.TimeSeconds - CutWakeAt > 1.5 && QueuedPeerCut == "" && !AnyCutscenePlaying() && Mgr.Player != None && RestartAt == 0)
    {
        Mgr.bDowned = false;
        CutWakeAt = 0;
        if (Mgr.RemoteMap == Mgr.MapName() && !Mgr.Player.SetLocation(Mgr.SpotBeside(Mgr.RLoc, Mgr.RRot)))
            Mgr.Player.SetLocation(Mgr.RLoc);
        Mgr.Player.CoopRevive(Mgr.CutsceneWakeHealth());
        Mgr.LogMsg("woke up for "$Mgr.RemoteName$"'s cutscene (health "$Mgr.MyHudHealth(false)$"/"$Mgr.MyHudHealth(true)$")");
    }
    if (!Mgr.bDowned)
        CutWakeAt = 0;
    if (Mgr.bDowned)
    {
        // Both unconscious, or the partner is gone: as in the solo game,
        // the last save is loaded (both games have the same one).
        if (RestartAt == 0 && (Mgr.bRemoteDowned || !Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName()))
        {
            RestartAt = Mgr.Level.TimeSeconds + 2.5;
            Mgr.ShowMsg(MsgBothDown);
        }
        if (RestartAt > 0 && Mgr.Level.TimeSeconds >= RestartAt && Mgr.Player != None)
        {
            RestartAt = -1;
            Mgr.LogMsg("both unconscious: loading the last save");
            Mgr.Player.CoopSoloDeath(true);
        }
        return true;
    }
    return false;
}
