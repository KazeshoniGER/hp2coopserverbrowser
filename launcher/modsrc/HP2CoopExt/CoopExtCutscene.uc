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
var float ShownAt;
var bool bShownAlone;
var CoopKeep Kept;
var CoopExtTalk Talk;
// Cutscene sync: cutscenes seen playing here (announced once per run).
var byte CutWasPlaying[160];   // (both hubs have more than a hundred)
var int CutSeenCount;
// Scenes that go on without anybody: some never end (the camera they ask for
// is not theirs), some only walk a student away. Nobody waits for them.
var float CutBusyAt[160];      // when it last held us
var byte CutLeft[160];
var byte CutTook[160];         // it has had our figure or our view already
const LEFT_START = 5.0;        // one that starts with the level
const LEFT_OTHER = 20.0;
var float CutPollAt;
var config int PeerLoadAt;    // wall clock and number of the partner's lost flights lately (kept across the load)
var config int PeerLoads;
const PEER_AT_IT = 800.0;     // the guest beside what starts a cutscene (it runs on until we hear of it)
const PEER_LOAD_BURST = 3;    // so many in a row, then one in PEER_LOAD_EVERY
const PEER_LOAD_EVERY = 30;
const PEER_LOAD_REST = 120;   // quiet for so long: a burst again
var string QueuedPeerCut;     // partner's cutscene, waits for ours to end
var float QueuedPeerCutAt;
var float CaughtAt;           // since then a scene that is over holds us
const CAUGHT_MAX = 4.0;
var string MoreCuts[6];       // ... and those after it
// Waiting for the partner before a cutscene (see HoldCutscene).
const CUT_NEAR = 100.0;      // right beside, in sight (PartnerNear)
var bool bHeldBarrier;        // set with BarrierCut: the cutscene may vanish
var bool bStartAgain;         // after a break: the scenes that play are told again
var bool bCutPlayNow;         // play without holding
var string CutBusyText;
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
const BARRIER_WAIT_LESSON = 300.0; // partner still in a spell lesson; in all on this map
const BUSY_POOL = 90.0;       // waiting for a busy partner, longer than BARRIER_WAIT, in all ...
const BUSY_BACK = 0.2;        // ... and so much of it comes back each second
var float BusyUsed, BusyAt, LessonUsed;
var bool bLessonWait;         // this wait is for a lesson
const RECONNECT_WAIT = 20.0;  // after the travel guard: partner reconnecting
var bool bWaiting;            // held since BarrierSince, at whatever cutscene
var float BarrierSince, BarrierSentAt, BarrierLimit, BarrierGoAt;
var string PeerReadyCut;      // the partner is ready at this cutscene
var float PeerReadyAt;
var string ReadySaid;         // guest: the cutscene we last said we are ready at
var float ReadySaidAt;
const GO_ANSWERS = 10.0;      // the host's go counts so long after that
var string ExitCounted;       // host: the guest's cutscene through an exit, counted already
var float GoSentAt, BusySentAt;
const PEER_CUT_LASTS = 300.0; // ... with all that follows from it
var bool bAloneSeen;          // ... because the partner saw it already
var float BehindAt;           // the partner is behind us, not in our cutscene
var string GoCut;             // the cutscene our last go was for
var byte CutFacts[160];       // what their scripts do:
const TAKES_PLAYER = 1;       // command Harry or the camera, or save
const LOADS_SAVE = 2;
const FIRES_EXIT = 4;
const LEADS_OUT = 8;         // ... through what they trigger
const CHAIN_READ = 16;       // (we have looked)
const SMALL_TALK = 32;       // nobody waits for it (CoopExtTalk)
const SMALL_READ = 64;
var int KnownCount;
var string ExitTags;          // of our map: "|TAG|TAG|"
var float PeerCutAt;          // host: the partner started a cutscene here
var bool bPeerCutLeads;       // ... that leads out through others
var string Owed[4];           // host: refused for now, played once they may (see PeerMayExit), the oldest first
var bool bCame;               // the level start is noted
var bool bPut;                // PutAt: where we last came to without walking
var vector PutAt;
var bool bPutByPeer;          // ... on the partner's word
var float MovedAt;            // when they last moved us
var float OwedLookAt;
var string WasAtCut;          // host: the guest was at this one when it got ready (ours may have come first and moved them)
var byte OwedFar[4];          // 1: the guest was not at it, only our own way there starts it
const MOVE_EVERY = 5.0;
const CAUSED_NEAR = 300.0;    // the partner we see further off is not there yet: the thing's place counts
const CAUSED_FOR = 15.0;      // a thing picked up sets its scene off this soon
const TOUCHES = 50.0;         // our own radius and a bit
const SAME_FLOOR = 40.0;      // a step or a slope, not another floor
const LIFT_OVER = 250.0;      // a lift this near above
const DROP = 250.0;           // no deeper below them may the ground be
const DOORSTEP = 100.0;       // so near an exit they never put us
var name Caused[4];           // events the partner's pickups set off here, too
var float CausedAt[4];
var vector CausedLoc[4];
var int CausedNext;
var float TogetherAt;         // guest: the last scene, or the partner's arrival
const APART_AFTER = 0.5;      // so long after it ...
const APART_UNTIL = 5.0;      // ... and no later we make room
const SAME_SPOT = 25.0;       // so close the figures are inside each other
const AT_IT = 600.0;          // we stand at what starts a cutscene

function Init(CoopManager m)
{
    Mgr = m;
    CutBusyText = Mgr.Text("CutBusyText");
    MsgBothDown = Mgr.Text("MsgBothDown");
    CutAloneText = Mgr.Text("CutAloneText");
    CutSeenText = Mgr.Text("CutSeenText");
    Talk = new class'CoopExtTalk';
    Talk.Init(m, self);
    LevelReset();
}

// New level or loaded save; also clears every actor reference.
// (time goes on while the game is paused; what waits for the partner does not)
function PausedTick(float dt)
{
    BarrierSince += dt;
}

function LevelReset()
{
    local int i;

    for (i = 0; i < CutSeenCount; i++)
        Kept.CutSeen[i] = None;
    CutSeenCount = 0;
    Talk.LevelReset();
    bStartAgain = false;
    for (i = 0; i < KnownCount; i++)
        Kept.CutKnown[i] = None;
    KnownCount = 0;
    ExitTags = "";
    PeerCutAt = -1000;
    bPeerCutLeads = false;
    bPut = false;
    bCame = false;
    TogetherAt = Mgr.Level.TimeSeconds;
    ForgetOwed();
    BusyUsed = 0;
    LessonUsed = 0;
    bPutByPeer = false;
    MovedAt = -100;
    for (i = 0; i < ArrayCount(Caused); i++)
        Caused[i] = '';
    OwedLookAt = 0;
    WasAtCut = "";
    RestartAt = 0;
    CutWakeAt = 0;
    Kept.AloneCut = None;
    BehindAt = -100;
    GoCut = "";
    if (Kept.BarrierCut != None && Mgr.Player != None)
        Mgr.Player.CoopFreeze(false);
    Kept.BarrierCut = None;
    Kept.EarlyCut = None;
    BarrierGoAt = 0;
    PeerReadyCut = "";
    ReadySaid = "";
    ExitCounted = "";
    bWaiting = false;
    Kept.DeferredCut = None;
    for (i = 0; i < ArrayCount(Kept.MoreDeferred); i++)
        Kept.MoreDeferred[i] = None;
    CaughtAt = 0;
    while (QueuedPeerCut != "")
        NextQueued();
    bCutPlayNow = false;
}

