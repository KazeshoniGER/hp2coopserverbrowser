//================================================================================
// CoopExtTimers - "make it in time": both players have the same clock.
//
// A countdown starts in the game of the player who sets it off. It is told to
// the partner (TM), whose clock starts, too, and goes by the host's from then
// on: the host's running out is what counts, and what follows from it (the map
// starts again) reaches both as always.
//   TM|clock|1 or 0 (runs or not)|tenths of a second left
// The score of a challenge falls by the second: a clock, too. The host's counts.
//   TS|score
// The bean room gives half its time: two collect there.
//
// From the partner only: a clock of this map, on or off. The guest sets one
// off only near what does so on the map (never one that a cutscene or the start
// of the level sets off), and never says how much time is left.
//================================================================================

class CoopExtTimers extends Object;

const MAX_CLOCKS = 8;
const TELL_EVERY = 2.0;     // the host says how much is left
const OFF_BY = 0.7;         // the guest's clock may differ by so much
const LAST_BIT = 0.4;       // the guest's clock waits here for the host's to run out
const HOST_TIME = 5.0;      // ... if that has said something in this time
const SCORE_BY = 2;         // the guest's score may differ by so much
const MAX_SCORE = 20000;
const RATE = 5.0;           // messages about clocks a second we take from the partner
const BURST = 15.0;
const HALVED = 'CoopHalved';// this clock has been halved (a save keeps it)
const TWICE = 1.5;          // the same switch, set off in both games: counts once

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtWorld World;
var LevelInfo ForLevel;

var string TName[8];
var byte bRuns[8];          // at our last look
var byte bUntold[8];        // started or stopped here while they did not hear it
var float PeerAt[8];        // when the partner's word changed it here
var float HeardAt[8];       // guest: the host's last word about it
var int NumClocks, NextOne;
var float TellAt, ScoreAt, ScoreHeardAt;
var int ScoreOff;           // guest: so often in a row it was another
var bool bPartnerHere;
var float Tokens, TokensAt;

function Init(CoopManager m, CoopExtWorld w)
{
    Mgr = m;
    World = w;
    LevelReset();
}

function LevelReset()
{
    ForLevel = None;
    NumClocks = 0;
    NextOne = 0;
    TellAt = 0;
    ScoreAt = 0;
    ScoreHeardAt = -100;
    ScoreOff = 0;
    bPartnerHere = false;
    Tokens = BURST;
    TokensAt = 0;
}

function LinkReset()
{
    bPartnerHere = false;
}

function Build()
{
    local CountdownTimerManager t;
    local ChallengeScoreManager s;

    if (ForLevel == Mgr.Level)
        return;
    LevelReset();
    ForLevel = Mgr.Level;
    foreach Mgr.AllActors(class'CountdownTimerManager', t)
        if (NumClocks < MAX_CLOCKS && !t.bDeleteMe)
        {
            Kept.Clocks[NumClocks] = t;
            TName[NumClocks] = string(t.Name);
            bRuns[NumClocks] = byte(Runs(t));
            bUntold[NumClocks] = 0;
            PeerAt[NumClocks] = -100;
            HeardAt[NumClocks] = -100;
            NumClocks++;
        }
    Kept.Score = None;
    foreach Mgr.AllActors(class'ChallengeScoreManager', s)
    {
        Kept.Score = s;
        break;
    }
}

static function bool Runs(CountdownTimerManager t)
{
    return t.IsInState('CountingDown');
}

function Tell(int i)
{
    local CountdownTimerManager t;
    local int left;

    t = Kept.Clocks[i];
    if (Runs(t))
        left = int(t.fCountdownTime * 10);
    Mgr.SendPeer("TM|"$TName[i]$"|"$int(Runs(t))$"|"$left);
}

function Tick(float dt)
{
    local int i;
    local bool here;
    local float now;
    local CountdownTimerManager t;

    Build();
    if (Mgr.Player == None)
        return;
    if (Kept.Score != None && World.PartnerHere())
        ScoreTick();
    if (NumClocks == 0)
        return;
    now = Mgr.Level.TimeSeconds;
    here = World.PartnerHere();
    for (i = 0; i < NumClocks; i++)
    {
        t = Kept.Clocks[i];
        if (t == None || t.bDeleteMe)
            continue;
        if (Mgr.bConnected && t.Group != HALVED && Runs(t) && t.IsA('BeanRoomTimerManager'))
            Halve(t);
        if (here && !Mgr.bIsHost && Runs(t) && now - HeardAt[i] < HOST_TIME)
            t.fCountdownTime = FMax(t.fCountdownTime, LAST_BIT);
        if (Runs(t) == (bRuns[i] != 0))
        {
            if (here && bUntold[i] != 0)
            {
                bUntold[i] = 0;
                Tell(i);
            }
            continue;
        }
        if (here && now - PeerAt[i] < TWICE)
        {
            // (the switch works in our game as well, a moment later)
            Set(i, bRuns[i] != 0);
            continue;
        }
        bRuns[i] = byte(Runs(t));
        bUntold[i] = byte(!here && Mgr.bConnected);
        if (here)
            Tell(i);
    }
    if (!here)
    {
        bPartnerHere = false;
        return;
    }
    if (Mgr.bIsHost && (!bPartnerHere || now - TellAt > TELL_EVERY / NumClocks) && Mgr.LinkHasRoom())
    {
        TellAt = now;
        NextOne = (NextOne + 1) % NumClocks;
        t = Kept.Clocks[NextOne];
        if (t != None && !t.bDeleteMe)
            Tell(NextOne);
    }
    bPartnerHere = true;
}

