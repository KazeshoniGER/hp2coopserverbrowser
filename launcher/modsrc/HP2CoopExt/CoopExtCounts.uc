//================================================================================
// CoopExtCounts - "press both plates", "put out all four fire crabs": the
// map's counters count what either player does.
//
// A creature counts by its name in both games, also a gnome thrown out.
//
// Much of what sets a counter off happens in one game only (a plate the
// partner stands on moves here, too, but does not press anything here). Each
// game tells the partner what has set off its counters, and how often (CT).
// What does not happen here within GRACE counts as an extra. If it happens
// here after all, the extra is taken back: nothing counts twice.
//
// A count completed in one game sets off there what follows; it reaches the
// other one the usual way (movers, cutscenes ...). If it is complete only
// together with the extras, the host sets it off. If the guest says it has
// done so, the host makes up for what has not come (MakeUp).
//
// The same goes for a sequence (RoundRobin: "the first plate lifts it halfway,
// the second all the way"). Who is behind the other goes on silently, for
// the step has been done there; a step nobody has done yet is the host's.
// One that starts over again and again (a lever) only keeps to the same step.
//
// A counter that starts over (three statues that raise a lift, each can be
// hit again) only ever goes round: each game tells how often it was set off
// there (CT ... "+"), and the other one counts on as often. If it is full only
// together, the host sets off what follows. Slime that grows again counts in
// both games by itself (CoopExtObstacles).
//
// If the host does not believe the guest, it says so: "?" the guest tells all
// it has once more, "=" that is how far a sequence is.
//
// From the partner only: a counter of this map, an actor that sets it off
// according to the map, a number of times.
//================================================================================

class CoopExtCounts extends Object;

const MAX_COUNTERS = 40;
const MAX_SOURCES = 128;
const MAX_TIMES = 16;         // so often one thing sets off a counter
const GRACE = 1.5;
const MOST_STEPS = 100000;
const STEP_GRACE = 3.0;       // a sequence: what the partner cut or hit happens here by itself
const FAR_EVERY = 0.5;        // so often we look whether the guest has come near
const ASK_TIME = 2.0;         // the guest repeats all it has, at most so often
const HOST_TIME = 8.0;        // the guest waits so long for the host to complete it
const SEE_TIME = 4.0;         // the host waits so long for what follows from the guest's game
const REACH = 4096.0;         // the guest sets off only what is this near to them
const RATE = 20.0;            // messages a second we take from the partner
const BURST = 150.0;

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtWorld World;
var CoopExtFoes Foes;
var LevelInfo ForLevel;

var string CName[40];
var int StartNum[40];         // left to count when this map started
var float DoneAt[40];         // the host has completed it: ours ends then; 0: no
var byte bTheySet[40];        // the partner says it is complete: what follows comes from its game
var float FullAt[40];         // complete with the extras since then; 0: no
var int NumCounters;
var int ToGo[40];             // one that starts over: still to count
var int TheirStep[40];        // sequences: how far the partner is,
var int Steps[40];            // ... those that start over: how often set off here,
var int TheirSteps[40];       // ... and there,
var byte bMetStep[40];        // ... the host's count taken over; 2: that was before a break
var float StepAt[40];         // ... when to keep to theirs; 0: nothing to do

var int SrcOf[128];           // what has set off a counter: which one,
var string SrcName[128];      // ... by whom,
var int Ours[128];            // ... how often here,
var int Theirs[128];          // ... in the partner's game,
var int Done[128];            // ... and how often it has counted here
var float WantAt[128];        // when what only they had counts here; 0: nothing to do
var int NumSrc;

var int MeetNext;             // MeetTick
var string FarWho[40];        // host: set off this one while the guest was far away
var float FarAt;              // ... when to look whether they are near now,
var int FarNext;              // ... and for which counter
var float AgainAt;            // guest: when to tell the host all again; 0: no
var bool bPartnerHere;
var float Tokens, TokensAt;