function Tick(float dt)
{
    // the level start, or a cutscene: we did not walk here
    if (Mgr.bIsHost && Mgr.Player != None && (!bCame || Mgr.InCutscene()))
        NotePut();
    if (bPut && Mgr.Player != None && Mgr.Player.Physics == PHYS_Walking
        && VSize((Mgr.Player.Location - PutAt) * vect(1,1,0)) > 2 * AT_IT)
    {
        bPut = false;   // walked away
        bPutByPeer = false;
    }
    ApartTick();
    OwedTick();
    BarrierTick();
    Talk.Tick();
    SyncTick();
}

// A scene, or the start of a map, puts both of us on the very same spot, one
// figure inside the other: the guest steps aside, once, if both still stand
// there. Only onto the same floor, and to no exit.
function ApartTick()
{
    local vector d, spot, floor;
    local rotator r;
    local int i;

    if (Mgr.bIsHost || Mgr.Player == None)
        return;
    if (Mgr.InCutscene() || Mgr.bDowned || Kept.BarrierCut != None || !Mgr.PartnerOnMap())
    {
        TogetherAt = Mgr.Level.TimeSeconds;
        return;
    }
    if (Mgr.Level.TimeSeconds - TogetherAt < APART_AFTER || Mgr.Level.TimeSeconds - TogetherAt > APART_UNTIL)
        return;
    d = Mgr.RLoc - Mgr.Player.Location;
    if (VSize(d * vect(1,1,0)) > SAME_SPOT || Abs(d.Z) > 2 * Mgr.Player.CollisionHeight
        || VSize(Mgr.RVel) > 10 || VSize(Mgr.Player.Velocity) > 10
        || Mgr.Player.Physics != PHYS_Walking || !Mgr.Player.IsInState('PlayerWalking'))
        return;
    TogetherAt = -100;
    r = Mgr.Player.Rotation;
    for (i = 0; i < 4; i++)
    {
        spot = SpotBeside(Mgr.Player.Location, r);
        if (spot != Mgr.Player.Location && Ground(spot, Mgr.Player.CollisionHeight + 30, floor)
            && !ExitAt(spot, None) && PutThere(spot))
        {
            Mgr.LogMsg("stepped aside from "$Mgr.RemoteName);
            return;
        }
        r.Yaw += 16384;
    }
    Mgr.LogMsg("no room to step aside from "$Mgr.RemoteName);
}

