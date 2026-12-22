//================================================================================
// CoopExtGates - doors and bars that shut for good behind the players.
//
// Nearly every map has bars that shut once and stay shut, so that nobody
// goes back. They are made for one player: with two, the first one shuts
// them in front of the second, or even in front of both (the trigger often
// reaches through the bars). So such a door waits: its trigger is held back,
// and it shuts when both are really through, or HOLD_TIME after the first.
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
//================================================================================

class CoopExtGates extends Object;

const MAX_GATES = 96;
const SCAN_EVERY = 0.1;
const TRIGGER_AFTER = 0.3;    // shut this long: who stands in the trigger
const PARTNER_AFTER = 1.2;    // ... then who is left outside (the partner's own move is seen by then)
const TELL_EVERY = 1.0;
const MOVE_EVERY = 15.0;
const MAX_HELD = 32;
const HOLD_TIME = 30.0;       // a door waits this long for the second player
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
var int Gate[96];             // number of the mover (CoopKeep.MoverAt)
var byte KeyWas[96];
var float ShutAt[96];         // 0: nothing to look at
var byte bStood[96];          // we stood in its trigger as it began to move
var vector StoodAt[96];       // ... the middle of that trigger
var byte bTrigDone[96];       // looked at its triggers
var byte bMoved[96];          // moved us once already
var byte Side[96];            // the partner has gone through it: 1 no, 2 yes, 0 not told yet
var float ToldAt[96];
var int NumGates;
var float ScanAt;
var float MovedAt;

var vector HeldAt[32];        // middle of the doorway
var vector HeldDir[32];       // through it, to the trigger's side
var byte bMeIn[32], bThemIn[32]; // is through
var float FirstAt[32];        // the first one is through since, 0 = nobody
var int HeldGate[32];         // number of the mover (CoopKeep.MoverAt)
var int NumHeld;
var float HereAt;             // the partner was here last
var bool bHolding;            // looked for them on this level
var string MsgLocked;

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

function LevelReset()
{
    ForLevel = None;
    NumGates = 0;
    NumHeld = 0;
    bHolding = false;
    ScanAt = 0;
    MovedAt = -100;
    HereAt = -100;
    Mine.Clear();
    Theirs.Clear();
}

