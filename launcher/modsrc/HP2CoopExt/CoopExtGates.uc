//================================================================================
// CoopExtGates - doors and bars that shut for good behind the players.
//
// Nearly every map has bars that shut once and stay shut, so that nobody
// goes back. They are made for one player: with two, the first one shuts
// them in front of the second, or even in front of both (the trigger often
// reaches through the bars). So such a door waits: its trigger is held back,
// and it shuts when both are really through, or HOLD_TIME after the first (or after it
// wanted to shut with nobody through).
// Whatever else shuts a doorway for good (a cutscene, a dispatcher, a
// counter, a trigger that does more than that) goes on as always; there the
// door itself waits (CoopDoorWait) until both are on the same side.
//
// For the rest (nobody came after, doors we do not hold), when one has shut:
// - who set it off while still in front of it (its trigger reaches through
//   the bars) is put behind it, to the middle of that trigger;
// - else, if the partner's way led through it and ours did not, we are put
//   beside the partner.
// Each game knows its own player's way (CoopExtTrail), tells the partner on
// which side of the door it ended (GATE) and moves only its own player: so
// never both at once. The partner can only name a door of this map that has
// just shut here too and that we saw them go through; every door moves us
// once at most, and all together once in MOVE_EVERY.
//
// No list of names: this goes for every door of every map that nobody can
// open again, and for lifts that go only once (who missed it is brought).
//================================================================================

class CoopExtGates extends Object;

const PLATE_WAY = 24.0;       // what moves no further than this is a foot plate, no door
const MAX_GATES = 256;
const SCAN_EVERY = 0.1;
const TRIGGER_AFTER = 0.3;    // shut this long: who stands in the trigger
const PARTNER_AFTER = 1.2;    // ... then who is left outside (the partner's own move is seen by then)
const TELL_EVERY = 1.0;
const MOVE_EVERY = 15.0;
const MAX_HELD = 32;
const MAX_WAIT = 32;
const STEP_UP = 26.0;         // one walks over what is lower
const CLEAR = 200.0;          // nobody this far above or below a door that is measured
const SIDE_WALL = 256.0;      // a doorway has walls this near on both sides
const DOOR_FLOOR = 200.0;     // ... and a floor this near
const DOOR_HALF = 160.0;      // through a doorway: this near to its middle
const LATE_EVENT = 10.0;      // the partner's game shut it: our own event for that comes this late at most
const LIFT_AWAY = 150.0;      // a lift this far from us has left without us
const SAFE_DROP = 512.0;      // the game's own height from which a fall hurts
const HOLD_TIME = 180.0;      // a door waits this long for the second player
const HOLD_AGAIN = 3.0;       // somebody stood too near to measure a door: looked at again after this
const MEASURE_TRIES = 4;      // ... so often at most
const THROUGH = 48.0;         // so far behind the shut door one is through
const DOORWAY = 300.0;        // near it: who goes back is not through any more
const LOOK_ACROSS = 90.0;     // the doorway is free this far to both sides
const HELD_MARK = 'CoopHeld'; // Group of a held trigger (also in a save)
const SAME_SIDE = 4.0;        // shut this long and both on one side: done
const GIVE_UP = 60.0;         // looked at this long at most (cutscene, partner in the air)
const TRIGGER_MARGIN = 64.0;  // stands beside a trigger rather than in it
const ASIDE = 64.0;           // a bar's own middle may be at its edge
const HEIGHT = 128.0;         // a rising or falling bar ends this near to its trigger's height
const GONE_AFTER = 5.0;       // a partner silent for longer does not come any more
const NEAR_GATE = 1000.0;     // only this part of a way is looked at
const PAST = 40.0;            // through it: this far behind where it was hit
const FLOOR = 200.0;          // the partner stands on something

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtWorld World;
var CoopExtUnstuck Unstuck;
var LevelInfo ForLevel;

var CoopExtTrail Mine, Theirs;
var int Gate[256];             // number of the mover (CoopKeep.MoverAt)
var int LookFrom;             // Tick: each door gets its turn
var byte KeyWas[256];
var byte KeyFrom[256];        // where it stood before that
var float ShutAt[256];         // 0: nothing to look at
var byte bStood[256];          // we stood in its trigger as it began to move
var vector StoodAt[256];       // ... the middle of that trigger
var byte bTrigDone[256];       // looked at its triggers
var byte bMoved[256];          // moved us once already
var byte bRode[256];           // on it while it moved: 1 the partner, 2 we
var byte Side[256];            // the partner has gone through it: 1 no, 2 yes, 0 not told yet
var float ToldAt[256];
var int NumGates;
var float ScanAt;
var float MovedAt;

var vector HeldAt[32];        // middle of the doorway
var vector HeldDir[32];       // through it, to the trigger's side
var byte bMeIn[32], bThemIn[32]; // is through
var float FirstAt[32];        // the first one is through since, 0 = nobody
var float NoneAt[32];         // somebody stands in the trigger, nobody is through, since
var int HeldGate[32];         // number of the mover (CoopKeep.MoverAt)
var int NumHeld;
var int ShutGate[32];         // Kept.Shutters: number of the mover
var int ShutKey[32];          // where this trigger sends it
var vector ShutterAt[32], ShutterDir[32];
var byte bShutMe[32], bShutThem[32];
var int NumShut;
var bool bShutters;           // looked for them on this level
var float ShuttersAt;
var float HereAt;             // the partner was here last
var bool bHolding;            // looked for them on this level
var bool bHoldAgain;          // ... not all could be measured
var float HoldAt;             // ... looked last
var int HoldTries;            // ... so often
var string WhyNot;            // ShutsDoorway: what spoke against it
var string MsgLocked;

var vector Spot[18], SpotDir[18]; // FindSpots' answer
var int NumSpots;
var int TryNext;
var float TryAt;
var byte bTryWait[256];       // may this door wait? (looked at one by one)
var int WaitGate[32];         // doors that wait themselves, -1: free
var int WaitKey[32];          // where it stands open
var vector WaitAt[32], WaitDir[32];   // middle of the doorway, through it
var byte bWaitMe[32], bWaitThem[32];
var float WaitSince[32];      // it wants to shut since (and the first one is through)
var byte bWaitWas[32];        // somebody was through since
var float WaitLook[32];
var float LateUntil[32];      // shut by the partner's game: until then our event is swallowed

function Init(CoopManager m, CoopExtWorld w, CoopExtUnstuck u)
{
    Mgr = m;
    World = w;
    Unstuck = u;
    Mine = new class'CoopExtTrail';
    Theirs = new class'CoopExtTrail';
    MsgLocked = Mgr.Text("MsgLockedToPartner");
    LevelReset();
}

// (time goes on while the game is paused; a door that waits does not)
function PausedTick(float dt)
{
    local int i;

    for (i = 0; i < NumGates; i++)
        if (ShutAt[i] != 0)
            ShutAt[i] += dt;
    for (i = 0; i < NumHeld; i++)
        if (FirstAt[i] != 0)
            FirstAt[i] += dt;
    for (i = 0; i < NumHeld; i++)
        if (NoneAt[i] != 0)
            NoneAt[i] += dt;
    for (i = 0; i < ArrayCount(WaitSince); i++)
        if (WaitSince[i] != 0)
            WaitSince[i] += dt;
}

function LevelReset()
{
    local int i;

    ForLevel = None;
    NumGates = 0;
    NumHeld = 0;
    NumShut = 0;
    bShutters = false;
    ShuttersAt = 0;
    for (i = 0; i < MAX_WAIT; i++)
        WaitGate[i] = -1;
    bHolding = false;
    bHoldAgain = false;
    HoldTries = 0;
    ScanAt = 0;
    MovedAt = -100;
    TryAt = 0;
    HereAt = -100;
    Mine.Clear();
    Theirs.Clear();
}