// CUTSTART / CUTREADY / CUTGO / CUTNO / CUTWAKE from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    local float limit;

    if (parts[2] == "CUTSTART")
    {
        if (n >= 5 && parts[3] == Mgr.MapName())
        {
            if (PeerWasAtIt(FindCut(parts[4])))
                PlayPeerCutscene(parts[4]);
            else
                Owe(parts[4], true);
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
            else if (n >= 6 && parts[5] == "lesson" && HasLesson())  // still learning a spell: wait for them
            {
                limit = FMin(Mgr.Level.TimeSeconds - BarrierSince + 5.0, BARRIER_WAIT_LESSON - LessonUsed);
                if (limit > BarrierLimit)
                {
                    bLessonWait = true;
                    BarrierLimit = limit;
                }
            }
            else    // still in another cutscene: keep waiting (up to a limit)
                BarrierLimit = FMax(BarrierLimit, FMin(BarrierLimit + 1.0, FMin(BARRIER_WAIT_MAX, BARRIER_WAIT + BUSY_POOL - BusyNow())));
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
    local int i, k;

    if (Mgr.Level.TimeSeconds < CutPollAt)
        return;
    CutPollAt = Mgr.Level.TimeSeconds + 0.1;
    if (Mgr.Player != None)
        CaughtTick();
    if (bStartAgain && Mgr.bConnected && CoopExtMain(Mgr.Ext).Session.SameWorld())
        TellStarts();
    // one we walked into too early: now, if we still stand there
    if (Kept.EarlyCut != None && !AnyCutscenePlaying())
    {
        c = Kept.EarlyCut;
        Kept.EarlyCut = None;
        if (!c.bPlaying && !CannotPlay(c) && !(c.bPlayOnce && c.nPlayedCount > 0) && StandAt(c, DOORSTEP))
            c.Play();
    }
    // our held cutscene that the partner's cutscene interrupted
    if (Kept.DeferredCut != None && QueuedPeerCut == "" && Kept.BarrierCut == None && !AnyCutscenePlaying())
    {
        c = Kept.DeferredCut;
        Kept.DeferredCut = Kept.MoreDeferred[0];
        for (i = 0; i < ArrayCount(Kept.MoreDeferred) - 1; i++)
            Kept.MoreDeferred[i] = Kept.MoreDeferred[i + 1];
        Kept.MoreDeferred[i] = None;
        // One a player walked into while the partner's played is not
        // played afterwards: the partner's may have moved the story on
        // (Willow: Ron's call for help after he was freed, both stuck).
        // Walking into it again plays it, if it still can. (A small talk
        // moves nothing on, and may come only once.)
        if (c.bBumpStarts && !c.bLevelLoadStarts && !SmallTalk(c))
            Mgr.LogMsg("cutscene "$string(c.Name)$": not played afterwards (touched while another played)");
        else if (!c.bPlaying && !(c.bPlayOnce && c.nPlayedCount > 0))
        {
            PlayCutNow(c);
            StartsWith(c);
        }
    }
    // a partner's cutscene that arrived while one of ours was playing
    if (QueuedPeerCut != "")
    {
        if (InLesson() || AnyCutscenePlaying())
            QueuedPeerCutAt = Mgr.Level.TimeSeconds;   // after our lesson, after our scene
        else if (Mgr.Level.TimeSeconds - QueuedPeerCutAt > 60.0)
            NextQueued();
        else if (!AnyCutscenePlaying())
            PlayPeerCutscene(QueuedPeerCut);
    }
    foreach Mgr.AllActors(class'CutScene', c)
    {
        // (they come in the same order each time)
        i = k++;
        if (i >= CutSeenCount || Kept.CutSeen[i] != c)
            for (i = 0; i < CutSeenCount; i++)
                if (Kept.CutSeen[i] == c)
                    break;
        if (i == CutSeenCount)
        {
            if (CutSeenCount >= ArrayCount(CutWasPlaying))
                continue;
            Kept.CutSeen[i] = c;
            CutWasPlaying[i] = 0;
            CutLeft[i] = 0;
            CutTook[i] = 0;
            CutBusyAt[i] = Mgr.Level.TimeSeconds;
            CutSeenCount++;
        }
        if (c.bPlaying && CutWasPlaying[i] == 0 && Mgr.bConnected && !OwnOutcome(c))
        {
            Mgr.SendPeer("CUTSTART|"$Mgr.MapName()$"|"$string(c.Name));
            Mgr.LogMsg("cutscene "$string(c.Name)$" started: told "$Mgr.RemoteName);
        }
        if (!c.bPlaying || Holds(c))
        {
            CutLeft[i] = 0;
            CutTook[i] = byte(c.bPlaying);
        }
        if (!c.bPlaying || (Mgr.InCutscene() && CutLeft[i] == 0))
            CutBusyAt[i] = Mgr.Level.TimeSeconds;
        else if (CutLeft[i] == 0 && (Mgr.Level.TimeSeconds - CutBusyAt[i] > LEFT_OTHER
            || (c.bLevelLoadStarts && Mgr.Level.TimeSeconds - CutBusyAt[i] > LEFT_START)))
            CutLeft[i] = 1;
        // (just started by PlayPeerCutscene: it says so a moment later)
        if (c.bPlaying || !Runs(c))
            CutWasPlaying[i] = byte(c.bPlaying);
    }
}

// The connection started over: the news of a scene that has just begun may be
// lost. (Who has seen it or sees it ignores it. A small talk is over soon.)
function LinkReset()
{
    bStartAgain = true;
}

function TellStarts()
{
    local int i;

    bStartAgain = false;
    for (i = 0; i < CutSeenCount; i++)
        if (Kept.CutSeen[i] != None && Kept.CutSeen[i].bPlaying && CutWasPlaying[i] != 0
            && !OwnOutcome(Kept.CutSeen[i]) && !SmallTalk(Kept.CutSeen[i]))
            Mgr.SendPeer("CUTSTART|"$Mgr.MapName()$"|"$string(Kept.CutSeen[i].Name));
}

// c plays when what plays or waits now is over.
function Defer(CutScene c)
{
    local int i;

    if (Kept.DeferredCut == None || Kept.DeferredCut == c)
    {
        Kept.DeferredCut = c;
        return;
    }
    for (i = 0; i < ArrayCount(Kept.MoreDeferred); i++)
        if (Kept.MoreDeferred[i] == None || Kept.MoreDeferred[i] == c)
        {
            Kept.MoreDeferred[i] = c;
            return;
        }
}

// A scene that was cut short may leave our player caught in it for good.
// Nothing plays any more: let them go.
function CaughtTick()
{
    local CutScene c;
    local bool b;

    b = Mgr.InCutscene() && Mgr.Player.bIsCaptured && Mgr.Player.IsInState('stateCutIdle')
        && !InLesson() && !CoopExtMain(Mgr.Ext).Match.Playing() && !CoopExtMain(Mgr.Ext).Match.Watching();
    if (b)
        foreach Mgr.AllActors(class'CutScene', c)
            if (Runs(c) && !LeftAlone(c))
            {
                b = false;
                break;
            }
    if (!b)
        CaughtAt = 0;
    else if (CaughtAt == 0)
        CaughtAt = Mgr.Level.TimeSeconds;
    else if (Mgr.Level.TimeSeconds - CaughtAt > CAUGHT_MAX)
    {
        CaughtAt = 0;
        Mgr.LogMsg("cutscene over, but it still held us: released");
        if (Mgr.Player.Cam != None)
        {
            Mgr.Player.Cam.CutNotifyActor = None;
            Mgr.Player.Cam.CutCommand("Release");
        }
        Mgr.Player.CutNotifyActor = None;
        if (Mgr.InCutscene())
            Mgr.Player.CutCommand("Release");
    }
}

function bool AnyCutscenePlaying()
{
    local CutScene c;

    if (Mgr.InCutscene())
        return true;
    foreach Mgr.AllActors(class'CutScene', c)
        if (Runs(c) && !LeftAlone(c))
            return true;
    return false;
}

function bool LeftAlone(CutScene c)
{
    local int i;

    for (i = 0; i < CutSeenCount; i++)
        if (Kept.CutSeen[i] == c)
            return CutLeft[i] != 0 && !Holds(c);
    return false;
}

// Another scene than c plays that takes our figure or our view, but has not
// yet (somebody walks up to us first).
function bool AboutToTake(CutScene c)
{
    local int i;

    if (Mgr.InCutscene())
        return false;
    for (i = 0; i < CutSeenCount; i++)
        if (Kept.CutSeen[i] != None && Kept.CutSeen[i] != c && Runs(Kept.CutSeen[i]) && CutTook[i] == 0 && CutLeft[i] == 0
            && Kept.CutSeen[i] != Kept.SideTalk && !QuickCut(Kept.CutSeen[i]) && !SoftCut(Kept.CutSeen[i]))
            return true;
    return false;
}

// c has our figure or our view now (some take them only after minutes).
function bool Holds(CutScene c)
{
    return Mgr.InCutscene() && (Belongs(Mgr.Player.CutNotifyActor, c)
        || (Mgr.Player.Cam != None && Belongs(Mgr.Player.Cam.CutNotifyActor, c)));
}

static function bool Belongs(Actor a, CutScene c)
{
    return CutScript(a) != None && CutScript(a).parentCutScene == c;
}

// The scene that plays without the partner still does.
function bool AloneOn()
{
    return Kept.AloneCut != None && Kept.AloneCut.bPlaying && !LeftAlone(Kept.AloneCut);
}

// The scenes that start with a level run side by side (one sets the hall up,
// one talks): those held behind c start with it.
function StartsWith(CutScene c)
{
    local CutScene l[5];
    local int i;

    if (!c.bLevelLoadStarts)
        return;
    l[0] = Kept.DeferredCut;
    for (i = 0; i < ArrayCount(Kept.MoreDeferred); i++)
        l[i + 1] = Kept.MoreDeferred[i];
    Kept.DeferredCut = None;
    for (i = 0; i < ArrayCount(Kept.MoreDeferred); i++)
        Kept.MoreDeferred[i] = None;
    // (first the rest back in line: playing one may hold another)
    for (i = 0; i < ArrayCount(l); i++)
        if (l[i] != None && !l[i].bLevelLoadStarts)
            Defer(l[i]);
    for (i = 0; i < ArrayCount(l); i++)
        if (l[i] != None && l[i].bLevelLoadStarts && !Runs(l[i]) && !(l[i].bPlayOnce && l[i].nPlayedCount > 0))
        {
            Mgr.LogMsg("cutscene "$string(l[i].Name)$": playing (with "$string(c.Name)$")");
            PlayCutNow(l[i]);
        }
}

// A scene plays or is about to: what belongs to it comes with it.
function bool SceneOn()
{
    return QueuedPeerCut != "" || AnyCutscenePlaying();
}

function PlayCutNow(CutScene c)
{
    bCutPlayNow = true;
    c.Play();
    bCutPlayNow = false;
}

// Called by every cutscene before it plays. True: held. Not held: solo,
// partner gone, or the go of our own handshake (bCutPlayNow).
// Nobody waits for the partner to walk there: both games get ready at it, a
// partner far away is put beside us, and it starts in both together
// (StartBarrier, JoinPeerCut).
function bool HoldCutscene(CutScene c)
{
    local bool bLoading;
    local vector L;

    if (bCutPlayNow || c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0) || OwnOutcome(c))
        return false;
    // the game is lost here (the flying car hit): nobody waits, the partner's
    // game shows it at once and loads the same save
    if (LoadsSave(c))
        return false;
    // a short camera cut (a door opens): nobody waits, the partner's game
    // plays it at the same moment (SyncTick, PlayPeerCutscene)
    // a talk on the side (Ron says something and runs off; the player
    // keeps walking): nobody waits or is held, both games play it at once
    if (QuickCut(c) || SoftCut(c))
    {
        if (Talk.WaitsForAside(c))
            return true;
        if (Talk.OnlyLook(c))
        {
            Talk.PlayAside(c, true);
            return true;
        }
        Talk.OwnStart(c);
        return false;
    }
    // a new co-op game: hold it until the partner has joined; after a
    // level change until the partner's game has connected again
    if ((FirstJoinPending() || PartnerReconnecting()) && Mgr.Player != None)
    {
        if (Kept.BarrierCut == None)
            StartBarrier(c, true);
        else if (c != Kept.BarrierCut)
            Defer(c);
        return true;
    }
    if (!Mgr.bConnected || Mgr.Link == None || Mgr.Player == None)
        return false;
    bLoading = c.bLevelLoadStarts || Mgr.Level.TimeSeconds < Mgr.JustTraveledUntil;
    // the partner is in another level (and not just loading into ours)
    if (!bLoading && Mgr.RemoteMap != Mgr.MapName())
        return false;
    if (c == Kept.BarrierCut)
        return true;
    // one after the other: two at once both want our figure, and hang
    if (!bLoading && c.bBumpStarts && !c.bTriggerStarts && AboutToTake(c))
    {
        Kept.EarlyCut = c;
        return true;
    }
    // a small talk: it starts at once, beside both of us (PlayPeerCutscene)
    if (!bLoading && Kept.BarrierCut == None && SmallTalk(c))
    {
        if (!Talk.WaitsForAside(c))
            Talk.Begin(c);
        return true;
    }
    // (our own way out: not on the word for one of theirs before it)
    if (Mgr.bIsHost && LeadsOut(c) && WeAreAtIt(c))
        Settled();
    if (Kept.BarrierCut != None)
    {
        // busy with another one: this one follows
        if (!Guards(c))
            Defer(c);
        return true;
    }
    if (!bLoading && Mgr.Player != None && CausedByPeer(c, L) && VSize(L - Mgr.Player.Location) > CUT_NEAR)
        PutBeside(L, c);
    StartBarrier(c, bLoading);
    return true;
}