function Init(CoopManager m, CoopExtWorld w)
{
    local CoopCountEar e;

    Mgr = m;
    World = w;
    // from a loaded save: what has counted stays
    foreach Mgr.AllActors(class'CoopCountEar', e)
    {
        if (e.Of != None && e.Of.NumToCount > 0)
            e.Of.NumToCount = Max(1, e.Of.NumToCount - e.Extra);
        if (e.Robin != None)
            e.GiveBack();
        e.Destroy();
    }
    LevelReset();
}

function LevelReset()
{
    ForLevel = None;
    NumCounters = 0;
    NumSrc = 0;
    bPartnerHere = false;
    AgainAt = 0;
    FarAt = 0;
    TokensAt = 0;
    Tokens = BURST;
}

function LinkReset()
{
    local int i;

    bPartnerHere = false;
    for (i = 0; i < NumCounters; i++)
        bMetStep[i] = byte(bMetStep[i] != 0) * 2;
}

function Build()
{
    local Counter c;
    local RoundRobin r;

    if (ForLevel == Mgr.Level)
        return;
    LevelReset();
    ForLevel = Mgr.Level;
    foreach Mgr.AllActors(class'Counter', c)
    {
        if (NumCounters >= MAX_COUNTERS || c.bDeleteMe || c.Tag == '' || (c.bResetWhenDone && BySlime(c.Tag)))
            continue;
        Kept.Ears[NumCounters] = Mgr.Spawn(class'CoopCountEar', , c.Tag);
        if (Kept.Ears[NumCounters] == None)
            continue;
        Kept.Ears[NumCounters].Of = c;
        StartNum[NumCounters] = c.NumToCount;
        ToGo[NumCounters] = c.NumToCount;
        Add(string(c.Name));
    }
    foreach Mgr.AllActors(class'RoundRobin', r)
    {
        if (NumCounters >= MAX_COUNTERS || r.bDeleteMe || r.Tag == '' || StepsOf(r) >= ArrayCount(r.OutEvents))
            continue;
        Kept.Ears[NumCounters] = Mgr.Spawn(class'CoopCountEar', , r.Tag);
        if (Kept.Ears[NumCounters] == None)
            continue;
        Kept.Ears[NumCounters].Take(r);
        StartNum[NumCounters] = 0;
        Add(string(r.Name));
    }
}

function bool BySlime(name ev)
{
    local Ectoplasma s;

    foreach Mgr.AllActors(class'Ectoplasma', s)
        if (s.Event == ev)
            return true;
    return false;
}

function Add(string s)
{
    CName[NumCounters] = s;
    DoneAt[NumCounters] = 0;
    bTheySet[NumCounters] = 0;
    FullAt[NumCounters] = 0;
    TheirStep[NumCounters] = -1;
    Steps[NumCounters] = 0;
    TheirSteps[NumCounters] = 0;
    bMetStep[NumCounters] = 0;
    StepAt[NumCounters] = 0;
    FarWho[NumCounters] = "";
    NumCounters++;
}

function Tick(float dt)
{
    local int i, k;
    local bool here;
    local CoopCountEar e;

    if (Mgr.Player == None)
        return;
    Build();
    here = World.PartnerHere();
    if (here && !bPartnerHere)
        Meet();
    bPartnerHere = here;
    if (AgainAt != 0 && Mgr.Level.TimeSeconds > AgainAt)
    {
        AgainAt = 0;
        MeetNext = NumCounters;
    }
    if (here)
        MeetTick();
    if (here && Mgr.bIsHost && Mgr.Level.TimeSeconds > FarAt)
        FarTick();
    for (i = 0; i < NumCounters; i++)
    {
        e = Kept.Ears[i];
        if (e == None)
            continue;
        for (k = 0; k < e.NumHeard; k++)
            Fired(i, e, e.Heard[k], here);
        e.NumHeard = 0;
    }
    for (i = 0; i < NumSrc; i++)
        if (WantAt[i] != 0 && Mgr.Level.TimeSeconds > WantAt[i])
        {
            WantAt[i] = 0;
            e = Kept.Ears[SrcOf[i]];
            if (e != None && e.Robin != None)
                WantAt[i] = OneStep(SrcOf[i], i, here);
            else if (Mgr.bIsHost && Alive(SrcName[i]))
                WantAt[i] = Mgr.Level.TimeSeconds + 0.5;
            else if (e != None && Theirs[i] > Done[i])
            {
                Mgr.DebugLog("counter "$CName[SrcOf[i]]$": the partner's "$SrcName[i]$" counts");
                e.Extra += Theirs[i] - Done[i];
                Done[i] = Theirs[i];
            }
        }
    for (i = 0; i < NumCounters; i++)
        if (Kept.Ears[i] != None && Kept.Ears[i].Robin != None)
            Follow(i, here);
        else
            Complete(i, here);
}