// The movers of this level that shut once and stay.
function Build()
{
    local int i;
    local Mover m;
    local Trigger t;

    LevelReset();
    ForLevel = Mgr.Level;
    // a save made while doors waited: as the map has them (held again below)
    foreach Mgr.AllActors(class'Trigger', t)
        if (t.Group == HELD_MARK)
            Release(t);
    for (i = 0; i < World.NumMovers && NumGates < MAX_GATES; i++)
    {
        m = Kept.MoverAt(i);
        if (m == None || !MovesOnce(m) || Known(m))
            continue;
        Gate[NumGates] = i;
        KeyWas[NumGates] = m.KeyNum;
        ShutAt[NumGates] = 0;
        Side[NumGates] = 0;
        bTrigDone[NumGates] = 0;
        bStood[NumGates] = 0;
        bMoved[NumGates] = 0;
        NumGates++;
    }
    Mgr.LogMsg("gates: "$NumGates$" doors that move once");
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

// Set off once and it stays there: a mover that stops for good, or one that
// toggles and is set off only by what works once. (Lifts and doors one can
// use again are not meant.)
function bool MovesOnce(Mover m)
{
    if (m.IsA('GridMover') || m.Tag == '')
        return false;
    if (m.InitialState == 'TriggerOpenTimed')
        return m.bTriggerOnceOnly;
    return m.InitialState == 'TriggerToggle' && OnceOnly(m.Tag, 0);
}

// All that sends this event does so once (a dispatcher: what sets it off).
function bool OnceOnly(name ev, int depth)
{
    local Actor a;
    local bool bAny, bSends;
    local int k;

    if (ev == '' || depth > 3)
        return false;
    foreach Mgr.AllActors(class'Actor', a)
    {
        bSends = a.Event == ev && Mover(a) == None;
        if (Dispatcher(a) != None)
            for (k = 0; k < 8; k++)
                bSends = bSends || Dispatcher(a).OutEvents[k] == ev;
        if (!bSends)
            continue;
        if (Trigger(a) != None)
        {
            if (!Trigger(a).bTriggerOnceOnly)
                return false;
        }
        else if (Dispatcher(a) != None)
        {
            if (!OnceOnly(a.Tag, depth + 1))
                return false;
        }
        else if (Counter(a) == None)
            return false;
        bAny = true;
    }
    return bAny;
}

function Tick(float dt)
{
    local int i;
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
    for (i = 0; i < NumGates; i++)
    {
        m = Kept.MoverAt(Gate[i]);
        if (m == None || m.bDeleteMe)
            continue;
        if (m.KeyNum == KeyWas[i])
        {
            if (ShutAt[i] == 0)
                bStood[i] = 0;
            continue;
        }
        if (bStood[i] == 0)
            Stands(i, m);
        if (m.bInterpolating)
            continue;
        KeyWas[i] = m.KeyNum;
        ShutAt[i] = now;
        ToldAt[i] = now + PARTNER_AFTER - TELL_EVERY;
        Side[i] = 0;
        bTrigDone[i] = 0;
    }
    if (World.bPartnerHere)
        HereAt = now;
    if (World.bPartnerHere && !bHolding)
        HoldDoors();
    for (i = 0; i < NumHeld; i++)
        HeldTick(i, now);
    if (!World.bPartnerHere)
        return;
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
    foreach Mgr.AllActors(class'Trigger', t)
    {
        if (NumHeld >= MAX_HELD)
            break;
        if (t.Event == '' || !t.bCollideActors || t.TriggerType > TT_PawnProximity)
            continue;
        if (!t.bInitiallyActive || (t.InitialState != '' && t.InitialState != 'NormalTrigger'))
            continue;
        if (!ShutsDoorway(t, c, d))
            continue;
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

    c = vect(0,0,0);
    foreach Mgr.AllActors(class'Actor', a, t.Event)
    {
        m = Mover(a);
        if (m == None || !MovesOnce(m) || m.KeyNum != 0 || m.bInterpolating || m.NumKeys < 2)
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
    p = t.Location - c;
    p.Z = 0;
    if (Abs(by.Z) > Abs(by.X) + Abs(by.Y))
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
    if (Open(t.Event, c, d))
        return true;
    if (Open(t.Event, c + side, d))
        c += side;
    else if (Open(t.Event, c - side, d))
        c -= side;
    else
        return false;
    return true;
}

// The way through is free now, of walls and of the door itself (one that
// opens still stands in it). Another door may stand there: it opens before
// one comes through (the engine names the level, too, where it hits a door).
function bool Open(name door, vector c, vector d)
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
    if (bWall)
        return false;
    foreach Mgr.TraceActors(class'Mover', m, hit, n, b, a, HalfSize())
        if (m.Tag == door)
            return false;
    return true;
}

function HeldTick(int i, float now)
{
    local Trigger t;
    local Mover m;
    local bool bComing, bMe, bThem;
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
    bMeIn[i] = IsThrough(i, t, Mgr.Player.Location, bMeIn[i]);
    if (World.bPartnerHere)
        bThemIn[i] = IsThrough(i, t, Mgr.RLoc, bThemIn[i]);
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
        FirstAt[i] = 0;
        return;
    }
    if (FirstAt[i] == 0)
        FirstAt[i] = now;
    if (bComing && !(bMe && bThem) && now - FirstAt[i] < HOLD_TIME)
        return;
    Mgr.LogMsg("gates: "$t.Event$" shuts, through: me="$bMe$" partner="$bThem);
    Release(t);
    t.Touch(Mgr.Player);
    LetGo(t.Event);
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
function byte IsThrough(int i, Trigger t, vector v, byte bWas)
{
    local vector p;
    local float along;

    p = v - HeldAt[i];
    along = p dot HeldDir[i];
    if (along >= THROUGH)
    {
        if (bWas != 0 || World.Inside(t, v, Mgr.Player.CollisionRadius, Mgr.Player.CollisionHeight))
            return 1;
        return 0;
    }
    p.Z = 0;
    if (VSize(p) < DOORWAY)
        return 0;
    return bWas;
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
    local vector hit;

    if (VSize(Mgr.Player.Location - StoodAt[i]) > NEAR_GATE || !Hits(m, StoodAt[i], Mgr.Player.Location, hit))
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

    if (Mgr.bRemoteDowned && Mgr.bDowned)
        return false;
    if (Mgr.FastTrace(Mgr.RLoc - vect(0,0,1) * FLOOR, Mgr.RLoc))
        return false;
    spot = Mgr.SpotBeside(Mgr.RLoc, Mgr.RRot);
    if ((Hits(m, Mgr.RLoc, spot, hit) || !Unstuck.PlaceAt(spot, Mgr.RRot, true)) && !Unstuck.PlaceAt(Mgr.RLoc, Mgr.RRot, true))
        return false;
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

function vector HalfSize()
{
    local vector size;

    size.X = Mgr.Player.CollisionRadius * 0.5;
    size.Y = size.X;
    size.Z = Mgr.Player.CollisionHeight * 0.5;
    return size;
}