// Get ready at c: hold it, freeze, tell the partner (repeated until the
// go, see BarrierTick).
function StartBarrier(CutScene c, optional bool bLoading)
{
    Talk.EndAside();
    Kept.BarrierCut = c;
    // (one after the other without a break is one wait)
    if (!bWaiting)
    {
        BarrierSince = Mgr.Level.TimeSeconds;
        BarrierLimit = 0;
        bLessonWait = false;
    }
    bWaiting = true;
    BarrierSentAt = -100;
    BarrierGoAt = 0;
    if (bLoading)
        BarrierLimit = FMax(BarrierLimit, BARRIER_WAIT_LOAD);
    else
        BarrierLimit = FMax(BarrierLimit, BARRIER_WAIT);
    // (an unconscious figure stays lying; the cutscene wakes it)
    if (Mgr.Player != None && !Mgr.bDowned)
        Mgr.Player.CoopFreeze(true);
    if (Mgr.MayPeerSay())
        Mgr.LogMsg("cutscene "$string(c.Name)$": ready, waiting for "$Mgr.RemoteName);
}

// How long we have waited for a busy partner lately. Nobody holds us with it
// at one cutscene after the other.
function float BusyNow()
{
    return FMax(0, BusyUsed - (Mgr.Level.TimeSeconds - BusyAt) * BUSY_BACK);
}

function WaitEnded()
{
    local float t, lesson;

    t = Mgr.Level.TimeSeconds - BarrierSince;
    // (more than the lessons may take is an ordinary wait)
    if (bLessonWait)
        lesson = FMin(t, FMax(0, BARRIER_WAIT_LESSON - LessonUsed));
    LessonUsed += lesson;
    BusyUsed = BusyNow() + FMax(0, t - lesson - BARRIER_WAIT);
    BusyAt = Mgr.Level.TimeSeconds;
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
    // Not one of this moment of the story: it cannot play here, nobody is
    // moved or held for it. (Our story may be a moment behind: they ask again.)
    if (c != None && CannotPlay(c))
        return;
    // (one that loads the save, nobody gets ready at; one through an exit:
    // not again and again, they play it alone and ask us for the exit)
    if (c == None || OwnOutcome(c) || LoadsSave(c)
        || (!c.bPlaying && c.nPlayedCount == 0 && !PeerMayExit(c)))
    {
        Mgr.SendPeer("CUTNO|"$map$"|"$cutName);
        return;
    }
    // far from it: they play it alone, ours starts once we get there
    if (!PeerWasAtIt(c))
    {
        Owe(cutName, true);
        Mgr.SendPeer("CUTNO|"$map$"|"$cutName);
        return;
    }
    WasAtCut = cutName;
    PeerReadyCut = cutName;
    PeerReadyAt = Mgr.Level.TimeSeconds;
    // It plays here already: our go got lost, or the partner arrived
    // while it plays (back from a save, a level behind). Late: they watch
    // it from the start, and both of us skip without a vote.
    if (Mgr.bIsHost && Runs(c) && Mgr.Level.TimeSeconds - GoSentAt > 0.5)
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
    if (Runs(c))
    {
        PeerReadyCut = "";   // (else it would start again when it ends)
        return;
    }
    if (c.nPlayedCount > 0 && Kept.BarrierCut != c)
    {
        // seen here already (the partner is behind, e.g. back from a save)
        Mgr.SendPeer("CUTDONE|"$map$"|"$cutName);
        PeerReadyCut = "";
        BehindAt = Mgr.Level.TimeSeconds;
        return;
    }
    JoinPeerCut(c);
}

// The partner picked something up; ours will set ev off in a moment, too. Its
// scene then belongs where they are (the star at the end of a challenge), not
// where we happen to stand.
function PeerCaused(name ev, vector L)
{
    if (ev == '' || ev == 'None')
        return;
    CausedNext = (CausedNext + 1) % ArrayCount(Caused);
    Caused[CausedNext] = ev;
    CausedAt[CausedNext] = Mgr.Level.TimeSeconds;
    CausedLoc[CausedNext] = L;
}

function bool CausedByPeer(CutScene c, out vector L)
{
    local int i;
    local FinalStar f;

    for (i = 0; i < ArrayCount(Caused); i++)
        if (Caused[i] != '' && Caused[i] == c.Tag && Mgr.Level.TimeSeconds - CausedAt[i] < CAUSED_FOR)
        {
            L = CausedLoc[i];
            if (VSize(Mgr.RLoc - L) < CAUSED_NEAR)
                L = Mgr.RLoc;
            return true;
        }
    // (their pickup is not here yet: where our own star is)
    foreach Mgr.AllActors(class'FinalStar', f)
        if (f.Event == c.Tag && c.Tag != '')
        {
            L = f.Location;
            return true;
        }
    return false;
}

// c plays. (The game sets bPlaying a frame after it has started one, and never
// if it is skipped before that.)
static function bool Runs(CutScene c)
{
    return c != None && (c.bPlaying || c.IsInState('Running') || c.IsInState('FastForwarding'));
}

// A small talk that comes each time somebody walks there ("Get back over there
// and complete your lesson!"): said at once or not at all, never after the
// scene that was in its way.
function bool Guards(CutScene c)
{
    return c != None && c.bBumpStarts && !c.bPlayOnce && SmallTalk(c);
}

function bool CannotPlay(CutScene c)
{
    return !c.bPlaying && c.nPlayedCount == 0 && !c.IsInState('Idle');
}