// The movers of this level that something sets off (which of them stay shut
// for good is looked at when they move).
function Build()
{
    local int i;
    local Mover m;
    local Trigger t;
    local ElevatorTrigger e;
    local CoopDoorWait w;

    LevelReset();
    ForLevel = Mgr.Level;
    // a save made while doors waited: as the map has them (held again below)
    foreach Mgr.AllActors(class'Trigger', t)
        if (t.Group == HELD_MARK)
        {
            // (a shutter: ShutterTick)
            if (!t.bCollideActors)
                t.SetCollision(true);
            Release(t);
        }
    foreach Mgr.AllActors(class'ElevatorTrigger', e)
        if (e.Group == HELD_MARK)
            FreeShutter(e);
    foreach Mgr.AllActors(class'CoopDoorWait', w)
    {
        WakeDoor(w.Tag, w.bFired);
        w.Destroy();
    }
    for (i = 0; i < World.NumMovers && NumGates < MAX_GATES; i++)
    {
        m = Kept.MoverAt(i);
        if (m == None || !SetOff(m) || Known(m))
            continue;
        Gate[NumGates] = i;
        KeyWas[NumGates] = m.KeyNum;
        ShutAt[NumGates] = 0;
        Side[NumGates] = 0;
        bTrigDone[NumGates] = 0;
        bStood[NumGates] = 0;
        bRode[NumGates] = 0;
        bMoved[NumGates] = 0;
        bTryWait[NumGates] = 1;
        NumGates++;
    }
    Mgr.LogMsg("gates: "$NumGates$" doors and lifts");
}

// The leaves of one door count as one: the first of them stands for all.
function bool Known(Mover m)
{
    local int i;

    for (i = 0; i < NumGates; i++)
        if (SameDoor(Kept.MoverAt(Gate[i]), m))
            return true;
    return false;
}

function bool SameDoor(Mover a, Mover b)
{
    return a == b || (a != None && a.Tag == b.Tag && VSize(ShutPlace(a) - ShutPlace(b)) < DOORWAY);
}

function vector ShutPlace(Mover m)
{
    return m.BasePos + m.KeyPos[World.LastKey(m)];
}

// m went up or down far, like a lift (many are made like doors).
function bool Rises(int i, Mover m)
{
    return IsLift(m) || Abs(m.KeyPos[m.KeyNum].Z - m.KeyPos[KeyFrom[i]].Z) > LIFT_AWAY;
}

function bool IsLift(Mover m)
{
    return m.InitialState == 'ElevatorTriggerGradual' || m.InitialState == 'ElevatorTrigger';
}

// It only sinks or shifts a little, like a foot plate: nobody is shut out.
function bool IsPlate(Mover m)
{
    local int k;

    for (k = World.LastKey(m); k > 0; k--)
        if (VSize(m.KeyPos[k] - m.KeyPos[0]) > PLATE_WAY || m.KeyRot[k] != m.KeyRot[0])
            return false;
    return true;
}

// Doors and lifts that an event moves (not crates, not what one opens by
// walking into it, not what moves all the time).
function bool SetOff(Mover m)
{
    if (m.IsA('GridMover') || m.Tag == '' || m.NumKeys < 2)
        return false;
    return !IsPlate(m) && (IsLift(m) || m.InitialState == 'TriggerToggle' || m.InitialState == 'TriggerOpenTimed'
        || m.InitialState == 'TriggerControl' || m.InitialState == 'TriggerPound');
}

// It stays where it is or goes next: it moves only once, or no player can
// set it off again.
function bool ForGood(Mover m)
{
    return (m.InitialState == 'TriggerOpenTimed' && m.bTriggerOnceOnly) || !Usable(m.Tag, 0);
}

// Only a spell, a counter or the like moves it: that opens a way (a secret,
// a riddle done). What shuts behind the players is set off by walking, or by
// a cutscene, which no event shows.
function bool ByRiddle(Mover m)
{
    return Causes(m.Tag, vect(100000,0,0), 0) == 4;
}

// Something a player can use again and again sends this event, also through
// a dispatcher. What works once (a trigger, an enemy, a rope, a counter) and
// cutscenes are not meant: a player shut out cannot rely on them.
function bool Usable(name ev, int depth)
{
    local Actor a;
    local bool bSends;
    local int k;

    if (ev == '')
        return false;
    if (depth > 3)
        return true;
    foreach Mgr.AllActors(class'Actor', a)
    {
        bSends = a.Event == ev;
        if (Dispatcher(a) != None)
            for (k = 0; k < 8; k++)
                bSends = bSends || Dispatcher(a).OutEvents[k] == ev;
        else if (RoundRobin(a) != None && RoundRobin(a).bLoop)
            for (k = 0; k < ArrayCount(RoundRobin(a).OutEvents); k++)
                bSends = bSends || RoundRobin(a).OutEvents[k] == ev;
        if (!bSends)
            continue;
        if (Trigger(a) != None)
        {
            if (!Trigger(a).bTriggerOnceOnly && Trigger(a).bInitiallyActive && (a.bCollideActors || a.Group == HELD_MARK))
                return true;
        }
        else if (ElevatorTrigger(a) != None)
        {
            if (a.bCollideActors || a.Group == HELD_MARK)
                return true;
        }
        else if (a.IsA('LumosTrigger'))
            return true;
        else if (Mover(a) != None && !SetOff(Mover(a)))
        {
            if (!Mover(a).bTriggerOnceOnly)
                return true;
        }
        else if ((Mover(a) != None || Dispatcher(a) != None || RoundRobin(a) != None) && a.Tag != ev && Usable(a.Tag, depth + 1))
            return true;
    }
    return false;
}

function Tick(float dt)
{
    local int i, k, first, looked;
    local Mover m;
    local float now;

    if (Mgr.Player == None || World.ForLevel != Mgr.Level)
        return;
    if (ForLevel != Mgr.Level)
        Build();
    now = Mgr.Level.TimeSeconds;
    if (now < ScanAt)
        return;
    ScanAt = now + SCAN_EVERY;
    Mine.Walk(Mgr.Player.Location, Theirs, Mgr.RLoc, World.bPartnerHere);
    if (World.bPartnerHere)
        Theirs.Walk(Mgr.RLoc, Mine, Mgr.Player.Location, true);
    first = LookFrom;
    for (k = 0; k < NumGates; k++)
    {
        i = (first + k) % NumGates;
        m = Kept.MoverAt(Gate[i]);
        if (m == None || m.bDeleteMe)
            continue;
        if (m.KeyNum == KeyWas[i])
        {
            if (ShutAt[i] == 0)
            {
                bStood[i] = 0;
                bRode[i] = 0;
            }
            continue;
        }
        if (bStood[i] == 0)
            Stands(i, m);
        if (m.bInterpolating)
        {
            if (Mgr.Player.Base == m)
                bRode[i] = bRode[i] | 2;
            if ((bRode[i] & 1) == 0 && World.bPartnerHere && PartnerOn(m))
                bRode[i] = bRode[i] | 1;
            continue;
        }
        // (ForGood looks through all actors: one door a look, however many move)
        if (looked > 0)
            continue;
        looked++;
        LookFrom = i + 1;
        KeyFrom[i] = KeyWas[i];
        KeyWas[i] = m.KeyNum;
        bTryWait[i] = 1;
        if (!ForGood(m) || (!IsLift(m) && ByRiddle(m)))
            continue;
        ShutAt[i] = now;
        ToldAt[i] = now + PARTNER_AFTER - TELL_EVERY;
        Side[i] = 0;
        bTrigDone[i] = 0;
    }
    if (World.bPartnerHere)
        HereAt = now;
    if (World.bPartnerHere && (!bHolding || (bHoldAgain && now - HoldAt > HOLD_AGAIN)))
        HoldDoors();
    for (i = 0; i < NumHeld; i++)
        HeldTick(i, now);
    if (World.bPartnerHere && !bShutters && now >= ShuttersAt)
        FindShutters();
    for (i = 0; i < NumShut; i++)
        ShutterTick(i, now);
    for (i = 0; i < MAX_WAIT; i++)
        if (WaitGate[i] >= 0)
            WaitTick(i, now);
    if (!World.bPartnerHere)
        return;
    // one door at each look, in turn
    for (i = 0; i < NumGates && now >= TryAt; i++)
    {
        TryNext = (TryNext + 1) % NumGates;
        if (bTryWait[TryNext] != 0)
        {
            bTryWait[TryNext] = 0;
            TryWait(TryNext);
            break;
        }
    }
    for (i = 0; i < NumGates; i++)
    {
        if (ShutAt[i] == 0)
            continue;
        if (Mgr.InCutscene())
            ShutAt[i] += SCAN_EVERY;   // nobody can be moved now
        if (now - ShutAt[i] > GIVE_UP)
            ShutAt[i] = 0;
        else if (Look(i, now))
            return;
    }
}

