//================================================================================
// CoopExtCutscene - cutscenes in co-op. A cutscene started in one game
// starts in the other too; a cutscene triggered while the partner is away
// is held, the triggering player waits (frozen) until the partner walks in.
// Every cutscene starts in both games at once (a "ready / go" handshake,
// see StartBarrier), also each one of a chain of cutscenes.
// Also: waking up in cutscenes while unconscious, and "both unconscious"
// (the last save is loaded, as in the solo game). The figures' states stay
// in HGame (CoopHarry); HGame.CoopCutScene asks HoldCutscene.
//================================================================================

class CoopExtCutscene extends Object;

var CoopManager Mgr;
var CoopKeep Kept;
// Cutscene sync: cutscenes seen playing here (announced once per run).
var byte CutWasPlaying[64];
var int CutSeenCount;
var float CutPollAt;
var config int PeerLoadAt;    // wall clock and number of the partner's lost flights lately (kept across the load)
var config int PeerLoads;
const PEER_LOAD_BURST = 3;    // so many in a row, then one in PEER_LOAD_EVERY
const PEER_LOAD_EVERY = 30;
const PEER_LOAD_REST = 120;   // quiet for so long: a burst again
var string QueuedPeerCut;     // partner's cutscene, waits for ours to end
var float QueuedPeerCutAt;
// Waiting for the partner before a cutscene (see HoldCutscene).
const CUT_NEAR = 100.0;      // right beside, in sight (PartnerNear)
var bool bHeldPending, bHeldBarrier;   // set with PendingCut / BarrierCut: the cutscene may vanish
var float PendingCutSentAt;
var float PendingCutSince;
const PENDING_MAX = 20.0;     // partner did not come: start anyway, they are put beside us
var bool bCutPlayNow;         // play without holding
var string PartnerWaitCut;    // the partner waits for us at this cutscene
var float PartnerWaitAt;
var string CutWaitSelfText, CutWaitPartnerText;
var float CutWakeSentAt;
var float CutWakeAt;          // partner's cutscene started while we are down
var float RestartAt;          // both unconscious: restart the level at this time
var string MsgBothDown;
var string CutAloneText, CutSeenText;
// Starting together: our cutscene waits here until the partner is ready
// at the same one; the host gives the go.
const BARRIER_WAIT = 10.0;    // no answer: play alone
const BARRIER_WAIT_LOAD = 25.0; // right after a level change (partner loading)
const BARRIER_WAIT_MAX = 60.0;  // partner busy with another cutscene
const BARRIER_WAIT_LESSON = 300.0; // partner still in a spell lesson
const RECONNECT_WAIT = 20.0;  // after the travel guard: partner reconnecting
var float BarrierSince, BarrierSentAt, BarrierLimit, BarrierGoAt;
var string PeerReadyCut;      // the partner is ready at this cutscene
var float PeerReadyAt;
var float GoSentAt, BusySentAt;
var bool bAloneSeen;          // ... because the partner saw it already
var float BehindAt;           // the partner is behind us, not in our cutscene
var string GoCut;             // the cutscene our last go was for
var byte SoftWas[64];         // 1 soft, 2 not
var int SoftCount;

function Init(CoopManager m)
{
    Mgr = m;
    CutWaitSelfText = Mgr.Text("CutWaitSelfText");
    CutWaitPartnerText = Mgr.Text("CutWaitPartnerText");
    MsgBothDown = Mgr.Text("MsgBothDown");
    CutAloneText = Mgr.Text("CutAloneText");
    CutSeenText = Mgr.Text("CutSeenText");
    LevelReset();
}

// New level or loaded save; also clears every actor reference.
function LevelReset()
{
    local int i;

    for (i = 0; i < CutSeenCount; i++)
        Kept.CutSeen[i] = None;
    CutSeenCount = 0;
    for (i = 0; i < SoftCount; i++)
        Kept.SoftSeen[i] = None;
    SoftCount = 0;
    RestartAt = 0;
    CutWakeAt = 0;
    Kept.PendingCut = None;
    Kept.AloneCut = None;
    BehindAt = -100;
    GoCut = "";
    if (Kept.BarrierCut != None && Mgr.Player != None)
        Mgr.Player.CoopFreeze(false);
    Kept.BarrierCut = None;
    BarrierGoAt = 0;
    PeerReadyCut = "";
    Kept.DeferredCut = None;
    QueuedPeerCut = "";
    PartnerWaitCut = "";
    PartnerWaitAt = -100;
    bCutPlayNow = false;
}