// ---------------------------------------------------------------------------
// Sequences
// ---------------------------------------------------------------------------

static function int StepsOf(RoundRobin r)
{
    local int i;

    while (i < ArrayCount(r.OutEvents) && r.OutEvents[i] != '')
        i++;
    return i;
}

function TellStep(int c)
{
    local RoundRobin r;
    local CoopCountEar e;

    e = Kept.Ears[c];
    r = e.Robin;
    if (r.bLoop)
        Mgr.SendPeer("CT|"$CName[c]$"||"$e.Step$"|"$Steps[c]);
    else
        Mgr.SendPeer("CT|"$CName[c]$"||"$e.Step$"|0");
}

// What only the partner had takes this sequence a step on. Returns when to
// look again, 0: done.
function float OneStep(int c, int s, bool here)
{
    local RoundRobin r;
    local CoopCountEar e;

    e = Kept.Ears[c];
    r = e.Robin;
    if (Theirs[s] <= Done[s])
        return 0;
    if (e.Step < TheirStep[c])
    {
        // (done there; the guest's word alone keeps nothing from happening)
        if (Mgr.bIsHost)
            World.MakeUp(r.OutEvents[e.Step]);
        else
            World.SwitchAsAfter(r.OutEvents[e.Step]);
        e.Step++;
        AtEnd(r, e.Step);
    }
    else if (e.Step < StepsOf(r))
    {
        if (here && !Mgr.bIsHost && Mgr.Level.TimeSeconds < StepAt[c] + HOST_TIME)
            return Mgr.Level.TimeSeconds + 0.2;
        e.Advance(Mgr.Player);
    }
    Done[s]++;
    UseUp(SrcName[s]);
    Mgr.DebugLog("sequence "$CName[c]$": the partner's "$SrcName[s]$" counts, step "$e.Step);
    if (here)
        TellStep(c);
    if (Theirs[s] > Done[s])
        return Mgr.Level.TimeSeconds;
    return 0;
}

// A sequence that does not start over is spent after its last step (as
// RoundRobin does it).
static function AtEnd(RoundRobin r, int step)
{
    if (!r.bLoop && step >= StepsOf(r))
        r.SetCollision(false, false, false);
}

// What works once is used up here, too: a trigger, or the one that moves the
// plate.
function UseUp(string s)
{
    local Actor a;
    local Trigger t;

    a = Mgr.FindActorByName(s);
    if (Trigger(a) != None && Trigger(a).bTriggerOnceOnly)
        a.SetCollision(false);
    else if (Mover(a) != None && a.Tag != '')
        foreach Mgr.AllActors(class'Trigger', t)
            if (t.Event == a.Tag && t.bTriggerOnceOnly)
                t.SetCollision(false);
}