// ---------------------------------------------------------------------------
// Doors that wait for both
// ---------------------------------------------------------------------------

function HoldDoors()
{
    local Trigger t;
    local vector c, d;
    local int k;

    bHolding = true;
    bHoldAgain = false;
    HoldAt = Mgr.Level.TimeSeconds;
    HoldTries++;
    foreach Mgr.AllActors(class'Trigger', t)
    {
        if (NumHeld >= MAX_HELD)
            break;
        // (one that creatures set off, too, is part of a riddle)
        if (t.Event == '' || !t.bCollideActors || t.TriggerType != TT_PlayerProximity || t.Group == HELD_MARK)
            continue;
        if (!t.bInitiallyActive || (t.InitialState != '' && t.InitialState != 'NormalTrigger'))
            continue;
        WhyNot = "";
        if (!ShutsDoorway(t, c, d))
        {
            if (HoldTries == 1 && WhyNot != "")
                Mgr.DebugLog("gates: "$t.Event$" ("$t.Name$") does not wait: "$WhyNot);
            continue;
        }
        for (k = 0; k < NumGates; k++)
            if (Kept.MoverAt(Gate[k]).Tag == t.Event)
                break;
        if (k == NumGates)
            continue;
        HeldGate[NumHeld] = Gate[k];
        t.Group = HELD_MARK;
        t.bInitiallyActive = false;
        Kept.Held[NumHeld] = t;
        HeldAt[NumHeld] = c;
        HeldDir[NumHeld] = d;
        bMeIn[NumHeld] = 0;
        bThemIn[NumHeld] = 0;
        FirstAt[NumHeld] = 0;
        NoneAt[NumHeld] = 0;
        NumHeld++;
        Mgr.LogMsg("gates: "$t.Event$" ("$t.Name$") waits for both");
    }
}

// All this trigger does is to shut one doorway that is open now: its middle
// and the way through it.
function bool ShutsDoorway(Trigger t, out vector c, out vector d)
{
    local Actor a;
    local Mover m;
    local vector p, by, side;
    local int n;
    local bool bRises, bNear;

    c = vect(0,0,0);
    d = vect(0,0,0);
    foreach Mgr.AllActors(class'Actor', a, t.Event)
    {
        if (a.IsA('Sound_FX'))
            continue;
        m = Mover(a);
        if (m == None || !SetOff(m) || m.KeyNum != 0 || m.bInterpolating || !Stays(m))
            return false;
        c += ShutPlace(m);
        by = m.KeyPos[World.LastKey(m)] - m.KeyPos[0];
        n++;
    }
    if (n == 0)
        return false;
    c = c / n;
    foreach Mgr.AllActors(class'Mover', m, t.Event)
        if (VSize(ShutPlace(m) - c) > DOORWAY)
            return false;
    WhyNot = "place";
    p = t.Location - c;
    p.Z = 0;
    bRises = Abs(by.Z) > Abs(by.X) + Abs(by.Y);
    if (Turns(Kept.MoverAt(Doorkeeper(t.Event))))
    {
        // turns: the doorway faces the trigger
        bRises = true;
        if (Abs(c.Z - t.Location.Z) > HEIGHT)
            return false;
        if (Abs(p.X) > Abs(p.Y))
            d.X = 1;
        else
            d.Y = 1;
    }
    else if (bRises)
    {
        // rises or falls (one bar, towards the height of the trigger; a
        // platform or a gate that opens moves away from it): the doorway
        // faces the trigger
        if (n > 1 || Abs(c.Z - t.Location.Z) > HEIGHT || Abs(c.Z - t.Location.Z) >= Abs(c.Z - by.Z - t.Location.Z))
            return false;
        if (Abs(p.X) > Abs(p.Y))
            d.X = 1;
        else
            d.Y = 1;
    }
    else
    {
        // slides: across the slide
        d.X = -by.Y;
        d.Y = by.X;
        d = Normal(d);
    }
    if (p dot d < 0)
        d = -d;
    if (p dot d < THROUGH)
        return false;
    c.Z = t.Location.Z;
    side.X = -d.Y * ASIDE;
    side.Y = d.X * ASIDE;
    WhyNot = "not open";
    if (!Open(t.Event, c, d) && !Open(t.Event, c + side, d) && !Open(t.Event, c - side, d))
        return false;
    foreach Mgr.AllActors(class'Mover', m, t.Event)
        if (!NobodyNear(m, m.Location, ShutPlace(m)))
            bNear = true;
    if (bNear && (bRises || HoldTries <= MEASURE_TRIES))
    {
        WhyNot = "somebody near";
        bHoldAgain = true;
        return false;
    }
    if (bNear)
    {
        // (a player who does not go away: what slides into an open doorway
        // shuts it, measured or not)
        if (Open(t.Event, c, d))
            return true;
        if (!Open(t.Event, c + side, d))
            side = -side;
        c += side;
        return true;
    }
    WhyNot = "leaves the way free";
    if (Shuts(t.Event, c, d))
        return true;
    if (Shuts(t.Event, c + side, d))
        c += side;
    else if (Shuts(t.Event, c - side, d))
        c -= side;
    else
        return false;
    return true;
}

// Measured: free now, and in the way once the door stands at its last place
// (a plate or a hatch in the floor never is).
function bool Shuts(name door, vector c, vector d)
{
    local Mover m;
    local bool bShuts;

    if (!Open(door, c, d))
        return false;
    foreach Mgr.AllActors(class'Mover', m, door)
        PutAtKey(m, World.LastKey(m));
    bShuts = InTheWay(door, c, d);
    foreach Mgr.AllActors(class'Mover', m, door)
        PutAtKey(m, m.KeyNum);
    return bShuts;
}

// The way through is free now, of walls and of the door itself (one that
// opens still stands in it). Another door may stand there: it opens before
// one comes through (the engine names the level, too, where it hits a door).
function bool Open(name door, vector c, vector d)
{
    return FreeOfWalls(c, d) && !InTheWay(door, c, d);
}