// Get ready at the partner's cutscene (now, or once ours has ended).
function JoinPeerCut(CutScene c)
{
    local vector L;

    if (Kept.BarrierCut == c)
        return;
    if (Kept.BarrierCut != None)
    {
        // ready at different ones: the host's goes first
        if (Mgr.bIsHost)
            return;
        Defer(Kept.BarrierCut);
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
    // the cutscene expects to start where the partner triggered it
    // (a camera cut does not move anybody)
    // (at the star that ends a challenge: the star's place counts, what we
    // see of the partner may still be a moment behind)
    if (!QuickCut(c) && !SoftCut(c) && Mgr.Player != None && Mgr.RemoteMap == Mgr.MapName())
    {
        if (CausedByPeer(c, L))
        {
            if (VSize(L - Mgr.Player.Location) > CUT_NEAR)
                PutBeside(L, c);
        }
        else if (Mgr.Puppet != None && !Mgr.Puppet.bHidden && !PartnerNear())
            GoToPartner(c);
    }
    StartBarrier(c);
}

// Beside the partner, for their cutscene c. Where that is, is their word:
// nobody is put in the air by it, nor the host at an exit (see MayPut).
function GoToPartner(CutScene c)
{
    PutBeside(Mgr.RLoc, c);
}

function PutBeside(vector L, CutScene c)
{
    local vector spot;
    local bool bCounted;

    if (Mgr.bIsHost && Mgr.Level.TimeSeconds - MovedAt < MOVE_EVERY)
        return;
    // (refused: looked at again in a second, they may only be jumping)
    MovedAt = Mgr.Level.TimeSeconds - MOVE_EVERY + 1.0;
    spot = SpotBeside(L, Mgr.RRot);
    bCounted = c != None && (Facts(c) & FIRES_EXIT) != 0 && (!Mgr.bIsHost || ExitCounted ~= string(c.Name));
    if ((!MayPut(spot, c, bCounted) || !PutThere(spot))
        && (!MayPut(L, c, bCounted) || !PutThere(L)))
        return;
    MovedAt = Mgr.Level.TimeSeconds;
    Mgr.Player.Velocity = vect(0,0,0);
    PutByPeer();
    if (Mgr.MayPeerSay())
        Mgr.LogMsg("cutscene: put beside "$Mgr.RemoteName);
    if (bCounted)
        bPutByPeer = false;
}

// Beside L, on the same floor: not off a lift or a ledge they stand on.
// L itself if there is no such place.
function vector SpotBeside(vector L, rotator R)
{
    local vector spot, floor, theirs;

    spot = Mgr.SpotBeside(L, R);
    if (spot != L && Ground(L, DROP, theirs) && (!Ground(spot, DROP, floor) || Abs(floor.Z - theirs.Z) > SAME_FLOOR))
        return L;
    return spot;
}

// We go to L, or onto the ground below it; not where it hurts.
function bool PutThere(vector L)
{
    local vector from, floor;

    from = Mgr.Player.Location;
    if (!Mgr.Player.SetLocation(L))
        return false;
    if (Ground(L, DROP, floor))
    {
        floor.Z += Mgr.Player.CollisionHeight + 2;
        // (no room right there: a small step down is fine from L, too)
        if (floor.Z < L.Z && !Mgr.Player.SetLocation(floor) && L.Z - floor.Z > 30)
        {
            Mgr.Player.SetLocation(from);
            return false;
        }
    }
    if (Hurts(Mgr.Player.Region.Zone) || Hurts(Mgr.Player.FootRegion.Zone))
    {
        Mgr.Player.SetLocation(from);
        return false;
    }
    return true;
}

function bool Hurts(ZoneInfo z)
{
    // (bTortureZone: by name, not every engine has it)
    return z != None && (z.bPainZone || z.GetPropertyText("bTortureZone") ~= "True");
}

// May we be put at L, a place on the partner's word? There is ground near
// below, and for the host no exit (bCounted: c goes through one anyway, only
// not right into it, or we are gone before c has played).
function bool MayPut(vector L, CutScene c, optional bool bCounted)
{
    local string why;

    if (!Ground(L, DROP))
        why = "no ground";
    else if (UnderLift(L))
        why = "a lift is above";
    else if (Mgr.bIsHost && ExitAt(L, c, bCounted))
        why = "an exit is there";
    else
        return true;
    if (Mgr.MayPeerSay())
        Mgr.LogMsg("not put beside "$Mgr.RemoteName$": "$why);
    return false;
}

// The level, a lift or a thing one can stand on is at most depth below L.
// (floor: where, the highest of them. As wide as we are: one stands on a ledge
// with the middle over the drop. Right beside a wall only the middle counts.)
function bool Ground(vector L, float depth, optional out vector floor)
{
    local Actor a;
    local vector hit, n, down, wide;
    local bool bFound;

    down = L - vect(0,0,1) * depth;
    wide.X = Mgr.Player.CollisionRadius - 1;
    wide.Y = wide.X;
    wide.Z = 1;
    bFound = (Mgr.Player.Trace(hit, n, down, L, false, wide) != None && IsFloor(L, hit, n))
        || (Mgr.Player.Trace(hit, n, down, L, false) != None && IsFloor(L, hit, n));
    if (bFound)
        floor = hit;
    foreach Mgr.TraceActors(class'Actor', a, hit, n, down, L, wide)
    {
        if (a.bBlockPlayers && Pawn(a) == None && a != Mgr.Level && IsFloor(L, hit, n) && (!bFound || hit.Z > floor.Z))
        {
            floor = hit;
            bFound = true;
        }
    }
    return bFound;
}

// A lift moves over L: they ride on it and their word is a little old, or it
// comes down there.
function bool UnderLift(vector L)
{
    local Mover m;
    local vector hit, n;

    foreach Mgr.TraceActors(class'Mover', m, hit, n, L + vect(0,0,1) * LIFT_OVER, L)
        if (m.bInterpolating && Abs(m.KeyPos[m.KeyNum].Z - m.OldPos.Z + m.BasePos.Z) > SAME_FLOOR)
            return true;
    return false;
}

// Something to stand on, not the wall or rock L itself is in.
function bool IsFloor(vector L, vector hit, vector n)
{
    return n.Z > 0.5 && hit.Z < L.Z - 5;
}

// We were put beside the partner: an exit from there is on their word.
function PutByPeer()
{
    NotePut();
    bPutByPeer = true;
}

// Whoever stands there is taken out of the map (not by c, which plays anyway).
// (bTouch: only what changes the map by touch, right there)
function bool ExitAt(vector L, CutScene c, optional bool bTouch)
{
    local Actor a;
    local vector d;
    local float margin;

    margin = DOORSTEP;
    if (bTouch)
        margin = TOUCHES;

    foreach Mgr.AllActors(class'Actor', a)
    {
        if (!a.bCollideActors || a == c || (bTouch && !a.IsA('TriggerChangeLevel')))
            continue;
        d = a.Location - L;
        // (or further below, where one falls to)
        if (d.Z > a.CollisionHeight + DOORSTEP || d.Z < -a.CollisionHeight - DOORSTEP - DROP)
            continue;
        d.Z = 0;
        if (VSize(d) > a.CollisionRadius + margin)
            continue;
        if (a.IsA('TriggerChangeLevel'))
            return true;
        if (a.IsA('CutScene'))
        {
            if (CutScene(a).bBumpStarts && (LoadsSave(CutScene(a)) || LeadsOut(CutScene(a))))
                return true;
        }
        else if (a.Event != '' && (c == None || a.Event != c.Tag) && EventsLeadOut("|"$Caps(string(a.Event))$"|", 1))
            return true;
    }
    return false;
}

function NotePut()
{
    bCame = true;
    bPut = true;
    PutAt = Mgr.Player.Location;
}

// The partner started a cutscene here, or one that led to the one playing.
function bool PeerCutRuns()
{
    return Mgr.Level.TimeSeconds - PeerCutAt < PEER_CUT_LASTS;
}

// Host: the partner names a cutscene. One that takes us through an exit counts
// like a map change on their word. Our own one (held here already, or we stand
// at what starts it) does not. One that leads there only through others is
// counted when it happens (PeerCutTookUs), and refused after too many.
function bool PeerMayExit(CutScene c)
{
    local CoopExtSession s;
    local bool bLeads;

    if (!Mgr.bIsHost || Kept.BarrierCut == c || ExitCounted ~= string(c.Name))
        return true;
    s = CoopExtMain(Mgr.Ext).Session;
    // (their figure jumps about: what they say they walked into waits)
    if (!s.PlaceCounts() && !WeAreAtIt(c))
    {
        Owe(string(c.Name));
        return false;
    }
    if ((Facts(c) & FIRES_EXIT) != 0)
    {
        if (!WeAreAtIt(c))
        {
            if (!s.MayGoOnWord())
            {
                Owe(string(c.Name));
                return false;
            }
            ExitCounted = string(c.Name);
        }
        PeerCutAt = -1000;
        return true;
    }
    bLeads = LeadsOut(c) && !WeAreAtIt(c);
    if (bLeads && s.WordsSpent())
    {
        s.TellRefusedCut();
        Owe(string(c.Name));
        return false;
    }
    // (a harmless one after it does not make us forget it)
    bPeerCutLeads = bLeads || (bPeerCutLeads && PeerCutRuns());
    PeerCutAt = Mgr.Level.TimeSeconds;
    return true;
}

// The refused cutscene, later: the guest has seen it, and what it does to the
// story has to happen here too before both leave.
function OwedTick()
{
    local int i;
    local bool bOnlyOurs;

    if (Owed[0] == "" || Mgr.Level.TimeSeconds < OwedLookAt || !Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName())
        return;
    OwedLookAt = Mgr.Level.TimeSeconds + 0.5;
    if (!Owes())
        return;
    // (at once if we walk to what starts it: we agree)
    bOnlyOurs = CoopExtMain(Mgr.Ext).Session.WordsSpent() || !CoopExtMain(Mgr.Ext).Session.PlaceCounts();
    while (i < ArrayCount(Owed) && (Owed[i] == "" || ((bOnlyOurs || OwedFar[i] == 1) && !WeAreAtIt(FindCut(Owed[i])))))
        i++;
    if (i < ArrayCount(Owed))
        PlayOwed(i);
}

// (in the order the guest saw them)
function Owe(string s, optional bool bFar)
{
    local int i;

    for (i = 0; i < ArrayCount(Owed); i++)
        if (Owed[i] ~= s)
            return;
    // (no room: the oldest falls out)
    if (Owed[ArrayCount(Owed) - 1] != "")
        DropOwed(0);
    i = 0;
    while (Owed[i] != "")
        i++;
    Owed[i] = s;
    OwedFar[i] = byte(bFar);
}

function DropOwed(int i)
{
    while (i < ArrayCount(Owed) - 1)
    {
        Owed[i] = Owed[i + 1];
        OwedFar[i] = OwedFar[i + 1];
        i++;
    }
    Owed[i] = "";
}

function ForgetOwed()
{
    while (Owed[0] != "")
        DropOwed(0);
}

// The one that goes through the exit to this map, else -1.
function int OwesExitTo(string map)
{
    local int i;

    if (Owes())
        for (i = 0; i < ArrayCount(Owed) && Owed[i] != ""; i++)
            if (CoopExtMain(Mgr.Ext).Session.FiresExitTo(FindCut(Owed[i]), map))
                return i;
    return -1;
}

// A refused cutscene can still play here (those that cannot are forgotten).
function bool Owes()
{
    local CutScene c;
    local int i;

    while (i < ArrayCount(Owed) && Owed[i] != "")
    {
        c = FindCut(Owed[i]);
        if (c != None && !c.bPlaying && c.nPlayedCount == 0 && c.IsInState('Idle'))
            i++;
        else
            DropOwed(i);
    }
    return Owed[0] != "";
}

// (bFree: we walked to its exit, too; it is not counted) True: it plays.
function bool PlayOwed(int i, optional bool bFree)
{
    local string s;
    local CutScene c;

    if (Kept.BarrierCut != None || AnyCutscenePlaying() || InLesson())
        return false;
    s = Owed[i];
    DropOwed(i);
    if (bFree)
        ExitCounted = s;
    CoopExtMain(Mgr.Ext).Session.DropTravel();
    PlayPeerCutscene(s);
    c = FindCut(s);
    // (bPlaying comes a frame later)
    return c != None && (c.bPlaying || c.nPlayedCount > 0);
}

// A cutscene here that leads to an exit.
function bool ExitCutPlays()
{
    local CutScene c;

    foreach Mgr.AllActors(class'CutScene', c)
        if (c.bPlaying && LeadsOut(c))
            return true;
    return false;
}

// Host: the map change that comes now is counted already.
function Settled()
{
    PeerCutAt = -1000;
    bPutByPeer = false;
}

// We walked to what starts this cutscene (not one that can be played again
// and again; and we were not put there by the partner, a cutscene or the level
// start: that would be a way to throw us back and forth).
function bool WeAreAtIt(CutScene c)
{
    local Actor a;

    if (!c.bPlayOnce || Mgr.Player == None)
        return false;
    if (c.bBumpStarts && StandAt(c, DOORSTEP))
        return true;
    if (c.Tag == '' || c.Tag == c.Class.Name)
        return false;
    foreach Mgr.AllActors(class'Actor', a)
        if (a.Event == c.Tag && a.bCollideActors && StandAt(a, DOORSTEP))
            return true;
    return false;
}

// Host: the guest's figure is near what starts this cutscene. Only asked where
// nothing but walking there starts it; what a spell, an enemy or another event
// can start too is on their word.
function bool PeerWasAtIt(CutScene c)
{
    local Actor a;
    local Trigger t;
    local bool bWalk;

    if (!Mgr.bIsHost || c == None || c.bPlaying || (c.nPlayedCount > 0 && !TalkAgain(c)) || Kept.BarrierCut == c
        || c.bLevelLoadStarts || string(c.Name) ~= WasAtCut)
        return true;
    if (c.bBumpStarts)
    {
        if (c.bTriggerStarts || PeerNear(c))
            return true;
        bWalk = true;
    }
    if (c.Tag != '' && c.Tag != c.Class.Name)
        foreach Mgr.AllActors(class'Actor', a)
        {
            if (a.Event != c.Tag)
                continue;
            t = Trigger(a);
            if (t == None || t.Class != class'Trigger' || t.bDoActionWhenTriggered
                || (t.TriggerType != TT_PlayerProximity && t.TriggerType != TT_MainPlayerProximity) || PeerNear(t))
                return true;
            bWalk = true;
        }
    return !bWalk;
}

function bool PeerNear(Actor a)
{
    return VSize(a.Location - Mgr.RLoc) < a.CollisionRadius + a.CollisionHeight + PEER_AT_IT;
}

// We walked right to it, and nothing is between.
function bool StandAt(Actor a, optional float more)
{
    local vector d;

    d = a.Location - Mgr.Player.Location;
    return Near(a) && Abs(d.Z) < a.CollisionHeight + DOORSTEP
        && VSize(d * vect(1,1,0)) < a.CollisionRadius + DOORSTEP + more
        && Mgr.FastTrace(a.Location, Mgr.Player.Location);
}

function bool Near(Actor a)
{
    if (bPut && VSize(a.Location - PutAt) < a.CollisionRadius + 2 * AT_IT)
        return false;
    return VSize(a.Location - Mgr.Player.Location) < a.CollisionRadius + AT_IT;
}

// Host: we leave the map. True (once): the partner's word put us here, or a
// cutscene they started leads out, or one plays that followed from it, and it
// is not counted yet.
function bool PeerCutTookUs()
{
    if (!bPutByPeer && (!PeerCutRuns() || (!bPeerCutLeads && !Mgr.InCutscene())))
        return false;
    bPutByPeer = false;
    PeerCutAt = -1000;
    return true;
}

// The host's go. Only for a cutscene we got ready at: it is no order to play
// any one of our map.
function PeerGo(string cutName, bool bLate)
{
    local CutScene c;

    c = FindCut(cutName);
    if (Mgr.bIsHost || c == None || c.bPlaying || (c.bPlayOnce && c.nPlayedCount > 0)
        || !(ReadySaid ~= cutName) || Mgr.Level.TimeSeconds - ReadySaidAt > GO_ANSWERS)
        return;
    if (Kept.BarrierCut != None && Kept.BarrierCut != c)
        Defer(Kept.BarrierCut);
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

    if (bWaiting && Kept.BarrierCut == None)
        WaitEnded();
    bWaiting = Kept.BarrierCut != None;
    if (bWaiting)
        bHeldBarrier = true;
    else if (bHeldBarrier && Mgr.Player != None && !AnyCutscenePlaying())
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
            if (c != None && !c.bPlaying && c.nPlayedCount == 0 && !CannotPlay(c))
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
        StartsWith(c);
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
    // (ready once the talk beside us has ended)
    if (Talk.Aside())
    {
        Talk.EndAside();
        return;
    }
    if (Mgr.Level.TimeSeconds - BarrierSentAt > 0.5)
    {
        BarrierSentAt = Mgr.Level.TimeSeconds;
        ReadySaid = string(c.Name);
        ReadySaidAt = BarrierSentAt;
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
    BehindAt = -100;   // (they watch this one, whatever they were busy with before)
    if (c == None)
        return;
    if (Mgr.Player != None)
        Mgr.Player.CoopFreeze(false);
    Mgr.LogMsg("cutscene "$string(c.Name)$": playing ("$why$")");
    MarkCutAnnounced(c);
    PlayCutNow(c);
    StartsWith(c);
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
    StartsWith(c);
    // (our map began anew, the host plays on: straight to its end)
    if (CoopExtMain(Mgr.Ext).Rejoin.OpeningAhead())
        CoopExtMain(Mgr.Ext).Skip.DoSkip(string(c.Name));
}

// The end of a duel, a Quidditch match or a challenge shows this game's
// own result (won, lost, score). The partner's game may have another
// result, so it is not held, not announced and not played from the
// partner: the partner's game, waiting for its own match or duel to end,
// would stop for good. Both end with a level change, the guest follows.
// (The player's own scenes in the middle of a match are shown by the camera
// and the figures of the watching, CoopExtMatch: they are not named here.)
// Also the trench run of the final Quidditch match: only the player's game
// goes there, the watching partner sees it through the player's camera.
// (Where these scenes have no file name, as on Quidditch_Match, both play
// them together: both figures are on the same path there.)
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

// A scene for both plays here: the world belongs to it. Not the small talk of
// our player alone: the partner plays on beside us.
function bool BigScene()
{
    return Mgr.InCutscene() && !Talk.InTalk() && !AloneOn();
}

// (for the screen, which asks in every frame)
function bool ShownAlone()
{
    if (Mgr.Level.TimeSeconds > ShownAt || ShownAt - Mgr.Level.TimeSeconds > 1)
    {
        ShownAt = Mgr.Level.TimeSeconds + 0.2;
        bShownAlone = PlayingAlone();
    }
    return bShownAlone;
}

// We watch this cutscene without the partner: skipping needs no vote.
// Also when the partner already waits for us at another cutscene (we are
// behind them): they do not watch this one and cannot vote.
function bool PlayingAlone()
{
    local CutScene c;

    if (AloneOn() || Talk.InTalk())
        return true;
    foreach Mgr.AllActors(class'CutScene', c)
        if (c.bPlaying && OwnOutcome(c))
            return true;
    return PartnerBehind();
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
    return c != None && (Facts(c) & LOADS_SAVE) != 0;
}

// What the script of c does. Read once per level: it may be a long file.
function int Facts(CutScene c)
{
    local int i, f;
    local string fired;
    local TriggerChangeLevel t;

    for (i = 0; i < KnownCount; i++)
        if (Kept.CutKnown[i] == c)
            return CutFacts[i];
    if (ExitTags == "")
    {
        ExitTags = "|";
        foreach Mgr.AllActors(class'TriggerChangeLevel', t)
            if (t.Tag != '')   // (scripts do fire "TriggerChangeLevel")
                ExitTags = ExitTags$Caps(string(t.Tag))$"|";
    }
    f = ReadCut(c, ExitTags, fired);
    if (KnownCount < ArrayCount(Kept.CutKnown))
    {
        Kept.CutKnown[KnownCount] = c;
        CutFacts[KnownCount] = f;
        KnownCount++;
    }
    return f;
}

// Reads the script of c as the game does (in the map, or a file in
// Cutscenes); exits: the tags that count as one; fired: all it triggers.
function int ReadCut(CutScene c, string exits, out string fired)
{
    local int t, l, f;
    local string s;

    fired = "|";
    if (c.UncompiledFileName != "")
        return TAKES_PLAYER | FIRES_EXIT;   // unknown to us
    for (t = 0; t < ArrayCount(c.aThreadScripts); t++)
    {
        if (c.FileName == "")
        {
            if (c.aThreadScripts[t] != "")
                f = f | ReadLines(c.aThreadScripts[t], exits, fired);
            continue;
        }
        for (l = 0; l < 2000; l++)
        {
            s = Localize("thread_"$t, "line_"$l, "Cutscenes\\"$c.FileName);
            if (InStr(s, "<?") >= 0)
                break;
            f = f | ReadLines(s, exits, fired);
        }
    }
    return f;
}

function int ReadLines(string s, string exits, out string fired)
{
    local int i, f;
    local string l, w1, w2;

    s = Caps(s);
    if (InStr(s, "EXEC LOADGAME") >= 0 || InStr(s, "LOADSAVE") >= 0)
        f = LOADS_SAVE;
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
            f = f | TAKES_PLAYER;
        else if (w1 == "TRIGGER" && w2 != "")
        {
            if (InStr(fired, "|"$w2$"|") < 0)
                fired = fired$w2$"|";
            if (InStr(exits, "|"$w2$"|") >= 0)
                f = f | FIRES_EXIT;
        }
    }
    return f;
}

// The script of c fires this very exit.
function bool FiresThis(CutScene c, name exitTag)
{
    local string fired;

    return (Facts(c) & FIRES_EXIT) != 0
        && (ReadCut(c, "|"$Caps(string(exitTag))$"|", fired) & FIRES_EXIT) != 0;
}

// Nobody waits for c (see CoopExtTalk). Read once per level.
function bool SmallTalk(CutScene c)
{
    local int i;
    local bool b;

    Facts(c);
    for (i = 0; i < KnownCount; i++)
        if (Kept.CutKnown[i] == c)
            break;
    if (i < KnownCount && (CutFacts[i] & SMALL_READ) != 0)
        return (CutFacts[i] & SMALL_TALK) != 0;
    b = !OwnOutcome(c) && !LoadsSave(c) && Talk.Small(c);
    if (i < KnownCount)
    {
        CutFacts[i] = CutFacts[i] | SMALL_READ;
        if (b)
            CutFacts[i] = CutFacts[i] | SMALL_TALK;
    }
    return b;
}

function bool TalkAgain(CutScene c)
{
    return !c.bPlayOnce && c.IsInState('Idle') && SmallTalk(c) && !Talk.JustPlayed(c);
}

// c leads to an exit, itself or through what it triggers (another cutscene,
// a dispatcher, a lesson).
function bool LeadsOut(CutScene c)
{
    local string fired;
    local int i;
    local bool bLeads;

    if ((Facts(c) & FIRES_EXIT) != 0)
        return true;
    for (i = 0; i < KnownCount; i++)
        if (Kept.CutKnown[i] == c)
            break;
    if (i < KnownCount && (CutFacts[i] & CHAIN_READ) != 0)
        return (CutFacts[i] & LEADS_OUT) != 0;
    ReadCut(c, ExitTags, fired);
    bLeads = EventsLeadOut(fired, 1);
    if (i < KnownCount)
    {
        CutFacts[i] = CutFacts[i] | CHAIN_READ;
        if (bLeads)
            CutFacts[i] = CutFacts[i] | LEADS_OUT;
    }
    return bLeads;
}

function bool EventsLeadOut(string events, int depth)
{
    local Actor a;
    local string next, fired;
    local int i;

    if (events == "|" || depth > 5)
        return false;
    next = "|";
    foreach Mgr.AllActors(class'Actor', a)
    {
        if (a.Tag == '' || InStr(events, "|"$Caps(string(a.Tag))$"|") < 0)
            continue;
        if (a.IsA('TriggerChangeLevel'))
            return true;
        if (a.IsA('CutScene'))
        {
            // (a trigger may only arm it: it plays when somebody walks in)
            if (!CutScene(a).bTriggerStarts)
                continue;
            ReadCut(CutScene(a), ExitTags, fired);
            next = next$Mid(fired, 1);
        }
        else if (a.IsA('RoundRobin'))
        {
            for (i = 0; i < ArrayCount(RoundRobin(a).OutEvents); i++)
                if (RoundRobin(a).OutEvents[i] != '')
                    next = next$Caps(string(RoundRobin(a).OutEvents[i]))$"|";
        }
        else if (a.IsA('Dispatcher'))
            for (i = 0; i < ArrayCount(Dispatcher(a).OutEvents); i++)
                if (Dispatcher(a).OutEvents[i] != '')
                    next = next$Caps(string(Dispatcher(a).OutEvents[i]))$"|";
        if (a.Event != '')
            next = next$Caps(string(a.Event))$"|";
    }
    return EventsLeadOut(next, depth + 1);
}

// We are learning a spell (the arrow game). The partner's cutscene waits:
// it would end our lesson before the spell is in our book.
function bool HasLesson()
{
    local SpellLessonTrigger s;

    foreach Mgr.AllActors(class'SpellLessonTrigger', s)
        return true;
    return false;
}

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
    return (Facts(c) & TAKES_PLAYER) == 0;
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
    return AloneOn() && bAloneSeen;
}