// Guest: the host's map was further than ours from the start (a save).
// Those that start over: whoever is behind.
function Follow(int c, bool here)
{
    local RoundRobin r;
    local CoopCountEar e;
    local int i;

    e = Kept.Ears[c];
    r = e.Robin;
    if (!here || StepAt[c] == 0 || Mgr.Level.TimeSeconds < StepAt[c] + STEP_GRACE)
        return;
    if (r.bLoop)
    {
        StepAt[c] = 0;
        if (TheirSteps[c] <= Steps[c] || StepsOf(r) == 0)
            return;
        e.Step = (e.Step + (TheirSteps[c] - Steps[c]) % StepsOf(r)) % StepsOf(r);
        Steps[c] = TheirSteps[c];
        Mgr.DebugLog("sequence "$CName[c]$": at step "$e.Step$" as in "$Mgr.RemoteName$"'s game");
        if (Mgr.bIsHost)
            TellStep(c);
        return;
    }
    for (i = 0; i < NumSrc; i++)
        if (SrcOf[i] == c && WantAt[i] != 0)
            return;
    StepAt[c] = 0;
    if (!Mgr.bIsHost && e.Step < TheirStep[c])
    {
        e.Step = Min(TheirStep[c], StepsOf(r));
        AtEnd(r, e.Step);
        Mgr.DebugLog("sequence "$CName[c]$": step "$e.Step$" as in "$Mgr.RemoteName$"'s game");
    }
}

// Host: the guest is where they can have set it off.
function bool MayCount(Actor a)
{
    // (a dispatcher may lie anywhere: what sets it off counts)
    return World.GuestNear(a.Location, REACH) || (Dispatcher(a) != None && World.PeerCanSetOff(a.Tag));
}

// Host: too far away to believe it. We ask again when they come near.
function TooFar(int c, Actor a)
{
    if (!World.bDoubted)
        FarWho[c] = string(a.Name);
}

function FarTick()
{
    local int i;
    local Actor a;

    FarAt = Mgr.Level.TimeSeconds + FAR_EVERY;
    if (!Mgr.LinkHasRoom())
        return;
    for (i = 0; i < NumCounters; i++)
    {
        FarNext = (FarNext + 1) % NumCounters;
        if (FarWho[FarNext] != "")
            break;
    }
    if (i == NumCounters)
        return;
    a = Mgr.FindActorByName(FarWho[FarNext]);
    if (a != None && !a.bDeleteMe && !MayCount(a))
        return;
    FarWho[FarNext] = "";
    Mgr.SendPeer("CT|"$CName[FarNext]$"|?|0|0");
}

// Host: so often the guest has set off c with s, as far as we count it.
function int Known(int c, string s)
{
    local int i;

    for (i = 0; i < NumSrc; i++)
        if (SrcOf[i] == c && SrcName[i] == s)
            return Theirs[i];
    return 0;
}

// Host: so far is this sequence, whatever the guest says.
function SetStep(int c)
{
    Mgr.SendPeer("CT|"$CName[c]$"|=|"$Kept.Ears[c].Step$"|"$Steps[c]);
}

// Host: the guest's word does not count after all (CoopExtWorld.LateTick).
function Refuse(string word)
{
    local string f[24];
    local int c;

    if (class'CoopManager'.static.StrSplit("||"$word$"|", "|", f) < 7 || f[2] != "CT")
        return;
    for (c = 0; c < NumCounters; c++)
        if (CName[c] == f[3])
            break;
    if (c == NumCounters || Kept.Ears[c] == None)
        return;
    if (Kept.Ears[c].Robin != None && Kept.Ears[c].Robin.bLoop)
        SetStep(c);
    else if (Rounds(Kept.Ears[c]))
        Forget(c, int(f[5]));
    else
        Mgr.SendPeer("CT|"$CName[c]$"|?|0|0");
}

function PeerStep(int c, int step, int times)
{
    local RoundRobin r;
    local CoopCountEar e;

    e = Kept.Ears[c];
    r = e.Robin;
    if (step < 0 || step > StepsOf(r) || times < 0 || times > MOST_STEPS)
        return;
    if (r.bLoop)
    {
        // (the guest: only near it, and no more than one can do)
        if (Mgr.bIsHost)
        {
            if (times > Steps[c] + MAX_TIMES || !World.PeerCanSetOff(r.Tag))
            {
                // (else it counts later: LateTick)
                if (!World.bDoubted && times > Steps[c])
                    SetStep(c);
                return;
            }
        }
        else if (bMetStep[c] != 1)
        {
            // (it has not heard of our last one)
            if (bMetStep[c] == 2 && times < Steps[c])
            {
                // (what it says to that counts: it may refuse)
                bMetStep[c] = 0;
                TellStep(c);
                return;
            }
            bMetStep[c] = 1;
            e.Step = step % Max(1, StepsOf(r));
            Steps[c] = times;
            return;
        }
        if (times <= Steps[c])
            return;
        TheirSteps[c] = times;
    }
    else
        TheirStep[c] = step;
    if (StepAt[c] == 0)
        StepAt[c] = Mgr.Level.TimeSeconds;
}