function Tick(float dt)
{
    WaitTick();
    BarrierTick();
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
    else if (parts[2] == "CUTREADY")
    {
        if (n >= 5 && class'CoopManager'.static.SafeMapName(parts[4]))
            PeerReady(parts[3], parts[4]);
    }
    else if (parts[2] == "CUTGO")
    {
        if (n >= 5 && parts[3] == Mgr.MapName() && class'CoopManager'.static.SafeMapName(parts[4]))
            PeerGo(parts[4], n >= 6 && parts[5] == "late");
    }
    else if (parts[2] == "CUTNO" || parts[2] == "CUTBUSY" || parts[2] == "CUTDONE")
    {
        if (n >= 5 && Kept.BarrierCut != None && parts[3] == Mgr.MapName() && parts[4] ~= string(Kept.BarrierCut.Name))
        {
            if (parts[2] == "CUTDONE")
            {
                // the partner saw it already (we are behind them)
                BarrierCut_PlayAlone("partner saw it already");
                bAloneSeen = true;
            }
            else if (parts[2] == "CUTNO")
                BarrierCut_PlayAlone("partner cannot play it");
            else if (n >= 6 && parts[5] == "lesson")  // still learning a spell: wait for them
                BarrierLimit = FMin(FMax(BarrierLimit, Mgr.Level.TimeSeconds - BarrierSince + 5.0), BARRIER_WAIT_LESSON);
            else    // still in another cutscene: keep waiting (up to a limit)
                BarrierLimit = FMin(BarrierLimit + 1.0, BARRIER_WAIT_MAX);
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
    if (Kept.DeferredCut != None && QueuedPeerCut == "" && Kept.BarrierCut == None && Kept.PendingCut == None && !AnyCutscenePlaying())
    {
        c = Kept.DeferredCut;
        Kept.DeferredCut = None;
        // One a player walked into while the partner's played is not
        // played afterwards: the partner's may have moved the story on
        // (Willow: Ron's call for help after he was freed, both stuck).
        // Walking into it again plays it, if it still can.
        if (c.bBumpStarts)
            Mgr.LogMsg("cutscene "$string(c.Name)$": not played afterwards (touched while another played)");
        else if (!c.bPlaying && !(c.bPlayOnce && c.nPlayedCount > 0))
            PlayCutNow(c);
    }
    // a partner's cutscene that arrived while one of ours was playing
    if (QueuedPeerCut != "")
    {
        if (InLesson())
            QueuedPeerCutAt = Mgr.Level.TimeSeconds;   // after our lesson
        else if (Mgr.Level.TimeSeconds - QueuedPeerCutAt > 60.0)
            QueuedPeerCut = "";
        else if (!AnyCutscenePlaying())
            PlayPeerCutscene(QueuedPeerCut);
    }
    foreach Mgr.AllActors(class'CutScene', c)
    {
        for (i = 0; i < CutSeenCount; i++)
            if (Kept.CutSeen[i] == c)
                break;
        if (i == CutSeenCount)
        {
            if (CutSeenCount >= 64)
                continue;
            Kept.CutSeen[i] = c;
            CutWasPlaying[i] = 0;
            CutSeenCount++;
        }
        if (c.bPlaying && CutWasPlaying[i] == 0 && Mgr.bConnected && !OwnOutcome(c))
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

// Called by every cutscene before it plays. True: held. Not held: solo,
// partner gone, or the go of our own handshake (bCutPlayNow).
// Partner away from a trigger cutscene: we wait (frozen) until they walk in
// (PendingCut, WaitTick); then, and for every other cutscene (level start,
// events, chains), both games get ready at it and start it together
// (StartBarrier).
function bool HoldCutscene(CutScene c)
{
    local bool bLoading;

    if (bCutPlayNow || c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0) || OwnOutcome(c))
        return false;
    // the game is lost here (the flying car hit): nobody waits, the partner's
    // game shows it at once and loads the same save
    if (LoadsSave(c))
        return false;
    // a short camera cut (a door opens): nobody waits, the partner's game
    // plays it at the same moment (SyncTick, PlayPeerCutscene)
    if (QuickCut(c))
        return false;
    // a talk on the side (Ron says something and runs off; the player
    // keeps walking): nobody waits or is held, both games play it at once
    if (SoftCut(c))
        return false;
    // a new co-op game: hold it until the partner has joined; after a
    // level change until the partner's game has connected again
    if ((FirstJoinPending() || PartnerReconnecting()) && Mgr.Player != None)
    {
        if (Kept.BarrierCut == None)
            StartBarrier(c, true);
        else if (c != Kept.BarrierCut)
            Kept.DeferredCut = c;
        return true;
    }
    if (!Mgr.bConnected || Mgr.Link == None || Mgr.Player == None)
        return false;
    bLoading = c.bLevelLoadStarts || Mgr.Level.TimeSeconds < Mgr.JustTraveledUntil;
    // the partner is in another level (and not just loading into ours)
    if (!bLoading && Mgr.RemoteMap != Mgr.MapName())
        return false;
    if (c == Kept.BarrierCut || c == Kept.PendingCut)
        return true;
    if (Kept.BarrierCut != None)
    {
        // busy with another one: this one follows
        Kept.DeferredCut = c;
        return true;
    }
    if (!bLoading && Mgr.Puppet != None && !Mgr.Puppet.bHidden && !Mgr.bRemoteDowned && !Mgr.bDowned
        && !PartnerNear() && !(Kept.PendingCut == None && PartnerWaiting()))
    {
        if (Kept.PendingCut == None)
        {
            Kept.PendingCut = c;
            PendingCutSentAt = 0;
            PendingCutSince = Mgr.Level.TimeSeconds;
            Mgr.Player.CoopFreeze(true);
            Mgr.LogMsg("cutscene "$string(c.Name)$": waiting for "$Mgr.RemoteName);
        }
        return true;
    }
    StartBarrier(c, bLoading);
    return true;
}

// Get ready at c: hold it, freeze, tell the partner (repeated until the
// go, see BarrierTick).
function StartBarrier(CutScene c, optional bool bLoading)
{
    Kept.BarrierCut = c;
    BarrierSince = Mgr.Level.TimeSeconds;
    BarrierSentAt = -100;
    BarrierGoAt = 0;
    if (bLoading)
        BarrierLimit = BARRIER_WAIT_LOAD;
    else
        BarrierLimit = BARRIER_WAIT;
    // (an unconscious figure stays lying; the cutscene wakes it)
    if (Mgr.Player != None && !Mgr.bDowned)
        Mgr.Player.CoopFreeze(true);
    Mgr.LogMsg("cutscene "$string(c.Name)$": ready, waiting for "$Mgr.RemoteName);
}

// The partner is ready at cutName (map: theirs).
function PeerReady(string map, string cutName)
{
    local CutScene c;

    // another level: we are still loading into theirs, or they into ours
    // (their handshake waits; ours starts when we arrive)
    if (map != Mgr.MapName())
        return;
    c = FindCut(cutName);
    if (c == None || OwnOutcome(c))
    {
        Mgr.SendPeer("CUTNO|"$map$"|"$cutName);
        return;
    }
    PeerReadyCut = cutName;
    PeerReadyAt = Mgr.Level.TimeSeconds;
    // It plays here already: our go got lost, or the partner arrived
    // while it plays (back from a save, a level behind). Late: they watch
    // it from the start, and both of us skip without a vote.
    if (Mgr.bIsHost && c.bPlaying && Mgr.Level.TimeSeconds - GoSentAt > 0.5)
    {
        if (Kept.AloneCut == c || !(GoCut ~= cutName) || Mgr.Level.TimeSeconds - GoSentAt > 2.0)
        {
            Kept.AloneCut = c;
            bAloneSeen = false;
            Mgr.SendPeer("CUTGO|"$Mgr.MapName()$"|"$cutName$"|late");
        }
        else
            Mgr.SendPeer("CUTGO|"$Mgr.MapName()$"|"$cutName);
        GoSentAt = Mgr.Level.TimeSeconds;
        GoCut = cutName;
        return;
    }
    if (c.bPlaying)
        return;
    if (c.nPlayedCount > 0 && Kept.BarrierCut != c && Kept.PendingCut != c)
    {
        // seen here already (the partner is behind, e.g. back from a save)
        Mgr.SendPeer("CUTDONE|"$map$"|"$cutName);
        PeerReadyCut = "";
        BehindAt = Mgr.Level.TimeSeconds;
        return;
    }
    JoinPeerCut(c);
}

// Get ready at the partner's cutscene (now, or once ours has ended).
function JoinPeerCut(CutScene c)
{
    if (Kept.BarrierCut == c)
        return;
    if (Kept.BarrierCut != None)
    {
        // ready at different ones: the host's goes first
        if (Mgr.bIsHost)
            return;
        Kept.DeferredCut = Kept.BarrierCut;
        Kept.BarrierCut = None;
    }
    if (AnyCutscenePlaying() || InLesson())
    {
        // still in another cutscene or a spell lesson here: tell the
        // partner to keep waiting (a lesson ends with this very cutscene)
        if (Mgr.Level.TimeSeconds - BusySentAt > 0.5)
        {
            BusySentAt = Mgr.Level.TimeSeconds;
            BehindAt = BusySentAt;   // they do not watch ours
            if (InLesson())
                Mgr.SendPeer("CUTBUSY|"$Mgr.MapName()$"|"$string(c.Name)$"|lesson");
            else
                Mgr.SendPeer("CUTBUSY|"$Mgr.MapName()$"|"$string(c.Name));
        }
        return;
    }
    if (Kept.PendingCut != None)
    {
        if (Kept.PendingCut != c)
            Kept.DeferredCut = Kept.PendingCut;
        Kept.PendingCut = None;
    }
    // the cutscene expects to start where the partner triggered it
    if (Mgr.Player != None && Mgr.Puppet != None && !Mgr.Puppet.bHidden && Mgr.RemoteMap == Mgr.MapName() && !PartnerNear())
    {
        if (!Mgr.Player.SetLocation(Mgr.SpotBeside(Mgr.RLoc, Mgr.RRot)))
            Mgr.Player.SetLocation(Mgr.RLoc);
        Mgr.Player.Velocity = vect(0,0,0);
    }
    StartBarrier(c);
}

// The host's go.
function PeerGo(string cutName, bool bLate)
{
    local CutScene c;

    c = FindCut(cutName);
    if (c == None || c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
        return;
    if (Kept.BarrierCut != None && Kept.BarrierCut != c)
        Kept.DeferredCut = Kept.BarrierCut;
    Kept.BarrierCut = c;
    if (bLate)
    {
        // the partner is in the middle of it: we watch it from the start
        BarrierPlay("late, from the start");
        Kept.AloneCut = c;
        bAloneSeen = true;
    }
    else
        BarrierPlay("go from "$Mgr.RemoteName);
}

function BarrierTick()
{
    local CutScene c;

    if (Kept.BarrierCut != None)
        bHeldBarrier = true;
    else if (bHeldBarrier && Kept.PendingCut == None && Mgr.Player != None && !AnyCutscenePlaying())
    {
        bHeldBarrier = false;
        Mgr.Player.CoopFreeze(false);
    }
    // the partner is ready somewhere we are not (we were busy): join now
    if (Kept.BarrierCut == None)
    {
        if (PeerReadyCut != "" && Mgr.Level.TimeSeconds - PeerReadyAt < 1.5 && !AnyCutscenePlaying() && !InLesson())
        {
            c = FindCut(PeerReadyCut);
            if (c != None && !c.bPlaying && !(c.bPlayOnce && c.nPlayedCount > 0))
                JoinPeerCut(c);
        }
        return;
    }
    c = Kept.BarrierCut;
    if (c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
    {
        // started meanwhile (by the game itself)
        Kept.BarrierCut = None;
        if (Mgr.Player != None)
            Mgr.Player.CoopFreeze(false);
        return;
    }
    if (!Mgr.bConnected || Mgr.Link == None)
    {
        if (!FirstJoinPending() && !PartnerReconnecting())
            BarrierCut_PlayAlone("partner gone");
        return;
    }
    if (BarrierGoAt > 0)
    {
        if (Mgr.Level.TimeSeconds >= BarrierGoAt)
            BarrierPlay("together");
        return;
    }
    if (Mgr.Level.TimeSeconds - BarrierSentAt > 0.5)
    {
        BarrierSentAt = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("CUTREADY|"$Mgr.MapName()$"|"$string(c.Name));
    }
    // both ready: the host gives the go and starts half a ping later, when
    // the go arrives in the partner's game
    if (Mgr.bIsHost && PeerReadyCut ~= string(c.Name) && Mgr.Level.TimeSeconds - PeerReadyAt < 1.5)
    {
        GoSentAt = Mgr.Level.TimeSeconds;
        GoCut = string(c.Name);
        Mgr.SendPeer("CUTGO|"$Mgr.MapName()$"|"$string(c.Name));
        BarrierGoAt = Mgr.Level.TimeSeconds + FClamp(Mgr.EstPingMs / 2000.0, 0.0, 0.5);
        if (BarrierGoAt <= Mgr.Level.TimeSeconds)
            BarrierPlay("together");
        return;
    }
    if (Mgr.Level.TimeSeconds - BarrierSince > BarrierLimit)
        BarrierCut_PlayAlone("no answer from "$Mgr.RemoteName);
}

function BarrierPlay(string why)
{
    local CutScene c;

    c = Kept.BarrierCut;
    Kept.BarrierCut = None;
    BarrierGoAt = 0;
    PeerReadyCut = "";
    if (c == None)
        return;
    if (Mgr.Player != None)
        Mgr.Player.CoopFreeze(false);
    Mgr.LogMsg("cutscene "$string(c.Name)$": playing ("$why$")");
    MarkCutAnnounced(c);
    PlayCutNow(c);
}

// Without the partner (it is still announced, see SyncTick: the partner
// plays it when it can).
function BarrierCut_PlayAlone(string why)
{
    local CutScene c;

    c = Kept.BarrierCut;
    Kept.BarrierCut = None;
    BarrierGoAt = 0;
    if (c == None)
        return;
    if (Mgr.Player != None)
        Mgr.Player.CoopFreeze(false);
    Mgr.LogMsg("cutscene "$string(c.Name)$": playing alone ("$why$")");
    Kept.AloneCut = c;
    bAloneSeen = false;
    PlayCutNow(c);
}

// The end of a duel, a Quidditch match or a challenge shows this game's
// own result (won, lost, score). The partner's game may have another
// result, so it is not held, not announced and not played from the
// partner: the partner's game, waiting for its own match or duel to end,
// would stop for good. Both end with a level change, the guest follows.
// Also the trench run of the final Quidditch match: only the player's game
// goes there, the watching partner sees it through the player's camera.
function bool OwnOutcome(CutScene c)
{
    local string f;

    f = c.FileName;
    return f ~= "120000Duel01HarryWins" || f ~= "120000Duel01HarryLoses"
        || f ~= "07070DuelSnake"
        || f ~= "00308QuidditchWIN" || f ~= "00308QuidditchLOSS_Seeker"
        || f ~= "00308Quidditch_HarryDie" || f ~= "00308Quidditch_EnterTrenchRun"
        || f ~= "00308Quidditch_LeaveTrenchRun";
}

// We watch this cutscene without the partner: skipping needs no vote.
// Also when the partner already waits for us at another cutscene (we are
// behind them): they do not watch this one and cannot vote.
function bool PlayingAlone()
{
    local CutScene c;

    if (Kept.AloneCut != None && Kept.AloneCut.bPlaying)
        return true;
    foreach Mgr.AllActors(class'CutScene', c)
        if (c.bPlaying && OwnOutcome(c))
            return true;
    return PartnerAhead() || PartnerBehind();
}

// The partner already waits for us at a later cutscene.
function bool PartnerAhead()
{
    local CutScene c;

    if (!PartnerWaiting())
        return false;
    foreach Mgr.AllActors(class'CutScene', c)
        if (c.bPlaying && !(string(c.Name) ~= PartnerWaitCut))
            return true;
    return false;
}

// The partner is behind us (another level, or at a cutscene we have
// passed) and does not watch the one playing here.
function bool PartnerBehind()
{
    if (!Mgr.bConnected || !AnyCutscenePlaying())
        return false;
    return Mgr.Level.TimeSeconds - BehindAt < 2.5
        || (Mgr.RemoteMap != "" && Mgr.RemoteMap != Mgr.MapName());
}

function bool FirstJoinPending()
{
    return CoopExtMain(Mgr.Ext) != None && CoopExtMain(Mgr.Ext).Rejoin != None
        && CoopExtMain(Mgr.Ext).Rejoin.AwaitingFirstJoin();
}

// After a level change the partner's game connects again (a few seconds
// after ours has loaded): hold the level's first cutscenes until then.
function bool PartnerReconnecting()
{
    local CoopExtRejoin r;

    if (Mgr.bConnected || !Mgr.bSessionActive || CoopExtMain(Mgr.Ext) == None)
        return false;
    r = CoopExtMain(Mgr.Ext).Rejoin;
    return r != None && r.default.bWasConnected && !r.default.bLeft && !r.default.bAlone
        && Mgr.Level.TimeSeconds < Mgr.JustTraveledUntil + RECONNECT_WAIT;
}

// A cutscene that ends with loading the last save (the flying car was hit
// by the plane, struck by lightning or seen).
function bool LoadsSave(CutScene c)
{
    local int i;

    if (c == None)
        return false;
    for (i = 0; i < ArrayCount(c.aThreadScripts); i++)
        if (InStr(Caps(c.aThreadScripts[i]), "EXEC LOADGAME") >= 0)
            return true;
    return false;
}

// We are learning a spell (the arrow game). The partner's cutscene waits:
// it would end our lesson before the spell is in our book.
function bool InLesson()
{
    local SpellLessonTrigger s;

    foreach Mgr.AllActors(class'SpellLessonTrigger', s)
        if (!s.IsInState('Idle'))
            return true;
    return false;
}

// A short camera cut without story: no dialogue file, no line spoken, no
// save, no objective, Harry not walked anywhere (a door opens, a platform
// lowers). Such a cut does not hold anybody; both games play it at once.
function bool QuickCut(CutScene c)
{
    local int i;

    if (c.FileName != "" || c.bLevelLoadStarts)
        return false;
    for (i = 0; i < ArrayCount(c.aThreadScripts); i++)
        if (c.aThreadScripts[i] != "" && StoryScript(c.aThreadScripts[i]))
            return false;
    return true;
}

// A cutscene on the side: it takes neither Harry nor the camera (no line
// commands Harry or the camera) and does not save. The player keeps
// playing while it runs, so nobody needs to wait for the partner.
function bool SoftCut(CutScene c)
{
    local int i, t, l;
    local string s;
    local bool bHard;

    for (i = 0; i < SoftCount; i++)
        if (Kept.SoftSeen[i] == c)
            return SoftWas[i] == 1;
    if (c.UncompiledFileName != "")
        bHard = true;
    else if (c.FileName != "")
    {
        for (t = 0; t < ArrayCount(c.aThreadScripts) && !bHard; t++)
            for (l = 0; l < 2000; l++)
            {
                s = Localize("thread_"$t, "line_"$l, "Cutscenes\\"$c.FileName);
                if (InStr(s, "<?") >= 0)
                    break;
                if (TakesPlayer(s))
                {
                    bHard = true;
                    break;
                }
            }
    }
    else
        for (t = 0; t < ArrayCount(c.aThreadScripts) && !bHard; t++)
            bHard = c.aThreadScripts[t] != "" && TakesPlayer(c.aThreadScripts[t]);
    if (SoftCount < ArrayCount(Kept.SoftSeen))
    {
        Kept.SoftSeen[SoftCount] = c;
        SoftWas[SoftCount] = 1 + byte(bHard);
        SoftCount++;
    }
    return !bHard;
}

// Some line of s takes Harry or the camera, or saves.
function bool TakesPlayer(string s)
{
    local int i;
    local string l, w1, w2;

    s = Caps(s);
    while (s != "")
    {
        i = InStr(s, Chr(10));
        if (i < 0)
        {
            l = s;
            s = "";
        }
        else
        {
            l = Left(s, i);
            s = Mid(s, i + 1);
        }
        l = Trimmed(l);
        if (l == "" || Left(l, 2) == "//")
            continue;
        w1 = Word(l, l);
        w2 = Word(l, l);
        if (w1 == "HARRY" || w1 == "BASECAM" || w1 == "SAVEGAME"
            || (w1 == "CAPTURE" && (w2 == "HARRY" || w2 == "BASECAM")))
            return true;
    }
    return false;
}

function bool StoryScript(string s)
{
    local int i;
    local string l, w1, w2;

    s = Caps(s);
    while (s != "")
    {
        i = InStr(s, Chr(10));
        if (i < 0)
        {
            l = s;
            s = "";
        }
        else
        {
            l = Left(s, i);
            s = Mid(s, i + 1);
        }
        l = Trimmed(l);
        if (l == "" || Left(l, 2) == "//")
            continue;
        w1 = Word(l, l);
        w2 = Word(l, l);
        if (w1 == "SAVEGAME" || w1 == "SETOBJECTIVEID" || w2 == "SAY" || w2 == "TALK")
            return true;
        if (w1 == "HARRY" && (w2 == "WALKTO" || w2 == "RUNTO" || w2 == "MOVETO" || w2 == "TELEPORT"
            || w2 == "SETLOCATION" || w2 == "TURNTO" || w2 == "FLYTO"))
            return true;
    }
    return false;
}

// Spaces, tabs and line ends off both sides.
function string Trimmed(string s)
{
    while (s != "" && (Left(s, 1) == " " || Left(s, 1) == Chr(9) || Left(s, 1) == Chr(13)))
        s = Mid(s, 1);
    while (s != "" && (Right(s, 1) == " " || Right(s, 1) == Chr(9) || Right(s, 1) == Chr(13)))
        s = Left(s, Len(s) - 1);
    return s;
}

// The first word of s; rest gets what follows.
function string Word(string s, out string rest)
{
    local int i;

    s = Trimmed(s);
    i = InStr(s, " ");
    if (InStr(s, Chr(9)) >= 0 && (i < 0 || InStr(s, Chr(9)) < i))
        i = InStr(s, Chr(9));
    if (i < 0)
    {
        rest = "";
        return s;
    }
    rest = Mid(s, i + 1);
    return Left(s, i);
}

// ... and the partner has seen it (or is past it already).
function bool PartnerSawIt()
{
    if (Kept.AloneCut != None && Kept.AloneCut.bPlaying)
        return bAloneSeen;
    return PartnerAhead();
}

function CutScene FindCut(string cutName)
{
    local CutScene c;

    foreach Mgr.AllActors(class'CutScene', c)
        if (string(c.Name) ~= cutName)
            return c;
    return None;
}

function WaitTick()
{
    local CutScene c;

    if (Kept.PendingCut != None)
        bHeldPending = true;
    else if (bHeldPending && Kept.BarrierCut == None)
    {
        bHeldPending = false;
        Mgr.Player.CoopFreeze(false);
    }
    if (Kept.PendingCut == None)
        return;
    c = Kept.PendingCut;
    if (c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0))
    {
        // started meanwhile (the partner triggered it too)
        Kept.PendingCut = None;
        Mgr.Player.CoopFreeze(false);
        return;
    }
    if (!Mgr.bConnected || Mgr.Link == None || Mgr.RemoteMap != Mgr.MapName())
    {
        Kept.PendingCut = None;
        Mgr.Player.CoopFreeze(false);
        PlayCutNow(c);
        return;
    }
    if (Mgr.Puppet == None || Mgr.Puppet.bHidden
        || Mgr.bRemoteDowned || PartnerNear()
        || (PartnerWaiting() && PartnerWaitCut ~= string(c.Name))   // the partner walked into it too
        || (Mgr.bIsHost && PartnerWaiting()))   // held at different ones: the host's goes first
    {
        Kept.PendingCut = None;
        Mgr.LogMsg("cutscene "$string(c.Name)$": partner is here");
        StartBarrier(c);
        return;
    }
    // The partner cannot get here (a gap, a door open only here): start
    // anyway, the partner's game puts them beside us (JoinPeerCut).
    if (Mgr.Level.TimeSeconds - PendingCutSince > PENDING_MAX)
    {
        Kept.PendingCut = None;
        Mgr.LogMsg("cutscene "$string(c.Name)$": "$Mgr.RemoteName$" did not come, starting");
        StartBarrier(c);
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

// The partner names a cutscene that loads the save: only while we watch
// their flight, only one that can play now, and not again and again (one
// too many waits, so that both games still end at the same save).
function bool PeerMayLoad(CutScene c)
{
    if (!CoopExtMain(Mgr.Ext).Match.WatchingFlight() || !c.IsInState('Idle') || (c.bPlayOnce && c.nPlayedCount > 0))
        return false;
    if (Mgr.WallPassed(PeerLoadAt, PEER_LOAD_REST))
        PeerLoads = 0;
    else if (Mgr.WallPassed(PeerLoadAt, PEER_LOAD_EVERY))
        PeerLoads = Min(PeerLoads, PEER_LOAD_BURST - 1);
    if (PeerLoads >= PEER_LOAD_BURST)
    {
        QueuedPeerCut = string(c.Name);
        QueuedPeerCutAt = Mgr.Level.TimeSeconds;
        return false;
    }
    PeerLoads++;
    PeerLoadAt = Mgr.WallSeconds();
    default.PeerLoads = PeerLoads;
    default.PeerLoadAt = PeerLoadAt;
    SaveConfig();
    return true;
}

function PlayPeerCutscene(string cutName)
{
    local CutScene c;

    if (!class'CoopManager'.static.SafeMapName(cutName))
        return;
    // Two cutscenes at once fight over the camera (black screen): ours
    // ends first, then the partner's plays. Not if the partner has lost
    // there: that ends whatever plays here, too.
    if ((AnyCutscenePlaying() || InLesson()) && !LoadsSave(FindCut(cutName)))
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
            // seen here already: the partner is behind us
            if (c.bPlaying || (c.nPlayedCount > 0 && !LoadsSave(c)) || OwnOutcome(c))
                return;
            if (LoadsSave(c) && !PeerMayLoad(c))
                return;
            Mgr.LogMsg("playing "$Mgr.RemoteName$"'s cutscene "$cutName);
            // the cutscene expects to start where the partner triggered it
            // (a camera cut does not move anybody)
            if (!QuickCut(c) && !SoftCut(c) && Mgr.Player != None && Mgr.Puppet != None && !Mgr.Puppet.bHidden && Mgr.RemoteMap == Mgr.MapName() && !PartnerNear())
            {
                if (!Mgr.Player.SetLocation(Mgr.SpotBeside(Mgr.RLoc, Mgr.RRot)))
                    Mgr.Player.SetLocation(Mgr.RLoc);
                Mgr.Player.Velocity = vect(0,0,0);
            }
            if (Kept.PendingCut != None)
            {
                if (Kept.PendingCut != c)
                    Kept.DeferredCut = Kept.PendingCut;
                Kept.PendingCut = None;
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
        if (Kept.CutSeen[i] == c)
        {
            CutWasPlaying[i] = 1;
            return;
        }
    if (CutSeenCount < 64)
    {
        Kept.CutSeen[CutSeenCount] = c;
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