function CutScene FindCut(string cutName)
{
    local CutScene c;

    foreach Mgr.AllActors(class'CutScene', c)
        if (string(c.Name) ~= cutName)
            return c;
    return None;
}

// Partner close and not behind a wall or door.
function bool PartnerNear()
{
    return Mgr.Puppet != None && Mgr.Player != None
        && VSize(Mgr.Puppet.Location - Mgr.Player.Location) < CUT_NEAR
        && Mgr.FastTrace(Mgr.Puppet.Location, Mgr.Player.Location);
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
        QueueCut(string(c.Name));
        return false;
    }
    PeerLoads++;
    PeerLoadAt = Mgr.WallSeconds();
    default.PeerLoads = PeerLoads;
    default.PeerLoadAt = PeerLoadAt;
    SaveConfig();
    return true;
}

// The partner's cutscenes wait in line while one plays here.
function QueueCut(string cutName)
{
    local int i;

    if (QueuedPeerCut == "")
    {
        QueuedPeerCut = cutName;
        QueuedPeerCutAt = Mgr.Level.TimeSeconds;
        return;
    }
    if (QueuedPeerCut ~= cutName)
        return;
    for (i = 0; i < ArrayCount(MoreCuts); i++)
    {
        if (MoreCuts[i] ~= cutName)
            return;
        if (MoreCuts[i] == "")
        {
            MoreCuts[i] = cutName;
            return;
        }
    }
}