// ---------------------------------------------------------------------------
// Counters
// ---------------------------------------------------------------------------

// The partner has come to this map: tell what has counted so far.
function Meet()
{
    MeetNext = 0;
    if (!Mgr.bIsHost)
        MeetNext = NumCounters;
}

// ... as fast as the connection takes it: first the counters, then who counted.
function MeetTick()
{
    local int i;

    while (MeetNext < NumCounters + NumSrc && Mgr.LinkHasRoom())
    {
        i = MeetNext;
        MeetNext++;
        if (i >= NumCounters)
            Tell(i - NumCounters);
        else if (Kept.Ears[i] != None && Kept.Ears[i].Robin != None)
            TellStep(i);
        else if (Rounds(Kept.Ears[i]))
            Mgr.SendPeer("CT|"$CName[i]$"|=|"$ToGo[i]$"|"$Steps[i]$"|"$TheirSteps[i]);
        else
            Mgr.SendPeer("CT|"$CName[i]$"||"$StartNum[i]$"|0");
    }
}

function Tell(int i)
{
    local Counter n;

    if (Kept.Ears[SrcOf[i]] != None && Kept.Ears[SrcOf[i]].Robin != None)
    {
        if (Ours[i] > 0)
        {
            TellStep(SrcOf[i]);
            Mgr.SendPeer("CT|"$CName[SrcOf[i]]$"|"$SrcName[i]$"|"$Min(Ours[i], MAX_TIMES)$"|0");
        }
        return;
    }
    if (Kept.Ears[SrcOf[i]] != None)
        n = Kept.Ears[SrcOf[i]].Of;
    if (n != None && Ours[i] > 0)
        Mgr.SendPeer("CT|"$CName[SrcOf[i]]$"|"$SrcName[i]$"|"$Min(Ours[i], MAX_TIMES)$"|"$int(n.NumToCount == 0));
}

function int Source(int c, string s)
{
    local int i;

    for (i = 0; i < NumSrc; i++)
        if (SrcOf[i] == c && SrcName[i] == s)
            return i;
    if (NumSrc >= MAX_SOURCES)
        return -1;
    SrcOf[i] = c;
    SrcName[i] = s;
    Ours[i] = 0;
    Theirs[i] = 0;
    Done[i] = 0;
    WantAt[i] = 0;
    NumSrc++;
    return i;
}

static function bool Rounds(CoopCountEar e)
{
    return e != None && e.Of != None && e.Of.bResetWhenDone && e.Of.OriginalNum > 0;
}

// Host: what the guest says it did does not count, now or later.
function Forget(int c, int times)
{
    if (times <= TheirSteps[c] || times > MOST_STEPS)
        return;
    TheirSteps[c] = times;
    Mgr.SendPeer("CT|"$CName[c]$"|=|"$ToGo[c]$"|"$Steps[c]$"|"$times);
}