function bool FreeOfWalls(vector c, vector d)
{
    local Actor o;
    local Mover m;
    local vector hit, n, a, b, wall;
    local bool bWall;

    a = c + d * LOOK_ACROSS;
    b = c - d * LOOK_ACROSS;
    foreach Mgr.TraceActors(class'Actor', o, hit, n, b, a)
        if (o == Mgr.Level)
        {
            bWall = true;
            wall = hit;
        }
    if (bWall)
        foreach Mgr.TraceActors(class'Mover', m, hit, n, b, a)
            if (VSize(hit - wall) < 8)
                bWall = false;
    return !bWall;
}

function HeldTick(int i, float now)
{
    local Trigger t;
    local Mover m;
    local bool bComing, bMe, bThem, bOver;
    local int k;

    t = Kept.Held[i];
    if (t == None || t.bDeleteMe || t.Group != HELD_MARK)
        return;
    m = Kept.MoverAt(HeldGate[i]);
    if (m == None || m.KeyNum != 0)
    {
        // shut already (by the partner's game)
        LetGo(t.Event);
        return;
    }
    bComing = now - HereAt < GONE_AFTER;
    bMeIn[i] = IsThrough(t, HeldAt[i], HeldDir[i], Mgr.Player.Location, bMeIn[i]);
    if (World.bPartnerHere)
        bThemIn[i] = IsThrough(t, HeldAt[i], HeldDir[i], Mgr.RLoc, bThemIn[i]);
    else if (!bComing)
        bThemIn[i] = 0;
    // a door may have several triggers, and each of us goes through another
    for (k = 0; k < NumHeld; k++)
        if (Kept.Held[k] != None && Kept.Held[k].Event == t.Event)
        {
            bMe = bMe || bMeIn[k] != 0;
            bThem = bThem || bThemIn[k] != 0;
        }
    if (!bMe && !bThem)
    {
        // nobody went through: it shuts all the same in the end
        FirstAt[i] = 0;
        if (NoneAt[i] == 0 && (InTrigger(t, Mgr.Player.Location) || (World.bPartnerHere && InTrigger(t, Mgr.RLoc))))
            NoneAt[i] = now;
        if (NoneAt[i] == 0 || now - NoneAt[i] < HOLD_TIME)
            return;
        BringAlong(HeldGate[i], t);
        bOver = true;
    }
    else
        NoneAt[i] = 0;
    if (FirstAt[i] == 0)
        FirstAt[i] = now;
    if (bComing && !bOver && !(bMe && bThem) && now - FirstAt[i] < HOLD_TIME)
        return;
    Mgr.LogMsg("gates: "$t.Event$" shuts, through: me="$bMe$" partner="$bThem);
    Release(t);
    t.Touch(Mgr.Player);
    LetGo(t.Event);
}

// ---------------------------------------------------------------------------
// Doors that every step into a trigger shuts, but that can be opened again
// (the bars before the Slytherin common room, the padlocked doors of the two
// extra dungeons, the snail gates of the Diffindo challenge): the first one
// through would shut the second one out. The trigger sleeps while the door is
// open, until both are through.
// ---------------------------------------------------------------------------

function FindShutters()
{
    local Actor a;

    bShutters = true;
    ShuttersAt = Mgr.Level.TimeSeconds + HOLD_AGAIN;
    foreach Mgr.AllActors(class'Actor', a)
        if (a.Event != '' && a.bCollideActors && a.Group != HELD_MARK && NumShut < ArrayCount(ShutGate))
        {
            if (ElevatorTrigger(a) != None)
            {
                if (ElevatorTrigger(a).TriggerType == TT_PlayerProximity)
                    AddShutter(a, ElevatorTrigger(a));
            }
            else if (Trigger(a) != None && Trigger(a).TriggerType == TT_PlayerProximity && Trigger(a).bInitiallyActive
                && (a.InitialState == '' || a.InitialState == 'NormalTrigger'))
                AddShutter(a, Sends(a.Event));
        }
}

// The one thing this event does is to send a door to a keyframe.
function ElevatorTrigger Sends(name ev)
{
    local Actor a;
    local ElevatorTrigger e;

    foreach Mgr.AllActors(class'Actor', a, ev)
        if (!a.IsA('Sound_FX'))
        {
            if (e != None || ElevatorTrigger(a) == None)
                return None;
            e = ElevatorTrigger(a);
        }
    return e;
}

function AddShutter(Actor t, ElevatorTrigger e)
{
    local Actor a;
    local Mover m;
    local vector c, d;
    local int g, k;

    if (e == None || e.Event == '' || e.GotoKeyframe < 0)
        return;
    for (k = 0; k < NumShut; k++)
        if (Kept.Shutters[k] == t)
            return;
    foreach Mgr.AllActors(class'Actor', a, e.Event)
        if (ElevatorMover(a) == None || e.GotoKeyframe > World.LastKey(Mover(a))
            || (IsLift(Mover(a)) && !BarsPart(Mover(a), e.GotoKeyframe, c, d)))
            return;
    g = Doorkeeper(e.Event);
    m = Kept.MoverAt(g);
    if (m == None)
        return;
    for (k = 0; k <= World.LastKey(m); k++)
        if (k != e.GotoKeyframe && (IsLift(m) || ShutsBetween(m, k, e.GotoKeyframe, c, d)))
        {
            if ((t.Location - c) dot d < 0)
                d = -d;
            ShutterAt[NumShut] = c;
            ShutterDir[NumShut] = d;
            Kept.Shutters[NumShut] = t;
            ShutGate[NumShut] = g;
            ShutKey[NumShut] = e.GotoKeyframe;
            bShutMe[NumShut] = 0;
            bShutThem[NumShut] = 0;
            NumShut++;
            Mgr.LogMsg("gates: "$e.Event$" ("$t.Name$") shuts only once both are through");
            return;
        }
}

// Bars built like a lift: another piece comes from the opposite side, and at
// this key they meet at c, across the way d. No lift does that. (Not measured:
// lines pass between the bars, and a second gate stands right behind them.)
function bool BarsPart(Mover m, int iShut, out vector c, out vector d)
{
    local Mover o;
    local vector a, b;
    local int k;

    for (k = 0; k <= World.LastKey(m); k++)
    {
        a = m.KeyPos[k] - m.KeyPos[iShut];
        if (Abs(a.Z) > 1 || VSize(a) < THROUGH)
            continue;
        foreach Mgr.AllActors(class'Mover', o, m.Tag)
        {
            b = o.KeyPos[k] - o.KeyPos[iShut];
            if (Abs(b.Z) > 1 || VSize(b) < THROUGH || Normal(a) dot Normal(b) > -0.9)
                continue;
            c = m.BasePos + m.KeyPos[iShut];
            b = o.BasePos + o.KeyPos[iShut] - c;
            b.Z = 0;
            if (VSize(b) > THROUGH)
                continue;
            d.X = -a.Y;
            d.Y = a.X;
            d.Z = 0;
            d = Normal(d);
            return true;
        }
    }
    return false;
}

// The number of the mover that stands for this door, -1: none.
function int Doorkeeper(name door)
{
    local int i;

    for (i = 0; i < NumGates; i++)
        if (Kept.MoverAt(Gate[i]) != None && Kept.MoverAt(Gate[i]).Tag == door)
            return Gate[i];
    return -1;
}