// Once for each clock, whenever the second player is there: what is left goes
// down with it. (The guest's goes by the host's from then on.)
function Halve(CountdownTimerManager t)
{
    t.Group = HALVED;
    t.fDuration = t.GetTimerDuration() / 2;
    if (Mgr.bIsHost)
        t.fCountdownTime /= 2;
    else
        t.fCountdownTime = FMin(t.fCountdownTime, t.fDuration);
    Mgr.LogMsg("clock "$t.Name$": half the time for two, "$t.fDuration$" s");
}

// The score as it counts down, or after the last star, before it is added up.
static function bool ScoreOpen(ChallengeScoreManager s)
{
    return s.nCurrScore > 0 && (s.IsInState('ChallengeInProgress') || s.IsInState('Idle'));
}

function ScoreTick()
{
    local ChallengeScoreManager s;
    local float now;

    s = Kept.Score;
    now = Mgr.Level.TimeSeconds;
    if (!ScoreOpen(s))
        return;
    if (!Mgr.bIsHost)
    {
        // (the host's time runs out, not ours)
        if (s.nCurrScore < 2 && now - ScoreHeardAt < HOST_TIME)
            s.nCurrScore = 2;
    }
    else if (now - ScoreAt > TELL_EVERY && Mgr.LinkHasRoom())
    {
        ScoreAt = now;
        Mgr.SendPeer("TS|"$s.nCurrScore);
    }
}

function PeerScore(int score)
{
    local ChallengeScoreManager s;

    s = Kept.Score;
    if (s == None || Mgr.bIsHost || !ScoreOpen(s) || score < 1 || score > MAX_SCORE)
        return;
    ScoreHeardAt = Mgr.Level.TimeSeconds;
    // (a star just taken counts a moment later in one of the games)
    if (Abs(score - s.nCurrScore) <= SCORE_BY)
        ScoreOff = 0;
    else if (++ScoreOff >= 2)
    {
        ScoreOff = 0;
        Mgr.DebugLog("score "$s.nCurrScore$" to the host's "$score);
        s.nCurrScore = score;
    }
}

function Set(int i, bool bOn)
{
    local CountdownTimerManager t;
    local Trigger s;

    t = Kept.Clocks[i];
    bRuns[i] = byte(bOn);
    bUntold[i] = 0;
    if (Runs(t) == bOn)
        return;
    if (!bOn)
    {
        t.StopCountDown();
        return;
    }
    t.StartCountDown();
    // What starts it once must not come again here: that would stop it.
    if (t.Tag != '')
        foreach Mgr.AllActors(class'Trigger', s)
            if (s.Event == t.Tag && s.bTriggerOnceOnly && s.bCollideActors)
                s.SetCollision(false);
}

function bool PeerMessage(out string parts[24], int n)
{
    local int i;
    local bool bOn;
    local float left, now;
    local CountdownTimerManager t;

    if (parts[2] == "TS")
    {
        if (n >= 4 && ForLevel == Mgr.Level && World.Hears())
            PeerScore(int(parts[3]));
        return true;
    }
    if (parts[2] != "TM")
        return false;
    if (n < 6 || ForLevel != Mgr.Level || Mgr.Player == None || !World.Hears())
        return true;
    Tokens = FMin(BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    for (i = 0; i < NumClocks; i++)
        if (TName[i] == parts[3])
            break;
    if (i == NumClocks)
        return true;
    t = Kept.Clocks[i];
    if (t == None || t.bDeleteMe)
        return true;
    now = Mgr.Level.TimeSeconds;
    bOn = parts[4] == "1";
    // (we have just changed it ourselves: the partner does not know yet)
    if (Runs(t) != (bRuns[i] != 0) || (!Mgr.bIsHost && bUntold[i] != 0))
        return true;
    if (Mgr.bIsHost)
    {
        if (Runs(t) == bOn || now - PeerAt[i] < TWICE || !World.PeerCanSetOff(t.Tag, true))
            return true;
    }
    else
        HeardAt[i] = now;
    if (Runs(t) != bOn)
    {
        PeerAt[i] = now;
        Set(i, bOn);
        Mgr.LogMsg("clock "$TName[i]$" as in "$Mgr.RemoteName$"'s game: "$bOn);
    }
    if (bOn && !Mgr.bIsHost)
    {
        left = FClamp(class'CoopManager'.static.PeerFloat(parts[5], 100000) / 10, LAST_BIT, t.GetTimerDuration());
        if (Abs(left - t.fCountdownTime) > OFF_BY)
            t.fCountdownTime = left;
    }
    return true;
}