// CT for a counter that starts over: so often the partner has set it off, or
// (host) where it stands.
function PeerRounds(int c, out string parts[24], int n)
{
    local Counter k;
    local int times, d;
    local bool bFull;

    // (first what was set off here in this very moment)
    for (d = 0; d < Kept.Ears[c].NumHeard; d++)
        Fired(c, Kept.Ears[c], "", World.PartnerHere());
    Kept.Ears[c].NumHeard = 0;
    k = Kept.Ears[c].Of;
    times = int(parts[5]);
    if (parts[4] == "=" && !Mgr.bIsHost && n >= 8)
    {
        d = int(parts[6]);
        if (times < 1 || times > k.OriginalNum || d < 0 || d > MOST_STEPS || int(parts[7]) < 0 || int(parts[7]) > MOST_STEPS)
            return;
        ToGo[c] = times;
        k.NumToCount = times;
        TheirSteps[c] = d;
        d = Steps[c] - int(parts[7]);
        Steps[c] = Max(Steps[c], int(parts[7]));
        // (what the host does not have of ours yet)
        if (d > 0)
        {
            ToGo[c] -= d % k.OriginalNum;
            if (ToGo[c] < 1)
                ToGo[c] += k.OriginalNum;
            k.NumToCount = ToGo[c];
            Mgr.SendPeer("CT|"$CName[c]$"|+|"$Steps[c]$"|0");
        }
        return;
    }
    if (parts[4] != "+" || times <= TheirSteps[c] || times > MOST_STEPS)
        return;
    if (Mgr.bIsHost && (times > TheirSteps[c] + MAX_TIMES || !World.PeerCanSetOff(Kept.Ears[c].Tag)))
    {
        // (else it counts later: CoopExtWorld.LateTick)
        if (!World.bDoubted)
            Forget(c, times);
        return;
    }
    for (d = times - TheirSteps[c]; d > 0; d--)
    {
        ToGo[c]--;
        if (ToGo[c] < 1)
        {
            ToGo[c] = k.OriginalNum;
            bFull = true;
        }
    }
    TheirSteps[c] = times;
    k.NumToCount = ToGo[c];
    // (full in the partner's game by itself: what follows comes from there)
    if (bFull && Mgr.bIsHost && parts[6] != "1")
    {
        Mgr.DebugLog("counter "$CName[c]$": full by both together");
        k.NumToCount = 1;
        k.Trigger(Mgr.Player, Mgr.Player);
    }
}

// Something has set off a counter in our game.
function Fired(int c, CoopCountEar e, string who, bool here)
{
    local int i;
    local Actor a;

    if (Rounds(e))
    {
        // (it has counted already; ToGo: how far it was before)
        Steps[c]++;
        ToGo[c]--;
        if (ToGo[c] <= 0)
            ToGo[c] = e.Of.OriginalNum;
        if (here)
            Mgr.SendPeer("CT|"$CName[c]$"|+|"$Steps[c]$"|"$int(ToGo[c] == e.Of.OriginalNum));
        return;
    }
    if (e.Robin != None && e.Robin.bLoop)
    {
        e.Advance(Mgr.Player);
        Steps[c]++;
        if (here)
            TellStep(c);
        return;
    }
    if (who == "")
    {
        a = SteppedOn(c, e.Tag);
        if (a != None)
            who = string(a.Name);
    }
    i = -1;
    if (who != "")
        i = Source(c, who);
    if (i < 0)
    {
        if (e.Robin != None)
            e.Advance(Mgr.Player);
        return;
    }
    Ours[i]++;
    if (Ours[i] > Done[i])
    {
        Done[i] = Ours[i];
        if (e.Robin != None)
            e.Advance(Mgr.Player);
    }
    else if (e.Robin == None)
        e.Extra = Max(0, e.Extra - 1);
    if (here && Ours[i] <= MAX_TIMES)
        Tell(i);
}

// A trigger names who stepped on it, not itself: the one that is used up and
// has not counted yet, else the one that works more than once.
function Actor SteppedOn(int c, name ev)
{
    local Trigger t, other;
    local int i;

    foreach Mgr.AllActors(class'Trigger', t)
    {
        if (t.Event != ev)
            continue;
        if (!t.bTriggerOnceOnly)
            other = t;
        else if (!t.bCollideActors)
        {
            i = Source(c, string(t.Name));
            if (i >= 0 && Ours[i] == 0)
                return t;
        }
    }
    return other;
}