// Measured: at one keyframe the door leaves a doorway free that it shuts at
// the other. (Nobody can be touched: it blocks nothing meanwhile.)
function bool ShutsBetween(Mover m, int iOpen, int iShut, out vector c, out vector d)
{
    local Mover o;
    local vector at, by;
    local int i, n;
    local bool bShuts;

    foreach Mgr.AllActors(class'Mover', o, m.Tag)
    {
        if (o.bInterpolating || !NobodyNear(o, o.BasePos + o.KeyPos[iOpen], o.BasePos + o.KeyPos[iShut]))
        {
            bShutters = false;      // later
            return false;
        }
        at += o.BasePos + o.KeyPos[iShut];
        n++;
    }
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        PutAtKey(o, iOpen);
    by = m.KeyPos[iShut] - m.KeyPos[iOpen];
    if (Turns(m))
        by = vect(0,0,1);
    FindSpots(m.Tag, by, at / n);
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        PutAtKey(o, iShut);
    for (i = 0; i < NumSpots && !bShuts; i++)
        if (InTheWay(m.Tag, Spot[i], SpotDir[i]))
        {
            bShuts = true;
            c = Spot[i];
            d = SpotDir[i];
        }
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        PutAtKey(o, o.KeyNum);
    return bShuts;
}

function ShutterTick(int i, float now)
{
    local Actor t;
    local Mover m;
    local bool bMe, bThem;
    local int k;

    t = Kept.Shutters[i];
    m = Kept.MoverAt(ShutGate[i]);
    if (t == None || t.bDeleteMe || m == None)
        return;
    if (m.KeyNum == ShutKey[i] || now - HereAt >= GONE_AFTER)
    {
        bShutMe[i] = 0;
        bShutThem[i] = 0;
        FreeShutter(t);
        return;
    }
    if (t.Group != HELD_MARK)
    {
        // (one that works only once and has done so stays off)
        if (!t.bCollideActors || !World.bPartnerHere)
            return;
        t.Group = HELD_MARK;
        t.SetCollision(false);
    }
    bShutMe[i] = Behind(i, Mgr.Player.Location, bShutMe[i]);
    if (World.bPartnerHere)
        bShutThem[i] = Behind(i, Mgr.RLoc, bShutThem[i]);
    for (k = 0; k < NumShut; k++)
        if (ShutGate[k] == ShutGate[i] && ShutKey[k] == ShutKey[i])
        {
            bMe = bMe || bShutMe[k] != 0;
            bThem = bThem || bShutThem[k] != 0;
        }
    // (a door on its way takes no new order)
    if (!bMe || !bThem || m.bInterpolating)
        return;
    Mgr.LogMsg("gates: "$m.Tag$" ("$t.Name$") shuts, both are through");
    FreeShutter(t);
    t.Touch(Mgr.Player);
}

function FreeShutter(Actor t)
{
    if (t.Group != HELD_MARK)
        return;
    t.Group = '';
    t.SetCollision(true);
}

// Behind the door and once in its trigger; not any more: before it again.
function byte Behind(int i, vector v, byte bWas)
{
    if ((v - ShutterAt[i]) dot ShutterDir[i] < THROUGH)
        return 0;
    if (bWas != 0 || World.Inside(Kept.Shutters[i], v, Mgr.Player.CollisionRadius, Mgr.Player.CollisionHeight))
        return 1;
    return 0;
}

// It swings open and shut (its keyframes may slide a little besides).
function bool Turns(Mover m)
{
    local int k, yaw;

    if (m == None)
        return false;
    for (k = 1; k < m.NumKeys; k++)
    {
        yaw = (m.KeyRot[k].Yaw - m.KeyRot[0].Yaw) & 65535;
        if (yaw > 4096 && yaw < 61440)
            return true;
    }
    return false;
}

function bool InTrigger(Trigger t, vector v)
{
    return World.Inside(t, v, Mgr.Player.CollisionRadius, Mgr.Player.CollisionHeight);
}

// The door shuts though nobody went through: who is in front of it is put
// behind it (BehindTrigger).
function BringAlong(int mover, Trigger t)
{
    local int i;

    for (i = 0; i < NumGates; i++)
        if (Gate[i] == mover)
        {
            bStood[i] = 1;
            StoodAt[i] = t.Location;
        }
}

// This door has shut: its triggers are done.
function LetGo(name ev)
{
    local int i;

    for (i = 0; i < NumHeld; i++)
        if (Kept.Held[i] != None && Kept.Held[i].Event == ev)
        {
            Release(Kept.Held[i]);
            Kept.Held[i].SetCollision(false);
        }
}

function Release(Trigger t)
{
    t.Group = '';
    t.bInitiallyActive = true;
}

// Through: in the trigger and behind the doorway; not any more: back in it.
function byte IsThrough(Trigger t, vector c, vector d, vector v, byte bWas)
{
    local vector p;
    local float along;

    p = v - c;
    along = p dot d;
    if (along >= THROUGH)
    {
        if (bWas != 0 || InTrigger(t, v))
            return 1;
        return 0;
    }
    p.Z = 0;
    if (VSize(p) < DOORWAY)
        return 0;
    return bWas;
}

// ---------------------------------------------------------------------------
// Doors that wait themselves: whatever sets them off
// ---------------------------------------------------------------------------

// It does not come back by itself, and nobody can set it off again.
function bool Stays(Mover m)
{
    if (m.InitialState == 'TriggerOpenTimed')
        return m.bTriggerOnceOnly;
    return m.InitialState == 'TriggerToggle' && ForGood(m);
}

// This door stands open now and its next move shuts a doorway for good: it
// waits for both.
function TryWait(int g)
{
    local Mover m, o;
    local CoopDoorWait w;
    local vector c, d, by;
    local int k, n, slot;

    m = Kept.MoverAt(Gate[g]);
    if (m == None || m.bDeleteMe || m.bInterpolating || m.Group == HELD_MARK || !Stays(m))
    {
        return;
    }
    if (m.KeyNum != 0 && (m.KeyNum != World.LastKey(m) || m.InitialState == 'TriggerOpenTimed'))
        return;
    for (k = 0; k < NumHeld; k++)
        if (Kept.Held[k] != None && Kept.Held[k].Event == m.Tag && Kept.Held[k].Group == HELD_MARK)
            return;
    slot = -1;
    for (k = 0; k < MAX_WAIT; k++)
        if (WaitGate[k] < 0)
            slot = k;
        else if (Kept.MoverAt(Gate[WaitGate[k]]) != None && Kept.MoverAt(Gate[WaitGate[k]]).Tag == m.Tag)
            return;
    if (slot < 0)
        return;
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
    {
        if (o.KeyNum != m.KeyNum || o.bInterpolating || o.InitialState != m.InitialState)
            return;
        c += NextPlace(o);
        n++;
    }
    c = c / n;
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        if (VSize(NextPlace(o) - c) > DOORWAY)
            return;
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        if (!NobodyNear(o, o.Location, NextPlace(o)))
        {
            bTryWait[g] = 1;   // later
            TryAt = Mgr.Level.TimeSeconds + 1;
            return;
        }
    // only what a player sets off by walking there, or a script: a door that
    // a creature, a spell or a lock moves is part of a riddle and never waits
    k = Causes(m.Tag, c, 0);
    if (k != 0 && ((k & 1) == 0 || (k & 2) != 0))
        return;
    by = m.KeyPos[NextKey(m)] - m.KeyPos[m.KeyNum];
    if (Turns(m))
        by = vect(0,0,1);          // (its doorway may lie either way)
    if (!WillShut(m, by, c, d))
        return;
    w = Mgr.Spawn(class'CoopDoorWait', , m.Tag);
    if (w == None)
        return;
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
    {
        o.Group = HELD_MARK;
        o.GotoState('');
    }
    w.bToggle = m.InitialState == 'TriggerToggle';
    Kept.Waits[slot] = w;
    WaitGate[slot] = g;
    WaitKey[slot] = m.KeyNum;
    WaitAt[slot] = c;
    WaitDir[slot] = d;
    bWaitMe[slot] = 0;
    bWaitThem[slot] = 0;
    WaitSince[slot] = 0;
    bWaitWas[slot] = 0;
    WaitLook[slot] = 0;
    LateUntil[slot] = 0;
    Mgr.LogMsg("gates: door "$m.Tag$" ("$m.Name$") waits for both");
}