function NextQueued()
{
    local int i;

    QueuedPeerCut = MoreCuts[0];
    QueuedPeerCutAt = Mgr.Level.TimeSeconds;
    for (i = 0; i < ArrayCount(MoreCuts) - 1; i++)
        MoreCuts[i] = MoreCuts[i + 1];
    MoreCuts[i] = "";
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
        // (we both walked into the same one: it plays here already)
        c = FindCut(cutName);
        if (!Runs(c) && !Guards(c))
            QueueCut(cutName);
        return;
    }
    if (QueuedPeerCut ~= cutName)
        NextQueued();
    foreach Mgr.AllActors(class'CutScene', c)
    {
        if (string(c.Name) ~= cutName)
        {
            // seen here already: the partner is behind us
            // (a small talk that can come again is played again)
            if (c.bPlaying || (c.nPlayedCount > 0 && !LoadsSave(c) && !TalkAgain(c)) || OwnOutcome(c) || CannotPlay(c))
                return;
            if (LoadsSave(c) && !PeerMayLoad(c))
                return;
            if (!PeerMayExit(c))
                return;
            if (SmallTalk(c) && Mgr.Player != None)
            {
                Mgr.LogMsg("playing "$Mgr.RemoteName$"'s small talk "$cutName$" beside us");
                Talk.PlayAside(c, false);
                MarkCutAnnounced(c);
                return;
            }
            Mgr.LogMsg("playing "$Mgr.RemoteName$"'s cutscene "$cutName);
            // the cutscene expects to start where the partner triggered it
            // (a camera cut does not move anybody)
            if (!QuickCut(c) && !SoftCut(c) && Mgr.Player != None && Mgr.Puppet != None && !Mgr.Puppet.bHidden && Mgr.RemoteMap == Mgr.MapName() && !PartnerNear())
                GoToPartner(c);
            PlayCutNow(c);
            MarkCutAnnounced(c);
            StartsWith(c);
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
    if (CutSeenCount < ArrayCount(CutWasPlaying))
    {
        Kept.CutSeen[CutSeenCount] = c;
        CutWasPlaying[CutSeenCount] = 1;
        CutLeft[CutSeenCount] = 0;
        CutTook[CutSeenCount] = 0;
        CutBusyAt[CutSeenCount] = Mgr.Level.TimeSeconds;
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
    local bool bNoHelp;

    // A cutscene runs only in the game of who triggered it: tell an
    // unconscious partner, who then gets up beside us (CUTWAKE).
    if (Mgr.bRemoteDowned && Mgr.InCutscene() && !Talk.InTalk() && Mgr.Level.TimeSeconds - CutWakeSentAt > 0.5)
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
        if (Mgr.RemoteMap == Mgr.MapName())
            GoToPartner(None);
        Mgr.Player.CoopRevive(Mgr.CutsceneWakeHealth());
        Mgr.LogMsg("woke up for "$Mgr.RemoteName$"'s cutscene (health "$Mgr.MyHudHealth(false)$"/"$Mgr.MyHudHealth(true)$")");
    }
    if (!Mgr.bDowned)
    {
        CutWakeAt = 0;
        RestartAt = 0;
    }
    if (Mgr.bDowned)
    {
        // Both unconscious, or the partner is gone: as in the solo game,
        // the last save is loaded (both games have the same one). Not if the
        // partner is up again, or back, before that.
        bNoHelp = Mgr.bRemoteDowned || !Mgr.bConnected || Mgr.RemoteMap != Mgr.MapName();
        if (RestartAt > 0 && !bNoHelp)
            RestartAt = 0;
        if (RestartAt == 0 && bNoHelp)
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