function Complete(int c, bool here)
{
    local Counter n;
    local CoopCountEar e;

    e = Kept.Ears[c];
    if (e == None || e.Of == None || e.Of.NumToCount == 0 || Rounds(e))
        return;
    n = e.Of;
    if (DoneAt[c] != 0 && Mgr.Level.TimeSeconds > DoneAt[c])
    {
        n.NumToCount = 0;
        World.SwitchAsAfter(n.Event);
        return;
    }
    if (n.NumToCount > e.Extra)
    {
        FullAt[c] = 0;
        return;
    }
    if (FullAt[c] == 0)
        FullAt[c] = Mgr.Level.TimeSeconds;
    if (bTheySet[c] != 0)
    {
        // (the guest's word alone keeps nothing from happening)
        if (Mgr.bIsHost && Mgr.Level.TimeSeconds < FullAt[c] + SEE_TIME)
            return;
        n.NumToCount = 0;
        if (Mgr.bIsHost)
            World.MakeUp(n.Event);
        else
            World.SwitchAsAfter(n.Event);
        return;
    }
    if (DoneAt[c] != 0 || (here && !Mgr.bIsHost && Mgr.Level.TimeSeconds < FullAt[c] + HOST_TIME))
        return;
    Mgr.DebugLog("counter "$CName[c]$": complete by both together");
    n.NumToCount = 1;
    n.Trigger(Mgr.Player, Mgr.Player);
    if (here)
        Mgr.SendPeer("CT|"$CName[c]$"||0|1");
}

// Creatures that vanish in a despawner count here.
function bool ThrownOut(name ev)
{
    local Despawner d;

    foreach Mgr.AllActors(class'Despawner', d)
        if (d.EventName == ev)
            return true;
    return false;
}

// Host: a creature that counts by its end, and still lives here. The guest's
// word alone does not count it; its end comes by its own message.
function bool Alive(string who)
{
    local int i;

    i = Foes.FindFoe(who);
    return i >= 0 && Foes.bGone[i] == 0 && Foes.Kept.Foes[i] != None && !Foes.Kept.Foes[i].bDeleteMe;
}

// So often this can set off a counter.
static function int MostOf(Actor a)
{
    if ((Trigger(a) != None && Trigger(a).bTriggerOnceOnly) || (Mover(a) != None && Mover(a).bTriggerOnceOnly)
        || (CutScene(a) != None && CutScene(a).bPlayOnce) || HPawn(a) != None || a.IsA('HDiffindo'))
        return 1;
    return MAX_TIMES;
}

// This actor sets off that counter according to the map.
static function bool SetsOff(Actor a, name ev)
{
    local int k;

    if (a == None || ev == '')
        return false;
    if (a.Event == ev)
        return true;
    if (Dispatcher(a) != None)
        for (k = 0; k < 8; k++)
            if (Dispatcher(a).OutEvents[k] == ev)
                return true;
    if (RoundRobin(a) != None)
        for (k = 0; k < ArrayCount(RoundRobin(a).OutEvents); k++)
            if (RoundRobin(a).OutEvents[k] == ev)
                return true;
    return false;
}

// Host, CoopExtSolve: not complete yet (a sequence that starts over never is).
function bool Unfinished(int c)
{
    local CoopCountEar e;

    e = Kept.Ears[c];
    if (e == None)
        return false;
    if (e.Robin != None)
        return !e.Robin.bLoop && e.Step < StepsOf(e.Robin);
    return e.Of != None && e.Of.NumToCount > 0 && DoneAt[c] == 0 && !Rounds(e);
}

// What it sends when it goes on.
function name NextEvent(int c)
{
    if (Kept.Ears[c].Robin != None)
        return Kept.Ears[c].Robin.OutEvents[Kept.Ears[c].Step];
    return Kept.Ears[c].Of.Event;
}

// Host: full, or a step further, though not all has come together.
function Finish(int c)
{
    local CoopCountEar e;

    e = Kept.Ears[c];
    if (e.Robin != None)
    {
        e.Advance(Mgr.Player);
        if (World.PartnerHere())
            TellStep(c);
        return;
    }
    e.Of.NumToCount = 1;
    e.Of.Trigger(Mgr.Player, Mgr.Player);
    if (World.PartnerHere())
        Mgr.SendPeer("CT|"$CName[c]$"||0|1");
}