// What sends this event, also through others. 1: a player walking there,
// 2: any creature or thing that gets there, 4: something else.
function int Causes(name ev, vector at, int depth)
{
    local Actor a;
    local Trigger t;
    local vector p;
    local bool bSends;
    local int k, what;

    if (ev == '' || depth > 3)
        return 0;
    foreach Mgr.AllActors(class'Actor', a)
    {
        bSends = a.Event == ev;
        if (Dispatcher(a) != None)
            for (k = 0; k < 8; k++)
                bSends = bSends || Dispatcher(a).OutEvents[k] == ev;
        else if (RoundRobin(a) != None)
            for (k = 0; k < ArrayCount(RoundRobin(a).OutEvents); k++)
                bSends = bSends || RoundRobin(a).OutEvents[k] == ev;
        if (!bSends)
            continue;
        t = Trigger(a);
        if (t != None && t.TriggerType == TT_EventOnly)
            what = what | Causes(t.Tag, at, depth + 1);
        else if (t != None && !t.IsA('spellTrigger') && (t.TriggerType == TT_PlayerProximity || t.TriggerType == TT_MainPlayerProximity))
        {
            // (a plate stands where its own trigger is)
            p = t.Location - at;
            p.Z = 0;
            if (VSize(p) < THROUGH)
                what = what | 4;
            else
                what = what | 1;
        }
        else if (t != None && (t.TriggerType == TT_PawnProximity || t.TriggerType == TT_ClassProximity || t.TriggerType == TT_AnyProximity))
            what = what | 2;
        else if (Dispatcher(a) != None || RoundRobin(a) != None || Counter(a) != None || Mover(a) != None)
        {
            k = 0;
            if (a.Tag != ev)
                k = Causes(a.Tag, at, depth + 1);
            // (creatures are counted by other ways than an event, too)
            if (k == 0 && Counter(a) != None)
                k = 4;
            what = what | k;
        }
        else
            what = what | 4;
    }
    return what;
}

function int NextKey(Mover m)
{
    if (m.KeyNum == 0)
        return World.LastKey(m);
    return 0;
}

// Where its next move takes it.
function vector NextPlace(Mover m)
{
    return m.BasePos + m.KeyPos[NextKey(m)];
}

// No player is near these places and nothing stands on the door: it may be
// moved there and back in this frame (creatures: see PutAtKey).
function bool NobodyNear(Mover m, vector here, vector there)
{
    local Pawn p;
    local Actor a;

    foreach Mgr.AllActors(class'Pawn', p)
        if (p.bIsPlayer && (Meets(m, p, here) || Meets(m, p, there)))
            return false;
    foreach Mgr.AllActors(class'Actor', a)
        if (a.Base == m)
            return false;
    return true;
}

static function bool Meets(Mover m, Pawn p, vector at)
{
    local vector d;

    d = p.Location - at;
    return Abs(d.Z) < CLEAR && VSize(d * vect(1,1,0)) < FMax(m.CollisionRadius, 64.0) * 1.42 + p.CollisionRadius + 16.0;
}

// Does the next move of this door shut a doorway? Measured: the ways that
// are free now, then the door is put to its next place for this moment, and
// one of them is blocked. (Not: what opens, a switch, a plate in the floor.)
function bool WillShut(Mover m, vector by, out vector c, out vector d)
{
    local Mover o;
    local int i;
    local bool bShuts;

    FindSpots(m.Tag, by, c);
    if (NumSpots == 0)
        return false;
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        PutAtKey(o, NextKey(o));
    for (i = 0; i < NumSpots && !bShuts; i++)
        if (InTheWay(m.Tag, Spot[i], SpotDir[i]))
        {
            bShuts = true;
            c = Spot[i];
            d = SpotDir[i];
        }
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        PutAtKey(o, o.KeyNum);
    return bShuts;
}

// This door stands in a doorway that would be free without it. Measured
// without moving it (somebody may stand before it).
function bool BlocksWay(Mover m)
{
    local Mover o;
    local vector c;
    local int i, n;
    local byte bCol[16], bAct[16], bPla[16];

    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        if (n < ArrayCount(bCol))
        {
            bCol[n] = byte(o.bCollideActors);
            bAct[n] = byte(o.bBlockActors);
            bPla[n] = byte(o.bBlockPlayers);
            c += o.Location;
            o.SetCollision(false, false, false);
            n++;
        }
    FindSpots(m.Tag, m.KeyPos[World.LastKey(m)] - m.KeyPos[0], m.Location);
    if (NumSpots == 0 && n > 1)
        FindSpots(m.Tag, m.KeyPos[World.LastKey(m)] - m.KeyPos[0], c / n);
    n = 0;
    foreach Mgr.AllActors(class'Mover', o, m.Tag)
        if (n < ArrayCount(bCol))
        {
            o.SetCollision(bCol[n] != 0, bAct[n] != 0, bPla[n] != 0);
            n++;
        }
    for (i = 0; i < NumSpots; i++)
        if (InTheWay(m.Tag, Spot[i], SpotDir[i]))
            return true;
    return false;
}

function PutAtKey(Mover m, int key)
{
    local Mover.EMoverEncroachType was;
    local int hurts;

    was = m.MoverEncroachType;
    hurts = m.EncroachDamage;
    m.MoverEncroachType = ME_ReallyIgnoreWhenEncroach;
    m.EncroachDamage = 0;
    m.SetLocation(m.BasePos + m.KeyPos[key]);
    m.SetRotation(m.BaseRot + m.KeyRot[key]);
    m.MoverEncroachType = was;
    m.EncroachDamage = hurts;
}

// The doorways around c that are free now: walls on both sides, a floor.
// (Lines meet movers, too, so this door must stand elsewhere.)
function FindSpots(name door, vector by, vector c)
{
    local int a, i, z;
    local vector side, p, d, feet, n;

    NumSpots = 0;
    for (a = 0; a < 2; a++)
    {
        side = vect(0,0,0);
        if (Abs(by.Z) <= Abs(by.X) + Abs(by.Y))
        {
            // slides: along the doorway
            if (a > 0)
                return;
            side.X = by.X;
            side.Y = by.Y;
            side = Normal(side);
        }
        else if (a == 0)
            side.X = 1;
        else
            side.Y = 1;
        d.X = -side.Y;
        d.Y = side.X;
        d.Z = 0;
        for (i = 0; i < 3; i++)
            for (z = 0; z < 3; z++)
            {
                p = c + side * (ASIDE * (i * (3 * i - 5) / 2));   // 0, -1, 1
                p.Z += 48 * (z * (3 * z - 5) / 2);
                if (InWall(p) || Mgr.Trace(feet, n, p - vect(0,0,1) * DOOR_FLOOR, p, false) == None)
                    continue;
                p.Z = feet.Z + HalfSize().Z + STEP_UP;
                if (InWall(p) || Mgr.FastTrace(p + side * SIDE_WALL, p) || Mgr.FastTrace(p - side * SIDE_WALL, p)
                    || InWall(p + d * LOOK_ACROSS) || InWall(p - d * LOOK_ACROSS) || !Open(door, p, d))
                    continue;
                Spot[NumSpots] = p;
                SpotDir[NumSpots++] = d;
            }
    }
}

// (a line that starts in something solid is blocked at once)
function bool InWall(vector v)
{
    return !Mgr.FastTrace(v + vect(0,0,4), v);
}

// The door is met by who walks through at c.
function bool InTheWay(name door, vector c, vector d)
{
    local Mover m;
    local vector hit, n;

    foreach Mgr.TraceActors(class'Mover', m, hit, n, c - d * LOOK_ACROSS, c + d * LOOK_ACROSS, HalfSize())
        if (m.Tag == door)
            return true;
    return false;
}

function WaitTick(int k, float now)
{
    local CoopDoorWait w;
    local Mover m;
    local Trigger t;
    local bool bWait, bAny;

    w = Kept.Waits[k];
    m = Kept.MoverAt(Gate[WaitGate[k]]);
    if (m == None || w == None)
    {
        WaitGate[k] = -1;
        return;
    }
    if (LateUntil[k] != 0)
    {
        if (w.bFired || now > LateUntil[k])
            EndWait(k, false);
        return;
    }
    if (m.KeyNum != WaitKey[k] || m.bInterpolating)
    {
        // the partner's game shut it: our own event for that is done with
        if (w.bFired)
            EndWait(k, false);
        else
            LateUntil[k] = now + LATE_EVENT;
        return;
    }
    if (!w.bFired)
    {
        WaitSince[k] = 0;
        return;
    }
    if (now < WaitLook[k])
        return;
    WaitLook[k] = now + 0.3;
    if (now - HereAt < GONE_AFTER)
    {
        t = SetOffBy(m.Tag, WaitAt[k], WaitDir[k]);
        if (t != None)
        {
            // a trigger behind the doorway: both through, as above
            if ((t.Location - WaitAt[k]) dot WaitDir[k] < 0)
                WaitDir[k] = -WaitDir[k];
            bWaitMe[k] = IsThrough(t, WaitAt[k], WaitDir[k], Mgr.Player.Location, WalkedIn(k, Mine, Mgr.Player.Location, bWaitMe[k]));
            bWaitThem[k] = IsThrough(t, WaitAt[k], WaitDir[k], Mgr.RLoc, WalkedIn(k, Theirs, Mgr.RLoc, bWaitThem[k]));
            bWait = bWaitMe[k] == 0 || bWaitThem[k] == 0;
            bAny = bWaitMe[k] != 0 || bWaitThem[k] != 0;
        }
        else
        {
            bAny = true;
            bWait = InDoorway(k, Mgr.Player.Location) || InDoorway(k, Mgr.RLoc)
                || (Passes(k, Mine, Mgr.Player.Location) & 1) != (Passes(k, Theirs, Mgr.RLoc) & 1);
        }
        if (bWait)
        {
            // (from the first one through; who went back out starts it anew,
            // but it never waits without end)
            if (WaitSince[k] == 0 || (bAny != (bWaitWas[k] != 0)))
            {
                WaitSince[k] = now;
                bWaitWas[k] = int(bAny);
            }
            if (now - WaitSince[k] < HOLD_TIME)
                return;
            if (!bAny)
                BringAlong(Gate[WaitGate[k]], t);
        }
    }
    Mgr.LogMsg("gates: door "$m.Tag$" shuts, together="$(!bWait));
    EndWait(k, true);
}

function EndWait(int k, bool bShut)
{
    local name ev;

    ev = Kept.Waits[k].Tag;
    Kept.Waits[k].Destroy();
    Kept.Waits[k] = None;
    WaitGate[k] = -1;
    WakeDoor(ev, bShut);
}

// A door that waited takes events again; bShut: the one it got meanwhile.
function WakeDoor(name ev, bool bShut)
{
    local Mover m;

    foreach Mgr.AllActors(class'Mover', m, ev)
        if (m.Group == HELD_MARK)
        {
            m.Group = '';
            // (one that moves only once and has done so is finished)
            if (m.bTriggerOnceOnly && m.InitialState == 'TriggerOpenTimed' && (m.KeyNum != 0 || m.bInterpolating))
                continue;
            m.GotoState(m.InitialState);
            if (bShut)
                m.Trigger(Mgr.Player, Mgr.Player);
        }
}

// The trigger one walks into that sets off this door, behind or before it.
function Trigger SetOffBy(name ev, vector c, vector d)
{
    local Trigger t;

    foreach Mgr.AllActors(class'Trigger', t)
        if (t.TriggerType == TT_PlayerProximity && VSize(t.Location - c) < NEAR_GATE
            && Abs((t.Location - c) dot d) >= THROUGH && SetsOff(t, ev))
            return t;
    return None;
}

// Already through, or their way led through (they may have run past the
// trigger between two looks).
function byte WalkedIn(int k, CoopExtTrail t, vector v, byte bWas)
{
    if (bWas != 0 || (Passes(k, t, v) & 1) != 0)
        return 1;
    return 0;
}

function bool InDoorway(int k, vector v)
{
    local vector p;

    p = v - WaitAt[k];
    return Abs(p.Z) < DOOR_HALF && VSize(p) < DOOR_HALF && Abs(p dot WaitDir[k]) < THROUGH;
}

// How often a way (up to last) leads through this open doorway.
function int Passes(int k, CoopExtTrail t, vector last)
{
    local int i, n;
    local vector from, p, x;
    local float a, b;

    if (t.N == 0)
        return 0;
    from = t.At(0);
    a = (from - WaitAt[k]) dot WaitDir[k];
    for (i = 1; i <= t.N; i++)
    {
        if (i < t.N)
            p = t.At(i);
        else
            p = last;
        b = (p - WaitAt[k]) dot WaitDir[k];
        if ((a < 0) != (b < 0))
        {
            x = from + (p - from) * (a / (a - b)) - WaitAt[k];
            if (Abs(x.Z) < DOOR_HALF && VSize(x) < DOOR_HALF * 1.4)
                n++;
        }
        from = p;
        a = b;
    }
    return n;
}

// ---------------------------------------------------------------------------
// Doors that have shut
// ---------------------------------------------------------------------------

// Nothing else has our figure.
function bool Free()
{
    return Mgr.Level.Pauser == "" && !Mgr.InCutscene() && !Mgr.CutsceneHeld()
        && (Mgr.bDowned || Mgr.Player.IsInState('PlayerWalking'));
}

// GATE from the partner. True if it was ours.
function bool PeerMessage(out string parts[24], int n)
{
    local int i, k;

    if (parts[2] != "GATE")
        return false;
    if (n < 6 || parts[3] != Mgr.MapName() || ForLevel != Mgr.Level)
        return true;
    k = World.FindMover(parts[4]);
    for (i = 0; i < NumGates; i++)
        if (Gate[i] == k && ShutAt[i] != 0)
        {
            Side[i] = 1 + int(parts[5] == "1");
            break;
        }
    return true;
}