// CT from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    local int c, i, times;
    local Actor a;
    local Counter k;
    local name ev;

    if (parts[2] != "CT")
        return false;
    if (n < 7 || Mgr.Player == None)
        return true;
    Build();
    if (!World.Hears())
        return true;
    Tokens = FMin(BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    for (c = 0; c < NumCounters; c++)
        if (CName[c] == parts[3])
            break;
    if (c == NumCounters || Kept.Ears[c] == None || (Kept.Ears[c].Of == None && Kept.Ears[c].Robin == None))
        return true;
    k = Kept.Ears[c].Of;
    if (Rounds(Kept.Ears[c]))
    {
        PeerRounds(c, parts, n);
        return true;
    }
    ev = Kept.Ears[c].Tag;
    times = int(parts[5]);
    if (parts[4] == "?" || parts[4] == "=")
    {
        if (Mgr.bIsHost)
            return true;
        if (parts[4] == "?")
        {
            if (AgainAt == 0)
                AgainAt = Mgr.Level.TimeSeconds + ASK_TIME;
        }
        else if (k == None && Kept.Ears[c].Robin.bLoop && times >= 0 && int(parts[6]) >= 0 && int(parts[6]) <= MOST_STEPS)
        {
            Kept.Ears[c].Step = times % Max(1, StepsOf(Kept.Ears[c].Robin));
            Steps[c] = int(parts[6]);
            bMetStep[c] = 1;
            StepAt[c] = 0;
        }
        return true;
    }
    if (k == None && parts[4] == "")
    {
        PeerStep(c, times, int(parts[6]));
        return true;
    }
    if (k == None && Kept.Ears[c].Robin.bLoop)
        return true;
    if (parts[4] == "")
    {
        if (parts[6] == "1")
        {
            bTheySet[c] = 1;
            if (!Mgr.bIsHost)
                DoneAt[c] = Mgr.Level.TimeSeconds;
        }
        else if (!Mgr.bIsHost && times >= 0 && times <= k.OriginalNum && times != StartNum[c])
        {
            // the host's map had started with another count
            if (k.NumToCount > 0)
                k.NumToCount = Clamp(int(k.NumToCount) + times - StartNum[c], 0, k.OriginalNum);
            StartNum[c] = times;
        }
        return true;
    }
    if (Len(parts[4]) > 40 || times < 1 || times > MAX_TIMES)
        return true;
    // (nothing new, wherever they are)
    if (Mgr.bIsHost && times <= Known(c, parts[4]))
        return true;
    i = Foes.FindFoe(parts[4]);
    if (i >= 0)
    {
        // (it may be gone here already; each creature counts once)
        if (times != 1 || (Foes.FEvent[i] != ev && !SetsOff(Foes.Kept.Foes[i], ev)
            && (Foes.bThrown[i] == 0 || !ThrownOut(ev))))
            return true;
        a = Foes.Kept.Foes[i];
        if (Mgr.bIsHost && a != None && Foes.bGone[i] == 0 && !MayCount(a))
        {
            TooFar(c, a);
            return true;
        }
    }
    else
    {
        a = Mgr.FindActorByName(parts[4]);
        if (!SetsOff(a, ev) || (Mgr.bIsHost && Foes.Listed(a)))
            return true;
        if (Mgr.bIsHost && !MayCount(a))
        {
            TooFar(c, a);
            return true;
        }
        times = Min(times, MostOf(a));
    }
    i = Source(c, parts[4]);
    if (i < 0 || times <= Theirs[i])
        return true;
    Theirs[i] = times;
    if (Theirs[i] > Done[i])
    {
        WantAt[i] = Mgr.Level.TimeSeconds + GRACE;
        if (k == None)
            WantAt[i] = Mgr.Level.TimeSeconds + STEP_GRACE;
    }
    if (k == None)
        return true;
    // (the guest's word alone ends nothing: the host counts for itself)
    if (parts[6] == "1")
    {
        bTheySet[c] = 1;
        if (!Mgr.bIsHost)
            DoneAt[c] = Mgr.Level.TimeSeconds + GRACE;
    }
    return true;
}