// True: we were moved, or enough looked at for now.
function bool Look(int i, float now)
{
    local Mover m;
    local int s, k;

    m = Kept.MoverAt(Gate[i]);
    if (m == None || m.bDeleteMe || m.bInterpolating)
        return false;
    if (Rises(i, m) && bMoved[i] == 0 && Free() && now - ShutAt[i] > PARTNER_AFTER && now - MovedAt > MOVE_EVERY
        && LeftWithout(i, m) && ToPartner(m))
    {
        Moved(i, now);
        Mgr.LogMsg("gates: "$m.Name$" left without us, brought to "$Mgr.RemoteName);
        Mgr.ShowMsg(MsgLocked, Mgr.RemoteName);
        Mgr.SendPeer("UNSTUCK|1|"$Mgr.MapName());
        return true;
    }
    if (bTrigDone[i] == 0)
    {
        if (now - ShutAt[i] < TRIGGER_AFTER || !Free())
            return false;
        bTrigDone[i] = 1;
        k = bStood[i];
        bStood[i] = 0;
        if (bMoved[i] == 0 && k != 0 && BehindTrigger(i, m))
        {
            Moved(i, now);
            return true;
        }
    }
    if (now - ToldAt[i] < TELL_EVERY)
        return false;
    ToldAt[i] = now;
    s = 1 + (Crossings(Mine, m, Mgr.Player.Location) & 1);
    Mgr.SendPeer("GATE|"$Mgr.MapName()$"|"$string(m.Name)$"|"$(s - 1));
    if (s == Side[i])
    {
        if (now - ShutAt[i] > SAME_SIDE)
            ShutAt[i] = 0;
        return true;
    }
    if (s != 1 || Side[i] != 2 || bMoved[i] != 0 || now - MovedAt < MOVE_EVERY || !Free()
        || (Crossings(Theirs, m, Mgr.RLoc) & 1) == 0 || !ToPartner(m))
        return true;
    Moved(i, now);
    Mgr.LogMsg("gates: "$m.Name$" shut between us, brought to "$Mgr.RemoteName);
    Mgr.ShowMsg(MsgLocked, Mgr.RemoteName);
    Mgr.SendPeer("UNSTUCK|1|"$Mgr.MapName());
    return true;
}

// The partner stands on this lift, or rode on it without us, and is far from us.
function bool LeftWithout(int i, Mover m)
{
    local float down;

    if (Mgr.Player.Base == m || Abs(Mgr.Player.Location.Z - Mgr.RLoc.Z) < LIFT_AWAY)
        return false;
    // (a trapdoor or a lift that went down leaves its shaft open: jump after)
    down = m.KeyPos[KeyFrom[i]].Z - m.KeyPos[m.KeyNum].Z;
    if (down > 0 && down < SAFE_DROP && Mgr.Player.Location.Z > Mgr.RLoc.Z)
        return false;
    return bRode[i] == 1 || PartnerOn(m);
}

function bool PartnerOn(Mover m)
{
    local Mover o;
    local vector hit, n;

    foreach Mgr.TraceActors(class'Mover', o, hit, n, Mgr.RLoc - vect(0,0,1) * FLOOR, Mgr.RLoc)
        if (o == m)
            return true;
    return false;
}

function Moved(int i, float now)
{
    bMoved[i] = 1;
    MovedAt = now;
    ToldAt[i] = now;
}

// Do we stand in a trigger of this door as it begins to move?
function Stands(int i, Mover m)
{
    local Trigger t;

    foreach Mgr.AllActors(class'Trigger', t)
        if (World.Inside(t, Mgr.Player.Location, Mgr.Player.CollisionRadius + TRIGGER_MARGIN, Mgr.Player.CollisionHeight)
            && SetsOff(t, m.Tag))
        {
            bStood[i] = 1;
            StoodAt[i] = t.Location;
            return;
        }
}

function bool SetsOff(Trigger t, name ev)
{
    local Dispatcher d;
    local int k;

    if (t.Event == ev)
        return true;
    if (t.Event == '')
        return false;
    foreach Mgr.AllActors(class'Dispatcher', d, t.Event)
        for (k = 0; k < 8; k++)
            if (d.OutEvents[k] == ev)
                return true;
    return false;
}

// We stood in its trigger, and now the door is between us and the middle
// of that trigger: to that middle.
function bool BehindTrigger(int i, Mover m)
{
    local vector hit, d;

    // (we rode on it: the trigger is far below us, not behind a door)
    d = Mgr.Player.Location - StoodAt[i];
    if (Mgr.Player.Base == m || Abs(d.Z) > VSize(d * vect(1,1,0)))
        return false;
    if (VSize(d) > NEAR_GATE || !Hits(m, StoodAt[i], Mgr.Player.Location, hit)
        || HitBefore(m, KeyFrom[i], StoodAt[i], Mgr.Player.Location))
        return false;
    if (!Unstuck.PlaceAt(StoodAt[i], Mgr.Player.Rotation, true) && !Unstuck.PlaceAt(StoodAt[i] + vect(0,0,40), Mgr.Player.Rotation, true))
        return false;
    Mgr.LogMsg("gates: "$m.Name$" shut in front of us, put behind it");
    return true;
}

// Beside the partner, on their side of the door; not while they are in the
// air or over a drop.
function bool ToPartner(Mover m)
{
    local vector spot, hit;
    local CoopExtCutscene Cut;

    if (Mgr.bRemoteDowned && Mgr.bDowned)
        return false;
    Cut = CoopExtMain(Mgr.Ext).Cut;
    if (!Cut.Ground(Mgr.RLoc, FLOOR))
        return false;
    MovedAt = Mgr.Level.TimeSeconds;   // (not tried every frame)
    spot = Cut.SpotBeside(Mgr.RLoc, Mgr.RRot);
    if ((Hits(m, Mgr.RLoc, spot, hit) || !Cut.MayPut(spot, None) || !Unstuck.PlaceAt(spot, Mgr.RRot, true))
        && (!Cut.MayPut(Mgr.RLoc, None) || !Unstuck.PlaceAt(Mgr.RLoc, Mgr.RRot, true)))
        return false;
    Cut.PutByPeer();
    if (VSize(Unstuck.PartnerSafeLoc - Mgr.RLoc) < 1500)
        Unstuck.ApplyHideState(Unstuck.PartnerSafeHide);
    return true;
}

// How often a way (up to last) leads through the shut door.
function int Crossings(CoopExtTrail t, Mover m, vector last)
{
    local int i, c;
    local vector from, p, hit;

    if (t.N == 0)
        return 0;
    from = t.At(0);
    for (i = 1; i <= t.N; i++)
    {
        if (i < t.N)
            p = t.At(i);
        else
            p = last;
        if (VSize(p - m.Location) < NEAR_GATE && Hits(m, from, p, hit))
        {
            // a point inside the door: on to the next one
            if (i < t.N && VSize(p - hit) < PAST)
                continue;
            c++;
        }
        from = p;
    }
    return c;
}

// The door is hit on the way from a to b, by something of about half our
// figure's size (not through the gaps between bars).
function bool Hits(Mover m, vector a, vector b, out vector hit)
{
    local Mover o;
    local vector n;

    foreach Mgr.TraceActors(class'Mover', o, hit, n, b, a, HalfSize())
        if (SameDoor(m, o))
            return true;
    return false;
}

// It stood between a and b before it moved, too (a secret wall that opens
// does not shut anything). The way is moved and turned to where the door is
// now, instead of the door back to where it was.
function bool HitBefore(Mover m, int key, vector a, vector b)
{
    local Mover o, t;
    local vector hit, n, at, p, q;
    local rotator r;

    foreach Mgr.AllActors(class'Mover', o, m.Tag)
    {
        at = o.BasePos + o.KeyPos[key];
        r = o.BaseRot + o.KeyRot[key];
        p = o.Location + (((a - at) << r) >> o.Rotation);
        q = o.Location + (((b - at) << r) >> o.Rotation);
        foreach Mgr.TraceActors(class'Mover', t, hit, n, q, p, HalfSize())
            if (t == o)
                return true;
    }
    return false;
}

function vector HalfSize()
{
    local vector size;

    size.X = Mgr.Player.CollisionRadius * 0.5;
    size.Y = size.X;
    size.Z = Mgr.Player.CollisionHeight * 0.5;
    return size;
}
